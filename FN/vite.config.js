import { defineConfig } from "vite";
import react from "@vitejs/plugin-react";
export default defineConfig({
  plugins: [react()],
  // Expose API_URL to browser code alongside the default VITE_* variables.
  // Anything matching these prefixes ends up in the public bundle.
  envPrefix: ["VITE_", "API_URL"],
  server: {
    port: 5173,
  },
});
