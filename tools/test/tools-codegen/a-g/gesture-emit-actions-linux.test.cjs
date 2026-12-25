// tools/test/tools-codegen/a-g/gesture-emit-actions-linux.test.cjs

/**
 * ==============================================================================
 * MODULE: Linux Gesture Emit-Action Codegen Behaviour
 * DESCRIPTION:
 * Runs a copy of codegen-gesture-emit-actions-linux.cjs on a fixture action
 * catalogue and loads the Lua table: which rows are taken, their order, and
 * the refusal of every combo that would be unsafe on an xdotool command line.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const { spawnSync } = require('node:child_process');
const { withSandbox } = require('../helpers/script-tree-apps.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-gesture-emit-actions-linux.cjs`;
const CATALOGUE = `${repoPath('{ergoptia.shared}')}/shortcuts/data/actions/actions.toml`;
const OUT = `${repoPath('{ergoptia.linux}')}/_generated/gesture_emit_actions.lua`;

/** Runs the generator on a catalogue and hands the finished tree to `body`. */
function generate(catalogue, body) {
	withSandbox(
		{
			copy: [
				SCRIPT,
				`${repoPath('{tools.lib}')}/paths.cjs`,
				`${repoPath('{tools.lib}')}/repo-paths.cjs`,
				'manifest/paths.json'
			],
			files: { [CATALOGUE]: catalogue }
		},
		(box) => body(box.run(SCRIPT), box)
	);
}

/** The table as "id=combo" lines, sorted. */
function loadLua(file) {
	const result = spawnSync(
		'luajit',
		['-e', 'for k, v in pairs(dofile(arg[1])) do print(k .. "=" .. v) end', '-', file],
		{ encoding: 'utf8', input: '' }
	);
	assert.equal(result.status, 0, result.stderr);
	return result.stdout.trim().split('\n').sort();
}

const CATALOGUE_TEXT = `
[sg_actions]
note = "not a table"
[sg_actions.word_next]
emit_linux = "ctrl+Right"
[sg_actions.close_window]
emit_linux = "alt+F4"
[sg_actions.windows_only]
emit_ahk = "x"
[sg_actions.numeric]
emit_linux = 4
[sg_actions.back_tab]
emit_linux = "shift+Tab"
[sg_actions.'we"ir\\d']
emit_linux = "Return"
[other.elsewhere]
emit_linux = "Escape"
`;

test('every action with an emit_linux combo becomes one row, the others none', () => {
	generate(CATALOGUE_TEXT, (result, box) => {
		assert.equal(result.status, 0, result.stderr);
		assert.deepEqual(loadLua(box.path(OUT)), [
			'back_tab=shift+Tab',
			'close_window=alt+F4',
			'we"ir\\d=Return',
			'word_next=ctrl+Right'
		]);
		assert.ok(result.stdout.includes(`wrote ${OUT}\n`), result.stdout);
		assert.ok(result.stdout.includes('[OK] 4 Linux keystroke action(s) generated.'));
	});
});

test('rows are written in id order under a do-not-edit header', () => {
	generate(CATALOGUE_TEXT, (result, box) => {
		const text = box.read(OUT);
		const ids = [...text.matchAll(/^\t\["((?:\\.|[^"\\])*)"\] = "[^"]*",$/gm)].map((m) => m[1]);
		assert.deepEqual(ids, ['back_tab', 'close_window', 'we\\"ir\\\\d', 'word_next']);
		assert.ok(text.startsWith('--- _generated/gesture_emit_actions.lua\n'));
		assert.ok(text.includes('run `npm run codegen:gesture-emit-actions:linux` to refresh'));
		assert.ok(text.endsWith('\t["word_next"] = "ctrl+Right",\n}\n'));
	});
});

/** A refusal: exit 1, the reason, and no file. */
function refuses(catalogue, reason, label) {
	generate(catalogue, (result, box) => {
		assert.equal(result.status, 1, `${label}: ${result.stdout}`);
		assert.ok(result.stderr.includes(reason), `${label}: ${result.stderr}`);
		assert.ok(!box.exists(OUT), label);
	});
}

test('an empty combo is refused by action id', () => {
	refuses(
		'[sg_actions.good]\nemit_linux = "a"\n[sg_actions.bad]\nemit_linux = ""\n',
		'[ERROR] bad: emit_linux is empty',
		'empty'
	);
});

test('a combo holding a shell metacharacter is refused', () => {
	for (const character of ['"', "'", '`', '$', '\\', ';', '|', '&', '<', '>']) {
		const combo = `ctrl+a${character}x`;
		refuses(
			`[sg_actions.bad]\nemit_linux = ${JSON.stringify(combo)}\n`,
			`[ERROR] bad: emit_linux "${combo}" contains a shell metacharacter.`,
			character
		);
	}
});

test('a catalogue without any combo never yields an empty table', () => {
	for (const catalogue of ['', '[sg_actions.a]\nemit_ahk = "x"\n', '[other.a]\nemit_linux = "a"\n'])
		refuses(catalogue, 'refusing to generate an empty table', JSON.stringify(catalogue));
});
