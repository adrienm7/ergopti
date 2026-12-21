// apps/site/src/web/lib/js/markdown.js

/**
 * ==============================================================================
 * MODULE: Site Markdown Subset
 * DESCRIPTION:
 * Turns the Markdown the repository's READMEs and CHANGELOGs use into HTML at
 * build time, for the developer reference pages: headings, paragraphs,
 * bullet and numbered lists, fenced code, inline code, emphasis and links.
 *
 * FEATURES & RATIONALE:
 * 1. Subset by design: the module READMEs follow one template (Purpose,
 *    Public API, Data, Tests, How to add…), so a small renderer covers them
 *    and the site takes no Markdown dependency.
 * 2. Escaped first: every text run is escaped before markup is added, so a
 *    README can never inject HTML into the page.
 * 3. Fail fast: an unclosed code fence is an error, not a silently truncated
 *    page.
 * 4. Links: relative links leave the site for the file on GitHub, through
 *    the `linkBase` the caller gives, since the site does not serve the
 *    repository's Markdown files.
 * ==============================================================================
 */

/**
 * Escape the HTML special characters of a text run.
 * @param {string} text Raw text.
 * @returns {string} Text safe inside an element or a quoted attribute.
 */
export function escapeHtml(text) {
	return text
		.replaceAll('&', '&amp;')
		.replaceAll('<', '&lt;')
		.replaceAll('>', '&gt;')
		.replaceAll('"', '&quot;')
		.replaceAll("'", '&#39;');
}

/**
 * Render the inline Markdown of one already-joined text block.
 * @param {string} text The block's text.
 * @param {(href: string) => string} link Maps a link target to the URL to use.
 * @returns {string} HTML.
 */
function inline(text, link) {
	// Code spans first: their content is literal, so they are cut out and put
	// back after the other rules ran on the rest.
	const spans = [];
	let out = escapeHtml(text).replace(/`([^`]+)`/g, (_, code) => {
		spans.push(`<code>${code}</code>`);
		return `\u0000${spans.length - 1}\u0000`;
	});
	out = out
		.replace(/\[([^\]]+)\]\(([^)\s]+)\)/g, (_, label, href) => {
			const target = escapeHtml(link(href.replaceAll('&amp;', '&')));
			return `<a href="${target}">${label}</a>`;
		})
		.replace(/\*\*([^*]+)\*\*/g, '<strong>$1</strong>')
		.replace(/(^|[^\w*])\*([^*\s][^*]*)\*/g, '$1<em>$2</em>')
		.replace(/(^|[^\w_])_([^_\s][^_]*)_(?=[^\w]|$)/g, '$1<em>$2</em>');
	return out.replace(/\u0000(\d+)\u0000/g, (_, i) => spans[Number(i)]);
}

/**
 * Render a Markdown document to HTML.
 * @param {string} source The Markdown text.
 * @param {{link?: (href: string) => string, headingShift?: number}} [options]
 *   `link` rewrites link targets (identity by default); `headingShift` adds
 *   levels to every heading so a README's `#` fits under the page's title.
 * @returns {string} HTML.
 * @throws {Error} When a code fence is never closed.
 */
export function renderMarkdown(source, options = {}) {
	const link = options.link ?? ((href) => href);
	const shift = options.headingShift ?? 0;
	const lines = source.replace(/\r\n?/g, '\n').split('\n');
	const html = [];
	let paragraph = [];
	let list = null;

	const flushParagraph = () => {
		if (paragraph.length) html.push(`<p>${inline(paragraph.join(' '), link)}</p>`);
		paragraph = [];
	};
	const flushList = () => {
		if (list)
			html.push(
				`<${list.tag}>${list.items.map((item) => `<li>${inline(item.join(' '), link)}</li>`).join('')}</${list.tag}>`
			);
		list = null;
	};

	for (let i = 0; i < lines.length; i++) {
		const line = lines[i];
		const fence = line.match(/^```\s*([\w-]*)\s*$/);
		if (fence) {
			flushParagraph();
			flushList();
			const body = [];
			let closed = false;
			for (i++; i < lines.length; i++) {
				if (/^```\s*$/.test(lines[i])) {
					closed = true;
					break;
				}
				body.push(lines[i]);
			}
			if (!closed) throw new Error(`markdown: code fence opened at line ${i} is never closed`);
			const lang = fence[1] ? ` data-lang="${escapeHtml(fence[1])}"` : '';
			html.push(`<pre${lang}><code>${escapeHtml(body.join('\n'))}</code></pre>`);
			continue;
		}
		// HTML comments (the file-path header of every README) are not content.
		if (/^<!--.*-->\s*$/.test(line)) continue;
		const heading = line.match(/^(#{1,6})\s+(.*)$/);
		if (heading) {
			flushParagraph();
			flushList();
			const level = Math.min(6, heading[1].length + shift);
			html.push(`<h${level}>${inline(heading[2].trim(), link)}</h${level}>`);
			continue;
		}
		const item = line.match(/^\s{0,3}([-*]|\d+\.)\s+(.*)$/);
		if (item) {
			flushParagraph();
			const tag = /\d/.test(item[1]) ? 'ol' : 'ul';
			if (list && list.tag !== tag) flushList();
			list ??= { tag, items: [] };
			list.items.push([item[2]]);
			continue;
		}
		if (line.trim() === '') {
			flushParagraph();
			flushList();
			continue;
		}
		// A continuation line belongs to the open list item, else to the paragraph.
		if (list && /^\s+\S/.test(line)) list.items[list.items.length - 1].push(line.trim());
		else {
			flushList();
			paragraph.push(line.trim());
		}
	}
	flushParagraph();
	flushList();
	return html.join('\n');
}

/**
 * Split a Markdown document into its level-two sections.
 * @param {string} source The Markdown text.
 * @returns {{title: string, intro: string, sections: {heading: string, body: string}[]}}
 *   The level-one title, the text before the first level-two heading and each
 *   level-two section with its own Markdown.
 */
export function splitSections(source) {
	const lines = source.replace(/\r\n?/g, '\n').split('\n');
	let title = '';
	const intro = [];
	const sections = [];
	let inFence = false;
	for (const line of lines) {
		if (/^```/.test(line)) inFence = !inFence;
		const h1 = !inFence && line.match(/^#\s+(.*)$/);
		const h2 = !inFence && line.match(/^##\s+(.*)$/);
		if (h1 && !title) title = h1[1].trim();
		else if (h2) sections.push({ heading: h2[1].trim(), lines: [] });
		else if (sections.length) sections[sections.length - 1].lines.push(line);
		else intro.push(line);
	}
	return {
		title,
		intro: intro.join('\n').trim(),
		sections: sections.map((s) => ({ heading: s.heading, body: s.lines.join('\n').trim() }))
	};
}
