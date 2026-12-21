// tools/test/test-site-data.cjs

/**
 * ==============================================================================
 * MODULE: Site Build-Time Data Gate
 * DESCRIPTION:
 * The redesigned site prints no figure, list or reference typed by hand: it
 * reads them from the repository while it prerenders. This gate runs those
 * readers outside the build, so a broken source fails in seconds instead of
 * in a seven-minute build, and pins the rules each one promises.
 *
 * WHAT IS CHECKED:
 * 1. The Markdown subset escapes HTML, keeps code literal, rewrites links and
 *    refuses an unclosed code fence.
 * 2. The i18n catalogue: every locale file has exactly the keys of fr.json,
 *    every plural value has `other`, every product placeholder resolves, no
 *    value types a product name the manifest owns, and the translator throws
 *    on a missing key or slot.
 * 3. The comparison tables: every tool has a known value for every feature,
 *    each feature has a label, each « partial » cell has a note and each note
 *    sits on a real, non-« yes » cell.
 * 4. The layout comparison runs the analyzer on its configured layouts and
 *    corpora, each metric has a label, and every value is a finite number.
 * 5. The developer reference reads every workspace module, and follows the
 *    re-exports of a public entry to the doc comment of each function.
 * 6. The site facts are positive counts and the layout version matches the
 *    registry.
 * 7. The SEO helpers: canonical URLs match the static pages (no trailing
 *    slash but on the root), the origin comes from
 *    the CNAME file, JSON-LD cannot close its script element, and the
 *    sitemap lists each page once.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { pathToFileURL } = require('node:url');

const ROOT = path.resolve(__dirname, '..', '..');
const SITE_LIB = path.join(ROOT, 'apps', 'site', 'src', 'web', 'lib');
const LOCALES_DIR = path.join(SITE_LIB, 'i18n', 'locales');
const COMPARISONS_DIR = path.join(SITE_LIB, 'data', 'comparisons');
const VALUES = new Set(['yes', 'partial', 'no']);

/**
 * Import one of the site's ES modules.
 * @param {string} rel Path below the site's lib folder.
 * @returns {Promise<any>} The module namespace.
 */
const load = (rel) => import(pathToFileURL(path.join(SITE_LIB, rel)).href);

/**
 * Read a JSON file.
 * @param {string} file Absolute path.
 * @returns {any} The parsed document.
 */
const readJson = (file) => JSON.parse(fs.readFileSync(file, 'utf8'));

/**
 * Look a dotted key up in a nested object.
 * @param {object} root The object.
 * @param {string} key The dotted key.
 * @returns {unknown} The value or undefined.
 */
function at(root, key) {
	return key
		.split('.')
		.reduce((node, part) => (node && typeof node === 'object' ? node[part] : undefined), root);
}

/**
 * Every string value of a catalogue, with its key.
 * @param {object} node A catalogue or one of its objects.
 * @param {string} [prefix] The key of node.
 * @returns {[string, string][]} Key and value pairs.
 */
function strings(node, prefix = '') {
	const out = [];
	for (const [name, value] of Object.entries(node)) {
		if (name.startsWith('_')) continue;
		const key = prefix ? `${prefix}.${name}` : name;
		if (typeof value === 'string') out.push([key, value]);
		else if (Array.isArray(value)) value.forEach((v, i) => out.push([`${key}.${i}`, v]));
		else if (value && typeof value === 'object') out.push(...strings(value, key));
	}
	return out;
}

