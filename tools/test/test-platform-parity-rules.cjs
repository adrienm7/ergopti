// tools/test/test-platform-parity-rules.cjs

/**
 * ==============================================================================
 * MODULE: Rules Of The Platform Parity Table
 * DESCRIPTION:
 * How the parity table is built and judged, on planted catalogues, sources and
 * declarations: what counts as a spelling of an entry, which file owns it,
 * which systems an entry is on, and every refusal of the gate in its words.
 * The committed table breaks no rule, so it shows none of the refusals.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Parity = require('../lib/platform-parity.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const SYSTEMS = ['windows', 'macos', 'linux'];
const sorted = (values) => [...values].sort();

// ==============================
// ======= 1/ Spellings =======
// ==============================

const tokens = (text) => Object.fromEntries(Parity.tokenCounts(text));
assert.deepEqual(tokens('a.b_1.C = a + "x y" + \'x y\' + "a\'b"'), {
	'q:x y': 2,
	"q:a'b": 1,
	'a.b_1.C': 1,
	a: 3,
	b_1: 1,
	C: 1,
	x: 2,
	y: 2,
	b: 1
});
assert.deepEqual(tokens('"" 9z .q _u'), { z: 1, q: 1, _u: 1 });
assert.deepEqual(tokens('"a\nb"'), { a: 1, b: 1 }, 'a string ends on its line');
for (const quote of ['"', "'"]) {
	const quoted = (length) => tokens(quote + '-'.repeat(length) + quote);
	assert.deepEqual(quoted(120), { [`q:${'-'.repeat(120)}`]: 1 });
	assert.deepEqual(quoted(121), {}, 'a long text names no entry');
}

const spellings = (entry) => sorted(Parity.entryTokens(entry));
const feature = (path, changes) => {
	const parts = path.split('.');
	const id = parts.pop();
	return { kind: 'feature', path, id, section: parts.join('.'), ...changes };
};
const SPELLINGS = [
	[
		feature('llm.display.multi_line'),
		[
			...['LLM_DISPLAY_MULTI_LINE', 'MULTI_LINE', 'MultiLine', 'llm_multi_line', 'multi_line'],
			...['q:llm.display.multi_line', 'q:llm_multi_line', 'q:multi_line']
		]
	],
	[feature('llm.delay'), ['LLM_DELAY', 'llm_delay', 'q:delay', 'q:llm.delay', 'q:llm_delay']],
	[feature('a.b_cde'), ['A_B_CDE', 'B_CDE', 'a_b_cde', 'q:a.b_cde', 'q:a_b_cde', 'q:b_cde']],
	[
		feature('a.b_cdef'),
		[
			...['A_B_CDEF', 'BCdef', 'B_CDEF', 'a_b_cdef', 'b_cdef'],
			...['q:a.b_cdef', 'q:a_b_cdef', 'q:b_cdef']
		]
	],
	[
		feature('keys.word_jump.enabled'),
		[
			...['KEYS_WORD_JUMP_ENABLED', 'WordJump', 'q:keys.word_jump'],
			...['q:keys.word_jump.enabled', 'word_jump']
		]
	],
	[{ kind: 'action', path: 'f.copy', id: 'copy' }, ['q:copy', 'q:f.copy']],
	[
		{ kind: 'layer', path: 'f._copy_all', id: '_copy_all' },
		['CopyAll', '_COPY_ALL', '_copy_all', 'q:_copy_all', 'q:f._copy_all']
	],
	[
		{ kind: 'menu', path: 'm.row', id: 'row', command: 'do_it', feature_path: 'llm.delay' },
		[
			...['DO_IT', 'DoIt', 'LLM_DELAY', 'do_it', 'llm_delay', 'q:delay', 'q:do_it'],
			...['q:llm.delay', 'q:llm_delay', 'q:m.row', 'q:row']
		]
	],
	[
		{ kind: 'menu', path: 'm.row', id: 'row', command: null, feature_path: 'nodots' },
		['q:m.row', 'q:row']
	]
];
for (const [entry, expected] of SPELLINGS)
	assert.deepEqual(spellings(entry), sorted(expected), entry.path);

// ==============================
// ======= 2/ Entries =======
// ==============================

const NOTHING = {
	features: [],
	actions: { sg_actions: {}, ax_actions: {} },
	layers: {},
	menu: {},
	hiddenReasons: {}
};
const entriesOf = (catalogues) => Parity.catalogueEntries({ ...NOTHING, ...catalogues });
const on = (...systems) => Object.fromEntries(SYSTEMS.map((os) => [os, systems.includes(os)]));

assert.deepEqual(entriesOf({}), []);
const FEATURES = [
	{
		path: 'a.b',
		id: 'b',
		section: 'a',
		description_key: 'k',
		platforms: ['ahk', 'linux'],
		reason_key: 'r',
		degraded: { linux: 'd' }
	},
	{ path: 'a.c', id: 'c', section: 'a', description_key: 'k2', platforms: ['hs'] }
];
assert.deepEqual(entriesOf({ features: FEATURES }), [
	{
		kind: 'feature',
		path: 'a.b',
		id: 'b',
		section: 'a',
		label_key: 'k',
		available: on('windows', 'linux'),
		reasons: { macos: 'r' },
		degraded: { linux: 'd' }
	},
	{
		kind: 'feature',
		path: 'a.c',
		id: 'c',
		section: 'a',
		label_key: 'k2',
		available: on('macos'),
		reasons: { windows: null, linux: null },
		degraded: {}
	}
]);
assert.deepEqual(
	entriesOf({
		actions: {
			sg_actions: { _none: { platform: 'all' }, copy: { platform: 'all' } },
			ax_actions: { cut: { platform: 'ahk,hs', reason_linux: 'r' }, paste: { platform: 'hs' } }
		}
	}),
	[
		['sg_actions', 'copy', on(...SYSTEMS), {}],
		['ax_actions', 'cut', on('windows', 'macos'), { linux: 'r' }],
		['ax_actions', 'paste', on('macos'), { windows: null, linux: null }]
	].map(([family, id, available, reasons]) => ({
		kind: 'action',
		path: `${family}.${id}`,
		id,
		label_key: `${family}.${id}`,
		available,
		reasons,
		degraded: {}
	}))
);
assert.deepEqual(
	entriesOf({
		layers: {
			actions: { up: { platforms: ['macos'], windows: 'x', reason_key: 'r' } },
			modifiers: { ctrl: { all: 'x' }, fn: { macos: false } },
			source_kinds: { key: { windows: 'x', linux: 'x' } },
			parameters: { step: { all: 0 } },
			others: { no: { all: 'x' } }
		}
	}),
	[
		['actions', 'up', on('macos'), { windows: 'r', linux: 'r' }],
		['modifiers', 'ctrl', on(...SYSTEMS), {}],
		['modifiers', 'fn', on('macos'), { windows: null, linux: null }],
		['source_kinds', 'key', on('windows', 'linux'), { macos: null }],
		['parameters', 'step', on(...SYSTEMS), {}]
	].map(([family, id, available, reasons]) => ({
		kind: 'layer',
		path: `layers.${family}.${id}`,
		id,
		label_key: `sg_actions.${id}`,
		available,
		reasons,
		degraded: {}
	}))
);

/** The menu entries of rows, as [path, systems it is on, its reason]. */
const drawnRows = (rows, hiddenReasons = {}) =>
	entriesOf({ features: FEATURES, menu: { version: 1, main: rows }, hiddenReasons })
		.filter(({ kind }) => kind === 'menu')
		.map(({ path, available, reasons }) => [
			path,
			SYSTEMS.filter((os) => available[os]).join(' '),
			reasons
		]);
