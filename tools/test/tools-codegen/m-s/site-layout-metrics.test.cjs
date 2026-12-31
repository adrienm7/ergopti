// tools/test/tools-codegen/m-s/site-layout-metrics.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Layout Metrics Generator Behaviour
 * DESCRIPTION:
 * The dataset the website's comparison shows: which layouts and corpora it
 * measures, how figures are rounded, what each key types alone, and the refusal
 * of an unknown id. A copy of the generator runs in a temporary tree against a
 * small analyzer whose results are chosen here.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { matching } = require('../../../lib/path_pattern.cjs');
const assert = require('node:assert/strict');
const test = require('node:test');
const { makeTree } = require('../helpers/script-tree-glossary.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/site/codegen-site-layout-metrics.cjs`;
const tree = makeTree([SCRIPT]);
test.after(() => tree.remove());

const repoPaths = tree.require(`${repoPath('{tools.lib}')}/repo-paths.cjs`);
const analyzer = (file) => repoPaths.rel('analyzer', file);
const SELECTION = repoPaths.rel('site', 'content/data/catalog/layout_metrics_selection.json');
const OUTPUT = repoPaths.rel('site', 'content/data/_generated/layout_metrics.json');
const EN = repoPaths.rel('i18n', 'data/locales/en.json');

const LIBRARY = [
	{
		id: 'alpha',
		name: 'Alpha',
		language: 'en',
		origin: 'o',
		source: 's',
		authors: ['A'],
		licence: 'MIT',
		url: 'u',
		rows: {
			KeyA: ['a', 'A'],
			KeyB: [''],
			KeyC: [null],
			KeyD: [{ dead: 'circ' }],
			KeyE: [{ dead: 'uml' }],
			KeyF: [{ dead: 'none' }]
		},
		dead: {
			circ: { ' ': '^', 'dead:circ': '°' },
			uml: { 'dead:uml': '¨' },
			none: { a: 'x' }
		}
	},
	{ id: 'beta', name: 'Beta', language: 'fr', origin: 'o2', source: 's2', rows: {} },
	{ id: 'gamma', name: 'Gamma', language: 'fr', origin: 'o3', source: 's3', rows: {} }
];

const corpus = (id) => ({
	id,
	title: `T ${id}`,
	language: 'en',
	kind: 'k',
	licence: 'l',
	attribution: 'att',
	url: 'http://x'
});

const ENGINE = `
var LAYOUT_ANALYSIS = {
	METRICS: { sfb: { unit: '%', better: 'low' }, roll: { unit: 'n', better: 'high' } },
	metricDigits: function (id) { return id === 'sfb' ? 3 : 0; },
	libraryLayouts: function () { return ${JSON.stringify(LIBRARY)}; },
	prepareNgrams: function (table) { return table.value; },
	analyse: function (layout, table, options) {
		return {
			score: { mark: table + layout.id.length + 0.04999 },
			incomplete: layout.id === 'beta',
			fingerShares: { li: 12.3456, rp: table === 100 ? NaN : 1.005001 },
			metrics: { sfb: 1.23456, roll: 2.5 + Object.keys(options).length }
		};
	}
};
`;

function setup(selection) {
	tree.write(SELECTION, selection);
	tree.write(EN, {
		'layout_analysis.metric.sfb': 'Same finger',
		'layout_analysis.info.sfb': 'Info of {@layout}'
	});
	tree.write(
		analyzer('_generated/analysis_data.js'),
		`var LAYOUT_ANALYSIS_DATA = { corpora: ${JSON.stringify([corpus('one'), corpus('two')])} };
var LAYOUT_ANALYSIS_CORPORA = {};`
	);
	tree.write(
		analyzer(require('node:path').posix.join('src', 'common', 'analysis_engine.js')),
		ENGINE
	);
	for (const [index, id] of ['one', 'two', 'alien'].entries())
		tree.write(
			analyzer(`_generated/corpus_${id}.js`),
			`LAYOUT_ANALYSIS_CORPORA.${id} = { value: ${index * 100} };`
		);
}

const SELECTED = { layouts: ['beta', 'alpha'], page_only: ['gamma'], corpora: ['two', 'one'] };
setup(SELECTED);
const generator = tree.require(SCRIPT);
const build = (selection = SELECTED) => {
	setup(selection);
	return generator.buildDataset();
};

test('compared layouts come first, then the page-only ones, in selection order', () => {
	const data = build();
	assert.deepEqual(
		data.layouts.map((layout) => [layout.id, layout.compared]),
		[
			['beta', true],
			['alpha', true],
			['gamma', false]
		]
	);
	assert.deepEqual(
		data.corpora.map((entry) => entry.id),
		['two', 'one']
	);
	for (const entry of data.corpora)
		assert.deepEqual(
			entry.results.map((result) => result.layout),
			['beta', 'alpha', 'gamma']
		);
});

test('a layout is described with what each key types alone', () => {
	// The library comes from the analyzer's own context: compare plain copies.
	const [beta, alpha] = JSON.parse(JSON.stringify(build().layouts));
	assert.deepEqual(alpha, {
		id: 'alpha',
		name: 'Alpha',
		language: 'en',
		origin: 'o',
		source: 's',
		authors: ['A'],
		licence: 'MIT',
		url: 'u',
		compared: true,
		keys: { KeyA: 'a', KeyD: { dead: '^' }, KeyE: { dead: '¨' }, KeyF: { dead: '' } }
	});
	assert.deepEqual(beta.authors, []);
	assert.equal(beta.licence, null);
	assert.equal(beta.url, null);
});

test('figures are rounded to their own digits and a non-number stays as it is', () => {
	const [two, one] = build().corpora;
	const alpha = two.results[1];
	// mark: table 100 + five letters of "alpha" + 0.04999, one decimal.
	assert.equal(alpha.mark, 105);
	assert.equal(alpha.finger_shares.li, 12.35);
	assert.ok(Number.isNaN(alpha.finger_shares.rp));
	assert.equal(one.results[1].finger_shares.rp, 1.01);
	assert.deepEqual(alpha.metrics, { sfb: 1.235, roll: 3 });
	assert.equal(two.results[0].incomplete, true);
	assert.equal(alpha.incomplete, false);
});

test('each metric carries its English name, unit and direction, or null', () => {
	const { metrics } = build();
	assert.deepEqual(metrics[0].name, 'Same finger');
	assert.ok(!metrics[0].info.includes('{@layout}'), 'product names are filled');
	assert.deepEqual(metrics[1], {
		id: 'roll',
		name: null,
		info: null,
		unit: 'n',
		better: 'high',
		digits: 0
	});
});

test('a corpus carries its provenance', () => {
	const [two] = build().corpora;
	const { results, ...described } = two;
	assert.equal(results.length, 3);
	assert.deepEqual(described, corpus('two'));
});

test('an unknown layout or corpus stops the build', () => {
	assert.throws(() => build({ ...SELECTED, page_only: ['delta'] }), {
		message: `${SELECTION}: delta is not in the analyzer library`
	});
	assert.throws(() => build({ ...SELECTED, corpora: ['alien'] }), {
		message: `${SELECTION}: alien is not a built-in corpus`
	});
});

test('the command writes tab-indented JSON and --check refuses a stale copy', () => {
	setup(SELECTED);
	const missing = tree.run(SCRIPT, ['--check']);
	assert.equal(missing.status, 1);
	assert.match(missing.stderr, matching`layout_metrics\.json is stale; run node {tools.codegen}/`);
	assert.ok(!tree.exists(OUTPUT), '--check writes nothing');
	assert.equal(tree.run(SCRIPT).status, 0);
	const text = tree.read(OUTPUT);
	assert.ok(text.startsWith('{\n\t"schema_version": 1,'));
	assert.ok(text.endsWith('}\n'));
	assert.equal(JSON.parse(text).generator, SCRIPT);
	assert.equal(tree.run(SCRIPT, ['--check']).status, 0);
	tree.write(OUTPUT, `${text} `);
	assert.equal(tree.run(SCRIPT, ['--check']).status, 1);
});
