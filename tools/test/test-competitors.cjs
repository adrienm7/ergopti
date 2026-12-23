// tools/test/test-competitors.cjs

/**
 * ==============================================================================
 * MODULE: Competitors Gate
 * DESCRIPTION:
 * Every user-facing module holds a competitors.json that follows
 * manifest/competitors.schema.json (the competitors library), each product's
 * shared facts have one source, and every README Competitors section is the
 * one generated from the data. The self-tests plant broken files to prove each
 * refusal can fire:
 * 1. a valid owner and a valid reference load;
 * 2. a missing file in a required module, invalid JSON, a schema violation
 *    (missing source, bad date, malformed or non-https link, unknown key) and
 *    an unknown path id or product placeholder are refused;
 * 3. a product owned by two modules, a reference to a module that does not
 *    own it, and a feature fact that diverges between modules are refused;
 * 4. the README section is generated between its markers and refused when
 *    they are missing;
 * 5. only a layout may omit its price, and every fact of the site projection
 *    names its version;
 * 6. our own « we differ » notes hold no typed figure, and the layouts and
 *    corpora the site's metrics cover follow their JSON Schema.
 * 7. the French of the sentences the site shows follows them: a missing, an
 *    unused, a diverging or an empty translation and another figure are refused.
 * The repository's files also name only measured analyzer layouts.
 * Links are checked for their form only, because CI has no network; the
 * opt-in {tools.maintainer}/check-competitor-links.cjs fetches them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../lib/repo-paths.cjs');
const competitors = require('../lib/competitors.cjs');
const readmeSection = require('../lib/competitors-readme.cjs');
const modules = require('../lib/modules.cjs');
const { siteProducts } = require('../lib/competitors-site.cjs');
const { translate, translatedSection } = require('../lib/competitors-translation.cjs');
const { figuresOf } = require('../lib/figures.cjs');
const productNames = require('../lib/products.cjs');
const { expectedReadmes } = require('../codegen/codegen-competitors-readme.cjs');

const schema = JSON.parse(
	fs.readFileSync(path.join(repoPaths.REPO_ROOT, competitors.SCHEMA_REL), 'utf8')
);

/** A product block that passes the schema. */
const PRODUCT = Object.freeze({
	name: 'Planted',
	url: 'https://planted.example.org/',
	version: 'Planted 2.1',
	platforms: ['macos'],
	licence: 'proprietary',
	price: 'free',
	source: 'https://planted.example.org/pricing',
	checked: '2026-12-21'
});

/** A feature fact that passes the schema. */
const FEATURE = Object.freeze({
	key: 'expansion',
	support: 'yes',
	fact: 'Expands abbreviations.',
	source: 'https://planted.example.org/docs'
});

/**
 * Builds one competitors file.
 * @param {object[]} entries Its competitors.
 * @returns {string} The JSON text.
 */
function file(entries) {
	return JSON.stringify({ schema: 1, competitors: entries });
}

/**
 * Builds an entry.
 * @param {object} extra Keys to add or override.
 * @returns {object} The entry.
 */
function entry(extra) {
	return { id: 'planted', features: [FEATURE], better: [], taken: [], differences: [], ...extra };
}

/**
 * Runs the validator over planted sources.
 * @param {{dir: string, text: string | null}[]} sources The planted files.
 * @param {string[]} [required] The folders that must hold a file.
 * @returns {ReturnType<typeof competitors.validateCompetitors>} The result.
 */
function run(sources, required = sources.map((s) => s.dir)) {
	return competitors.validateCompetitors(sources, { schema, required: new Set(required) });
}

/**
 * Asserts the planted sources are refused with a message matching the pattern.
 * @param {{dir: string, text: string | null}[]} sources The planted files.
 * @param {RegExp} pattern What the message must say.
 * @returns {void}
 */
function refused(sources, pattern) {
	assert.throws(() => run(sources), pattern);
}

// A planted module folder, written as the files write paths.
const ALPHA = '{packages}/features/alpha';
const ALPHA_DIR = repoPaths.expand(ALPHA);

const OWNER = {
	dir: ALPHA_DIR,
	text: file([entry({ product: PRODUCT })])
};
const REFERENCE = {
	dir: 'apps/beta',
	text: file([entry({ product_ref: ALPHA })])
};