const ALL = SYSTEMS.join(' ');
for (const type of [
	...['command', 'action', 'group', 'list', 'toggle', 'check', 'choice', 'feature'],
	'letter_picker'
])
	assert.deepEqual(drawnRows([{ type, id: 'x' }]), [['main.x', ALL, {}]], type);
for (const type of ['separator', 'label', undefined])
	assert.deepEqual(drawnRows([{ type, id: 'x' }]), [], 'a row nobody can act on');
const MENU_ROWS = [
	[{ type: 'feature', path: 'a.b' }, {}, ['main.a.b', 'windows linux', { macos: 'r' }]],
	[{ type: 'feature', path: 'a.z' }, {}, ['main.a.z', ALL, {}]],
	[{ type: 'toggle', path: 'a.b' }, {}, ['main.a.b', ALL, {}]],
	[
		{ type: 'feature', path: 'a.b', platforms: ['hs'] },
		{},
		['main.a.b', 'macos', { windows: null, linux: null }]
	],
	[
		{ type: 'feature', path: 'a.b', reason_key: 'own' },
		{ main: 'section' },
		['main.a.b', 'windows linux', { macos: 'own' }]
	],
	[
		{ type: 'command', id: 'x', platforms: ['ahk', 'hs'] },
		{ main: 'section', 'main.x': 'row' },
		['main.x', 'windows macos', { linux: 'row' }]
	],
	[
		{ type: 'command', id: 'x', platforms: ['ahk', 'hs'] },
		{ main: 'section' },
		['main.x', 'windows macos', { linux: 'section' }]
	]
];
for (const [row, hidden, expected] of MENU_ROWS)
	assert.deepEqual(drawnRows([row], hidden), [expected], JSON.stringify(row));
