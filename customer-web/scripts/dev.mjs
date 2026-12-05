// Start the customer web app in whichever mode the host expects.
//
// Platforms such as Voroa detect a Vite project and run `npm run dev` both
// locally and in production. Serving the dev server to real traffic is slow
// (on-demand transform, no minified assets) and needs a long health check,
// so when the platform provides PORT we serve the already-built `dist`
// instead. Without PORT (local development) this is plain `vite`.
//
// The build phase runs `npm run build` before this script, so `dist/` exists
// on the platform.

import { spawn } from "node:child_process";

const port = process.env.PORT;
const cli = "node_modules/vite/bin/vite.js";

const args = port
  ? ["preview", "--host", "0.0.0.0", "--port", String(port), "--strictPort"]
  : [];

console.log(
  port
    ? `[dev] PORT=${port} set - serving the production build with vite preview`
    : "[dev] no PORT - starting the vite dev server",
);

const child = spawn(process.execPath, [cli, ...args], { stdio: "inherit" });

child.on("exit", (code, signal) => {
  if (signal) process.kill(process.pid, signal);
  else process.exit(code ?? 0);
});
