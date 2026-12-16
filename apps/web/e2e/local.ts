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

/**
 * Reads the local API address and browser key from `supabase status` output.
 * The CLI prints JSON in some places and KEY="value" lines in others (CI).
 */
export function parseStatus(out: string): { url: string; key: string } {
  let values: Record<string, unknown> = {};
  const json = out.match(/\{[\s\S]*\}/);
  if (json) {
    try {
      const status = JSON.parse(json[0]) as Record<string, unknown>;
      values = (status.env as Record<string, unknown> | undefined) ?? status;
    } catch {
      values = {};
    }
  }
  for (const [, name, value] of out.matchAll(/^([A-Z_]+)="?([^"\r\n]*)"?\s*$/gm)) {
    values[name] ??= value;
  }
  const url = values.API_URL;
  const key = values.PUBLISHABLE_KEY;
  if (typeof url !== 'string' || typeof key !== 'string' || !url || !key) {
    throw new Error('Local Supabase is not running. Start it with `supabase start`.');
  }
  if (!/^http:\/\/(127\.0\.0\.1|localhost):/.test(url)) {
    throw new Error('Refusing to run end-to-end tests against a non-local database.');
  }
  return { url, key };
}

/** The local API address and browser key. Never printed. */
export function localStack(): { url: string; key: string } {
  return parseStatus(run('status --output-format json'));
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