// 1. Valid files load.
{
	const loaded = run([OWNER, REFERENCE]);
	assert.deepEqual(
		loaded.map((f) => f.module),
		['beta', 'alpha']
	);
	assert.equal(competitors.products(loaded).get('planted').name, 'Planted');
	const table = competitors.comparisonTable(loaded, {
		modules: ['beta'],
		competitors: ['planted'],
		features: ['expansion'],
		revision: { commit: 'a'.repeat(40), date: '2026-12-21' }
	});
	assert.equal(table.columns[0].name, 'Planted');
	assert.equal(table.columns[0].version, 'Planted 2.1');
	assert.equal(table.ergopti.commit, 'a'.repeat(40));
	assert.equal(table.rows[0].cells[0].source, FEATURE.source);
	assert.deepEqual(
		[table.rows[0].cells[0].version, table.rows[0].cells[0].checked],
		['Planted 2.1', '2026-12-21']
	);
	assert.deepEqual(
		competitors.factContext({ ...FEATURE, version: 'Planted 1.9', checked: '2026-01-02' }, PRODUCT),
		{ version: 'Planted 1.9', checked: '2026-01-02' }
	);
	assert.throws(
		() =>
			competitors.comparisonTable(loaded, {
				modules: ['beta'],
				competitors: ['planted'],
				features: ['expansion']
			}),
		/revision must be ownRevision/u
	);
	assert.throws(
		() =>
			competitors.comparisonTable(loaded, {
				modules: ['beta'],
				competitors: ['planted'],
				features: ['unstated'],
				revision: { commit: 'a'.repeat(40), date: '2026-12-21' }
			}),
		/stated by no chosen module/u
	);
}

// 2. Missing files and schema violations.
refused([{ dir: 'apps/beta', text: null }], /missing; every user-facing module/u);
assert.deepEqual(run([{ dir: 'apps/beta', text: null }], []), []);
refused([{ dir: 'apps/beta', text: '{' }], /invalid JSON/u);
refused([{ dir: 'apps/beta', text: file([]) }], /at least 1 items/u);
// An unknown path id or product placeholder is refused; known ones are filled.
for (const [bad, pattern] of [
	[{ ...FEATURE, fact: '{@nothing} expands.' }, /Unknown product placeholder/u],
	[{ ...FEATURE, fact: 'Lives in {nowhere}/there.' }, /unknown path id/u]
])
	refused(
		[{ dir: 'apps/beta', text: file([entry({ product: PRODUCT, features: [bad] })]) }],
		pattern
	);
{
	const fact = '{@app} reads {tools.lib}/x and types {clipboard}.';
	const [loaded] = run([
		{
			dir: 'apps/beta',
			text: file([entry({ product: PRODUCT, features: [{ ...FEATURE, fact }] })])
		}
	]);
	assert.equal(
		loaded.file.competitors[0].features[0].fact,
		`${productNames.name('app', 'display')} reads ${repoPaths.rel('tools.lib', 'x')} and types {clipboard}.`
	);
}
for (const [label, bad, pattern] of [
	['no source', { ...FEATURE, source: undefined }, /missing « source »/u],
	['empty version', { ...FEATURE, version: 'v' }, /version: must hold at least/u],
	['bad date', { ...FEATURE, checked: '2026-13-01' }, /checked: must match/u],
	['http link', { ...FEATURE, source: 'http://planted.example.org/' }, /source: must match/u],
	['no host', { ...FEATURE, source: 'https://localhost' }, /source: must match/u],
	['spaces', { ...FEATURE, source: 'https://planted.example.org/a b' }, /source: must match/u],
	['bad support', { ...FEATURE, support: 'maybe' }, /must be one of yes, partial, no/u],
	['unknown key', { ...FEATURE, rating: 5 }, /unknown key « rating »/u]
])
	assert.throws(
		() =>
			run([
				{
					dir: 'apps/beta',
					text: file([entry({ product: PRODUCT, features: [JSON.parse(JSON.stringify(bad))] })])
				}
			]),
		pattern,
		label
	);
refused(
	[
		{
			dir: 'apps/beta',
			text: file([entry({ product: { ...PRODUCT, platforms: ['beos'] } })])
		}
	],
	/must be one of windows/u
);
for (const missing of ['version', 'checked', 'source'])
	refused(
		[
			{
				dir: 'apps/beta',
				text: file([entry({ product: { ...PRODUCT, [missing]: undefined } })])
			}
		],
		new RegExp(`missing « ${missing} »`, 'u')
	);
refused(
	[
		{
			dir: 'apps/beta',
			text: file([entry({ product: PRODUCT }), entry({ product: PRODUCT })])
		}
	],
	/listed twice/u
);
refused(
	[
		{
			dir: 'apps/beta',
			text: file([entry({ product: PRODUCT, product_ref: '{packages}/features/gamma' })])
		}
	],
	/unknown key « product »/u
);

