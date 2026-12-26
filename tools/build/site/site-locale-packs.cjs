// tools/build/site/site-locale-packs.cjs

/**
 * ==============================================================================
 * MODULE: Locale Packs of the Published Lab Pages
 * DESCRIPTION:
 * A Lab page read the application's whole locale file to show a few hundred of
 * its strings: 7,600 texts, 170 KB compressed, often the largest file of a
 * first visit. The site's public tree gives each of these pages a file of its
 * own for each language, with the families of keys its scripts name.
 *
 * FEATURES & RATIONALE:
 * 1. Families, not keys: a script builds a key's end from data (a metric, a
 *    finger), never its first segment, so a family named anywhere in the page's
 *    markup and scripts, those it loads later included, is kept whole.
 * 2. The pages do not change: i18n.js already reads the folder a host gives it
 *    (window.__i18n_base), and the published page gives its own.
 * 3. The shared locale files stay published: the site and the application
 *    windows it frames read them.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { shared } = require('../../lib/paths.cjs');
const { fillCatalogue } = require('../../lib/product/products.cjs');

/** The pages the site frames that read their own strings (the Lab's). */
const LAB_PAGES = Object.freeze([
	'ergotype',
	'layout_analysis',
	'layout_editor',
	'layout_optimizer',
	'layout_try'
]);
const LOCALES = 'core/i18n/data/locales';
const PACKS = `${LOCALES}/pages`;
const LOADER = /<script (?:defer )?src="\.\.\/i18n\.js"><\/script>/;
// Corpora hold counted texts, no key.
const CORPUS = /\/corpus_[a-z0-9_]+\.js$/;

/** The scripts a page loads: those of its markup, then those they name to load later. */
function pageScripts(page) {
	const folder = shared('ui', page);
	const html = fs.readFileSync(path.join(folder, 'index.html'), 'utf8');
	const queue = Array.from(html.matchAll(/<script [^>]*src="([^"]+)"/g), (m) => m[1]);
	const files = new Set();
	while (queue.length > 0) {
		const file = path.resolve(folder, queue.pop());
		if (files.has(file) || CORPUS.test(file) || !fs.existsSync(file)) continue;
		files.add(file);
		const text = fs.readFileSync(file, 'utf8');
		for (const [, named] of text.matchAll(/['"`]([\w./-]+\.js)['"`]/g)) queue.push(named);
	}
	return [...files];
}

/**
 * The families of locale keys a page can show.
 * @param {string} page One of LAB_PAGES.
 * @param {string[]} families Every family of the catalogue.
 * @returns {string[]}
 */
function pageFamilies(page, families) {
	const text = [shared('ui', page, 'index.html'), ...pageScripts(page)]
		.map((file) => fs.readFileSync(file, 'utf8'))
		.join('\n');
	return families.filter((family) => new RegExp(`['"\`]${family}\\.`).test(text));
}

/** A key's family: its first segment. */
const familyOf = (key) => key.slice(0, key.indexOf('.'));

/**
 * The files the packs add to or change in the published shared tree.
 * @returns {Map<string, string>} Path below the shared tree → text: each page's
 *   strings per language, and its markup naming them.
 * @throws {Error} When a page no longer loads i18n.js by the tag it is given before.
 */
function localePacks() {
	const out = new Map();
	const locales = fs.readdirSync(shared(LOCALES)).filter((file) => file.endsWith('.json'));
	const strings = new Map(
		locales.map((file) => [
			file,
			fillCatalogue(JSON.parse(fs.readFileSync(shared(LOCALES, file), 'utf8')))
		])
	);
	const families = [
		...new Set([...strings.values()].flatMap((all) => Object.keys(all).map(familyOf)))
	];
	for (const page of LAB_PAGES) {
		const kept = new Set(pageFamilies(page, families));
		for (const [file, all] of strings)
			out.set(
				`${PACKS}/${page}/${file}`,
				JSON.stringify(
					Object.fromEntries(Object.entries(all).filter(([key]) => kept.has(familyOf(key))))
				)
			);
		const html = fs.readFileSync(shared('ui', page, 'index.html'), 'utf8');
		if (!LOADER.test(html)) throw new Error(`site-locale-packs: ${page} does not load i18n.js`);
		const folder = path.posix.relative(`ui/${page}`, `${PACKS}/${page}`);
		out.set(
			`ui/${page}/index.html`,
			html.replace(
				LOADER,
				(tag) => `<script>window.__i18n_base = '${folder}/';</script>\n\t\t${tag}`
			)
		);
	}
	return out;
}

module.exports = { LAB_PAGES, localePacks };
