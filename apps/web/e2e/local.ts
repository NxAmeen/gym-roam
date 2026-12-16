import { execSync } from 'node:child_process';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join, resolve } from 'node:path';

// End-to-end tests run against the LOCAL Supabase stack only.
const repoRoot = resolve(import.meta.dirname, '..', '..', '..');
// CI installs the CLI as `supabase`; locally it is the project's dev dependency.
const cli = process.env.SUPABASE_CLI ?? 'npx supabase';
const env = { ...process.env, SUPABASE_EXPERIMENTAL_STACK: '1' };

function run(args: string): string {
  return execSync(`${cli} ${args}`, { cwd: repoRoot, env, encoding: 'utf8', stdio: 'pipe' });
}

/** The local API address and browser key. Never printed. */
export function localStack(): { url: string; key: string } {
  const out = run('status --env');
  const json = out.match(/\{[\s\S]*\}/);
  if (!json) throw new Error('Local Supabase is not running. Start it with `supabase start`.');
  const status = JSON.parse(json[0]) as Record<string, string>;
  const url = status.API_URL;
  if (!/^http:\/\/(127\.0\.0\.1|localhost):/.test(url)) {
    throw new Error('Refusing to run end-to-end tests against a non-local database.');
  }
  return { url, key: status.PUBLISHABLE_KEY };
}

/** Runs one SQL statement against the local database and returns its rows. */
export function localSql(sql: string): Record<string, unknown>[] {
  const dir = mkdtempSync(join(tmpdir(), 'e2e-sql-'));
  try {
    const file = join(dir, 'setup.sql');
    writeFileSync(file, sql);
    const out = run(`db query --output-format json -f "${file}"`);
    const json = out.match(/\{[\s\S]*\}/);
    return json ? ((JSON.parse(json[0]) as { rows?: Record<string, unknown>[] }).rows ?? []) : [];
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}
