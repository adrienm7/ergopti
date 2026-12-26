// tools/mutation/modules/svelte-site/markup.mjs

/**
 * ==============================================================================
 * MODULE: Site Mutation Harness, Markup
 * DESCRIPTION:
 * Reads the markup of a rendered or mounted component, for the harness and the
 * tests.
 * ==============================================================================
 */

import { SCOPE_CLASS } from './compile.mjs';

/**
 * Leaves out of rendered markup what Svelte adds for itself.
 * @param {string} raw The markup.
 * @returns {string} Without comments, scope classes and outer blanks.
 */
export function cleanHtml(raw) {
	return raw
		.replace(/<!--[\s\S]*?-->/g, '')
		.replace(/ class="([^"]*)"/g, (whole, names) => {
			const kept = names.replace(SCOPE_CLASS, '').trim();
			if (kept === names) return whole;
			return kept ? ` class="${kept}"` : '';
		})
		.trim();
}

const ENTITIES = { amp: '&', lt: '<', gt: '>', quot: '"', '#39': "'", nbsp: '\u00a0' };
const decode = (text) => text.replace(/&([#\w]+);/g, (whole, name) => ENTITIES[name] ?? whole);

/**
 * The elements of some markup, in order: enough for assertions on render()'s
 * output. Anything finer is a job for mount().
 * @param {string} html The markup.
 * @param {string} name The tag name.
 * @returns {{attributes: Record<string, string>, inner: string, text: string}[]}
 *   A flag attribute is ''. `text` is the text inside, entities decoded and
 *   blanks collapsed.
 */
export function elements(html, name) {
	const tags = new RegExp(`<(/?)${name}((?:\\s+[^\\s=>/]+(?:="[^"]*")?)*)\\s*(/?)>`, 'g');
	const found = [];
	const open = [];
	for (const match of html.matchAll(tags)) {
		if (match[1]) {
			const element = open.pop();
			if (!element) throw new Error(`A </${name}> closes nothing`);
			element.inner = html.slice(element.from, match.index);
			continue;
		}
		const attributes = {};
		for (const [, key, value = ''] of match[2].matchAll(/([^\s=>/]+)(?:="([^"]*)")?/g))
			attributes[key] = decode(value);
		const element = { attributes, inner: '', from: match.index + match[0].length };
		found.push(element);
		if (!match[3]) open.push(element);
	}
	return found.map(({ attributes, inner }) => ({
		attributes,
		inner,
		text: decode(inner.replace(/<!--[\s\S]*?-->|<[^>]*>/g, ''))
			.replace(/[ \t\r\n]+/g, ' ')
			.trim()
	}));
}
