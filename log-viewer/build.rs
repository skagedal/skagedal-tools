//! Build script for log-viewer.
//!
//! With the `web` feature on, builds the React app under `browser/` so the
//! `include_dir!` in `src/web/server.rs` embeds an up-to-date copy. Without
//! it, does nothing.

use std::env;
use std::path::PathBuf;

fn main() {
    println!("cargo:rerun-if-env-changed=CARGO_FEATURE_WEB");
    println!("cargo:rerun-if-env-changed=LOG_VIEWER_SKIP_WEB_BUILD");
    if env::var("CARGO_FEATURE_WEB").is_err() {
        return;
    }
    let manifest = PathBuf::from(env::var("CARGO_MANIFEST_DIR").expect("CARGO_MANIFEST_DIR"));
    let browser = manifest.join("browser");
    let dist_index = browser.join("web/dist/index.html");

    // In a `--dev` loop the running Vite server supplies the UI, so the (slow)
    // production `vite build` is wasted work. Skip it when asked — but only
    // when a dist already exists, since `include_dir!` embeds it at compile
    // time regardless of runtime flags. Unsetting the var rebuilds (the
    // rerun-if-env-changed above fires).
    if env::var_os("LOG_VIEWER_SKIP_WEB_BUILD").is_some() && dist_index.exists() {
        println!(
            "cargo:warning=LOG_VIEWER_SKIP_WEB_BUILD set: embedding the existing web/dist \
             without rebuilding (use `--dev` for a live UI; unset to rebuild)"
        );
        return;
    }

    webview_shell::build::build_web_app(
        &browser,
        "build:web",
        &dist_index,
        &[&browser.join("web"), &browser.join("src")],
    );
}
