import DOMPurify from 'dompurify';

export { escape } from './markdown';
const forbidden = [
  'script',
  'iframe',
  'object',
  'embed',
  'foreignObject',
  'form',
  'base',
  'link',
  'meta',
  'animate',
  'animateTransform',
  'set',
  'image',
  'audio',
  'video',
  'source',
];
function policy(allowStyle: boolean) {
  return {
    FORBID_TAGS: allowStyle ? forbidden : [...forbidden, 'style'],
    FORBID_ATTR: ['srcset', 'formaction', 'action', 'autofocus', 'name'],
    ADD_ATTR: ['viewBox', 'preserveAspectRatio', 'marker-end', 'marker-start', 'crossorigin'],
    ALLOWED_URI_REGEXP: /^(?:(?:https?|mailto|iviewer-local):|[^a-z]|[a-z+.-]+(?:[^a-z+.\-:]|$))/i,
  };
}
export function sanitize(html: string, svg = false): string {
  return DOMPurify.sanitize(html, policy(svg));
}

// DOMPurify checks HTML URLs, but CSS must not load resources outside localImages.
function loadsResource(css: string) {
  // Decode escaped function names without turning escaped punctuation into a fragment prefix.
  const decoded = css.replace(/\\([a-f\d]{1,6})\s?|\\(.)/gi, (_, hex, char) => {
    const letter = hex ? String.fromCharCode(parseInt(hex, 16)) : char;
    return /[a-z-]/i.test(letter) ? letter : '_';
  });
  return /@import|(?:(?:-webkit-)?image-set|src|expression)\s*\(|url\s*\((?![ \t\r\n\f]*['"]?#)/i.test(decoded);
}
const markdownPurifier = DOMPurify(window);
markdownPurifier.addHook('uponSanitizeElement', (node, { tagName }) => {
  if (tagName === 'style' && loadsResource(node.textContent ?? '')) node.parentNode?.removeChild(node);
});
markdownPurifier.addHook('uponSanitizeAttribute', (node, attr) => {
  const { attrName, attrValue } = attr;
  if (attrName === 'src' && node.localName !== 'img') attr.keepAttr = false;
  if (attrName === 'background' || attrName === 'poster') attr.keepAttr = false;
  if ((attrName === 'href' || attrName === 'xlink:href') && node.localName !== 'a' && !attrValue.startsWith('#'))
    attr.keepAttr = false;
  if (/^(?:style|fill|stroke|filter|clip-path|mask|marker-(?:start|mid|end))$/.test(attrName) && loadsResource(attrValue))
    attr.keepAttr = false;
});
export function sanitizedFragment(html: string): DocumentFragment {
  return markdownPurifier.sanitize(html, {
    ...policy(true),
    ALLOWED_URI_REGEXP: /^(?:(?:https?|mailto):|(?![a-z][a-z\d+.-]*:))/i,
    // Keep a leading stylesheet in the fragment instead of the parser's discarded head.
    FORCE_BODY: true,
    RETURN_DOM_FRAGMENT: true,
  }) ?? document.createDocumentFragment();
}
export function localImages(root: ParentNode, baseDir: string) {
  for (const img of root.querySelectorAll('img')) {
    const original = img.getAttribute('src')?.trim();
    img.removeAttribute('src');
    if (!original) continue;
    if (/^data:image\/(png|jpe?g|gif|webp);base64,/i.test(original)) {
      img.src = original;
      continue;
    }
    let path: string;
    try {
      path = decodeURIComponent(original);
    } catch {
      continue;
    }
    if (/^(?:[a-z][\w+.-]*:|\/)|[\\\u0000-\u001f]/i.test(path)) continue;
    // Only native can decide whether the normalized candidate is in a grant.
    // Treat encoded traversal differently from an ordinary Markdown parent reference.
    if (/(?:^|\/)(?:%2e%2e|\.%2e|%2e\.)(?:\/|$)/i.test(original)) continue;
    const native = !!baseDir || location.protocol === 'iviewer-app:';
    const directory = native ? baseDir : decodeURIComponent(new URL('.', location.href).pathname);
    const parts: string[] = [];
    let outside = false;
    for (const part of `${directory}/${path}`.split('/')) {
      if (part === '..') {
        if (!parts.length) {
          outside = true;
          break;
        }
        parts.pop();
      } else if (part && part !== '.') parts.push(part);
    }
    if (outside || !parts.length) continue;
    img.dataset.originalSrc = original;
    img.crossOrigin = 'anonymous';
    img.src =
      native
        ? `iviewer-local://asset?path=${encodeURIComponent('/' + parts.join('/'))}`
        : '/' + parts.map(encodeURIComponent).join('/');
  }
}
