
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
  // Update service worker and generate version files on build
  if (mode === 'production') {
    // Update service worker with build timestamp
    const swPath = path.resolve(__dirname, 'public/sw.js');
    let swContent = fs.readFileSync(swPath, 'utf-8');
    swContent = swContent.replace('__BUILD_TIMESTAMP__', BUILD_TIMESTAMP);
    fs.writeFileSync(swPath, swContent);
    console.log(`[Build] Service Worker cache version: swadeshi-${BUILD_TIMESTAMP}`);

    // Generate version.json for runtime version checking
    const versionInfo = {
      version: APP_VERSION,
      buildTimestamp: BUILD_TIMESTAMP,
      buildDate: BUILD_DATE.toISOString()
    };
    fs.writeFileSync(
      path.resolve(__dirname, 'public/version.json'),
      JSON.stringify(versionInfo, null, 2)
    );
    console.log(`[Build] App version: ${APP_VERSION}`);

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
      // In production, Vercel/Netlify rewrites handle this instead.
      // This bypasses Jio and other ISP blocks on *.supabase.co domains.
      '/api/supabase': {
        target: 'https://swadeshisolutions.co.in',
        changeOrigin: true,
        // When proxying to Vercel, we actually DON'T want to rewrite the path 
        // because Vercel handles the /api/supabase -> real supabase routing.
        // We just want to forward the request as-is to the Vercel app.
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
