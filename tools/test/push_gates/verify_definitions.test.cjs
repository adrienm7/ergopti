// tools/test/push_gates/verify_definitions.test.cjs

/**
 * ==============================================================================
 * MODULE: Silent Failures Of The AutoHotkey Tests Units
 * DESCRIPTION:
 * Holds what stops a push before any gate runs: a test no runner includes, and a
 * test that reads the body of a function the driver does not define. Both pass a
 * green suite.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { test } = require('node:test');
const { checkTestsAreRegistered, hasAhkFunctionDefinition } = require('../verify-change.cjs');
const { rel } = require('../../lib/repo-paths.cjs');
const { APP } = require('./helpers/planner.cjs');

const defines = (...lines) => hasAhkFunctionDefinition(lines.join('\n'), 'Find');

test('a definition is a name at the start of a line, its parameters and a brace', () => {
	const found = [
		['Find() {'],
		['x := 1', '\t Find \t(a, b := Map("k", Value(1)))', '{'],
		['Find(a) ; why (', '; {', '/* ( */', '{'],
		['Find(a := ")", b := \')\') {'],
		['Find(a := "`")", b := "``") {'],
		['Find(', '\ta, ; the first )', '\tb) {'],
		['Find()', 'Find() {'],
		['; "', 'Find() {'],
		['/* " */ x', 'Find() {'],
		['x := "a /* b" ; c', 'Find() {'],
		['Find() {', '}', '"never closed']
	];
	for (const lines of found) assert.equal(defines(...lines), true, lines.join('\n'));
});

test('a call, a longer name, a comment or a string defines nothing', () => {
	const absent = [
		['Find()'],
		['Find()', 'Other() {'],
		['Find() "x" {'],
		['x := Find() {'],
		['Finder() {'],
		['ReFind() {'],
		['; Find() {'],
		['/*', 'Find() {', '*/'],
		['/*', 'Find() {'],
		['x := "', 'Find() {', '"'],
		["x := '", 'Find() {', "'"],
		['x := "`"', 'Find() {', '"'],
		['Find(('],
		['Find(() {'],
		['find() {']
	];
	for (const lines of absent) assert.equal(defines(...lines), false, lines.join('\n'));
});

/** The Windows tests of a checkout of its own, as a function to its problems. */
function checkout(t, files) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'push-gates-tests-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [name, text] of Object.entries(files)) {
		const file = path.join(root, name);
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, text);
	}
	return (...names) => checkTestsAreRegistered(names, root);
}
const at = (name) => `${APP}/windows/tests/${name}`;
const why = (file) =>
	`${file} is not #Include'd by tests/run_all.ahk — it will never run, and the suite will pass without it`;

test('a test runs when the runner includes it, or a test it includes starts it', (t) => {
	const kept = `${rel('packages')}/features/tap-hold/tests/windows/unit/test_kept.ahk`;
	const problems = checkout(t, {
		[at('run_all.ahk')]: '#Include unit/test_a.ahk\n#Include meta/Test_B.ahk',
		[at('unit/test_a.ahk')]: [
			'Run("Startup\\Smoke.ahk")',
			'\t; Run("startup/quiet.ahk")',
			'Run("unit/test_c.ahk")'
		].join('\n'),
		[at('meta/Test_B.ahk')]: '',
		[at('unit/test_c.ahk')]: '',
		[at('startup/smoke.ahk')]: '',
		[at('startup/quiet.ahk')]: '',
		[at('support/helper.ahk')]: '',
		[kept]: ''
	});
	const runs = ['unit/test_a.ahk', 'meta/Test_B.ahk', 'startup/smoke.ahk', 'support/helper.ahk'];
	assert.deepEqual(problems(...runs.map(at), at('unit/test_gone.ahk'), 'a/unit/b.ahk'), []);
	const never = [at('unit/test_c.ahk'), at('startup/quiet.ahk'), kept];
	assert.deepEqual(problems(...never), never.map(why));
	assert.deepEqual(problems(at('unit/test_c.lua')), []);
});

test('a checkout without the Windows driver has nothing to say', (t) => {
	assert.deepEqual(checkout(t, { [at('unit/test_a.ahk')]: '' })(at('unit/test_a.ahk')), []);
});