assert.deepEqual(
	entriesOf({
		menu: {
			main: [
				{ type: 'check', id: 'x' },
				{ type: 'check', id: 'y', path: 'p.q', command: 'c', unavailable: 'grey', i18n: 'k' }
			]
		}
	}),
	[
		{ id: 'x', command: null, feature_path: null, visibility: 'hide', label_key: null },
		{ id: 'y', command: 'c', feature_path: 'p.q', visibility: 'grey', label_key: 'k' }
	].map((row) => ({
		kind: 'menu',
		path: `main.${row.id}`,
		...row,
		available: on(...SYSTEMS),
		reasons: {},
		degraded: {}
	}))
);

// ==============================
// ======= 3/ Owners =======
// ==============================

const file = (rel, counts) => ({ rel, tokens: new Map(Object.entries(counts)) });
const pools = (driver, shared = [], generated = []) => ({ driver, shared, generated });
const NO_FILES = pools([]);
/** The cells of one planted entry on the systems it is on. */
function cellsOf(catalogues, linux, parity = {}) {
	const [row] = Parity.buildTable({
		catalogues: { ...NOTHING, ...catalogues },
		sources: { windows: NO_FILES, macos: NO_FILES, linux },
		parity
	});
	return row.cells;
}
const FEATURE = { features: [{ ...FEATURES[0], platforms: ['linux'], degraded: {} }] };
const ACTION = { actions: { sg_actions: { b: { platform: 'linux' } }, ax_actions: {} } };
const LAYER = { layers: { actions: { b: { linux: 'x' } } } };
const spelled = (owner, files) => ({
	status: 'supported',
	reason_key: null,
	owner,
	owner_files: files,
	owner_rule: 'spelled'
});
const orphan = {
	status: 'supported',
	reason_key: null,
	owner: null,
	owner_files: 0,
	owner_rule: null
};
const LINUX = [
	[
		FEATURE,
		pools([file('one.lua', { 'q:b': 1 }), file('two.lua', { 'q:b': 1, a_b: 1 })]),
		'two.lua',
		2
	],
	[FEATURE, pools([file('longer.lua', { 'q:b': 2 }), file('b.lua', { 'q:b': 2 })]), 'b.lua', 2],
	[FEATURE, pools([file('one.lua', { other: 9 }), file('two.lua', { 'q:b': 1 })]), 'two.lua', 1],
	[
		FEATURE,
		pools([file('driver.lua', { 'q:b': 1 })], [file('shared.lua', { 'q:b': 9 })]),
		'driver.lua',
		1
	],
	[FEATURE, pools([], [file('shared.lua', { 'q:b': 1 })]), 'shared.lua', 1],
	[ACTION, pools([], [], [file('made.lua', { 'q:b': 1 })]), 'made.lua', 1],
	[LAYER, pools([], [], [file('made.lua', { 'q:b': 1 })]), 'made.lua', 1]
];
for (const [catalogues, linux, owner, files] of LINUX)
	assert.deepEqual(cellsOf(catalogues, linux).linux, spelled(owner, files), owner);
