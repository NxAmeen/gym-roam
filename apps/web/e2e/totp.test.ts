import { describe, expect, it } from 'vitest';

import { totp } from './totp';

// RFC 6238, appendix B: the SHA-1 secret "12345678901234567890" in base32.
// The RFC lists 8-digit codes; an authenticator app shows the last 6.
const secret = 'GEZDGNBVGY3TQOJQGEZDGNBVGY3TQOJQ';

describe('authenticator codes', () => {
  it('match the standard example values', () => {
    expect(totp(secret, 59_000)).toBe('287082');
    expect(totp(secret, 1_111_111_109_000)).toBe('081804');
    expect(totp(secret, 1_234_567_890_000)).toBe('005924');
    expect(totp(secret, 2_000_000_000_000)).toBe('279037');
  });

  it('ignores spaces and lower case in the key', () => {
    expect(totp(secret.toLowerCase().replace(/(.{4})/g, '$1 '), 59_000)).toBe('287082');
  });
});
