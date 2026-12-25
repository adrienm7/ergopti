// tools/test/test-catalogue-label-and-layout-readers.cjs

/**
 * ==============================================================================
 * MODULE: Readers Of The Menu Labels And Of The Analyzer's Data
 * DESCRIPTION:
 * The order in which a menu label is looked up, the rows read from the
 * generated Windows manifest, and what the website takes from the analyzer's
 * browser bundles: hotstring families and layouts, on planted files.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const labels = require('../lib/menu/manifest-label-keys.cjs');
const site = require('../lib/site/site-analyzer-data.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

// ==============================
// ======= 1/ Label keys =======
// ==============================

assert.equal(labels.strip('a_b.c_d_'), 'ab.cd');
const CANDIDATES = [
	['', '', []],
	['a_b', '', ['a_b']],
	['menu.a_b', '', ['menu.a_b', 'a_b', 'ab']],
	['menu.a', '', ['menu.a', 'a', 'a']],
	['menu.hotstrings.a', '', ['menu.hotstrings.a', 'hotstrings.a', 'hotstrings.a', 'a', 'a']],
	['', 'ahk.a', ['ahk.a', 'a', 'a']],
	['', 'hotstrings.a', ['hotstrings.a', 'a', 'a']],
	['menu.', '', ['menu.']],
	['menus.a', '', ['menus.a']],
	[
		'menu.hotstrings.a_b',
		'',
		['menu.hotstrings.a_b', 'hotstrings.a_b', 'hotstrings.ab', 'a_b', 'ab']
	],
	['menu.hotstrings.', '', ['menu.hotstrings.', 'hotstrings.', 'hotstrings.']],
	['hotstrings.a_b', '', ['hotstrings.a_b']],
	['', 'a_b', ['a_b', 'ab']],
	['a_b', 'a_b', ['a_b']],
	['k', 'a_b', ['k', 'a_b', 'ab']],
	['', 'ahk.a_b', ['ahk.a_b', 'a_b', 'ab']],
	['', 'ahk.', ['ahk.', 'ahk.']],
	['', 'hotstrings.a_b', ['hotstrings.a_b', 'a_b', 'ab']],
	['', 'hotstrings.', ['hotstrings.', 'hotstrings.']],
	['', 'ahk.hotstrings.a_b', ['ahk.hotstrings.a_b', 'hotstrings.a_b', 'a_b', 'ab']],
	[
		'',
		'x.dynamic.a_b',
		['x.dynamic.a_b', 'x.dynamic.ab', 'dynamichotstrings.a_b', 'dynamichotstrings.ab']
	],
	['x.dynamic.a_b', '', ['x.dynamic.a_b', 'dynamichotstrings.a_b', 'dynamichotstrings.ab']],
	['.dynamic.a', '', ['.dynamic.a', 'dynamichotstrings.a', 'dynamichotstrings.a']],
	['x.dynamic.', '', ['x.dynamic.']],
	['k', 'x.dynamic.a', ['k', 'x.dynamic.a', 'x.dynamic.a']]
];
for (const [key, entryPath, expected] of CANDIDATES)
	assert.deepEqual(labels.candidateKeys(key, entryPath), expected, `${key} and ${entryPath}`);

const ROW = { key: 'menu.a_b', path: 'c' };
const RESOLVED = [
	[{ ab: 'x', a_b: 'y', 'menu.a_b': 'z' }, 'menu.a_b'],
	[{ ab: 'x', a_b: 'y' }, 'a_b'],
	[{ ab: 'x', a_b: '', 'menu.a_b': 3 }, 'ab'],
	[{ c: 'x' }, 'c'],
	[{ d: 'x' }, null]
];
for (const [catalogue, key] of RESOLVED)
	assert.equal(labels.resolvedLabelKey(ROW, catalogue), key, JSON.stringify(catalogue));
assert.equal(
	labels.resolvedLabelKey({ key: '', path: '_' }, { '': 'x' }),
	null,
	'an empty name is no key'
);

{
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-labels-'));
	const file = path.join(
		root,
		repoPaths.rel('ergoptia.windows'),
		'_generated/features_manifest.ahk'
	);
	const read = (count, ...lines) => {
		const rows = Array.from(
			{ length: count },
			(_, index) => `\tMap("path", "p${index}", "type", "feature", "description_key", "k${index}"),`
		);
		fs.writeFileSync(file, [...lines, ...rows].join('\n'));
		return labels.readManifestLabelRows(root);
	};
	try {
		fs.mkdirSync(path.dirname(file), { recursive: true });
		assert.deepEqual(
			read(
				150,
				'Map("path", "none", "type", "feature")',
				'Map("path",   "a.b", "description_key",\t"", "type",  "scalar"), Map("x", "y")',
				'Map("path", "", "description_key", "k")'
			).slice(0, 3),
			[
				{ path: 'a.b', key: '', type: 'scalar' },
				{ path: '', key: 'k', type: '' },
				{ path: 'p0', key: 'k0', type: 'feature' }
			]
		);
		assert.deepEqual(read(150, 'Map("path", "a", "description_key", "k", "type", "scalar"').at(0), {
			path: 'a',
			key: 'k',
			type: 'scalar'
		});
		fs.appendFileSync(file, '\nMap("path", "a", "description_key", "k", "type", "last"');
		assert.equal(labels.readManifestLabelRows(root).at(-1).type, 'last', 'no line end after it');
		const all = read(150);
		assert.equal(all.length, 150);
		assert.deepEqual(all.at(-1), { path: 'p149', key: 'k149', type: 'feature' });
		assert.throws(() => read(149), /yielded 149 labelled row\(s\); its shape changed\.$/);
	} finally {
		fs.rmSync(root, { recursive: true, force: true });
	}
}

// ==============================
// ======= 2/ The analyzer =======
// ==============================

/** Runs a body with repository files replaced by planted ones. */
function withFiles(planted, body) {
	const { existsSync, readFileSync } = fs;
	const content = new Map(
		Object.entries(planted).map(([rel, text]) => [path.join(repoPaths.REPO_ROOT, rel), text])
	);
	fs.existsSync = (file) => content.has(file) || existsSync(file);
	fs.readFileSync = (file, encoding) => {
		if (!content.has(file)) return readFileSync(file, encoding);
		return encoding ? content.get(file) : Buffer.from(content.get(file));
	};
	try {
		return body();
	} finally {
		Object.assign(fs, { existsSync, readFileSync });
	}
}
const made = (name) => repoPaths.rel('analyzer', `_generated/${name}.js`);
const ANALYZER = {
	[made('analysis_data')]:
		'const LAYOUT_ANALYSIS_DATA = { n: 1 }; var LAYOUT_ANALYSIS_CORPORA = {};',
	[site.ANALYZER_ENGINE]: `const LAYOUT_ANALYSIS = {
		seen: LAYOUT_ANALYSIS_DATA.n,
		LAYER_IDS: ['base', 'shift', 'altgr', 'both'],
		libraryLayouts: () => [
			{ id: 'one', rows: { a: ['a', null, 'x'], b: ['b', undefined, null, ''] }, dead: { c: {}, d: {} } },
			{ id: 'two', rows: { a: [null, 'A'] } }
		]
	};`
};
withFiles(
	{
		...ANALYZER,
		[made('corpus_fr')]: 'LAYOUT_ANALYSIS_CORPORA.fr = { t: 1 };',
		[made('corpus_en')]: 'LAYOUT_ANALYSIS_CORPORA.en = { t: 2 };',
		[made('corpus_no')]: ''
	},
	() => {
		const plain = (value) => JSON.parse(JSON.stringify(value));
		const loaded = site.loadAnalyzer(['fr', 'en']);
		assert.equal(loaded.engine.seen, 1);
		assert.equal(loaded.data.n, 1);
		assert.deepEqual(plain(loaded.tables), { fr: { t: 1 }, en: { t: 2 } });
		assert.deepEqual(site.loadAnalyzer([]).tables, {});
		assert.throws(() => site.loadAnalyzer(['fr', 'no']), { message: 'no: no n-gram table' });
	}
);
assert.ok(
	fs.statSync(path.join(repoPaths.REPO_ROOT, site.ANALYZER_ENGINE)).isFile(),
	'the engine is where the readers look for it'
);
withFiles({ 'planted.txt': 'x' }, () => assert.equal(site.readText('planted.txt'), 'x'));
assert.throws(() => site.readText('no/such.txt'), { message: 'no/such.txt: missing' });

