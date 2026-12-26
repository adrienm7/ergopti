// tools/test/tools-codegen/a-g/gesture-emit-actions-hs.test.cjs

/**
 * ==============================================================================
 * MODULE: Gesture Emit-Action Codegen Behaviour
 * DESCRIPTION:
 * The macOS keystroke table: which catalogue actions it holds, their order and
 * escaping, and the refusal of a modifier Hammerspoon does not accept or of an
 * empty table. A copy of the generator runs on fixture catalogues.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const assert = require('node:assert/strict');
const test = require('node:test');
const { makeTree } = require('../helpers/script-tree-glossary.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-gesture-emit-actions-hs.cjs`;
const CATALOGUE = `${repoPath('{ergoptia.shared}')}/shortcuts/data/actions/actions.toml`;
const OUT = `${repoPath('{ergoptia.macos}')}/_generated/gesture_emit_actions.lua`;
const tree = makeTree([SCRIPT]);
test.after(() => tree.remove());

function generate(catalogue) {
	tree.write(CATALOGUE, catalogue);
	tree.write(OUT, 'previous');
	return tree.run(SCRIPT);
}

test('only macOS keystroke rows are emitted, sorted by id, with their modifiers', () => {
	const run = generate(`
[sg_actions.zulu]
emit_hs_key = "w"
emit_hs_mods = ["cmd", "ctrl", "alt", "shift", "fn"]
[sg_actions.alpha]
emit_hs_key = 'a"\\b'
[sg_actions.windows_only]
emit_ahk_key = "F4"
[sg_actions]
scalar = "not a table"
[other_actions.ignored]
emit_hs_key = "x"
`);
	assert.equal(run.status, 0, run.stderr);
	const text = tree.read(OUT);
	assert.equal(
		text.slice(text.indexOf('return {')),
		[
			'return {',
			'\t{ id = "alpha", key = "a\\"\\\\b", mods = {  } },',
			'\t{ id = "zulu", key = "w", mods = { "cmd", "ctrl", "alt", "shift", "fn" } },',
			'}',
			''
		].join('\n')
	);
	assert.ok(text.startsWith('--- _generated/gesture_emit_actions.lua\n'));
	assert.ok(run.stdout.includes(`wrote ${OUT}`));
	assert.ok(run.stdout.includes('[OK] 2 macOS keystroke action(s) generated.'));
});

test('a modifier hs.eventtap does not accept is refused before writing', () => {
	const run = generate(`
[sg_actions.copy]
emit_hs_key = "c"
emit_hs_mods = ["cmd", "super"]
`);
	assert.equal(run.status, 1);
	assert.match(
		run.stderr,
		/^\[ERROR\] copy: modifier "super" is not one .* \(cmd, ctrl, alt, shift, fn\)\./
	);
	assert.equal(tree.read(OUT), 'previous');
});

for (const [name, catalogue] of [
	['no action table', 'x = 1'],
	['no macOS keystroke row', '[sg_actions.a]\nemit_ahk_key = "a"']
]) {
	test(`a catalogue with ${name} is refused instead of emptying the table`, () => {
		const run = generate(catalogue);
		assert.equal(run.status, 1);
		assert.match(run.stderr, /refusing to generate an empty table/);
		assert.equal(tree.read(OUT), 'previous');
	});
}
