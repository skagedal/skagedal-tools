import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";

// When the Rust binary launches this as a dev server (`log-viewer --dev`), it
// passes the port it wants Vite to listen on and the port its own API server
// is on, so Vite can proxy `/api/*` (including the `/api/stream` SSE endpoint)
// back to it. Run standalone (`pnpm run dev:web` with neither var set), Vite
// uses its own defaults and these blocks are no-ops.
const webPort = process.env.LOG_VIEWER_WEB_PORT;
const apiPort = process.env.LOG_VIEWER_API_PORT;

export default defineConfig({
  plugins: [react()],
  server: {
    // Bind 127.0.0.1 explicitly: the Rust side connects there, and Vite's
    // default "localhost" can resolve to IPv6 ::1 on some systems.
    ...(webPort ? { host: "127.0.0.1", port: Number(webPort), strictPort: true } : {}),
    ...(apiPort
      ? {
          proxy: {
            "/api": {
              target: `http://127.0.0.1:${apiPort}`,
              changeOrigin: true,
            },
          },
        }
      : {}),
  },
});
