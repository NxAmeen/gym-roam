import react from '@vitejs/plugin-react';
import { loadEnv, type Plugin } from 'vite';
import { defineConfig } from 'vitest/config';

import { contentPolicy } from './src/policy.ts';

/** Adds the content policy to the built page. The dev server needs inline scripts. */
function pagePolicy(): Plugin {
  let backendUrl: string | undefined;
  return {
    name: 'page-policy',
    apply: 'build',
    configResolved(config) {
      backendUrl = loadEnv(config.mode, config.envDir || config.root).VITE_SUPABASE_URL;
    },
    transformIndexHtml() {
      // Without a backend the page only says it is not configured.
      if (!backendUrl) return [];
      return [
        {
          tag: 'meta',
          attrs: {
            'http-equiv': 'Content-Security-Policy',
            content: contentPolicy(backendUrl),
          },
          injectTo: 'head-prepend' as const,
        },
      ];
    },
  };
}

export default defineConfig({
  plugins: [react(), pagePolicy()],
  test: { environment: 'jsdom' },
});
