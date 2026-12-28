import { fileURLToPath } from 'node:url'
import react from '@vitejs/plugin-react'
import tailwindcss from '@tailwindcss/vite'
import { defineConfig } from 'vite'

// 构建产物直接写进仓库的 docs/，GitHub Pages 从 main 分支 /docs 托管。
export default defineConfig({
  base: './',
  plugins: [react(), tailwindcss()],
  resolve: {
    alias: { '@': fileURLToPath(new URL('./src', import.meta.url)) },
  },
  build: {
    outDir: '../docs',
    emptyOutDir: true,
    chunkSizeWarningLimit: 1600,
  },
})
