// apps/site/src/web/lib/server/readme.server.js

/**
 * ==============================================================================
 * MODULE: README Renderer
 * DESCRIPTION:
 * Renders a passage of a module's README or changelog for the developer pages.
 * HTML written in the Markdown is shown as text, and a relative link opens the
 * file in the repository, since the site does not serve it.
 * ==============================================================================
 */

import { Marked } from 'marked';

const ESCAPES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' };
const escape = (text) => text.replace(/[&<>"]/g, (char) => ESCAPES[char]);
/** README headings start at level three under the page's own section headings. */
const HEADING_BASE = 1;

/**
 * Render a Markdown passage.
 * @param {string} markdown The passage.
 * @param {(href: string) => string} link Maps a link's target to the URL to open.
 * @returns {string} HTML.
 */
export function renderReadme(markdown, link) {
	const marked = new Marked({
		renderer: {
			html: ({ text }) => escape(text),
			heading({ tokens, depth }) {
				const level = Math.min(6, Math.max(3, depth + HEADING_BASE));
				return `<h${level}>${this.parser.parseInline(tokens)}</h${level}>\n`;
			},
			link({ href, tokens }) {
				return `<a href="${escape(link(href))}">${this.parser.parseInline(tokens)}</a>`;
			}
		}
	});
	return marked.parse(markdown);
}
