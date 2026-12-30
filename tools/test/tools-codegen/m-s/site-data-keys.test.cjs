// tools/test/tools-codegen/m-s/site-data-keys.test.cjs

/**
 * ==============================================================================
 * MODULE: Site Data Keys Generator Behaviour
 * DESCRIPTION:
 * Every figure an article may quote must come from the right file under the
 * right key, and a duplicate, non-value or two-source figure must stop the
 * build. The generator runs as a copy in a temp tree over a small analyzer and
 * site, with the three fact libraries replaced by probes.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const repoPaths = require('../../../lib/repo-paths.cjs');
const { load: loadScript } = require('../helpers/memory-sandbox.cjs');
const { makeTree } = require('../helpers/script-tree-theme.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/site/codegen-site-data-keys.cjs`;
const GENERATED = 'content/data/_generated';
const METRICS = repoPaths.rel('site', `${GENERATED}/layout_metrics.json`);
const CONTENT = repoPaths.rel('site', `${GENERATED}/site_content.json`);
const OUTPUT = repoPaths.rel('site', `${GENERATED}/data_keys.json`);
const ANALYZER = repoPaths.rel('analyzer', '_generated');
const ENGINE = repoPaths.rel('analyzer', 'src', 'common', 'analysis_engine.js');
const REGISTRY = repoPaths.rel('layouts.registry', 'index.json');
const TIMING = repoPaths.rel('ergoptia.shared', 'core/timing/data/constants.toml');
const SLUG = require('../../../lib/product/products.cjs').name('app', 'slug');

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

const metrics = () => ({
	metrics: [{ id: 'sfb', unit: '%' }, { id: 'distance', unit: 'm' }, { id: 'none' }],
	corpora: [
		{
			id: 'fr',
			results: [
				{
					layout: 'lay',
					mark: 12,
					finger_shares: { li: 7.5 },
					metrics: { sfb: 1.5, distance: 3, none: null, text: '4' }
				}
			]
		}
	]
});

const content = () => ({
	counts: { hotstrings: 40, features: { list: [1, 2, 3], total: 9 }, name: 'x' },
	platforms: {
		windows: { status: null, gaps: [] },
		linux: { status: 'beta', gaps: ['a', 'b'] },
		macos: { status: null, gaps: ['a'] }
	}
});

const FACTORS = { lp: 2, rp: 2, lr: 3, rr: 3, lm: 4, rm: 4, li: 5, ri: 5, lt: 6, rt: 6 };
const CHARS = {
	b: 100,
	a: 90,
	A: 20,
	é: 50,
	c: 50,
	d: 9,
	e: 8,
	f: 7,
	g: 6,
	h: 5,
	i: 4,
	j: 3,
	k: 2,
	' ': 500,
	1: 200
};
const BIGRAMS = { aA: 1, Ab: 2, 'é ': 3, ' 1': 10 };

/** The analyzer's three bundles as the pages load them. */
function analyzer({ factors = FACTORS, tables = { fr: { chars: CHARS, bigrams: BIGRAMS } } } = {}) {
	const files = {
		[`${ANALYZER}/analysis_data.js`]: `var LAYOUT_ANALYSIS_DATA = ${JSON.stringify({
			model: { same_finger_factor: factors, coverage_cap: 0.9 }
		})};`,
		[ENGINE]: `var LAYOUT_ANALYSIS = {
			SFS_DISTANCE_SHARE: 0.25,
			defaultWeights: () => ({ sfb: 5, distance: 1 }),
			defaultGrades: () => ({ sfb: { good: 1, label: 'x' }, flat: 3, empty: null })
		};
		var LAYOUT_ANALYSIS_CORPORA = {};`
	};
	for (const [id, table] of Object.entries(tables))
		files[`${ANALYZER}/corpus_${id}.js`] =
			`LAYOUT_ANALYSIS_CORPORA[${JSON.stringify(id)}] = ${JSON.stringify(table)};`;
	return files;
}

/** Fact libraries reduced to probes; `facts` is the body of the keyboard one. */
function probes(facts = '') {
	return {
		[`${repoPath('{tools.lib}')}/site/site-keyboard-facts.cjs`]: `exports.putKeyboardFacts = (put, engine, tables) => {
			put('probe.keyboard', Object.keys(tables).sort().join(), null, 'k.js', 'probe.keyboard');
			${facts}
		};`,
		[`${repoPath('{tools.lib}')}/site/site-layout-facts.cjs`]: `exports.CODE_CORPORA = ['code'];
			exports.putLayoutFacts = (put, engine) =>
				put('probe.layout', engine.SFS_DISTANCE_SHARE, null, 'l.js', 'probe.layout');`,
		[`${repoPath('{tools.lib}')}/site/site-reader-facts.cjs`]: `exports.putReaderFacts = (put) =>
			put('probe.reader', 1, 'u', 'r.js', 'probe.reader');`
	};
}

