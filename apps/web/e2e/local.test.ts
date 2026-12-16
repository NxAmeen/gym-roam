import { describe, expect, it } from 'vitest';

import { parseStatus } from './local';

// Made-up values. The CLI's output differs by where it runs: CI got plain
// KEY="value" lines, while the local run got JSON.
const url = 'http://127.0.0.1:54321';
const key = 'sb_publishable_made_up';

describe('reading the local stack status', () => {
  it('reads the JSON format, with the values under env', () => {
    const out = JSON.stringify({ env: { API_URL: url, PUBLISHABLE_KEY: key }, runtime: {} });
    expect(parseStatus(out)).toEqual({ url, key });
  });

  it('reads the flat JSON format', () => {
    expect(parseStatus(JSON.stringify({ API_URL: url, PUBLISHABLE_KEY: key }))).toEqual({ url, key });
  });

  it('reads plain KEY="value" lines', () => {
    const out = `Stack is ready.\nAPI_URL="${url}"\nPUBLISHABLE_KEY="${key}"\nDB_URL="postgresql://x"\n`;
    expect(parseStatus(out)).toEqual({ url, key });
  });

  it('says the stack is not running when nothing can be read', () => {
    expect(() => parseStatus('')).toThrow('Local Supabase is not running');
  });

  it('refuses a database that is not local', () => {
    const out = JSON.stringify({ env: { API_URL: 'https://abc.supabase.co', PUBLISHABLE_KEY: key } });
    expect(() => parseStatus(out)).toThrow('non-local');
  });
});