// 3. One source per product.
refused(
	[OWNER, { dir: 'apps/beta', text: file([entry({ product: PRODUCT })]) }],
	/also held by apps\/beta|also held by packages\/features\/alpha/u
);
refused(
	[OWNER, { dir: 'apps/beta', text: file([entry({ product_ref: '{packages}/features/gamma' })]) }],
	/is wrong; packages\/features\/alpha owns it/u
);
refused(
	[{ dir: 'apps/beta', text: file([entry({ product_ref: '{packages}/features/gamma' })]) }],
	/names no file that owns it/u
);
refused(
	[
		OWNER,
		{
			dir: 'apps/beta',
			text: file([
				entry({
					product_ref: ALPHA,
					features: [{ ...FEATURE, support: 'no' }]
				})
			])
		}
	],
	/feature expansion diverges/u
);

// Staleness counts up to a given day (the commit date), so it is deterministic.
{
	const loaded = run([
		{
			dir: 'apps/beta',
			text: file([
				entry({
					product: { ...PRODUCT, checked: '2026-01-01' },
					features: [{ ...FEATURE, checked: '2026-12-01' }]
				})
			])
		}
	]);
	assert.deepEqual(
		competitors.staleFacts(loaded, '2026-12-21').map((s) => s.what),
		['planted product']
	);
	assert.deepEqual(competitors.staleFacts(loaded, '2026-06-29'), []);
	assert.throws(() => competitors.staleFacts(loaded, 'today'), /invalid reference date/u);
}

// 4. README sections. Every platform of the schema has a display name.
assert.deepEqual(
	Object.keys(competitors.PLATFORM_NAMES).sort(),
	[...schema.$defs.platform.enum].sort()
);
{
	const [beta, alpha] = run([OWNER, REFERENCE]);
	const byId = competitors.products([alpha, beta]);
	const section = readmeSection.renderReadmeSection(beta, byId);
	assert.match(
		section,
		/\[Planted\]\(https:\/\/planted\.example\.org\/\)\*\*, compared with Planted 2\.1 on 2026-12-21/u
	);
	assert.match(section, /\.\.\/packages\/features\/alpha\/competitors\.json/u);
	const readme = `# Beta\n\n## Competitors\n\n${readmeSection.README_BEGIN}\nold\n${readmeSection.README_END}\n`;
	assert.equal(
		readmeSection.replaceReadmeSection(readme, section),
		`# Beta\n\n## Competitors\n\n${section}\n`
	);
	assert.throws(() => readmeSection.replaceReadmeSection('# Beta\n', section), /exactly once/u);
}

// 5. Only a layout may omit its price, and the site projection carries each
// fact with the version it was checked against.
{
	const free = { ...PRODUCT, price: undefined };
	refused(
		[{ dir: 'apps/beta', text: file([entry({ product: free })]) }],
		/missing « price »; only a layout/u
	);
	const layout = { ...free, category: 'layout' };
	const [row] = siteProducts(run([{ dir: 'apps/beta', text: file([entry({ product: layout })]) }]));
	assert.equal(row.price, undefined);
	assert.equal(row.modules[0].features[0].version, 'Planted 2.1');
}

// 6. A figure typed in our own notes is refused; the competitor's facts and
// notes may hold one.
refused(
	[
		{
			dir: 'apps/beta',
			text: file([entry({ product: PRODUCT, differences: ['Ships 12 layouts.'] })])
		}
	],
	/difference holds a typed figure \(« Ships 12 layouts\. »\)/u
);
run([
	{
		dir: 'apps/beta',
		text: file([
			entry({
				product: { ...PRODUCT, notes: ['Limited to 40 characters.'] },
				differences: ['Began as Optim7.']
			})
		])
	}
]);

