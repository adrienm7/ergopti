// apps/site/src/web/lib/server/readme.server.js

/**
 * ==============================================================================
 * MODULE: README Renderer
 * DESCRIPTION:
 * Renders a passage of a module's README or changelog for the developer pages.
 * HTML written in the Markdown is shown as text, its comments left out, a relative link opens the
 * file in the repository, since the site does not serve it, and a wide table scrolls in its own frame.
 * ==============================================================================
 */

import { Marked } from 'marked';
import { withFrenchSpaces } from '../i18n/core.js';

/** A note for the generators and the authors of the file. */
const COMMENT = /<!--[\s\S]*?-->/g;
const ESCAPES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' };
const escape = (text) => text.replace(/[&<>"]/g, (char) => ESCAPES[char]);
/** The page heads each README section with an h2, so what is inside starts at level three. */
const FIRST_LEVEL = 3;

/** A link that is a whole list item is a target of its own, not a link in a sentence. */
function markLoneLink({ tokens: [text] }) {
	const [first, ...others] = text?.tokens ?? [];
	if (first?.type === 'link' && !others.length) first.alone = true;
}

/**
 * Render a Markdown passage.
 * @param {string} markdown The passage.
 * @param {(href: string) => string} link Maps a link's target to the URL to open.
 * @param {string} [language] The language of the passage.
 * @param {ReturnType<import('./markdown-table.server.js').tableRenderer>} [table] How the page shows
 *   its tables; one renderer for all its passages, so that each table keeps its own number.
 * @returns {string} HTML.
 */
export function renderReadme(markdown, link, language, table) {
	const marked = new Marked({
		walkTokens(token) {
			if (token.type === 'list_item') markLoneLink(token);
			if (language === 'fr' && token.type === 'text' && !token.tokens)
				token.text = withFrenchSpaces(token.text);
		},
		renderer: {
			...(table && { table }),
			html: ({ text }) => escape(text.replace(COMMENT, '')),
			heading({ tokens, depth }) {
				const level = Math.max(FIRST_LEVEL, depth);
				return `<h${level}>${this.parser.parseInline(tokens)}</h${level}>\n`;
			},
			link({ href, tokens, alone }) {
				const look = alone ? ' class="title-link"' : '';
				return `<a${look} href="${escape(link(href))}">${this.parser.parseInline(tokens)}</a>`;
			}
		}
	});
	return marked.parse(markdown);
}
