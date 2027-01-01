# log-viewer (browser package)

The React app for log-viewer's `--web` / browser-style view, plus a
small Vite-backed Node CLI used to develop it.

For everyday log viewing, use the Rust `log-viewer` binary (`../`)
— its TUI is the default front-end, and `-w` / `--web` opens the
React app embedded in the binary.

## Layout

- `web/` — the Vite project root for the React app. `web/src/`
  is the React source, `web/dist/` (gitignored) is the build
  output.
- `src/` — the Node CLI that, in dev, runs the same `web/` app
  through a Vite dev server with the same `/api/meta` and
  `/api/stream` SSE endpoints the Rust binary's `--web` mode
  serves. Use this to work on the React app with hot-reload.

The Rust crate's `build.rs` runs `pnpm install && pnpm run build:web`
in this directory whenever it builds with `--features web`, so the
React app is always part of the Rust build pipeline.

## Working on the React app

```bash
# From this directory:
pnpm install        # one-time setup

# Vite dev server with hot reload, fed from a JSONL file:
pnpm dev ../examples/sample.jsonl

# Vite dev server fed from a streaming command:
pnpm dev -- --exec ../examples/streaming-logs
```

The Node CLI accepts the same `-f`, `--exec`, `--profile`, `--port`,
`--host`, and `--no-open` flags it always did — see
[`src/index.ts`](src/index.ts).

There is now a second way to get the same hot-reload loop, **through the
Rust binary** rather than this Node CLI:

```bash
# From the crate root (../):
cargo run --features web -- --dev ../examples/sample.jsonl
```

That runs the real `--web` API plumbing and spawns `pnpm run dev:web` (a
plain `vite web` dev server) next to it, proxying `/api` back to the Rust
server — see [`../src/web/dev.rs`](../src/web/dev.rs). It exercises the
production code path, where this Node CLI is a separate reimplementation.
Once that path is comfortable enough for everyday React work, this Node
CLI can be retired (see [`../TODO.md`](../TODO.md)).

To produce a static build (what the Rust binary embeds):

```bash
pnpm run build:web
# → web/dist/{index.html, assets/...}
```

## Configuration

This Node dev CLI reads its **own** config file,
`~/.config/skagedal-tools/log-viewer/config.json5` (JSON5) — the path and
format the original TS log-viewer used. It is **deliberately separate**
from the config the Rust binary reads, which is TOML at
`~/.config/skagedal-tools/log-viewer/config.toml`.

The two files are independent and neither is required:

- **A missing `config.json5` is normal, not an error.** When it is absent
  the dev CLI falls back to the same built-in defaults the Rust tool uses
  (time / level / message columns, no profiles or triggers). You only need
  one if you want custom fields, profiles, or triggers while developing the
  React app.
- The dev CLI does **not** read `config.toml`, and the Rust tool does not
  read `config.json5`. The parsers differ (JSON5 here, TOML there), so you
  cannot feed one file to the other side; use `-c <path>` or
  `LOG_VIEWER_CONFIG` to point the dev CLI at a specific JSON5 file. The
  two formats use the same key names, so a config.json5 mirrors a
  config.toml field-for-field, except that this CLI has no
  `flatten_fields` or `color_by_field` and ignores them.

This split is a transitional artifact: it disappears when this Node CLI is
retired (see [`../TODO.md`](../TODO.md)), after which `config.toml` is the
single source of truth.

See [`../README.md`](../README.md) for the full config reference (the
field/profile/trigger model is the same).

## Why this still exists

The Rust binary's `--web` mode embeds a pre-built copy of `web/dist/`
and serves it from a hand-rolled localhost HTTP server. That works
great for users but is awkward for developing the React app, since
every change needs `cargo build --features web`. The Vite dev server
in this package — invoked via `pnpm dev` — gives the usual
hot-reload loop instead. Once you're happy with a change, the
`build.rs`-driven rebuild picks it up the next time the Rust binary
is built.

See [`../TODO.md`](../TODO.md) for the longer-term plan to drop the
Node CLI entirely once the Rust binary's `--web` mode supports
hot-reload directly.
