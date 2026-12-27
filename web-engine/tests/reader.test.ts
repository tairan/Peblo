import { describe, expect, it, vi } from 'vitest';
import { readFileSync } from 'node:fs';
import { parseDocument } from '../src/core/parser';
import { sanitize } from '../src/core/sanitizer';
import { installBridge, defaults, type Annotation } from '../src/core/bridge';
import { toc } from '../src/core/toc';
import { ReaderSearch } from '../src/core/search';
import { locate, exportAnnotationsMarkdown } from '../src/features/remark';
import { splitSlides } from '../src/features/slidev';
import { diagramType } from '../src/core/markdown';
import { themes, applyTheme } from '../src/themes';
const fixture = (name: string) => readFileSync('../fixtures/' + name, 'utf8');
function parsed(md: string, options?: Parameters<typeof parseDocument>[1]) {
  const root = document.createElement('main');
  root.append(parseDocument(md, options).fragment);
  return root;
}
it('signals readiness and serializes typed native messages', async () => {
  const send = vi.fn(),
    dispatch = vi.fn();
  installBridge(dispatch, send);
  expect(send).toHaveBeenCalledWith({ type: 'ready' });
  await window.__PEBLO__.dispatch({ type: 'reloadLocalAssets' });
  expect(dispatch).toHaveBeenCalledWith({ type: 'reloadLocalAssets' });
});
it('keeps literal search offsets and Unicode case folding after emoji', () => {
  const root = document.createElement('main');
  root.textContent = '📖 SK+ sk+ ſK+ skk École école';
  const search = new ReaderSearch(root, vi.fn());
  function highlights(query: string, caseSensitive = false) {
    search.run({ query, caseSensitive, action: 'find' });
    return [...root.querySelectorAll('mark.pb-search-hit')].map(mark => mark.textContent);
  }
  expect(highlights('sk+')).toEqual(['SK+', 'sk+', 'ſK+']);
  expect(highlights('SK+', true)).toEqual(['SK+']);
  expect(highlights('école')).toEqual(['École', 'école']);
  expect(highlights('📖')).toEqual(['📖']);
});
describe('Markdown pipeline', () => {
  it('renders fixture metadata, heading hierarchy, tasks, notes and alerts', () => {
    const r = parsed(fixture('01-gfm-basics.md'));
    expect(r.querySelector('h1')?.dataset.sourceLine).toBe('7');
    expect(toc(r)[0].children[0].slug).toBe('drafts');
    expect(r.querySelectorAll('.alert')).toHaveLength(5);
    expect(r.querySelectorAll('input:checked')).toHaveLength(1);
    expect(r.querySelector('.footnotes')?.textContent).toContain('appendix');
    expect(r.querySelector('details')?.textContent).toContain('reviewers');
  });
  it('localizes generated frontmatter and review headings', () => {
    expect(parsed('---\ntitle: Test\n---\n# A', { language: 'zh-Hans' }).querySelector('summary')?.textContent).toBe('文档元数据');
    expect(exportAnnotationsMarkdown([], 'zh-Hans')).toBe('# 审阅批注');
  });
  it('keeps unique slugs, block anchors and optional frontmatter', () => {
    const r = parsed('---\ntitle: A\n---\n# A\n\n# A\n\n# A-1\n\n> text\n\n---\n\n```ts\nx\n```', {
      showFrontmatter: false,
    });
    expect([...r.querySelectorAll('h1')].map((h) => h.id)).toEqual(['a', 'a-1', 'a-1-1']);
    expect(r.querySelector('details')).toBeNull();
    for (const block of r.querySelectorAll('pre,blockquote,hr,h1,p'))
      expect(block.hasAttribute('data-source-line')).toBe(true);
  });
  it('rewrites only images within document scope', () => {
    const r = parsed(fixture('04-local-assets/index.md') + '\n![outside](%2e%2e/secret)', {
      baseDir: '/docs',
    });
    const imgs = r.querySelectorAll('img');
    expect(imgs[0].getAttribute('src')).toBe('peblo-local://asset?path=%2Fdocs%2Fimages%2Farch.png');
    expect(imgs[0].dataset.originalSrc).toBe('./images/arch.png');
    expect(imgs[2].hasAttribute('src')).toBe(false);
  });
  it('resolves ordinary parent-relative images from the document directory', () => {
    const root = parsed('![arch](../04-local-assets/images/arch.png)\n![denied](../../../etc/passwd)', { baseDir: '/fixtures/08-edge-cases' });
    expect(root.querySelector('img')?.getAttribute('src')).toBe('peblo-local://asset?path=%2Ffixtures%2F04-local-assets%2Fimages%2Farch.png');
    expect(root.querySelectorAll('img')[1].hasAttribute('src')).toBe(false);
  });
  it('recognizes all diagram aliases and XML draw.io auto-detection', () => {
    expect(diagramType('plantuml', 'A --> B')).toBe('plantuml');
    expect(diagramType('puml', 'A --> B')).toBe('plantuml');
    expect(diagramType('uml', 'A --> B')).toBe('plantuml');
    expect(diagramType('echarts', '{}')).toBe('echarts');
    expect(diagramType('svg', '<svg/>')).toBe('svg');
    expect(diagramType('xml', '<mxGraphModel/>')).toBe('drawio');
    expect(diagramType('xml', '<root/>')).toBeUndefined();
  });
  it('falls back to highlighted source when each diagram engine is disabled', () => {
    const source = ['plantuml', 'echarts', 'svg', 'vega', 'vega-lite', 'graphviz', 'drawio', 'canvas', 'infographic']
      .map(language => `\`\`\`${language}\n{}\n\`\`\``).join('\n\n');
    const root = parsed(source, { disabled: ['plantuml', 'echarts', 'svg', 'vega', 'graphviz', 'drawio', 'canvas', 'infographic'] });
    expect(root.querySelectorAll('.diagram-block')).toHaveLength(0);
    expect(root.querySelectorAll('.code-block')).toHaveLength(9);
  });
  it('recognizes three nonempty delimiter-only slides', () => {
    expect(parseDocument('# One\n\n---\n\nTwo\n\n---\n\n# Three').hasSlidev).toBe(true);
  });
  it('detects decks while preserving rules inside code fences', () => {
    const source = fixture('05-slidev-deck.md');
    expect(parseDocument(source).hasSlidev).toBe(true);
    expect(splitSlides(source)).toHaveLength(5);
    expect(splitSlides('# page\n```md\n---\n```\n---\nnext')).toHaveLength(2);
    expect(parseDocument('# A\n\n---\n\n---').hasSlidev).toBe(false);
  });
  it('preserves safe native HTML layout, CSS and metadata', () => {
    const r = parsed(`<style>
.grid { display: grid; }
</style>
<section id="architecture" class="grid" data-layout="cards" style="gap: 1rem">

  <aside class="card" data-kind="context">Context</aside>

  <div class="card" data-kind="main">Main</div>

</section>`);
    expect(r.querySelector('style')?.textContent).toContain('.grid { display: grid; }');
    const section = r.querySelector('section');
    expect(section?.id).toBe('architecture');
    expect(section?.className).toBe('grid');
    expect(section?.dataset.layout).toBe('cards');
    expect(section?.getAttribute('style')).toBe('gap: 1rem');
    expect(section?.querySelector(':scope > aside.card')?.getAttribute('data-kind')).toBe('context');
    expect(section?.querySelector(':scope > div.card')?.getAttribute('data-kind')).toBe('main');
  });
  it('keeps native layout classes separate from generated diagram and empty-document controls', () => {
    const r = parsed('<section class="empty"><aside>Context</aside><div class="diagram-block" data-type="mermaid">Main</div></section>', { disabled: ['mermaid'] });
    expect(r.querySelector('.empty aside')?.textContent).toBe('Context');
    expect(r.querySelector('.diagram-block')?.textContent).toBe('Main');
    expect(r.querySelector('[data-peblo-diagram],[data-peblo-empty]')).toBeNull();
    expect(parsed('```mermaid\ngraph TD\n```').querySelector('[data-peblo-diagram]')).not.toBeNull();
    expect(parsed('').querySelector('[data-peblo-empty]')).not.toBeNull();
  });
  it('keeps inline HTML around Markdown content', () => {
    const r = parsed('See <span class="label" style="color: red">**Context**</span> here.');
    expect(r.querySelector('p > span.label > strong')?.textContent).toBe('Context');
  });
  it('allows local SVG references and blocks resource loads outside the image pipeline', () => {
    const r = parsed(`<style>.card { filter: url(#shadow); }</style>
<style>@import "https://example.org/style.css";</style>
<style>.card { background: image-set("file:///private/image" 1x); }</style>
<div class="card" onclick="bad()" style="background: url(javascript:bad)">
  <span style="background: u\\72l(peblo-local://asset)">Context</span>
  <a href="javascript:bad">bad</a><a href="#architecture">local</a>
  <input type="image" src="https://example.org/x">
  <img src="file:///private/image"><img src="data:text/html,bad">
  <svg><rect fill="url(blob:bad)"/><foreignObject>bad</foreignObject></svg>
  <script>bad()</script><iframe></iframe><object></object><embed>
</div>`);
    expect(r.querySelectorAll('style')).toHaveLength(1);
    expect(r.querySelector('style')?.textContent).toContain('url(#shadow)');
    expect(r.querySelector('a[href]')?.getAttribute('href')).toBe('#architecture');
    expect(r.querySelector('[style],[onclick],[src],[fill],script,iframe,object,embed,foreignObject')).toBeNull();
  });
  it('blocks dangerous raw HTML, SVG, URL and event attributes', () => {
    const r = parsed(fixture('06-xss-security.md'));
    expect(
      r.querySelector('[onerror],[onload],script,[href^="javascript:"],img[src*="passwd"]'),
    ).toBeNull();
    const output = sanitize(
      '<svg><foreignObject><p>x</p></foreignObject><script>bad</script><circle r="3"/></svg><iframe></iframe><object></object><embed>',
      true,
    );
    expect(output).toContain('circle');
    expect(output).not.toMatch(/foreignObject|script|iframe|object|embed/i);
  });
});
it('re-anchors duplicate quotations using surrounding text', () => {
  const a: Annotation = {
    id: 'a',
    position: { start: 0, end: 3 },
    quote: { exact: 'cat', prefix: 'second ', suffix: '!' },
    createdAt: 'now',
    comment: 'Keep this',
  };
  expect(locate('cat first, second cat!', a)).toEqual({ start: 18, end: 21 });
  expect(exportAnnotationsMarkdown([a])).toContain('> cat\n\nKeep this');
});
it('registers twelve light and at least eight dark themes with shared tokens', () => {
  const modes = Object.keys(themes).map((theme) => applyTheme({ ...defaults, theme }, false));
  expect(modes.filter(Boolean).length).toBeGreaterThanOrEqual(8);
  expect(modes.filter((m) => !m).length).toBeGreaterThanOrEqual(12);
  expect(document.documentElement.style.getPropertyValue('--pb-code-bg')).toBeTruthy();
});
