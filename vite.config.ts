
import { defineConfig } from "vite";
import react from "@vitejs/plugin-react-swc";
import path from "path";
import { componentTagger } from "lovable-tagger";
import { mcpPlugin } from "@lovable.dev/mcp-js/stacks/supabase/vite";
import { sentryVitePlugin } from "@sentry/vite-plugin";
import fs from "fs";

// Read version from package.json
const packageJson = JSON.parse(fs.readFileSync(path.resolve(__dirname, 'package.json'), 'utf-8'));
const APP_VERSION = packageJson.version;

// Generate build timestamp for service worker cache busting
const BUILD_DATE = new Date();
const BUILD_TIMESTAMP = BUILD_DATE.getTime().toString();

// https://vitejs.dev/config/
export default defineConfig(({ mode }) => {
  // Generate version.json on production build; SW timestamp stamping runs in closeBundle on dist/sw.js
  if (mode === 'production') {
    const versionInfo = {
      version: APP_VERSION,
      buildTimestamp: BUILD_TIMESTAMP,
      buildDate: BUILD_DATE.toISOString()
    };
    fs.writeFileSync(
      path.resolve(__dirname, 'public/version.json'),
      JSON.stringify(versionInfo, null, 2)
    );
    console.log(`[Build] App version: ${APP_VERSION} (tracked in version.json)`);
  }

  return {
  esbuild: {
    pure: mode === 'production' ? ['console.log', 'console.info', 'console.debug'] : [],
  },
  define: {
    __APP_VERSION__: JSON.stringify(APP_VERSION),
  },
  server: {
    host: "::",
    port: 8080,
    watch: {
      ignored: ['**/android/**', '**/dist/**', '**/.git/**'],
    },
    proxy: {
      // Proxy /api/supabase to the real Supabase URL during local development.
      // In production, Netlify/Cloudflare rewrites handle this instead.
      '/api/supabase': {
        target: 'https://api.swadeshisolutions.co.in',
        changeOrigin: true,
        rewrite: (reqPath: string) => reqPath.replace(/^\/api\/supabase/, ''),
        secure: true,
        configure: (proxy: any) => {
          proxy.on('error', (err: any) => {
            console.error('[Proxy Error]', err.message);
          });
        },
      },
    },
  },
  plugins: [
    react(),
    mcpPlugin(),
    mode === 'development' &&
    componentTagger(),
    mode === 'production' && {
      name: 'stamp-dist-service-worker',
      closeBundle() {
        const distSwPath = path.resolve(__dirname, 'dist/sw.js');
        if (fs.existsSync(distSwPath)) {
          const swContent = fs.readFileSync(distSwPath, 'utf-8');
          fs.writeFileSync(distSwPath, swContent.replace(/__BUILD_TIMESTAMP__/g, BUILD_TIMESTAMP));
          console.log(`[Build] Stamped dist/sw.js cache version: swadeshi-${BUILD_TIMESTAMP}`);
        }
      },
    },
    mode === 'production' && {
      name: 'strip-unsafe-inline-csp',
      transformIndexHtml(html: string) {
        return html.replace(
          /(script-src\s+[^"]*?)'unsafe-inline'\s*/i,
          '$1',
        );
      },
    },
    mode === 'production' &&
    process.env.SENTRY_AUTH_TOKEN &&
    sentryVitePlugin({
      org: process.env.SENTRY_ORG,
      project: process.env.SENTRY_PROJECT,
      authToken: process.env.SENTRY_AUTH_TOKEN,
      url: process.env.SENTRY_URL || 'https://de.sentry.io/',
      release: { name: APP_VERSION },
      sourcemaps: {
        filesToDeleteAfterUpload: ['./dist/**/*.map'],
      },
    }),
  ].filter(Boolean),
  resolve: {
    alias: {
      "@": path.resolve(__dirname, "./src"),
    },
  },
  build: {
    sourcemap: mode === 'production' && Boolean(process.env.SENTRY_AUTH_TOKEN) ? 'hidden' : false,
    chunkSizeWarningLimit: 1500, // Suppress warnings for expected large vendor chunks like pdf/excel utils
    rollupOptions: {
      output: {
        manualChunks: {
          // Vendor chunks - split large dependencies
          'react-vendor': ['react', 'react-dom', 'react-router-dom'],
          'ui-vendor': [
            '@radix-ui/react-dialog',
            '@radix-ui/react-dropdown-menu',
            '@radix-ui/react-tabs',
            '@radix-ui/react-select',
            '@radix-ui/react-toast',
          ],
          'data-vendor': ['@supabase/supabase-js', '@tanstack/react-query'],
          'chart-vendor': ['recharts', 'highcharts', 'highcharts-react-official'],
          'form-vendor': ['react-hook-form', '@hookform/resolvers', 'zod'],
          'utils-vendor': ['date-fns', 'clsx', 'tailwind-merge'],
          'pdf-vendor': ['jspdf', 'html2canvas', 'html2pdf.js'],
          'excel-vendor': ['xlsx', 'exceljs'],
          'icon-vendor': ['lucide-react'],
        },
      },
    },
  },

  test: {
    globals: true,
    environment: 'jsdom',
    setupFiles: './src/tests/setup.ts',
  },
};
});
