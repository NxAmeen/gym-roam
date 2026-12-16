import type { ReactNode } from 'react';

/**
 * Keeps a value such as an email, ID, reference or amount reading left to right,
 * also inside a right-to-left (Arabic) page.
 */
export function Ltr({ children }: { children: ReactNode }) {
  return <bdi dir="ltr">{children}</bdi>;
}
