// tools/test/tools-codegen/t-z/touchpad-registry-command.test.cjs

/**
 * ==============================================================================
 * MODULE: Touchpad Registry Command Details
 * DESCRIPTION:
 * The command runs over an existing output folder, names the file from the
 * repository root, writes LF only and names the slot whose value is wrong.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { REPO_ROOT, expand: repoPath } = require('#paths');
const { load } = require('../helpers/memory-sandbox.cjs');
const { makeTree } = require('../helpers/script-tree-theme.cjs');
const { appPath } = require('../../../lib/paths.cjs');

const SCRIPT = 'actions/codegen-touchpad-registry.cjs';
const OUTPUT = appPath('windows', '_generated', 'touchpad_registry.ahk');
const { exports: generator } = load(SCRIPT);
const relative = (file) => file.split(path.sep).join('/');

const DATA = {
	key: 'HKEY_CURRENT_USER\\Software\\P',
	custom_value: 65535,
	custom_tap_value: 7,
	key_params_modifiers: 11,
	families: [{ id: 'three', enable: 'ThreeEnable', factory_default: 1 }],
	slots: [
		{
			id: 'tap3',
			family: 'three',
			custom_tap: 'ThreeTap',
			function_key: 2,
			key_params: 'ThreeParams',
			action: 'ThreeAction'
		}
	]
};

const TOML = `key = "HKEY_CURRENT_USER\\\\a\\r\\nb"
custom_value = 65535
custom_tap_value = 7
key_params_modifiers = 11
[[families]]
id = "three"
enable = "ThreeEnable"
factory_default = 1
[[slots]]
id = "tap3"
family = "three"
custom_tap = "ThreeTap"
function_key = 2
key_params = "ThreeParams"
action = "ThreeAction"
`;

test('a second run succeeds, names the file from the root and writes LF only', (t) => {
	const script = relative(path.join(repoPath('{tools.codegen}'), SCRIPT));
	const tree = makeTree(t, {
		copy: [
			script,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files: { [relative(path.relative(REPO_ROOT, generator.SOURCE))]: TOML }
	});
	const output = relative(path.relative(REPO_ROOT, OUTPUT));
	for (const pass of [1, 2]) {
		const run = tree.run(script);
		assert.equal(run.status, 0, `${pass}: ${run.stderr}`);
		assert.equal(run.stdout.split('\n')[0], `  wrote ${output}`);
	}
	assert.ok(tree.read(output).includes('"key", "HKEY_CURRENT_USER\\a\nb",'));
	assert.equal(tree.read(output).includes('\r'), false);
});

test('a wrong action names its slot', () => {
	const bad = structuredClone(DATA);
	bad.slots[0].action = 'a b';
	assert.throws(() => generator.buildContract(bad), {
		message: 'slot tap3 action must be a registry value name, got "a b"'
	});
});
