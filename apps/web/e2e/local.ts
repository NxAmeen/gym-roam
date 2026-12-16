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

/**
 * Reads the rows from `supabase db query --output-format json` output. Locally
 * the CLI wraps them as {"rows": [...]}; in CI it prints a bare list.
 */
export function parseRows(out: string): Record<string, unknown>[] {
  const list = out.indexOf('[');
  const object = out.indexOf('{');
  const starts = [list, object].filter((at) => at >= 0);
  if (starts.length > 0) {
    const start = Math.min(...starts);
    const end = out.lastIndexOf(start === list ? ']' : '}');
    try {
      const value = JSON.parse(out.slice(start, end + 1)) as unknown;
      if (Array.isArray(value)) return value as Record<string, unknown>[];
      const rows = (value as { rows?: unknown }).rows;
      if (Array.isArray(rows)) return rows as Record<string, unknown>[];
    } catch {
      // Falls through to the error below.
    }
  }
  throw new Error('Could not read the query result from the Supabase CLI.');
}

function runSqlFile(sql: string): string {
  const dir = mkdtempSync(join(tmpdir(), 'e2e-sql-'));
  try {
    const file = join(dir, 'setup.sql');
    writeFileSync(file, sql);
    // Throws if the statement fails: the CLI then exits with an error.
    return run(`db query --output-format json -f "${file}"`);
  } finally {
    rmSync(dir, { recursive: true, force: true });
  }
}

/** Runs one SQL query against the local database and returns its rows. */
export function localSql(sql: string): Record<string, unknown>[] {
  return parseRows(runSqlFile(sql));
}

/**
 * Runs one SQL statement that returns no rows, such as a `do` block. Only its
 * success counts: in CI the CLI prints just "DO" for these.
 */
export function localExec(sql: string): void {
  runSqlFile(sql);
}
