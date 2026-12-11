import react from '@vitejs/plugin-react'
import { defineConfig } from 'vite'

// https://vite.dev/config/
export default defineConfig({
  plugins: [react()],
  // supabase-js is most of the bundle; one file is fine for a family app.
  build: { chunkSizeWarningLimit: 700 },
})
