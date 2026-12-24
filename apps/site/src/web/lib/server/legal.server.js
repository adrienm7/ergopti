// apps/site/src/web/lib/server/legal.server.js

/**
 * ==============================================================================
 * MODULE: Legal Pages
 * DESCRIPTION:
 * The legal notice, the privacy policy and the licences, in English and in
 * French, from the Markdown of content/legal and the facts they share. A
 * placeholder nobody fills, an empty fact or a page missing in one language
 * stops the build: a legal page is never published with a hole.
 * ==============================================================================
 */

import { existsSync } from 'node:fs';
import { Marked } from 'marked';
import { resolve } from '$app/paths';
import history from '../../content/data/_history/site_history.json';
import facts from '../../content/legal/facts.json';
import storage from '../../content/legal/storage.json';
import products from '#manifest/products.json' with { type: 'json' };
import { translator } from '#lib/i18n/index.js';
import { DISCORD, ISSUES, REPOSITORY } from '#lib/navigation.js';
import { repoPaths } from './driver-files.server.js';

const files = import.meta.glob('../../content/legal/*/*.md', {
	eager: true,
	query: '?raw',
	import: 'default'
});
const FRONT_MATTER = /^---\ntitle: (.+)\ndescription: (.+)\n---\n/;
/** The full list of the app's connections, linked once the repository has it. */
const CONNECTIONS = 'network-connections.md';

/** The legal pages, by the name in their address. */
export const LEGAL_PAGES = Object.freeze(['notice', 'privacy', 'licences']);

/** The sentences that depend on a fact, per language. */
const SENTENCES = {
	en: {
		email: (address) => `- **E-mail:** [${address}](mailto:${address})`,
		network: (href) =>
			`The repository has [the full list](${href}): every address, when, and what is sent.`
	},
	fr: {
		email: (address) => `- **Courriel :** [${address}](mailto:${address})`,
		network: (href) =>
			`Le dépôt en donne [la liste complète, en anglais](${href}) : chaque adresse, quand, et ce qui est envoyé.`
	}
};

/** French sets its double signs apart by a space that never breaks. */
const DOUBLE_SIGNS = / (?=[:;!?»])|(?<=«) /g;
const NO_BREAK_SPACE = '\u00a0';

/** One source file of a language. */
function source(language, name) {
	const text = files[`../../content/legal/${language}/${name}.md`];
	if (text === undefined) throw new Error(`legal: no ${name} in ${language}`);
	return text;
}

/** A filled text with the spaces of its language, wherever each sentence came from. */
function typeset(language, text) {
	return language === 'fr' ? text.replace(DOUBLE_SIGNS, NO_BREAK_SPACE) : text;
}

/** A placeholder of the text, or the start of an address: « {publisher} », « (site:issues ». */
const PLACEHOLDER = /\{([\w.]+)\}|(?<=\]\()site:(\w+)/g;

/** Fill every placeholder; an unknown or empty one stops the build. */
function fill(text, values) {
	return text.replace(PLACEHOLDER, (placeholder, word, address) => {
		const name = word ?? address;
		const value = values[name];
		if (typeof value !== 'string') throw new Error(`legal: ${placeholder} has no value`);
		return value;
	});
}

/** A fact that must be written. */
function required(value, name) {
	if (typeof value !== 'string' || value.trim() === '') throw new Error(`legal: ${name} is empty`);
	return value;
}

/** What the site keeps in the browser: how many choices, then each of them, from their one list. */
function stored(language) {
	const items = storage.map((choice) => `- ${required(choice[language], choice.key)}`);
	return [translator(language).t('legal.stored', { count: items.length }), '', ...items].join('\n');
}

/** What the placeholders of a language stand for. */
function valuesOf(language) {
	const { email, network } = SENTENCES[language];
	const values = {
		app: products.products.app.current.display,
		stored: stored(language),
		publisher: required(facts.publisher, 'publisher'),
		'host.name': required(facts.host.name, 'host.name'),
		'host.address': required(facts.host.address, 'host.address'),
		private: required(facts.private_report, 'private_report'),
		issues: `${ISSUES}/new/choose`,
		repository: REPOSITORY,
		discord: DISCORD,
		email: facts.email === null ? '' : `\n${email(required(facts.email, 'email'))}\n`,
		network: existsSync(repoPaths.abs('docs', CONNECTIONS))
			? network(`${REPOSITORY}/blob/dev/${repoPaths.rel('docs', CONNECTIONS)}`)
			: ''
	};
	return { ...values, contact: fill(source(language, 'contact'), values).trim() };
}

/** A renderer that knows the site's own addresses from the others. */
const marked = new Marked({
	renderer: {
		link({ href, tokens }) {
			const label = this.parser.parseInline(tokens);
			return href.startsWith('/')
				? `<a href="${resolve(href)}">${label}</a>`
				: `<a href="${href}" rel="external">${label}</a>`;
		}
	}
});

/**
 * One legal page.
 * @param {'en'|'fr'} language Its language.
 * @param {string} name One of LEGAL_PAGES.
 * @returns {{title: string, description: string, html: string, updated: string|null}} The page;
 *   `updated` is the date of the last commit that changed its file.
 */
export function legalPage(language, name) {
	const text = typeset(language, fill(source(language, name), valuesOf(language)));
	const front = FRONT_MATTER.exec(text);
	if (!front) throw new Error(`legal: ${language}/${name} has no title and description`);
	const file = repoPaths.rel('site', `content/legal/${language}/${name}.md`);
	return {
		title: front[1],
		description: front[2],
		html: marked.parse(text.slice(front[0].length)),
		updated: history.last_updated[file] ?? null
	};
}
