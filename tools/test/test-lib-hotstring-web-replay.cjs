// tools/test/test-lib-hotstring-web-replay.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Catalogue Replay Test
 * DESCRIPTION:
 * Loads chosen sections of the shipped catalogue as engine rules, and types texts
 * through a planted engine, key by key.
 *
 * ROOT CAUSE ENCODED:
 * Every gate that pins a typed text goes through this loader: a rule loaded with
 * another switch, or a key typed twice, would falsify all of them alike.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const replay = require('../lib/hotstrings/hotstring-web-replay.cjs');
const catalogue = require('../lib/hotstrings/hotstring-catalogue.cjs');

const base = { trigger: 'a', output: 'b', expand: 'terminator', terminator: 'echo' };
for (const [rule, expected] of [
	[{}, { ...base, caseSensitive: false, wordStart: false }],
	[{ auto_expand: true }, { ...base, expand: 'immediate', caseSensitive: false, wordStart: false }],
	[
		{ auto_expand: false, is_word: true },
		{ ...base, caseSensitive: false, wordStart: true }
	],
	[{ is_word: 'yes' }, { ...base, caseSensitive: false, wordStart: false }],
	[
		{ is_case_sensitive: true },
		{ ...base, caseSensitive: false, wordStart: false, conformCase: false }
	],
	[{ is_case_sensitive_strict: true }, { ...base, caseSensitive: true, wordStart: false }],
	[
		{ is_case_sensitive: true, is_case_sensitive_strict: true },
		{ ...base, caseSensitive: true, wordStart: false }
	]
])
	assert.deepEqual(
		replay.hotstringOf('a', { output: 'b', ...rule }),
		expected,
		JSON.stringify(rule)
	);

const files = replay.catalogueFiles();
const groups = files.map(({ group }) => group);
assert.equal(new Set(groups).size, groups.length, 'each file has a group of its own');
const magic = files.find(({ file }) => path.basename(file) === 'magickey.toml');
assert.equal(magic.group, 'magic_key', 'the magic key has the name of its setting');
for (const { group, file } of files) {
	const stem = path.basename(file, '.toml');
	const pack = path.basename(path.dirname(file));
	const packed = path.dirname(path.dirname(file)) === catalogue.LANGUAGES_DIR;
	if (packed) assert.equal(group, `${pack}_${stem}`);
	else {
		assert.equal(path.dirname(file), catalogue.COMMON_DIR);
		if (file !== magic.file) assert.equal(group, stem);
	}
}
assert.ok(
	groups.some((group) => group.startsWith('french_')),
	'the packs follow'
);

const asked = [];
assert.deepEqual(
	replay.load((identity) => {
		asked.push(identity);
		return false;
	}),
	[]
);
assert.ok(
	asked.length > files.length && asked.every((identity) => /^[a-z_]+\.[^.]+$/.test(identity))
);
assert.ok(!asked.some((identity) => identity.endsWith('.-')), 'a separator is no section');
assert.deepEqual(
	[...new Set(asked.map((identity) => identity.split('.')[0]))],
	groups.filter((group) => asked.some((identity) => identity.startsWith(`${group}.`))),
	'the sections come in the order of the files'
);
const all = replay.load(() => true);
let sum = 0;
const counted = new Set(asked.slice(0, 5));
for (const identity of counted) sum += replay.load((other) => other === identity).length;
assert.equal(replay.load((identity) => counted.has(identity)).length, sum);
assert.ok(sum > 0 && all.length > sum);
for (const { trigger, output } of all)
	assert.ok(typeof trigger === 'string' && typeof output === 'string', trigger);

// The engine is asked at each key, with the line before that key.
const calls = [];
const engine = {
	match(line, key) {
		calls.push([line, key]);
		if (line === 'ab' && key === ' ') return { deleteCount: 2, insert: 'XYZ', consumedKey: false };
		if (line.endsWith('c') && key === '★')
			return { deleteCount: 1, insert: 'done', consumedKey: true };
		if (line === '' && key === 'q') return { deleteCount: 0, insert: 'Q', consumedKey: true };
		return null;
	}
};
assert.equal(replay.type(engine, 'ab c★!'), 'XYZ done!');
assert.deepEqual(calls.slice(0, 5), [
	['', 'a'],
	['a', 'b'],
	['ab', ' '],
	['XYZ ', 'c'],
	['XYZ c', '★']
]);
assert.equal(replay.type(engine, 'q😀'), 'Q😀');
assert.deepEqual(calls.at(-1), ['Q', '😀'], 'one character outside the basic plane is one key');
assert.equal(replay.type(engine, ''), '');

(async () => {
	const Matcher = await replay.matcherClass();
	const matcher = new Matcher([replay.hotstringOf('zz', { output: 'yes', auto_expand: true })]);
	assert.equal(replay.type(matcher, 'azz'), 'ayes', 'the shipped engine applies such a rule');
	console.log(
		'[OK] shipped catalogue replay: each rule keeps its switches, each key is typed once.'
	);
})().catch((error) => {
	console.error(error.stack);
	process.exit(1);
});