async function main() {
	// ==========================
	// ======= 1/ Markdown =======
	// ==========================
	const { renderMarkdown, splitSections } = await load('js/markdown.js');
	const html = renderMarkdown(
		'# Title\n\nA <b>tag</b> and `x < y` with [a link](docs/a.md) and [out](https://example.org).\n\n- one\n  more\n- two\n\n```js\nif (a < b) {}\n```',
		{ link: (href) => (href.startsWith('http') ? href : `https://repo/${href}`) }
	);
	assert.match(html, /A &lt;b&gt;tag&lt;\/b&gt;/, 'markdown: raw HTML is escaped');
	assert.match(html, /<code>x &lt; y<\/code>/, 'markdown: inline code stays literal');
	assert.match(
		html,
		/href="https:\/\/repo\/docs\/a\.md"/,
		'markdown: relative links are rewritten'
	);
	assert.match(html, /href="https:\/\/example\.org"/, 'markdown: absolute links are kept');
	assert.match(html, /<li>one more<\/li>/, 'markdown: a continuation line joins its item');
	assert.match(
		html,
		/<pre data-lang="js"><code>if \(a &lt; b\) \{\}<\/code><\/pre>/,
		'markdown: fenced code'
	);
	assert.throws(() => renderMarkdown('```\nnever closed'), /never closed/, 'markdown: open fence');
	const split = splitSections('# T\n\nIntro\n\n## A\n\n```\n## not a heading\n```\n\n## B\n\nb');
	assert.deepEqual(
		split.sections.map((s) => s.heading),
		['A', 'B'],
		'markdown: a heading inside a fence does not split'
	);

	// ======================
	// ======= 2/ i18n =======
	// ======================
	const { createTranslator, productNames, catalogueKeys } = await load('i18n/core.js');
	const products = readJson(path.join(ROOT, 'manifest', 'products.json'));
	const names = productNames(products);
	const fr = readJson(path.join(LOCALES_DIR, 'fr.json'));
	const reference = catalogueKeys(fr);
	assert.ok(reference.length > 100, `i18n: fr.json has only ${reference.length} keys`);
	for (const file of fs.readdirSync(LOCALES_DIR).filter((f) => f.endsWith('.json'))) {
		const catalogue = readJson(path.join(LOCALES_DIR, file));
		assert.deepEqual(
			catalogueKeys(catalogue).sort(),
			[...reference].sort(),
			`i18n: ${file} keys differ from fr.json`
		);
		const { t } = createTranslator(file.slice(0, -5), catalogue, names);
		for (const key of catalogueKeys(catalogue)) {
			const value = at(catalogue, key);
			if (value && typeof value === 'object' && !Array.isArray(value))
				assert.ok('other' in value, `i18n: ${file} ${key} plural has no other`);
			if (typeof value === 'string' && !/\{[a-zA-Z_]\w*\}/.test(value)) t(key);
		}
		// The names the manifest owns are placeholders: a typed copy would
		// survive a rename. The bare layout name is also the project's brand.
		for (const [key, value] of strings(catalogue))
			for (const [placeholder, name] of Object.entries(names))
				if (name !== names.layout && name.length > 3)
					assert.ok(
						!value.includes(name),
						`i18n: ${file} ${key} types « ${name} »; write {@${placeholder}}`
					);
	}
	const { t } = createTranslator('fr', fr, names);
	assert.throws(() => t('no.such.key'), /no text at no\.such\.key/, 'i18n: a missing key throws');
	assert.throws(
		() => t('common.version'),
		/needs a value for \{version\}/,
		'i18n: a missing slot throws'
	);
	assert.throws(() => t('facts.hotstrings'), /numeric count/, 'i18n: a plural needs a count');
	assert.equal(t('facts.metrics', { count: 1 }), '1 mesure', 'i18n: plural one');
	assert.match(t('site.description'), new RegExp(names.app), 'i18n: {@app} is filled');

	// =============================
	// ======= 3/ Comparisons =======
	// =============================
	for (const file of fs.readdirSync(COMPARISONS_DIR).filter((f) => f.endsWith('.json'))) {
		const table = readJson(path.join(COMPARISONS_DIR, file));
		const section = file.slice(0, -5);
		const tools = table.tools.map((tool) => tool.id);
		assert.equal(table.tools.filter((tool) => tool.self).length, 1, `${file}: one tool is ours`);
		assert.ok(table.tools[0].self, `${file}: our tool is the first column`);
		assert.match(table.checked, /^\d{4}-\d{2}-\d{2}$/, `${file}: checked is a date`);
		const notes = at(fr, `compare.${section}.notes`) ?? {};
		for (const feature of table.features) {
			assert.equal(
				typeof at(fr, `compare.${section}.features.${feature.id}`),
				'string',
				`${file}: no label for ${feature.id}`
			);
			assert.deepEqual(
				Object.keys(feature.values).sort(),
				[...tools].sort(),
				`${file}: ${feature.id} misses a tool`
			);
			for (const [tool, value] of Object.entries(feature.values)) {
				assert.ok(VALUES.has(value), `${file}: ${feature.id}.${tool} is ${value}`);
				if (value === 'partial')
					assert.equal(
						typeof notes[tool]?.[feature.id],
						'string',
						`${file}: partial ${tool}.${feature.id} needs a note`
					);
			}
		}
		for (const [tool, byFeature] of Object.entries(notes))
			for (const feature of Object.keys(byFeature)) {
				const row = table.features.find((f) => f.id === feature);
				assert.ok(row && tools.includes(tool), `${file}: note on unknown cell ${tool}.${feature}`);
				assert.notEqual(row.values[tool], 'yes', `${file}: note on a plain yes ${tool}.${feature}`);
			}
	}

	// ==================================
	// ======= 4/ Layout comparison =======
	// ==================================
	const { layoutComparison } = await load('server/layoutMetrics.server.js');
	const comparison = layoutComparison();
	assert.ok(comparison.metricCount > 10, 'layouts: the engine lists its metrics');
	for (const metric of comparison.metrics)
		assert.equal(
			typeof at(fr, `metrics.${metric.id}.label`),
			'string',
			`layouts: no label for ${metric.id}`
		);
	for (const corpus of comparison.corpora) {
		assert.equal(
			typeof at(fr, `corpora.${corpus.id}`),
			'string',
			`layouts: no label for corpus ${corpus.id}`
		);
		assert.ok(
			corpus.rows.some((row) => row.id === 'ergopti'),
			`layouts: ${corpus.id} has no Ergopti row`
		);
		for (const row of corpus.rows) {
			assert.ok(
				Number.isFinite(row.score) && row.score > 0,
				`layouts: ${row.id} score ${row.score}`
			);
			for (const [metric, value] of Object.entries(row.values))
				assert.ok(Number.isFinite(value), `layouts: ${corpus.id} ${row.id} ${metric} = ${value}`);
		}
		const qwerty = corpus.rows.find((row) => row.id === 'qwerty');
		if (qwerty)
			assert.ok(Math.abs(qwerty.score - 100) < 1e-9, 'layouts: QWERTY is the score reference');
	}

	// ===================================
	// ======= 5/ Developer reference =======
	// ===================================
	const { allModules, parseDocComment } = await load('server/packages.server.js');
	const modules = allModules();
	const expected = fs
		.readdirSync(path.join(ROOT, 'packages'))
		.flatMap((group) =>
			fs
				.readdirSync(path.join(ROOT, 'packages', group))
				.filter((name) => fs.existsSync(path.join(ROOT, 'packages', group, name, 'module.json')))
				.map((name) => `packages/${group}/${name}`)
		)
		.filter(
			(folder) =>
				!readJson(path.join(ROOT, 'package.json')).workspaces.some((g) => g === `!${folder}`)
		);
	for (const folder of expected)
		assert.ok(
			modules.some((m) => m.folder === folder),
			`reference: ${folder} is missing`
		);
	for (const module of modules) {
		assert.ok(module.sections.length > 0, `reference: ${module.folder} README has no section`);
		assert.ok(module.description, `reference: ${module.folder} has no description`);
	}
	const keyviz = modules.find((m) => m.folder === 'packages/layout/keyviz');
	const mount = keyviz.api.find((entry) => entry.name === 'mountKeyviz');
	assert.ok(mount, 'reference: the keyviz re-exports reach mountKeyviz');
	assert.ok(mount.doc.summary.length > 10, 'reference: mountKeyviz keeps its doc summary');
	const doc = parseDocComment(
		'\n * Adds two numbers.\n * @param {number} a - First.\n * @param {number} [b] Second.\n * @returns {number} The sum.\n '
	);
	assert.equal(doc.summary, 'Adds two numbers.');
	assert.deepEqual(
		doc.params.map((p) => [p.name, p.type, p.text]),
		[
			['a', 'number', 'First.'],
			['b', 'number', 'Second.']
		]
	);
	assert.equal(doc.returns, 'number — The sum.');

	// =========================
	// ======= 6/ Facts =======
	// =========================
	const { siteFacts } = await load('server/facts.server.js');
	const facts = siteFacts();
	const registry = readJson(
		path.join(ROOT, 'packages', 'layout', 'layouts', 'catalog', 'common', 'index.json')
	);
	assert.equal(
		facts.layout.version,
		registry.layouts.find((l) => l.id === 'ergopti').version,
		'facts: layout version'
	);
	for (const [group, values] of Object.entries(facts))
		for (const [name, value] of Object.entries(values))
			if (typeof value === 'number') assert.ok(value > 0, `facts: ${group}.${name} is ${value}`);

	// =======================
	// ======= 7/ SEO =======
	// =======================
	const seo = await load('js/seo.js');
	const origin = seo.originFromCname(
		fs.readFileSync(path.join(ROOT, 'apps', 'site', 'src', 'web', 'static', 'CNAME'), 'utf8')
	);
	assert.match(origin, /^https:\/\/[a-z0-9.-]+$/, 'seo: the CNAME gives an https origin');
	assert.equal(
		seo.canonicalUrl('https://x.fr', '/ergopti/'),
		'https://x.fr/ergopti',
		'seo: a page URL has no trailing slash'
	);
	assert.equal(
		seo.canonicalUrl('https://x.fr', '/sitemap.xml'),
		'https://x.fr/sitemap.xml',
		'seo: file URL'
	);
	assert.throws(
		() => seo.canonicalUrl('https://x.fr', 'ergopti'),
		/not absolute/,
		'seo: relative path'
	);
	assert.throws(() => seo.originFromCname('\n'), /no host/, 'seo: empty CNAME');
	assert.ok(!seo.jsonLd({ a: '</script><b>' }).includes('<'), 'seo: JSON-LD escapes <');
	const graph = seo.structuredData({
		origin,
		path: '/ergoptia',
		title: 'T',
		description: 'D',
		siteName: 'S',
		language: 'fr',
		crumbs: [{ name: 'A', path: '/' }],
		software: {
			name: 'N',
			description: 'D',
			os: ['Windows', 'macOS'],
			category: 'UtilitiesApplication'
		}
	})['@graph'];
	assert.deepEqual(
		graph.map((node) => node['@type']),
		['WebSite', 'WebPage', 'BreadcrumbList', 'SoftwareApplication'],
		'seo: graph nodes'
	);
	const sitemap = seo.sitemapXml('https://x.fr', ['/b', '/', '/b']);
	assert.equal((sitemap.match(/<loc>/g) ?? []).length, 2, 'seo: sitemap lists each page once');

	console.log(
		`site data: ${reference.length} i18n keys, ${modules.length} modules, ${comparison.corpora.length} corpora measured — OK`
	);
}

main().catch((error) => {
	console.error(error);
	process.exit(1);
});