function site(t, over = {}) {
	const fixtures = analyzer({
		tables: {
			fr: { chars: CHARS, bigrams: BIGRAMS },
			code: { chars: { z: 1 }, bigrams: { zz: 1 } }
		}
	});
	return makeTree(t, {
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			`${repoPath('{tools.lib}')}/host/generated-file.cjs`,
			`${repoPath('{tools.lib}')}/product/products.cjs`,
			`${repoPath('{tools.lib}')}/site/site-analyzer-data.cjs`,
			'manifest/paths.json',
			'manifest/products.json'
		],
		files: {
			...probes(),
			...fixtures,
			[METRICS]: metrics(),
			[CONTENT]: content(),
			[REGISTRY]: { layouts: [{ id: 'ergo', version: '2.1' }] },
			[TIMING]: '[tap_hold]\ndefault_activation_ms = 200\n',
			...over
		}
	});
}

const load = (tree) => require(path.join(tree.root, SCRIPT));
const build = (tree) => load(tree).buildKeys();
const only = (keys, prefix) =>
	Object.fromEntries(Object.entries(keys).filter(([key]) => key.startsWith(prefix)));

// =================================
// =================================
// ======= 2/ Table content ========
// =================================
// =================================

test('layout metrics become one key per layout, metric and corpus, numbers only', (t) => {
	const { keys, sources } = build(site(t));
	assert.deepEqual(only(keys, 'analysis.lay.'), {
		'analysis.lay.distance.fr': { value: 3, unit: 'm' },
		'analysis.lay.finger_load_li.fr': { value: 7.5, unit: '%' },
		'analysis.lay.mark.fr': { value: 12, unit: 'index' },
		'analysis.lay.sfb.fr': { value: 1.5, unit: '%' }
	});
	assert.equal(sources['analysis.<layout>.<metric>.<corpus>'], METRICS);
});

test('character shares, top letters and bigram shares are derived per corpus', (t) => {
	const { keys, sources } = build(site(t));
	const total = Object.values(CHARS).reduce((a, b) => a + b, 0);
	const share = (count, of) => Math.round((count / of) * 100000) / 1000;
	assert.deepEqual(keys['corpus.fr.char_share.b'], { value: share(100, total), unit: '%' });
	assert.deepEqual(keys['corpus.fr.char_share. '], { value: share(500, total), unit: '%' });
	// Both cases count together; c and é tie and sort by code point; ten letters only.
	assert.deepEqual(keys['examples.top_letters.fr'], {
		value: 'A, B, C, É, D, E, F, G, H, I',
		unit: null
	});
	// A bigram holding a letter twice counts once for it.
	assert.equal(keys['corpus.fr.bigram_share_with.a'].value, share(3, 16));
	assert.equal(keys['corpus.fr.bigram_share_with.b'].value, share(2, 16));
	assert.equal(keys['corpus.fr.bigram_share_with.é'].value, share(3, 16));
	assert.equal(keys['corpus.fr.bigram_share_with.k'].value, 0);
	assert.equal('corpus.fr.bigram_share_with. ' in keys, false);
	assert.equal('corpus.fr.bigram_share_with.1' in keys, false);
	assert.equal(sources['corpus.fr'], `${ANALYZER}/corpus_fr.js`);
	// The code corpora are loaded for the facts but get no share keys of their own.
	assert.equal(keys['probe.keyboard'].value, 'code,fr');
	assert.deepEqual(only(keys, 'corpus.code.'), {});
});

test('score defaults and model parameters come from the analyzer', (t) => {
	const { keys, sources } = build(site(t));
	assert.deepEqual(only(keys, 'analysis.weights.'), {
		'analysis.weights.distance': { value: 1, unit: null },
		'analysis.weights.sfb': { value: 5, unit: null }
	});
	assert.deepEqual(only(keys, 'analysis.grades.'), {
		'analysis.grades.sfb.good': { value: 1, unit: null }
	});
	const factors = only(keys, 'analysis.model.same_finger_factor.');
	const expected = { ...FACTORS, pinky: 2, ring: 3, middle: 4, index: 5, thumb: 6 };
	assert.deepEqual(
		Object.fromEntries(Object.entries(factors).map(([k, v]) => [k.split('.').pop(), v.value])),
		expected
	);
	assert.equal(keys['analysis.model.coverage_cap'].value, 0.9);
	assert.equal(keys['analysis.model.sfs_distance_share'].value, 0.25);
	assert.equal(sources['analysis.model.sfs_distance_share'], ENGINE);
	assert.equal(sources['analysis.weights'], `${ANALYZER}/analysis_data.js`);
});

