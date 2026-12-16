// The one Node function the style test uses. The project has no Node types.
declare module 'node:fs' {
  export function readFileSync(path: string, encoding: 'utf8'): string;
}
