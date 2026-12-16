/**
 * Matches the element whose whole text is `text`, even when part of it sits in
 * its own element (such as a left-to-right amount). Picks the innermost match.
 */
export const wholeText = (text: string) => (_content: string, element: Element | null) =>
  element?.textContent === text &&
  !Array.from(element.children).some((child) => child.textContent === text);

/** True when the element sits in a left-to-right wrapper. */
export const isLtr = (element: Element) => element.closest('bdi[dir="ltr"]') !== null;
