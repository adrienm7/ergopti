// tools/test/ci_readers/linux_parity_manifest.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Parity Manifest Reading Tests
 * DESCRIPTION:
 * linux-feature-parity.cjs reads each row of the generated Linux manifest. A row written
 * another way than it reads was left out of the evidence without a word.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { parseLinuxManifest } = require('../linux-feature-parity.cjs');

const ABSENT = 'path = "b.two", section = "b", reason_key = "why.two", platforms = { "ahk", "hs" }';
const manifest = (supported, unavailable) =>
	`M.features = {\n${supported.map((row) => `\t{ ${row} },\n`).join('')}}\n` +
	`M.unavailable = {\n${unavailable.map((row) => `\t{ ${row} },\n`).join('')}}\n`;

test('every row is read, on its side', () => {
	const source = manifest(
		['path = "a.one"', 'path="a.two"'],
		[ABSENT, 'path = "c", reason_key = "", platforms = {}']
	);
	assert.deepEqual(parseLinuxManifest(source), {
		supported: [{ path: 'a.one' }, { path: 'a.two' }],
		unavailable: [
			{ path: 'b.two', reason_key: 'why.two', platforms: ['ahk', 'hs'] },
			{ path: 'c', reason_key: '', platforms: [] }
		]
	});
});

for (const [name, row] of [
	['without a reason', 'path = "c", platforms = { "ahk" }'],
	['without its systems', 'path = "c", reason_key = "why"'],
	['whose systems come first', 'path = "c", platforms = { "ahk" }, reason_key = "why"'],
	['over two lines', 'path = "c",\n\t\treason_key = "why", platforms = { "ahk" }'],
	['in single quotes', "path = 'c', reason_key = 'why', platforms = { 'ahk' }"]
])
	test(`an unavailable row ${name} is refused, not left out`, () => {
		assert.throws(() => parseLinuxManifest(manifest(['path = "a"'], [ABSENT, row])), {
			message: 'Linux generated manifest has 2 unavailable rows, 1 of them readable'
		});
	});

test('a supported row whose path is unreadable is refused, not left out', () => {
	assert.throws(() => parseLinuxManifest(manifest(['path = "a"', "path = 'b'"], [ABSENT])), {
		message: 'Linux generated manifest has 2 supported rows, 1 of them readable'
	});
});

test('a manifest without its two tables, in order and filled, is refused', () => {
	const whole = manifest(['path = "a"'], [ABSENT]);
	for (const broken of [
		'',
		whole.replace('M.features', 'M.other'),
		whole.replace('M.unavailable', 'M.other'),
		`${whole.slice(whole.indexOf('M.unavailable'))}${whole.slice(0, whole.indexOf('M.unavailable'))}`
	])
		assert.throws(() => parseLinuxManifest(broken), {
			message: 'Linux generated manifest has no features/unavailable boundary'
		});
	for (const empty of [manifest([], [ABSENT]), manifest(['path = "a"'], [])])
		assert.throws(() => parseLinuxManifest(empty), {
			message: 'Linux generated manifest yielded an empty supported or unavailable set'
		});
});
