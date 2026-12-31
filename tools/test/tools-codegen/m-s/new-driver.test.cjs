// tools/test/tools-codegen/m-s/new-driver.test.cjs

/**
 * ==============================================================================
 * MODULE: New Driver Scaffold Behaviour
 * DESCRIPTION:
 * The scaffold must emit one loadable stub per port spec and a truthful
 * checklist, and refuse bad names, languages, an existing driver and an empty
 * port inventory before it writes anything. The tool runs as a copy inside a
 * temp tree, never against the repository.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { makeTree, runLua } = require('../helpers/script-tree-theme.cjs');

const TOOL = `${repoPath('{tools.codegen}')}/new-driver.js`;
const SRC = `${repoPath('{ergoptia}')}/src`;
const PORTS = `${SRC}/common/core/ports`;
const DOMAIN = `${SRC}/common/core/text/data/domain`;
// Deliberately narrow: exactly the folders the scaffold creates, not every source tree.
const SCAFFOLD = (
	'adapters infra modules platform ui data _generated tests core ' +
	'settings menu tray ai apps clipboard diagnostics gestures hotstrings ' +
	'onboarding keyboard layouts metrics shortcuts tap_hold updater widgets '
)
	.trim()
	.split(' ');

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

function project(t, extra = {}) {
	return makeTree(t, {
		copy: [TOOL],
		files: {
			'package.json': { type: 'module' },
			[`${PORTS}/KeyboardHook.spec.js`]: '',
			[`${PORTS}/Clock.spec.js`]: '',
			[`${PORTS}/README.md`]: '',
			[`${PORTS}/helper.js`]: '',
			[`${DOMAIN}/Zeta.spec.js`]: '',
			[`${DOMAIN}/Alpha.spec.js`]: '',
			[`${DOMAIN}/notes.txt`]: '',
			...extra
		}
	});
}

const drivers = (tree) => fs.readdirSync(path.join(tree.root, SRC)).sort();

// =================================
// =================================
// ======= 2/ Refusals =============
// =================================
// =================================

test('bad arguments are refused with a reason and write nothing', (t) => {
	const tree = project(t);
	const cases = [
		[[], /Usage: .*<driver-name>/],
		[['--lang', 'ahk'], /Usage:/],
		[['Upper'], /"Upper" must be lowercase letters, digits, and hyphens only/],
		[['1driver'], /must be lowercase/],
		[['-driver'], /must be lowercase/],
		[['a_b'], /must be lowercase/],
		[['../escape'], /must be lowercase/],
		[['a/b'], /must be lowercase/],
		[['ok', '--lang', 'python'], /unsupported language "python"\. Supported: lua, ahk/],
		[['ok', '--lang'], /unsupported language "undefined"/]
	];
	for (const [args, message] of cases) {
		const run = tree.run(TOOL, args);
		assert.equal(run.status, 1, args.join(' '));
		assert.match(run.stderr, message, args.join(' '));
		assert.deepEqual(drivers(tree), ['common'], args.join(' '));
	}
});

test('an existing driver directory is never overwritten', (t) => {
	const tree = project(t, { [`${SRC}/mine/adapters/clock.lua`]: 'work in progress' });
	const run = tree.run(TOOL, ['mine']);
	assert.equal(run.status, 1);
	assert.match(run.stderr, /directory already exists: .*mine/);
	assert.equal(tree.read(`${SRC}/mine/adapters/clock.lua`), 'work in progress');
	assert.deepEqual(fs.readdirSync(path.join(tree.root, SRC, 'mine')), ['adapters']);
});

test('an empty or missing port inventory refuses to scaffold', (t) => {
	for (const extra of [{}, { [`${PORTS}/README.md`]: '' }]) {
		const tree = makeTree(t, {
			copy: [TOOL],
			files: { 'package.json': { type: 'module' }, [`${DOMAIN}/A.spec.js`]: '', ...extra }
		});
		const run = tree.run(TOOL, ['mine']);
		assert.equal(run.status, 1);
		assert.match(run.stderr, /no port specs found in .*ports/);
		assert.equal(tree.exists(`${SRC}/mine`), false);
	}
});

// =================================
// =================================
// ======= 3/ Scaffold =============
// =================================
// =================================

test('a Lua scaffold holds the driver tree and one loadable stub per port', (t) => {
	const tree = project(t);
	const run = tree.run(TOOL, ['my-driver2']);
	assert.equal(run.status, 0, run.stderr);
	const target = `${SRC}/my-driver2`;
	assert.deepEqual(
		fs.readdirSync(path.join(tree.root, target)).sort(),
		[...SCAFFOLD, 'README.md'].sort()
	);
	assert.deepEqual(fs.readdirSync(path.join(tree.root, target, 'adapters')).sort(), [
		'README.md',
		'clock.lua',
		'keyboard_hook.lua'
	]);
	const stub = tree.read(`${target}/adapters/keyboard_hook.lua`);
	assert.ok(stub.startsWith(`--- ${target}/adapters/keyboard_hook.lua\n\n`), stub);
	assert.ok(stub.includes(`--- MODULE: KeyboardHook Adapter (my-driver2)\n`));
	assert.ok(stub.includes(`--- See: ${PORTS}/KeyboardHook.spec.js\n`));
	assert.deepEqual(runLua(stub, 'print(type(M), next(M))'), ['table\tnil']);
	assert.match(run.stdout, /Generating driver scaffold: my-driver2 \(lang=lua\)/);
	assert.match(run.stdout, /Ports found: {2}2\n/);
	assert.match(run.stdout, /Domain specs: 2\n/);
	assert.match(run.stdout, /\(2 files /);
	assert.match(run.stdout, /\(2 specs: Alpha, Zeta\)/);
	assert.match(run.stdout, /a main \.lua file/);
});

test('the READMEs list the ports and domains in order with their counts', (t) => {
	const tree = project(t);
	assert.equal(tree.run(TOOL, ['mine']).status, 0);
	const readme = tree.read(`${SRC}/mine/README.md`);
	assert.ok(readme.startsWith('# mine Driver\n'));
	assert.ok(readme.includes('The language target is **lua**.'));
	assert.ok(readme.includes('## Ports to implement (2)\n\n- `Clock`\n- `KeyboardHook`\n'), readme);
	assert.ok(readme.includes('## Domain specs (2)\n\n- `Alpha`\n- `Zeta`\n'), readme);
	const adapters = tree.read(`${SRC}/mine/adapters/README.md`);
	assert.ok(
		adapters.includes(
			'|------|------|------|--------|\n' +
				'| `clock.lua` | `Clock` | `common/core/ports/Clock.spec.js` | ❌ TODO |\n' +
				'| `keyboard_hook.lua` | `KeyboardHook` | `common/core/ports/KeyboardHook.spec.js` | ❌ TODO |\n'
		),
		adapters
	);
});

test('--lang ahk, before or after the name, yields AHK stubs only', (t) => {
	for (const args of [
		['mine', '--lang', 'ahk'],
		['--lang', 'ahk', 'mine']
	]) {
		const tree = project(t);
		const run = tree.run(TOOL, args);
		assert.equal(run.status, 0, run.stderr);
		const dir = `${SRC}/mine/adapters`;
		assert.deepEqual(fs.readdirSync(path.join(tree.root, dir)).sort(), [
			'README.md',
			'clock.ahk',
			'keyboard_hook.ahk'
		]);
		const stub = tree.read(`${dir}/clock.ahk`);
		assert.ok(stub.startsWith(`; ${dir}/clock.ahk\n`), stub);
		// Every non-blank line of an empty AHK stub is a comment.
		assert.deepEqual(
			stub.split('\n').filter((line) => line !== '' && !line.startsWith(';')),
			[]
		);
		assert.match(stub, /; MODULE: Clock Adapter \(mine\)/);
		assert.match(run.stdout, /\(lang=ahk\)/);
		assert.match(run.stdout, /a main \.ahk file/);
		assert.ok(tree.read(`${dir}/README.md`).includes('`clock.ahk`'));
		assert.ok(tree.read(`${SRC}/mine/README.md`).includes('**ahk**'));
	}
});
