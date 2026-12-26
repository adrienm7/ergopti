// tools/test/tools-codegen/t-z/touchpad-registry.test.cjs

/**
 * ==============================================================================
 * MODULE: Touchpad Registry Generator Behaviour
 * DESCRIPTION:
 * The contract decides what Ergopti writes to the Windows registry and what a
 * restore puts back, so every malformed value must be refused and the derived
 * KeyParams and write order must be exact.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { appPath, APP_REL, TREES_REL } = require('../../../lib/paths.cjs');
const generator = require('../../../codegen/actions/codegen-touchpad-registry.cjs');
const { REPO, makeTree } = require('../helpers/script-tree-theme.cjs');

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

const data = () => ({
	key: 'HKEY_CURRENT_USER\\Software\\Touch"`Pad',
	custom_value: 65535,
	custom_tap_value: 7,
	key_params_modifiers: 11,
	families: [
		{ id: 'three', enable: 'ThreeEnable', factory_default: 1 },
		{ id: 'four', enable: 'FourEnable', factory_default: 0 }
	],
	slots: [
		{
			id: 'tap3',
			family: 'three',
			custom_tap: 'ThreeTap',
			function_key: 1,
			key_params: 'ThreeParams',
			action: 'ThreeAction'
		},
		{
			id: 'up4',
			family: 'four',
			enable: 'FourUp',
			function_key: 24,
			key_params: 'FourParams',
			action: 'FourAction'
		}
	]
});

const F1 = 0x70 * 65536 + 11;
const F24 = 0x87 * 65536 + 11;

// =================================
// =================================
// ======= 2/ Contract =============
// =================================
// =================================

test('the contract lists every write in order with derived KeyParams', () => {
	const contract = generator.buildContract(data());
	assert.deepEqual(contract.familyEnables, ['ThreeEnable', 'FourEnable']);
	assert.deepEqual(contract.values, [
		{ name: 'ThreeEnable', value: 65535 },
		{ name: 'FourEnable', value: 65535 },
		{ name: 'ThreeTap', value: 7 },
		{ name: 'ThreeParams', value: F1 },
		{ name: 'ThreeAction', value: 65535 },
		{ name: 'FourUp', value: 65535 },
		{ name: 'FourParams', value: F24 },
		{ name: 'FourAction', value: 65535 }
	]);
	assert.deepEqual(contract.factoryDefaults, [
		{ name: 'ThreeEnable', value: 1 },
		{ name: 'FourEnable', value: 0 }
	]);
	assert.deepEqual(contract.slots[0], {
		id: 'tap3',
		familyEnable: 'ThreeEnable',
		functionKey: 1,
		keyParamsName: 'ThreeParams',
		keyParams: F1,
		action: 'ThreeAction',
		customTap: 'ThreeTap'
	});
	assert.equal(contract.slots[1].enable, 'FourUp');
	assert.equal(contract.slots[1].familyEnable, 'FourEnable');
});

test('the widest DWORD values are accepted', () => {
	const edge = data();
	edge.custom_value = 0xffffffff;
	edge.custom_tap_value = 0;
	edge.families[0].factory_default = 0xfffffffe;
	assert.equal(generator.buildContract(edge).customValue, 0xffffffff);
});

test('every malformed declaration is refused', () => {
	const cases = [
		['key outside HKCU', (d) => (d.key = 'HKEY_LOCAL_MACHINE\\x'), /key must live under/],
		['key not text', (d) => delete d.key, /key must live under/],
		['custom_value', (d) => (d.custom_value = -1), /custom_value must be a REG_DWORD, got -1/],
		['custom_tap_value', (d) => (d.custom_tap_value = 0x100000000), /custom_tap_value must be/],
		['modifiers', (d) => (d.key_params_modifiers = 1.5), /key_params_modifiers must be/],
		['modifiers text', (d) => (d.key_params_modifiers = '11'), /got "11"/],
		['key params overflow', (d) => (d.key_params_modifiers = 0x80000000), /key params must be/],
		['no family', (d) => ((d.families = []), (d.slots = [])), /at least one gesture family/],
		['families absent', (d) => (delete d.families, delete d.slots), /at least one gesture family/],
		['family id', (d) => delete d.families[0].id, /family id undefined is missing/],
		['family twice', (d) => (d.families[1].id = 'three'), /family id "three" is missing or dup/],
		['enable name', (d) => (d.families[0].enable = 'a b'), /family three must be a registry/],
		['enable number', (d) => (d.families[0].enable = 3), /family three must be a registry/],
		['enable suffix', (d) => (d.families[0].enable = 'ab1'), /registry value name, got "ab1"/],
		['enable twice', (d) => (d.families[1].enable = 'ThreeEnable'), /ThreeEnable is written twice/],
		['factory', (d) => delete d.families[0].factory_default, /three factory_default must be/],
		['factory custom', (d) => (d.families[0].factory_default = 65535), /cannot be the custom/],
		['no slot', (d) => (d.slots = []), /at least one gesture slot/],
		['slots absent', (d) => delete d.slots, /at least one gesture slot/],
		['slot id', (d) => delete d.slots[0].id, /id is missing or duplicated/],
		['slot twice', (d) => (d.slots[1].id = 'tap3'), /slot tap3: id is missing or duplicated/],
		['family ref', (d) => (d.slots[0].family = 'two'), /unknown family two/],
		['tap and swipe', (d) => (d.slots[0].enable = 'X'), /exactly one of custom_tap/],
		['neither', (d) => delete d.slots[0].custom_tap, /exactly one of custom_tap/],
		['F0', (d) => (d.slots[0].function_key = 0), /function_key must be 1\.\.24/],
		['F25', (d) => (d.slots[0].function_key = 25), /function_key must be 1\.\.24/],
		['F1.5', (d) => (d.slots[0].function_key = 1.5), /function_key must be/],
		['F text', (d) => (d.slots[0].function_key = '1'), /function_key must be/],
		['params name', (d) => (d.slots[0].key_params = ''), /tap3 key_params must be a registry/],
		['action twice', (d) => (d.slots[1].action = 'ThreeAction'), /ThreeAction is written twice/],
		['swipe name', (d) => (d.slots[1].enable = 'ThreeEnable'), /up4 enable: value ThreeEnable/],
		['tap name', (d) => (d.slots[0].custom_tap = '1'), /tap3 custom_tap must be a registry/]
	];
	for (const [label, mutate, message] of cases) {
		const bad = data();
		mutate(bad);
		assert.throws(() => generator.buildContract(bad), message, label);
	}
});

// =================================
// =================================
// ======= 3/ Emitted AHK ==========
// =================================
// =================================

test('the AHK data holds escaped strings, both slot kinds and factory values', () => {
	const [output] = generator.renderOutputs(data());
	const text = output.content;
	assert.equal(output.path, appPath('windows', '_generated', 'touchpad_registry.ahk'));
	assert.ok(text.startsWith('\ufeff; _generated/touchpad_registry.ahk\n'), text.slice(0, 40));
	const body = text.slice(text.indexOf('TouchpadRegistryData() {'));
	assert.equal(
		body,
		[
			'TouchpadRegistryData() {',
			'\treturn Map(',
			'\t\t"key", "HKEY_CURRENT_USER\\Software\\Touch`"``Pad",',
			'\t\t"custom_value", 65535,',
			'\t\t"custom_tap_value", 7,',
			'\t\t"family_enables", ["ThreeEnable", "FourEnable"],',
			'\t\t"slot_ids", ["tap3", "up4"],',
			'\t\t"slots", Map(',
			`\t\t\t"tap3", Map("family_enable", "ThreeEnable", "function_key", 1, "key_params_name", "ThreeParams", "key_params", ${F1}, "action", "ThreeAction", "custom_tap", "ThreeTap"),`,
			`\t\t\t"up4", Map("family_enable", "FourEnable", "function_key", 24, "key_params_name", "FourParams", "key_params", ${F24}, "action", "FourAction", "enable", "FourUp")`,
			'\t\t),',
			'\t\t"values", [',
			...generator
				.buildContract(data())
				.values.map(
					(v, i, all) =>
						`\t\t\tMap("name", "${v.name}", "value", ${v.value})${i < all.length - 1 ? ',' : ''}`
				),
			'\t\t],',
			'\t\t"factory_defaults", Map("ThreeEnable", 1, "FourEnable", 0))',
			'}',
			''
		].join('\n')
	);
});

// =================================
// =================================
// ======= 4/ Command line =========
// =================================
// =================================

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-touchpad-registry.cjs`;
const relative = (file) => path.relative(REPO, file).split(path.sep).join('/');

function project(t, toml) {
	return makeTree(t, {
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files: { [relative(generator.SOURCE)]: toml }
	});
}

const TOML = `key = 'HKEY_CURRENT_USER\\Software\\P'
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

const OUTPUT = `${TREES_REL}/windows/_generated/touchpad_registry.ahk`;

test('the command turns the TOML into the generated file and counts its values', (t) => {
	assert.ok(TREES_REL.startsWith(APP_REL));
	const tree = project(t, TOML.replaceAll('\n', '\r\n'));
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	const text = tree.read(OUTPUT);
	assert.ok(text.includes(`"key_params", ${0x71 * 65536 + 11},`), text);
	assert.equal(text.includes('\r'), false);
	assert.match(run.stdout, /wrote .*windows\/_generated\/touchpad_registry\.ahk\n/);
	assert.match(run.stdout, /\[OK\] touchpad registry generated: 4 value\(s\)\./);
});

test('the command exits 1 with the reason and writes nothing on a bad source', (t) => {
	const tree = project(t, TOML.replace('function_key = 2', 'function_key = 99'));
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 1);
	assert.match(run.stderr, /\[ERROR\] slot tap3: function_key must be 1\.\.24/);
	assert.equal(tree.exists(OUTPUT), false);
});
