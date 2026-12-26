// tools/test/test-platform-parity-gate.cjs

/**
 * ==============================================================================
 * MODULE: Refusals Of The Platform Parity Gate
 * DESCRIPTION:
 * What the gate says of a planted parity table: an entry without its reason, a
 * cell no file owns, a stale exception and an unsorted list, each in its own
 * words, beside the table it accepts.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const Parity = require('../lib/features/platform-parity.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

// ==============================
// ======= 1/ The gate =======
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
const TREE = repoPaths.rel('ergoptia.linux');
const owned = { file: '{ergoptia.linux}/x.lua', token: 't' };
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

console.log('platform parity gate: ok');
