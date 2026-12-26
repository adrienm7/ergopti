// tools/test/test-site-locale-packs.cjs

/**
 * ==============================================================================
 * TEST: Locale Packs of the Published Lab Pages
 * DESCRIPTION:
 * The site gives each Lab page a locale file with its own families of keys
 * (site-locale-packs.cjs) instead of the application's 7,600
 * strings. A family left out would show raw keys to a visitor only on the
 * published site, where no page test runs.
 *
 * WHAT IT PROVES:
 * 1. every page the site frames in the Lab has its pack, in every language;
 * 2. a pack holds the locale's own texts, and every key the page's markup or
 *    any script it loads writes whole, wherever the script lives;
 * 3. a page names its pack before i18n.js reads the folder, and nothing else
 *    of its markup changes;
 * 4. each pack stays within its share of the whole locale (a budget).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const zlib = require('node:zlib');
const repoPaths = require('../lib/repo-paths.cjs');
const { shared } = require('../lib/paths.cjs');
const { fillCatalogue } = require('../lib/product/products.cjs');
const { LOCALE_COUNT } = require('../lib/text/locale-set.cjs');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { LAB_PAGES, localePacks } = require('../build/site/site-locale-packs.cjs');

// The largest pack, the editor's, is half of the locale it comes from.
const PACK_BUDGET = 0.6;
const LOCALES = 'core/i18n/data/locales';

const packs = localePacks();
const locales = fs.readdirSync(shared(LOCALES)).filter((file) => file.endsWith('.json'));
assert.equal(locales.length, LOCALE_COUNT);
const read = (file) => fillCatalogue(JSON.parse(fs.readFileSync(shared(LOCALES, file), 'utf8')));
const strings = new Map(locales.map((file) => [file, read(file)]));

// 1. The pages the site frames
const routes = gitPaths(repoPaths.REPO_ROOT, ['ls-files', '-z', repoPaths.rel('site')]).filter(
	(file) => /\/routes\/.*\.svelte$/.test(file)
);
const framed = new Set(
	routes.flatMap((file) =>
		Array.from(
			fs
				.readFileSync(path.join(repoPaths.REPO_ROOT, file), 'utf8')
				.matchAll(/<LabTool [^>]*folder="([a-z_]+)"/g),
			(match) => match[1]
		)
	)
);
assert.ok(framed.size >= 4, `only ${framed.size} framed pages found in the site's routes`);
for (const page of framed) assert.ok(LAB_PAGES.includes(page), `${page} has no locale pack`);

const size = (text) => zlib.gzipSync(text).length;
for (const page of LAB_PAGES) {
	// 2. Every key written whole in the page or a script it loads
	const markup = fs.readFileSync(shared('ui', page, 'index.html'), 'utf8');
	const sources = [markup].concat(
		Array.from(markup.matchAll(/<script [^>]*src="([^"]+)"/g), ([, src]) =>
			fs.readFileSync(path.resolve(shared('ui', page), src), 'utf8')
		)
	);
	const written = new Set(
		sources.flatMap((text) =>
			Array.from(text.matchAll(/['"`]([a-z_]+(?:\.[a-z0-9_]+)+)['"`]/g), (match) => match[1])
		)
	);
	for (const [file, all] of strings) {
		const pack = JSON.parse(packs.get(`${LOCALES}/pages/${page}/${file}`));
		for (const [key, text] of Object.entries(pack)) assert.equal(text, all[key], `${file} ${key}`);
		for (const key of written)
			assert.equal(pack[key], all[key], `${page}: ${key} is missing from its ${file}`);
		const share = size(JSON.stringify(pack)) / size(JSON.stringify(all));
		assert.ok(share < PACK_BUDGET, `${page}: its ${file} is ${share.toFixed(2)} of the locale`);
	}
	// 3. The page names its pack
	const published = packs.get(`ui/${page}/index.html`);
	const added = /<script>window\.__i18n_base = '([^']+)';<\/script>\n\t\t/;
	const [, base] = added.exec(published);
	assert.equal(published.replace(added, ''), markup, `${page}: only the pack's line is added`);
	assert.ok(published.indexOf(base) < published.indexOf('/i18n.js"'), `${page}: before i18n.js`);
	assert.equal(path.posix.join('ui', page, base), `${LOCALES}/pages/${page}/`);
}
console.log(`test-site-locale-packs: ${LAB_PAGES.length} pages × ${locales.length} locales.`);
