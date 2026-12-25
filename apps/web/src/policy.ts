/**
 * What the built dashboard page may load and talk to: its own files, and the
 * one backend it is built for. If a harmful script ever got into the page, the
 * browser would refuse to run it or to send data elsewhere.
 */
export function contentPolicy(backendUrl: string): string {
  return [
    "default-src 'none'",
    "script-src 'self'",
    "style-src 'self'",
    "font-src 'self'",
    // The authenticator QR code arrives as a data: image.
    "img-src 'self' data:",
    `connect-src ${new URL(backendUrl).origin}`,
    "form-action 'self'",
    "base-uri 'none'",
  ].join('; ');
}
