// tools/test/tools-codegen/m-s/new-driver-golden.test.cjs

/**
 * ==============================================================================
 * MODULE: New Driver Scaffold Text
 * DESCRIPTION:
 * The scaffold is read by whoever writes the new driver, so every generated
 * line is compared with a reviewed copy: the stubs in both languages, the two
 * READMEs and the progress report.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { makeTree } = require('../helpers/script-tree-theme.cjs');

const TOOL = `${repoPath('{tools.codegen}')}/new-driver.js`;
const DRIVER = `${repoPath('{ergoptia}')}/src/mine`;
const SHARED = `${repoPath('{ergoptia}')}/src/_shared/core`;

function scaffold(t, args) {
	const tree = makeTree(t, {
		copy: [TOOL],
		files: {
			'package.json': { type: 'module' },
			[`${SHARED}/ports/KeyboardHook.spec.js`]: '',
			[`${SHARED}/ports/Clock.spec.js`]: '',
			[`${SHARED}/text/data/domain/Alpha.spec.js`]: ''
		}
	});
	const run = tree.run(TOOL, args);
	assert.equal(run.status, 0, run.stderr);
	return { tree, run };
}

// The reviewed copies write <src> where the tool writes the source folder.
const expected = (name) =>
	fs
		.readFileSync(path.join(__dirname, '../helpers', `new-driver-${name}.txt`), 'utf8')
		.split('<src>')
		.join(`${repoPath('{ergoptia}')}/src`);

test('a Lua scaffold writes the reviewed stub, READMEs and report', (t) => {
	const { tree, run } = scaffold(t, ['mine']);
	assert.equal(tree.read(`${DRIVER}/adapters/keyboard_hook.lua`), expected('lua-stub'));
	assert.equal(tree.read(`${DRIVER}/README.md`), expected('readme'));
	assert.equal(tree.read(`${DRIVER}/adapters/README.md`), expected('adapters-readme'));
	assert.equal(run.stdout.split(tree.root).join('<root>'), expected('report'));
});

test('an AHK scaffold writes the reviewed stub', (t) => {
	const { tree } = scaffold(t, ['mine', '--lang', 'ahk']);
	assert.equal(tree.read(`${DRIVER}/adapters/keyboard_hook.ahk`), expected('ahk-stub'));
});

test('each refusal prints its whole message and nothing after it', (t) => {
	const tree = makeTree(t, { copy: [TOOL], files: { 'package.json': { type: 'module' } } });
	const stderr = (args) => tree.run(TOOL, args).stderr.split(tree.root).join('<root>');
	assert.equal(stderr([]), 'Usage: node scripts/new-driver.js <driver-name> [--lang lua|ahk]\n');
	assert.equal(
		stderr(['mine']),
		`Error: no port specs found in <root>/${SHARED}/ports\n` +
			'Refusing to scaffold a driver with zero adapters — fix the spec path first.\n'
	);
	tree.write(`${DRIVER}/README.md`, '');
	assert.equal(
		stderr(['mine']),
		`Error: directory already exists: <root>/${DRIVER}\n` +
			'Remove it first or choose a different driver name.\n'
	);
});
