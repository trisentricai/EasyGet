import { defineConfig } from 'vite'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'

// Vite config runs in Node; `process` is there at runtime but the project has
// no @types/node, so declare the one field this file reads.
declare const process: { env: Record<string, string | undefined> }

// Hosts such as Voroa/Render inject PORT and expect the server to bind
// 0.0.0.0 on it. Locally PORT is unset, so `npm run dev` keeps port 3000 on
// localhost and may fall back to the next free port.
const deployedPort = Number(process.env.PORT) || undefined

export default defineConfig({
  plugins: [react(), tailwindcss()],
  // NEXT_UI vertical-slice preview: /preview.html renders flag-gated components
  // against live data without touching the shipped app's routes.
  build: {
    rollupOptions: {
      input: {
        main: 'index.html',
        preview: 'preview.html',
        privacy: 'privacy.html',
      },
    },
  },
  server: {
    port: deployedPort ?? 3000,
    host: deployedPort ? true : undefined,
    strictPort: Boolean(deployedPort),
    // The platform proxy forwards its own Host header; without this Vite
    // answers 403 "Blocked request" for any host it does not know.
    allowedHosts: deployedPort ? true : undefined,
    proxy: {
      '/api': {
        target: 'http://localhost:8000',
        changeOrigin: true,
      },
    },
  },
  preview: {
    port: deployedPort ?? 4173,
    host: true,
    strictPort: Boolean(deployedPort),
    allowedHosts: true,
  },
})
