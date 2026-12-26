// tools/test/tools-codegen/a-g/gesture-emit-actions-windows.test.cjs

/**
 * ==============================================================================
 * MODULE: Gesture Emit-Action Codegen Behaviour
 * DESCRIPTION:
 * The generator has no export, so each test runs it in a throwaway tree on a
 * fixture action catalogue and reads the AutoHotkey registry it wrote.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const { test } = require('node:test');
const assert = require('node:assert/strict');
const { sandbox } = require('../helpers/script-tree-lua.cjs');

const SCRIPT = 'actions/codegen-gesture-emit-actions.cjs';
const SOURCE = `${repoPath('{ergoptia.shared}')}/shortcuts/data/actions/actions.toml`;
const OUT = `${repoPath('{ergoptia.windows}')}/_generated/gesture_emit_actions.ahk`;

function run(t, toml) {
	const box = sandbox(t, [SCRIPT], { [SOURCE]: toml });
	return { box, result: box.run(SCRIPT) };
}

/** The entries of the generated Map, in order. */
const entries = (ahk) =>
	ahk
		.slice(ahk.indexOf('\treturn Map(\n') + '\treturn Map(\n'.length, ahk.indexOf('\n\t)\n}'))
		.split(',\n');

test('key rows come first, both kinds sorted by id, with Windows modifier names', (t) => {
	const { box, result } = run(
		t,
		`
[sg_actions.zeta]
emit_ahk_key = "c"
emit_ahk_mods = ["ctrl", "alt", "shift", "super"]
[sg_actions.seq_b]
emit_ahk = "{Media_Next}"
[sg_actions.alpha]
emit_ahk_key = "F4"
[sg_actions.seq_a]
emit_ahk = "{Volume_Up}"
[sg_actions.both]
emit_ahk_key = "k"
emit_ahk = "{ignored}"
[sg_actions.mac_only]
emit_hs_key = "w"
[sg_actions]
scalar = "not an action"
`
	);
	assert.equal(result.status, 0, result.stderr);
	const ahk = box.read(OUT);
	assert.ok(ahk.startsWith('\uFEFF; _generated/gesture_emit_actions.ahk\n'));
	assert.ok(ahk.includes('GestureEmitActionsData() {\n\treturn Map(\n'));
	assert.ok(ahk.endsWith('\n\t)\n}\n'));
	assert.deepEqual(entries(ahk), [
		'\t\t"alpha", { Key: "F4", Mods: [] }',
		'\t\t"both", { Key: "k", Mods: [] }',
		'\t\t"zeta", { Key: "c", Mods: ["Ctrl", "Alt", "Shift", "Win"] }',
		'\t\t"seq_a", { Seq: "{Volume_Up}" }',
		'\t\t"seq_b", { Seq: "{Media_Next}" }'
	]);
	assert.match(result.stdout, new RegExp(`wrote ${OUT}`));
	assert.match(result.stdout, /\[OK\] 3 key action\(s\) and 2 raw sequence\(s\) generated\./);
});

test('quotes and backticks in ids, keys and sequences are escaped for AHK', (t) => {
	const { box } = run(
		t,
		`
[sg_actions.'a"\`']
emit_ahk_key = '"'
[sg_actions.b]
emit_ahk = '\`"x\`'
`
	);
	assert.deepEqual(entries(box.read(OUT)), [
		'\t\t"a`"``", { Key: "`"", Mods: [] }',
		'\t\t"b", { Seq: "```"x``" }'
	]);
});

test('an unmapped modifier or an empty registry stops without writing', (t) => {
	const table = [
		[
			'[sg_actions.bad]\nemit_ahk_key = "c"\nemit_ahk_mods = ["ctrl", "cmd"]\n',
			/bad: modifier "cmd" has no Windows mapping/
		],
		['[sg_actions.x]\nlabel = "x"\n', /declares no emit rows/],
		['[other]\nvalue = 1\n', /declares no emit rows/]
	];
	for (const [toml, reason] of table) {
		const { box, result } = run(t, toml);
		assert.equal(result.status, 1, toml);
		assert.match(result.stderr, reason);
		assert.equal(box.exists(OUT), false);
	}
});

test('a catalogue with sequences only is enough', (t) => {
	const { box, result } = run(t, '[sg_actions.a]\nemit_ahk = "x"\n');
	assert.equal(result.status, 0, result.stderr);
	assert.deepEqual(entries(box.read(OUT)), ['\t\t"a", { Seq: "x" }']);
});
