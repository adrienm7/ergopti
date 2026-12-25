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

import { readFileSync } from 'node:fs';
import { Marked } from 'marked';
import { resolve } from '$app/paths';
import history from '../../content/data/_history/site_history.json';
import facts from '../../content/legal/facts.json';
import storage from '../../content/legal/storage.json';
import products from '#manifest/products.json' with { type: 'json' };
import { translator } from '#lib/i18n/index.js';
import { DEFAULT_LANGUAGE } from '#lib/i18n/languages.js';
import { DISCORD, ISSUES, REPOSITORY } from '#lib/navigation.js';
import { repoPaths } from './driver-files.server.js';
import { tableRenderer } from './markdown-table.server.js';

const files = import.meta.glob('../../content/legal/*/*.md', {
	eager: true,
	query: '?raw',
	import: 'default'
});
const FRONT_MATTER = /^---\ntitle: (.+)\ndescription: (.+)\n---\n/;
/** The full list of the app's connections: the page its menu opens, after the words on that menu. */
const CONNECTIONS = 'network-connections.md';
const CONNECTIONS_START = '\n{app} has no account';

/** The legal pages, by the name in their address. */
export const LEGAL_PAGES = Object.freeze(['notice', 'privacy', 'connections', 'licences']);

/** The sentences that depend on a fact, per language. */
const SENTENCES = {
	en: {
		email: (address) => `- **E-mail:** [${address}](mailto:${address})`,
		network: '[The full list](/legal/connections) gives every address, when, and what is sent.'
	},
	fr: {
		email: (address) => `- **Courriel :** [${address}](mailto:${address})`,
		network:
			'[La liste complète](/fr/legal/connections) donne chaque adresse, quand, et ce qui est envoyé.'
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

/** Every connection of the app: the repository's document in English, its translation in French. */
function connections(language, app) {
	if (language !== DEFAULT_LANGUAGE)
		return source(language, 'connections-list').replaceAll('{app}', app);
	const text = readFileSync(repoPaths.abs('docs', CONNECTIONS), 'utf8');
	const start = text.indexOf(CONNECTIONS_START.replace('{app}', app));
	if (start === -1) throw new Error(`legal: ${CONNECTIONS} no longer starts its list as expected`);
	return text.slice(start).trim();
}

/** What the placeholders of a language stand for. */
function valuesOf(language) {
	const { email, network } = SENTENCES[language];
	const app = products.products.app.current.display;
	const values = {
		app,
		connections: connections(language, app),
		stored: stored(language),
		publisher: required(facts.publisher, 'publisher'),
		'host.name': required(facts.host.name, 'host.name'),
		'host.address': required(facts.host.address, 'host.address'),
		private: required(facts.private_report, 'private_report'),
		issues: `${ISSUES}/new/choose`,
		repository: REPOSITORY,
		discord: DISCORD,
		email: facts.email === null ? '' : `\n${email(required(facts.email, 'email'))}\n`,
		network
	};
	return { ...values, contact: fill(source(language, 'contact'), values).trim() };
}

/** A renderer that knows the site's own addresses from the others. */
const rendererOf = (language) =>
	new Marked({
		renderer: {
			link({ href, tokens }) {
				const label = this.parser.parseInline(tokens);
				return href.startsWith('/')
					? `<a href="${resolve(href)}">${label}</a>`
					: `<a href="${href}" rel="external">${label}</a>`;
			},
			table: tableRenderer((count) => translator(language).t('learn.table', { count }))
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
		html: rendererOf(language).parse(text.slice(front[0].length)),
		updated: history.last_updated[file] ?? null
	};
}
