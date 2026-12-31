// tools/test/tools-codegen/h-l/keystats-roi-case.test.cjs

/**
 * ==============================================================================
 * MODULE: Measured Windows ROI Lowercase Projection Behaviour
 * DESCRIPTION:
 * The projection may only describe what was measured on Windows. A small fixture
 * profile (A to C and one supplementary letter keep their case) shows what is
 * mapped, and every receipt is falsified once to prove that it is refused.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const { sandbox, runLua } = require('../helpers/script-tree-lua.cjs');
const codegen = require('../../../codegen/metrics/codegen-keystats-roi-case.cjs');

const TABLE = 'return {\n\t["x"] = 1,\n}\n';
const UNICODE = Buffer.from(`--- where/this/file/lives.lua\n\n${TABLE}`);

/** How many scalars this runtime's Unicode changes when lowercased. */
let census = 0;
for (let point = 0; point <= 0x10ffff; point++) {
	if (point >= 0xd800 && point <= 0xdfff) continue;
	const scalar = String.fromCodePoint(point);
	if (scalar.toLowerCase() !== scalar) census++;
}

const profile = () => ({
	qualification: {
		node_version: process.version,
		unicode_version: process.versions.unicode,
		unicode_table_sha256: crypto.createHash('sha256').update(TABLE).digest('hex'),
		retained_scalars: 4,
		scalar_candidates: census,
		ahk_version: '2.0.99',
		windows_version: '11',
		language: '040C'
	},
	// Retained scalars keep their case on Windows: A, B, C and a supplementary letter.
	retained_ranges: [
		[0x41, 0x43],
		[0x10400, 0x10400]
	],
	context_vectors: [
		['ABDİ𐐀z', 'ABdİ𐐀z'],
		['', '']
	]
});

const project = (edit = () => {}, unicode = UNICODE) => {
	const value = profile();
	edit(value);
	return codegen.project(value, unicode);
};

// ===================================
// ===================================
// ======= 1/ Projection =============
// ===================================
// ===================================

test('retained letters and length-changing ones keep their case', () => {
	const { mappings, vectors, qualification } = project();
	// Four retained scalars and the dotted capital I, whose lowercase is two units.
	assert.equal(mappings.size, census - 5);
	assert.equal(mappings.get('D'), 'd');
	assert.equal(mappings.get('É'), 'é');
	for (const kept of ['A', 'B', 'C', '𐐀', 'İ']) assert.equal(mappings.has(kept), false, kept);
	assert.equal(vectors.length, census);
	assert.deepEqual(qualification, profile().qualification);
	const seen = new Map(vectors);
	assert.equal(seen.get('A'), 'A');
	assert.equal(seen.get('D'), 'd');
	assert.equal(seen.get('İ'), 'İ');
	assert.equal(seen.has('a'), false);
});

test('the header of the Unicode source does not change what was measured', () => {
	const moved = Buffer.from(`--- another/place.lua\n--- more\n\n${TABLE}`);
	assert.equal(project(() => {}, moved).mappings.size, census - 5);
	assert.throws(() => project(() => {}, Buffer.from(`--- h\n\n${TABLE} `)), /requalify/);
	assert.throws(() => project(() => {}, Buffer.from('local x = 1\n')), /has no case table/);
});

// ===================================
// ===================================
// ======= 2/ Refusals ===============
// ===================================
// ===================================

test('an unqualified runtime or a stale receipt is refused', () => {
	const table = [
		[(p) => delete p.qualification, /qualified Node and Unicode/],
		[(p) => (p.qualification.node_version = 'v0.0.0'), /qualified Node and Unicode/],
		[(p) => (p.qualification.unicode_version = '1.0'), /qualified Node and Unicode/],
		[(p) => (p.qualification.unicode_table_sha256 = '0'), /requalify/],
		[(p) => (p.qualification.retained_scalars = 5), /retained scalar receipt changed/],
		[(p) => (p.qualification.scalar_candidates -= 1), /candidate census changed/],
		[(p) => (p.context_vectors = [['AB', 'ab']]), /contextual Windows case/],
		[(p) => p.context_vectors.push(['D', 'D']), /contextual Windows case/]
	];
	for (const [edit, reason] of table) assert.throws(() => project(edit), reason, String(edit));
});