// 7. The translations of the sentences the site shows.
{
	assert.deepEqual(figuresOf('2,500 keys, 69.2 m, $6 and $6'), ['2500', '6', '69.2']);
	assert.deepEqual(figuresOf('1,167 fois', 'fr'), figuresOf('1.167 times'));
	assert.deepEqual(figuresOf('2 500 touches, 69,2 m et 6 $', 'fr'), ['2500', '6', '69.2']);
	const shown = entry({
		product: { ...PRODUCT, category: 'remapper', version: 'Planted 2.1 (git tag)' },
		summary: '{@app} moves 17 keys.',
		better: ['Small.']
	});
	const french = {
		free: 'gratuit',
		'git tag': 'tag git',
		'{@app} moves 17 keys.': '{@app} déplace 17 touches.',
		'Small.': 'Petit.'
	};
	const [loaded] = run([{ dir: 'apps/beta', text: file([shown]) }]);
	const app = productNames.name('app', 'display');
	const translated = (texts) => translate([loaded], new Map([['apps/beta', texts]]), 'fr');
	assert.deepEqual(translated(french), {
		[`${app} moves 17 keys.`]: `${app} déplace 17 touches.`,
		'Planted 2.1 (git tag)': 'Planted 2.1 (tag git)',
		'Small.': 'Petit.',
		free: 'gratuit',
		'git tag': 'tag git'
	});
	for (const [label, texts, pattern] of [
		['no file', {}, /« Small\. » is missing/u],
		['a changed sentence', { ...french, 'Tiny.': 'Minuscule.' }, /« Tiny\. » translates nothing/u],
		[
			'another figure',
			{ ...french, '{@app} moves 17 keys.': '{@app} déplace 18 touches.' },
			/says « 18 » where the English says « 17 »/u
		],
		['a text to the reader', { ...french, 'Small.': 'Votre petit.' }, /addresses the reader/u],
		['an empty text', { ...french, 'Small.': ' ' }, /« Small\. » is empty/u]
	])
		assert.throws(() => translated(texts), pattern, label);
	const [other] = run([{ dir: 'apps/gamma', text: file([shown]) }]);
	assert.throws(
		() =>
			translate(
				[loaded, other],
				new Map([
					['apps/beta', french],
					['apps/gamma', { ...french, 'Small.': 'Menu.' }]
				]),
				'fr'
			),
		/« Small\. » is translated otherwise by another module/u
	);
	// The site groups its comparisons by category: a product without one is not shown.
	const [hidden] = run([
		{ dir: 'apps/beta', text: file([entry({ product: PRODUCT, better: ['Small.'] })]) }
	]);
	assert.deepEqual(translate([hidden], new Map(), 'fr'), { 'Planted 2.1': 'Planted 2.1' });
	// Unless a package compares with it: its README is on the site, references included.
	const references = [{ label: 'Manual', url: 'https://planted.example.org/manual' }];
	const [packaged] = run([
		{ dir: ALPHA_DIR, text: file([entry({ product: { ...PRODUCT, references } })]) }
	]);
	const inPackage = (texts) => translate([packaged], new Map([[ALPHA_DIR, texts]]), 'fr');
	assert.throws(() => inPackage({ free: 'gratuit' }), /« Manual » is missing/u);
	const { markdown } = translatedSection(
		packaged,
		competitors.products([packaged]),
		'fr',
		inPackage({ Manual: 'Mode d’emploi', free: 'gratuit' })
	);
	assert.match(
		markdown,
		/comparé dans sa version Planted 2\.1, le 2026-12-21 \(macOS ; propriétaire, gratuit\)/u
	);
	assert.match(markdown, / {2}- \[Mode d’emploi\]\(https:/u);
	assert.doesNotMatch(markdown, /<!--/u);
}

// The metrics selection names its schema and follows it; every layout the
// site's metrics measure is named by the analyzer's id.
{
	const selection = repoPaths.abs('site', 'content/data/catalog/layout_metrics_selection.json');
	const data = JSON.parse(fs.readFileSync(selection, 'utf8'));
	const selectionSchema = JSON.parse(
		fs.readFileSync(path.resolve(path.dirname(selection), data.$schema), 'utf8')
	);
	const problems = (value) => modules.validateManifest(value, selectionSchema);
	assert.deepEqual(problems(data), [], 'layout_metrics_selection.json breaks its schema');
	for (const [label, planted] of [
		['a missing list', { ...data, corpora: undefined }],
		['an empty list', { ...data, layouts: [] }],
		['a layout that is no text', { ...data, layouts: [1] }],
		['another version', { ...data, schema_version: 2 }],
		['an unknown key', { ...data, layout: [] }]
	])
		assert.notDeepEqual(
			problems(JSON.parse(JSON.stringify(planted))),
			[],
			`the schema accepts ${label}`
		);
	const measured = data.layouts;
	for (const row of siteProducts(competitors.loadCompetitors()))
		assert.ok(
			row.metrics_layout === undefined || measured.includes(row.metrics_layout),
			`${row.id}: metrics_layout ${row.metrics_layout} is not measured`
		);
}

// The repository itself. Stale facts warn; --strict-staleness makes them fail.
(async () => {
	const loaded = competitors.loadCompetitors();
	const revision = competitors.ownRevision();
	const stale = competitors.staleFacts(loaded, revision.date);
	for (const s of stale)
		console.warn(
			`warning: ${s.where}: ${s.what} was checked ${s.age} days before commit ${revision.commit.slice(0, 10)} (${s.checked}); re-check it`
		);
	if (stale.length && process.argv.includes('--strict-staleness'))
		throw new Error(
			`${stale.length} competitor fact(s) older than ${competitors.STALE_AFTER_DAYS} days`
		);
	const staleReadmes = (await expectedReadmes())
		.filter((r) => r.current !== r.expected)
		.map((r) => r.rel);
	assert.deepEqual(
		staleReadmes,
		[],
		`stale Competitors README sections; run ${readmeSection.REGENERATE}`
	);
	console.log(
		`competitors: ${loaded.length} module files, ${competitors.products(loaded).size} products, README sections current`
	);
})().catch((error) => {
	console.error(error.stack || error.message);
	process.exit(1);
});