assert.deepEqual(
	cellsOf(FEATURE, pools([], [], [file('made.lua', { 'q:b': 1 })])).linux,
	orphan,
	'a generated manifest spells every feature and owns none'
);
assert.deepEqual(cellsOf(FEATURE, NO_FILES), {
	windows: { status: 'unavailable', reason_key: 'r' },
	macos: { status: 'unavailable', reason_key: 'r' },
	linux: orphan
});
assert.deepEqual(
	cellsOf(
		{ features: [{ ...FEATURES[0], platforms: ['linux'], degraded: { linux: 'd' } }] },
		pools([file('one.lua', { 'q:b': 1 })])
	).linux,
	{ ...spelled('one.lua', 1), status: 'degraded', reason_key: 'd' }
);

const TREE = repoPaths.rel('ergoptia.linux');
const owned = { file: '{ergoptia.linux}/x.lua', token: 't' };
const declared = (owner_rule) => ({
	...orphan,
	owner: `${TREE}/x.lua`,
	owner_files: 1,
	owner_rule
});
const DECLARED = [
	[FEATURE, { owners: { linux: { 'a.b': owned } } }, 'owners.linux."a.b"'],
	[FEATURE, { owners: { linux: { 'a.*': owned } } }, 'owners.linux."a.*"'],
	[FEATURE, { owners: { linux: { 'a.b.c': owned, 'a.': owned, 'b*': owned } } }, null],
	[FEATURE, { owners: { macos: { 'a.b': owned } } }, null],
	[FEATURE, { section_owners: { linux: { a: owned } } }, 'section_owners.linux."a"'],
	[FEATURE, { section_owners: { linux: { b: owned } } }, null],
	[ACTION, { section_owners: { linux: { undefined: owned } } }, null],
	[FEATURE, { kind_owners: { linux: { feature: owned } } }, 'kind_owners.linux.feature'],
	[FEATURE, { kind_owners: { linux: { layer: owned } } }, null],
	[
		FEATURE,
		{ section_owners: { linux: { a: owned } }, kind_owners: { linux: { feature: owned } } },
		'section_owners.linux."a"'
	],
	[
		FEATURE,
		{ unowned: { linux: { 'a.b': {} } }, kind_owners: { linux: { feature: owned } } },
		null
	],
	[
		FEATURE,
		{ unowned: { macos: { 'a.b': {} } }, kind_owners: { linux: { feature: owned } } },
		'kind_owners.linux.feature'
	]
];
for (const [catalogues, parity, rule] of DECLARED)
	assert.deepEqual(
		cellsOf(catalogues, NO_FILES, parity).linux,
		rule ? declared(rule) : orphan,
		JSON.stringify(parity)
	);
assert.equal(
	cellsOf(FEATURE, pools([file('one.lua', { 'q:b': 1 })]), { owners: { linux: { 'a.b': owned } } })
		.linux.owner,
	'one.lua',
	'a declaration serves only what no file spells'
);