test('driver data, platform badges and counts are published', (t) => {
	const { keys, sources } = build(site(t));
	assert.deepEqual(keys['layout.ergo.version'], { value: '2.1', unit: null });
	assert.deepEqual(keys[`tap_hold.${SLUG}.default_activation_ms`], { value: 200, unit: 'ms' });
	assert.deepEqual(keys[`hotstrings.${SLUG}.count`], { value: 40, unit: null });
	assert.deepEqual(only(keys, 'platforms.'), {
		[`platforms.${SLUG}.linux.badge`]: { value: 'beta', unit: null },
		[`platforms.${SLUG}.linux.gaps.count`]: { value: 2, unit: null },
		// A system with nothing to show keeps its keys, so that no page loses one.
		[`platforms.${SLUG}.macos.badge`]: { value: '', unit: null },
		[`platforms.${SLUG}.macos.gaps.count`]: { value: 1, unit: null },
		[`platforms.${SLUG}.windows.badge`]: { value: '', unit: null },
		[`platforms.${SLUG}.windows.gaps.count`]: { value: 0, unit: null }
	});
	assert.deepEqual(only(keys, 'counts.'), {
		'counts.features.list.count': { value: 3, unit: null },
		'counts.features.total': { value: 9, unit: null },
		'counts.hotstrings': { value: 40, unit: null },
		'counts.name': { value: 'x', unit: null }
	});
	assert.equal(sources.tap_hold, TIMING);
	assert.equal(sources.layout, REGISTRY);
});

test('keys and sources are sorted, and the rendered file is tabbed JSON', (t) => {
	const module_ = load(site(t));
	const { keys, sources } = module_.buildKeys();
	assert.deepEqual(Object.keys(keys), Object.keys(keys).sort());
	assert.deepEqual(Object.keys(sources), Object.keys(sources).sort());
	const text = module_.render();
	assert.ok(text.startsWith('{\n\t"schema_version": 1,\n\t"generator": '), text.slice(0, 80));
	assert.ok(text.endsWith('}\n'));
	assert.deepEqual(JSON.parse(text), { schema_version: 1, generator: SCRIPT, keys, sources });
	assert.equal(module_.OUTPUT, OUTPUT);
});

// =================================
// =================================
// ======= 3/ Refusals =============
// =================================
// =================================

test('a missing generated site file names itself and the command', (t) => {
	for (const [rel, name] of [
		[METRICS, 'layout_metrics.json'],
		[CONTENT, 'site_content.json']
	]) {
		const tree = site(t);
		require('node:fs').rmSync(path.join(tree.root, rel));
		assert.throws(() => build(tree), new RegExp(`${name}: missing; run npm run gen`));
	}
});

test('duplicate keys, non-values and two-source families stop the build', (t) => {
	const cases = [
		[`put('probe.keyboard', 1, null, 'k.js', 'other');`, /probe\.keyboard produced twice/],
		[`put('x', NaN, null, 'k.js', 'x');`, /data key x: null is not a value/],
		[`put('x', Infinity, null, 'k.js', 'x');`, /data key x/],
		[`put('x', null, null, 'k.js', 'x');`, /data key x: null/],
		[`put('x', true, null, 'k.js', 'x');`, /data key x: true/],
		[`put('x', { a: 1 }, null, 'k.js', 'x');`, /data key x: \{"a":1\}/],
		[`put('x', 1, null, 'other.js', 'probe.keyboard');`, /family probe\.keyboard read from two/]
	];
	for (const [facts, message] of cases)
		assert.throws(() => build(site(t, probes(facts))), message, facts);
	const same = `put('x', '', null, 'k.js', 'probe.keyboard');`;
	assert.deepEqual(build(site(t, probes(same))).keys.x, { value: '', unit: null });
});

test('hands with different same-finger factors are refused', (t) => {
	for (const [letter, name] of Object.entries({ p: 'pinky', t: 'thumb' })) {
		const factors = { ...FACTORS, [`r${letter}`]: 99 };
		const tree = site(t, {
			[`${ANALYZER}/analysis_data.js`]: analyzer({ factors })[`${ANALYZER}/analysis_data.js`]
		});
		assert.throws(() => build(tree), new RegExp(`of the ${name}s differs between hands`));
	}
});

// =================================
// =================================
// ======= 4/ Command line =========
// =================================
// =================================

test('the command writes the table and --check reports a stale or missing one', (t) => {
	const tree = site(t);
	const missing = tree.run(SCRIPT, ['--check']);
	assert.equal(missing.status, 1);
	assert.match(missing.stderr, /data_keys\.json is stale; run node /);
	assert.equal(tree.exists(OUTPUT), false);

	assert.equal(tree.run(SCRIPT).status, 0);
	assert.equal(JSON.parse(tree.read(OUTPUT)).keys['layout.ergo.version'].value, '2.1');
	assert.equal(tree.run(SCRIPT, ['--check']).status, 0);

	tree.write(OUTPUT, `${tree.read(OUTPUT)} `);
	assert.equal(tree.run(SCRIPT, ['--check']).status, 1);
});

test('a module that loads it writes nothing', () => {
	const written = [];
	const writer = { writeOrCheck: (call) => written.push(call) };
	const modules = { '../../lib/host/generated-file.cjs': writer };
	loadScript('site/codegen-site-data-keys.cjs', { modules });
	assert.deepEqual(written, []);
	loadScript('site/codegen-site-data-keys.cjs', { modules, main: true });
	assert.equal(written.length, 1);
});
