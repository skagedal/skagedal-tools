//! The `--dev` path for web mode (Unix only).
//!
//! Rather than serving the embedded, pre-built React app, this starts a Vite
//! dev server with hot-reload and points the webview at it. Vite serves the
//! app and proxies `/api/*` back to the in-process API server — so HMR stays
//! same-origin (no websocket proxying needed) and the `/api/meta` +
//! `/api/stream` contract is byte-for-byte the same as production `--web`.
//!
//! It shells out to `pnpm run dev:web` in the `browser/` source tree, located
//! via the compile-time `CARGO_MANIFEST_DIR` (overridable with
//! `LOG_VIEWER_BROWSER_DIR`). That makes it developer-only: it only works from
//! a source checkout, which is the only place `--dev` makes sense.
//!
//! Lifecycle: Vite runs in its own process group so the whole tree (pnpm plus
//! the node/esbuild children it spawns) can be torn down at once. A [`Drop`]
//! guard kills that group when the webview window closes (or on any early
//! return or panic), and a `signal-hook` thread kills it on `SIGINT`/`SIGTERM`
//! — covering both "close the window" and "Ctrl-C in the terminal".

use std::net::{TcpListener, TcpStream};
use std::os::unix::process::CommandExt;
use std::process::{Child, Command, Stdio};
use std::sync::Arc;
use std::thread;
use std::time::{Duration, Instant};

use anyhow::{Context, Result, bail};

use super::server::{self, EMPTY_DIST, ServerState};
use crate::config::Config;
use crate::source::EntryStream;
use crate::triggers::TriggerRuntime;

/// How long to wait for Vite to start listening before giving up.
const READY_TIMEOUT: Duration = Duration::from_secs(60);

pub fn run(
    config: Config,
    source_label: String,
    stream: EntryStream,
    triggers: TriggerRuntime,
) -> Result<()> {
    let state = Arc::new(ServerState::new(&config, source_label.clone()));
    let handler_state = state.clone();
    // `start` lives in the shared crate; `WEB_DIST`/`handle` are ours. Here we
    // pass the empty asset set — Vite serves the app, we only answer `/api/*`.
    let api_port = webview_shell::server::start(
        &EMPTY_DIST,
        Arc::new(move |request, stream| server::handle(&handler_state, request, stream)),
    )
    .context("starting API server")?;

    super::spawn_consumer(stream, triggers, state);

    let web_port = free_port().context("finding a free port for the Vite dev server")?;
    let browser_dir = browser_dir();

    eprintln!("log-viewer (web, dev) — starting Vite dev server in {browser_dir}");
    eprintln!("  api: 127.0.0.1:{api_port}  web: 127.0.0.1:{web_port}");
    eprintln!("  source: {source_label}");

    let mut child = Command::new("pnpm")
        .args(["run", "dev:web"])
        .current_dir(&browser_dir)
        .env("LOG_VIEWER_API_PORT", api_port.to_string())
        .env("LOG_VIEWER_WEB_PORT", web_port.to_string())
        .stdin(Stdio::null())
        // Own process group, so the whole Vite tree can be signalled at once.
        .process_group(0)
        .spawn()
        .with_context(|| {
            format!(
                "spawning `pnpm run dev:web` in {browser_dir} \
                 (is pnpm on PATH, and have you run `pnpm install` there?)"
            )
        })?;

    let pgid = child.id() as i32;
    let _guard = ChildGuard { pgid };
    install_signal_handler(pgid);

    wait_until_ready(&mut child, web_port)?;

    let url = format!("http://127.0.0.1:{web_port}/");
    eprintln!("log-viewer (web, dev) listening at {url}");

    webview_shell::window::open(
        &url,
        &format!("log-viewer — {source_label}"),
        (1100.0, 720.0),
        None,
    )
    // When the window closes, `_guard` tears down the Vite process group.
}

/// Bind an ephemeral port, note it, and release it. There is a small race
/// between here and Vite binding it (with `strictPort`), but in practice the
/// window is milliseconds; if Vite loses the race it exits and
/// [`wait_until_ready`] reports it.
fn free_port() -> Result<u16> {
    let listener = TcpListener::bind("127.0.0.1:0")?;
    Ok(listener.local_addr()?.port())
}

fn browser_dir() -> String {
    std::env::var("LOG_VIEWER_BROWSER_DIR")
        .unwrap_or_else(|_| concat!(env!("CARGO_MANIFEST_DIR"), "/browser").to_string())
}

/// Poll until the Vite dev server accepts connections, failing fast if it
/// exits first or the timeout elapses.
fn wait_until_ready(child: &mut Child, web_port: u16) -> Result<()> {
    let deadline = Instant::now() + READY_TIMEOUT;
    loop {
        if let Some(status) = child.try_wait().context("polling the Vite dev server")? {
            bail!(
                "the Vite dev server exited before it was ready ({status}); \
                 run `pnpm install` in the browser/ directory and check the `dev:web` script"
            );
        }
        if TcpStream::connect(("127.0.0.1", web_port)).is_ok() {
            return Ok(());
        }
        if Instant::now() >= deadline {
            bail!("timed out waiting for the Vite dev server on 127.0.0.1:{web_port}");
        }
        thread::sleep(Duration::from_millis(150));
    }
}

/// Catch `SIGINT`/`SIGTERM` (e.g. Ctrl-C in the terminal, which does not reach
/// the child's separate process group) and tear the Vite tree down before
/// exiting.
fn install_signal_handler(pgid: i32) {
    use signal_hook::consts::{SIGINT, SIGTERM};
    use signal_hook::iterator::Signals;

    let Ok(mut signals) = Signals::new([SIGINT, SIGTERM]) else {
        return;
    };
    thread::spawn(move || {
        if signals.forever().next().is_some() {
            kill_group(pgid);
            std::process::exit(130);
        }
    });
}

/// Kills the child's whole process group: `SIGTERM`, a short grace period,
/// then `SIGKILL`. A negative pid targets the group. Signalling an
/// already-dead group is a harmless no-op.
fn kill_group(pgid: i32) {
    unsafe {
        libc::kill(-pgid, libc::SIGTERM);
    }
    thread::sleep(Duration::from_millis(300));
    unsafe {
        libc::kill(-pgid, libc::SIGKILL);
    }
}

struct ChildGuard {
    pgid: i32,
}

impl Drop for ChildGuard {
    fn drop(&mut self) {
        kill_group(self.pgid);
    }
}