{
	const index = Parity.loadSourceIndex();
	const shared = `${repoPaths.rel('ergoptia.shared')}/`;
	assert.deepEqual(sorted(Object.keys(index)), sorted(SYSTEMS));
	for (const os of SYSTEMS) {
		const extension = os === 'windows' ? '.ahk' : '.lua';
		const names = Object.fromEntries(
			Object.entries(index[os]).map(([pool, files]) => [pool, files.map(({ rel }) => rel)])
		);
		assert.ok(names.driver.length > 50 && names.generated.length > 0, os);
		const everyFile = [...names.driver, ...names.shared, ...names.generated];
		assert.deepEqual(
			everyFile.filter((rel) => !rel.endsWith(extension) || rel.includes('/native/')),
			[]
		);
		const made = `${repoPaths.rel(`ergoptia.${os}`)}/_generated/`;
		assert.deepEqual(
			names.generated.filter((rel) => !rel.startsWith(made) || !/action|emit|layer/.test(rel)),
			[]
		);
		assert.ok(names.generated.some((rel) => rel.includes('action')));
		assert.equal(names.shared.length > 0, os !== 'windows', 'AutoHotkey loads no shared Lua');
		assert.deepEqual(
			names.shared.filter(
				(rel) => !rel.startsWith(shared) || /\/(tests|_generated|vendor)\//.test(rel)
			),
			[]
		);
		for (const registry of [
			'settings/engine/keys.lua',
			'settings/engine/features/manifest_data.lua'
		])
			assert.ok(!names.shared.includes(shared + registry), `${registry} owns no behaviour`);
		assert.ok(index[os].driver.some(({ tokens: counts }) => counts.size > 100));
	}
}

// ==============================
// ======= 4/ The gate =======
// ==============================

const REASON = { kind: 'os_api', technical: 'x'.repeat(20) };
const LANGUAGES = Array.from({ length: 21 }, (_, index) => `l${index}`);
const locales = (changes = {}) =>
	Object.fromEntries(LANGUAGES.map((name) => [name, { r: 'Text.', ...changes[name] }]));
const good = { status: 'supported', owner: 'x' };
const away = { status: 'unavailable', reason_key: 'r' };
const row = (cells, changes) => ({
	kind: 'feature',
	path: 'a.b',
	cells: { windows: good, macos: good, linux: away, ...cells },
	...changes
});
const PARITY = { reasons: { r: REASON } };
const judge = (table, parity = PARITY, context = {}) =>
	Parity.validateTable(table, {
		parity,
		locales: locales(),
		readSource: () => null,
		...context
	});
assert.deepEqual(judge([row()]), []);
assert.deepEqual(judge([row({ linux: good })], {}), []);
const TOML = 'platform_parity.toml';
const reasons = (changes) => ({ reasons: { r: { ...REASON, ...changes } } });
const JUDGED = [
	[
		row({ linux: { status: 'maybe', reason_key: 'r', owner: 'x' } }),
		PARITY,
		['a.b linux: bad status']
	],
	[
		row({ linux: { status: 'unavailable', reason_key: null }, macos: away }),
		PARITY,
		['feature a.b is unavailable on linux without a reason key']
	],
	[
		row({ linux: { ...away, reason_key: 'q' }, macos: away }),
		PARITY,
		[
			`feature a.b on linux: reason q has no kind and technical text in ${TOML}`,
			`feature a.b on linux: menu reason q is missing in ${LANGUAGES.join(', ')}`
		]
	],
	[row(), reasons({ kind: 'toString' }), [`${TOML} reason r has unknown kind toString`]],
	...[undefined, 'x'.repeat(19), ` ${'x'.repeat(19)} `].map((technical) => [
		row(),
		reasons({ technical }),
		[`${TOML} reason r needs a technical explanation`]
	]),
	[row({ linux: good }), PARITY, [`${TOML} reason r explains no cell`]],
	...['supported', 'degraded'].map((status) => [
		row({ macos: { status, reason_key: 'r', owner: null } }),
		PARITY,
		[
			`feature a.b is ${status} on macos but no macos production file spells it; fix the declaration or name its owner in ${TOML}`
		]
	]),
	[
		row({ macos: { status: 'supported', owner: null } }),
		{ ...PARITY, unowned: { macos: { 'a.b': { finding: 'PPT-01' } } } },
		[]
	],
	...['PPT-1', 'PPT-012', 'xPPT-01', undefined].map((finding) => [
		row({ macos: { status: 'supported', owner: null } }),
		{ ...PARITY, unowned: { macos: { 'a.b': { finding } } } },
		[`${TOML} unowned macos a.b names no PPT-nn finding`]
	]),
	[
		row(),
		{ ...PARITY, unowned: { macos: { 'a.b': { finding: 'PPT-01' } } } },
		[`${TOML} unowned macos a.b is stale: x owns it now`]
	],
	[
		row(),
		{ ...PARITY, unowned: { linux: { 'a.b': { finding: 'PPT-01' } } } },
		[`${TOML} unowned linux a.b is stale: the cell is unavailable`]
	]
];
for (const [planted, parity, expected] of JUDGED)
	assert.deepEqual(judge([planted], parity), expected, JSON.stringify(expected));
