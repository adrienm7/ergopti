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

import { Marked, Renderer } from 'marked';
import { withFrenchSpaces } from '../i18n/core.js';
import { translator } from '../i18n/index.js';

/** A note for the generators and the authors of the file. */
const COMMENT = /<!--[\s\S]*?-->/g;
const ESCAPES = { '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;' };
const escape = (text) => text.replace(/[&<>"]/g, (char) => ESCAPES[char]);
/** The page heads each README section with an h2, so what is inside starts at level three. */
const FIRST_LEVEL = 3;

/**
 * Render a Markdown passage.
 * @param {string} markdown The passage.
 * @param {(href: string) => string} link Maps a link's target to the URL to open.
 * @param {string} [language] The language of the passage.
 * @param {{tables: number}} [page] How many tables the page has so far, shared by its passages so
 *   that each table's frame has a name of its own.
 * @returns {string} HTML.
 */
export function renderReadme(markdown, link, language, page = { tables: 0 }) {
	const { t } = translator(language);
	const marked = new Marked({
		walkTokens(token) {
			if (language === 'fr' && token.type === 'text' && !token.tokens)
				token.text = withFrenchSpaces(token.text);
		},
		renderer: {
			html: ({ text }) => escape(text.replace(COMMENT, '')),
			heading({ tokens, depth }) {
				const level = Math.max(FIRST_LEVEL, depth);
				return `<h${level}>${this.parser.parseInline(tokens)}</h${level}>\n`;
			},
			table(token) {
				const table = Renderer.prototype.table.call(this, token);
				const label = escape(t('learn.table', { count: ++page.tables }));
				return `<div class="scroll" role="region" tabindex="0" aria-label="${label}">${table}</div>\n`;
			},
			link({ href, tokens }) {
				return `<a href="${escape(link(href))}">${this.parser.parseInline(tokens)}</a>`;
			}
		}
	});
	return marked.parse(markdown);
}