const entries = (count) =>
	Array.from({ length: count }, (_, index) => [`t${index}`, `o${index}`, 9]);
const section = (id, group, language, count) => ({
	id,
	group,
	section: `${id}!`,
	language,
	label: { en: `${id} label`, fr: 'x' },
	priority: count * 10,
	entries: entries(count)
});
const catalogue = {
	marker: '*',
	terminators: [{ key: 'space' }, { key: 'dot' }],
	sections: [
		section('one', 'first', 'fr', 7),
		section('two', 'second', '', 1),
		section('three', 'first', 'en', 2),
		section('four', 'first', 'fr', 0)
	]
};
const CATALOGUE = made('hotstring_catalogue');
withFiles({ [CATALOGUE]: `var LAYOUT_HOTSTRING_CATALOGUE = ${JSON.stringify(catalogue)};` }, () => {
	const drawn = (id, language, count) => ({
		id,
		section: `${id}!`,
		language,
		label: `${id} label`,
		priority: count * 10,
		count,
		examples: entries(Math.min(count, 6)).map(([trigger, output]) => ({ trigger, output }))
	});
	assert.deepEqual(site.hotstrings(), {
		source: CATALOGUE,
		marker: '*',
		terminators: ['space', 'dot'],
		total: 10,
		families: [
			{
				id: 'first',
				languages: ['en', 'fr'],
				count: 9,
				sections: [drawn('one', 'fr', 7), drawn('three', 'en', 2), drawn('four', 'fr', 0)]
			},
			{ id: 'second', languages: [], count: 1, sections: [drawn('two', '', 1)] }
		]
	});
});

const INDEX = repoPaths.rel('layouts.registry', 'index.json');
const FIELDS = [
	...['id', 'name', 'family', 'version', 'author', 'licence', 'homepage', 'languages'],
	...['variants', 'platforms', 'keycode_convention']
];
const layout = (id) =>
	Object.fromEntries(FIELDS.map((field) => [field, field === 'id' ? id : `${id} ${field}`]));
const index = (...ids) =>
	JSON.stringify({ layouts: ids.map((id) => ({ ...layout(id), more: 1 })) });
withFiles({ ...ANALYZER, [INDEX]: index('two', 'one') }, () =>
	assert.deepEqual(site.layouts(), [
		{ ...layout('two'), layers: ['shift'], dead_keys: 0, keys: 1 },
		{ ...layout('one'), layers: ['base', 'altgr', 'both'], dead_keys: 2, keys: 2 }
	])
);
withFiles({ ...ANALYZER, [INDEX]: index('one', 'three') }, () =>
	assert.throws(() => site.layouts(), {
		message: `${INDEX}: three is not in the analyzer library`
	})
);

console.log('label and layout readers: ok');