assert.deepEqual(
	judge([row()], PARITY, {
		locales: locales({ l1: { r: undefined }, l3: { r: '' }, l5: { r: ' ' }, l7: { r: 3 } })
	}),
	['feature a.b on linux: menu reason r is missing in l1, l3, l5, l7']
);
for (const count of [20, 22])
	assert.deepEqual(
		judge([row()], PARITY, {
			locales: Object.fromEntries(Array.from({ length: count }, (_, i) => [`l${i}`, { r: 'x' }]))
		}),
		[`expected 21 locales, found ${count}`]
	);

const menu = (cells, changes) =>
	row(cells, { kind: 'menu', path: 'm.x', feature_path: 'a.b', ...changes });
const SHOWN = 'menu row m.x shows on linux where its feature a.b is unavailable';
assert.deepEqual(judge([row(), menu({ linux: good })]), [SHOWN]);
assert.deepEqual(judge([menu({ linux: good }), row()]), [SHOWN], 'in either order');
for (const table of [
	[row(), menu()],
	[row(), menu({ linux: good }, { feature_path: 'a.c' })],
	[row(), menu({ linux: good }, { feature_path: null })],
	[row(), menu({ linux: good }, { kind: 'action' })],
	[row({}, { kind: 'action' }), menu({ linux: good })]
])
	assert.deepEqual(judge(table), []);

const RULES = {
	owners: 'owners.linux."a.b"',
	section_owners: 'section_owners.linux."a.b"',
	kind_owners: 'kind_owners.linux.a.b'
};
for (const [list, rule] of Object.entries(RULES)) {
	const parity = (os, owner) => ({ [list]: { [os]: { 'a.b': owner } } });
	const used = [row({ linux: { ...good, owner_rule: rule } })];
	const read = [];
	const context = (source) => ({
		readSource: (rel) => {
			read.push(rel);
			return source;
		}
	});
	assert.deepEqual(judge(used, parity('linux', owned), context('a t b')), []);
	assert.deepEqual(read, [`${TREE}/x.lua`]);
	assert.deepEqual(judge([row({ linux: good })], parity('linux', owned), context('t')), [
		`${TOML} ${rule} is stale: no unspelled cell uses it`
	]);
	assert.deepEqual(judge(used, parity('linux', owned)), [
		`${TOML} ${rule}: ${owned.file} does not exist`
	]);
	assert.deepEqual(judge(used, parity('linux', owned), context('-- t\nx')), [
		`${TOML} ${rule}: ${owned.file} has no code line with t`
	]);
	assert.deepEqual(judge(used, parity('linux', { file: 'x' }), context('undefined')), [
		`${TOML} ${rule}: x has no code line with undefined`
	]);
	assert.deepEqual(judge(used, parity('toString', owned), context('t')), [
		`${TOML} ${list} has unknown OS toString`
	]);
}

assert.deepEqual(Parity.summarize([row(), row({ macos: { status: 'degraded' }, linux: good })]), {
	windows: { supported: 2, degraded: 0, unavailable: 0 },
	macos: { supported: 1, degraded: 1, unavailable: 0 },
	linux: { supported: 1, degraded: 0, unavailable: 1 }
});

console.log('platform parity rules: ok');