test('retained ranges are sorted, disjoint scalar intervals', () => {
	for (const range of [
		'AC',
		[0x200],
		[0x200, 0x201, 0x202],
		[0x200, 512.5],
		['1', 0x200],
		[-1, 0x20],
		[0x20, 0x41],
		[0x43, 0x44],
		[0x205, 0x200],
		[0xd800, 0xd800],
		[0xdfff, 0xe000],
		[0xd000, 0xd800],
		[0x10fff0, 0x110000]
	]) {
		assert.throws(
			() => project((p) => p.retained_ranges.splice(1, 2, range)),
			/sorted, disjoint scalar intervals/,
			JSON.stringify(range)
		);
	}
	// A negative start is refused even as the first range.
	assert.throws(
		() => project((p) => (p.retained_ranges = [[-2, 1]])),
		/sorted, disjoint scalar intervals/
	);
});

test('a retained scalar that Unicode does not change was never measured', () => {
	assert.throws(
		() => project((p) => p.retained_ranges.splice(0, 1, [0x40, 0x42])),
		(error) => /unmeasured scalar/.test(error.message)
	);
});

// ===================================
// ===================================
// ======= 3/ Outputs ================
// ===================================
// ===================================

const LUA = `${repoPath('{metrics}')}/_generated/privacy/roi_case.lua`;
const CORPUS = `${repoPath('{ergoptia.shared}')}/tests/corpus/keystats/_generated/roi_lowercase_vectors.json`;

test('the Lua profile names its host and maps exactly the lowered letters', (t) => {
	const outputs = codegen.render(profile(), UNICODE);
	assert.deepEqual(Object.keys(outputs), [LUA, CORPUS]);
	const out = runLua(
		t,
		outputs[LUA],
		`local n = 0 for _ in pairs(M.lower) do n = n + 1 end
print(M.profile) print(n, M.lower.A, M.lower.C, M.lower.D, M.lower["É"])`
	);
	assert.equal(
		out,
		`AutoHotkey 2.0.99, Windows 11, language 040C\n${census - 5}\tnil\tnil\td\té\n`
	);
});

test('the corpus keeps each vector on one line and replays the contexts', () => {
	const corpus = codegen.render(profile(), UNICODE)[CORPUS];
	const parsed = JSON.parse(corpus);
	assert.equal(parsed.vectors.length, census);
	assert.deepEqual(parsed.context_vectors, profile().context_vectors);
	assert.deepEqual(parsed.qualification, profile().qualification);
	assert.match(corpus, /\n\t\t\["A", "A"\],\n\t\t\["B", "B"\],\n/);
	assert.ok(corpus.endsWith('}\n'));
});

test('the command writes both files, and --check refuses a stale one', (t) => {
	const script = 'metrics/codegen-keystats-roi-case.cjs';
	const box = sandbox(t, [script], {
		[`${repoPath('{ergoptia.shared}')}/metrics/data/keystats_roi_lowercase.json`]:
			JSON.stringify(profile()),
		[`${repoPath('{ergoptia.shared}')}/core/text/_generated/unicode_case_data.lua`]: UNICODE,
		[LUA]: 'stale',
		[CORPUS]: 'stale'
	});
	const stale = box.run(script, '--check');
	assert.notEqual(stale.status, 0);
	assert.match(stale.stderr, /Stale ROI casing projection: .*roi_case\.lua/);
	assert.equal(box.read(LUA), 'stale');
	assert.equal(box.run(script).status, 0);
	assert.equal(box.read(LUA), codegen.render(profile(), UNICODE)[LUA]);
	assert.equal(box.read(CORPUS), codegen.render(profile(), UNICODE)[CORPUS]);
	assert.equal(box.run(script, '--check').status, 0);
});
