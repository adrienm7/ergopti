// tools/test/tools-codegen/m-s/personal-files.test.cjs

/**
 * ==============================================================================
 * MODULE: Personal-File Descriptor Codegen Behaviour
 * DESCRIPTION:
 * The generator owns how every driver names a personal hotstrings file. These
 * tests refuse each invalid policy, then execute the generated Lua with a policy
 * different from the committed one, and read the AutoHotkey spellings.
 * ==============================================================================
 */

'use strict';

const { test } = require('node:test');
const assert = require('node:assert/strict');
const { sandbox, runLua } = require('../helpers/script-tree-lua.cjs');
const codegen = require('../../../codegen/hotstrings/codegen-personal-file-descriptors.cjs');

const POLICY = Object.freeze({
	version: 1,
	namespace: 'my-own_2:',
	component_separator: ':',
	extension: '.toml',
	additional_default_enabled: true,
	additional_priority_tier: 'package',
	additional_default_delay_seconds: 0,
	additional_scan_max_depth: 4,
	damaged_lines_told_max: 7,
	damaged_lines_log: 'Lines {1} "`; left $& out.',
	readable_texts_kept: 3,
	value_pattern: '^[\\x22;`]$&',
	backup_infix: '.save-',
	label_separator: ' "`;› '
});

const hex = (text) => Buffer.from(text).toString('hex');

// ===================================
// ===================================
// ======= 1/ Policy validation ======
// ===================================
// ===================================

test('each rule of the identity policy is enforced', () => {
	const table = {
		version: [2, '1', undefined],
		namespace: ['personal', 'Personal:', '1a:', 'a b:', ':', 'a::', 'x-a:y'],
		component_separator: ['/', '::'],
		extension: ['.yaml', 'toml'],
		additional_default_enabled: [false, 1],
		additional_priority_tier: ['user'],
		additional_default_delay_seconds: [1, '0'],
		additional_scan_max_depth: [0, -1, 1.5, '3', 2 ** 53],
		damaged_lines_told_max: [0, -1, 1.5, '3', 2 ** 53, undefined],
		damaged_lines_log: [undefined, 3, 'no place', '{1} 100 %', 'a\n{1}'],
		readable_texts_kept: [0, -1, 1.5, '3', 2 ** 53, undefined],
		value_pattern: [undefined, 3, '', 'a', '^', '^a\nb'],
		backup_infix: ['backup-', '.backup', '.Backup-', '.-', 'x.backup-', '.backup-x', '.ba9-'],
		label_separator: [undefined, 3, 'a\nb', '\0', '\x1f', '\x7f', '\ud800']
	};
	for (const [field, values] of Object.entries(table))
		for (const value of values)
			assert.throws(
				() => codegen.render({ ...POLICY, [field]: value }),
				/Invalid personal-file descriptor policy/,
				`${field}=${JSON.stringify(value)}`
			);
	for (const nothing of [null, undefined, 0])
		assert.throws(() => codegen.render(nothing), /Invalid personal-file descriptor policy/);
	assert.throws(() => codegen.render({ ...POLICY, extra: 1 }), /Unknown personal-file/);
	assert.doesNotThrow(() => codegen.render({ ...POLICY, additional_scan_max_depth: 1 }));
});

// ===================================
// ===================================
// ======= 2/ Generated Lua ==========
// ===================================
// ===================================

test('the generated Lua gives every file one reversible identity', (t) => {
	const { lua } = codegen.render(POLICY);
	const probe = `
local id = "my-own_2:${hex('Dir é')}:${hex('My.File.TOML')}"
local d = M.describe({ "Dir é", "My.File.TOML" })
print(d.id == id, d.label, table.concat(d.components, "|"))
d.components[1] = "changed"
print(M.describe({ "Dir é", "My.File.TOML" }).components[1])
print(table.concat(M.components(id), "|"))
print(M.is_descriptor(M.copy(M.describe({ "a.toml" }))))
for _, bad in ipairs({ {}, { "" }, { "." }, { "..", "a.toml" }, { "a/b.toml" }, { "a\\0.toml" }, { "a.yaml" },
	{ 1 }, { "a.toml", nil, "b.toml" }, { x = "a.toml" }, { "a.toml", [1.5] = "b.toml" }, { "\\255.toml" }, "a.toml" }) do
	io.write(tostring(pcall(M.describe, bad)), " ")
end
print()
local a = "my-own_2:"
for _, bad in ipairs({ 1, "personal:${hex('a.toml')}", a, a .. ":${hex('a.toml')}", a .. "${hex('a.toml')}:",
	a .. "61::${hex('a.toml')}", a .. "${hex('a.toml')}0", a .. "${hex('a.toml').toUpperCase()}", a .. "zz",
	a .. "2e2e:${hex('a.toml')}", a .. "ff2e746f6d6c", a .. "${hex('a.yaml')}" }) do
	io.write(tostring(M.components(bad)), " ")
end
print()
local good = M.describe({ "a.toml" })
local function with(key, value)
	local copy = { id = good.id, components = good.components, label = good.label }
	copy[key] = value
	return M.is_descriptor(copy)
end
print(with("label", "a"), with("label", "b"), with("id", a), with("extra", 1), with("components", { "b.toml" }),
	with("components", nil), with("label", nil), M.is_descriptor("x"),
	M.is_descriptor({ id = good.id, components = good.components, other = "a" }))
print(pcall(M.copy, { id = a, components = { "a.toml" }, label = "a" }) == false)
print(M.additional_default_enabled, M.additional_priority_tier, M.additional_default_delay_seconds,
	M.additional_scan_max_depth, M.damaged_lines_told_max, M.damaged_lines_log)
`;
	const out = runLua(t, lua, probe).trimEnd().split('\n');
	assert.deepEqual(out, [
		'true\tDir é "`;› My.File\tDir é|My.File.TOML',
		'Dir é',
		'Dir é|My.File.TOML',
		'true',
		'false '.repeat(13),
		'nil '.repeat(12),
		'true\tfalse\tfalse\tfalse\tfalse\tfalse\tfalse\tfalse\tfalse',
		'true',
		'true\tpackage\t0\t4\t7\tLines %s "`; left $& out.'
	]);
});

test('writer backups are recognised, ordinary names are not', (t) => {
	const table = [
		['notes.save-20260101.toml', true],
		['dir/NOTES.SAVE-2026-01-01.TOML', true],
		['a.save-x.save-12.toml', true],
		['notes.toml', false],
		['.save-12.toml', false],
		['notes.save-.toml', false],
		['notes.save-12a.toml', false],
		['notes.save-a12.toml', false],
		['notes.save-12.save-x.toml', false],
		['notes.save-12.yaml', false],
		['notes.backup-12.toml', false],
		['.toml', false],
		['d.save-1.toml/x', false]
	];
	const probe =
		table.map(([name]) => `print(M.is_backup(${JSON.stringify(name)}))`).join('\n') +
		'\nprint(M.is_backup(nil), M.is_backup(12))';
	const out = runLua(t, codegen.render(POLICY).lua, probe).trimEnd().split('\n');
	assert.deepEqual(out, [...table.map(([, expected]) => String(expected)), 'false\tfalse']);
});

test('only an exact personal preference path inherits the default activation', (t) => {
	const id = `my-own_2:${hex('a.toml')}`;
	const table = [
		[`hotstrings.groups."${id}"`, 'true'],
		[`hotstrings.modules."${id}".section`, 'true'],
		[`other.groups."${id}"`, 'nil'],
		[`hotstrings.other."${id}"`, 'nil'],
		[`hotstrings.groups."${id}".section`, 'nil'],
		[`hotstrings.modules."${id}"`, 'nil'],
		[`hotstrings.modules."${id}".""`, 'nil'],
		['hotstrings.groups.common', 'nil'],
		['hotstrings.modules.common.section', 'nil'],
		['hotstrings..groups', 'nil']
	];
	const probe = table
		.map(([p]) => `print(tostring(M.preference_default(${JSON.stringify(p)})))`)
		.join('\n');
	const out = runLua(t, codegen.render(POLICY).lua, probe).trimEnd().split('\n');
	assert.deepEqual(
		out,
		table.map(([, expected]) => expected)
	);
});

// ===================================
// ===================================
// ======= 3/ Generated AHK ==========
// ===================================
// ===================================

test('AHK receives the policy with its own literal escapes and no token left over', () => {
	const { lua, ahk } = codegen.render(POLICY);
	for (const line of [
		'PersonalFileDefaultEnabled() => true',
		'PersonalFilePriorityTier() => "package"',
		'PersonalFileDefaultDelay() => 0',
		'PersonalFileScanMaxDepth() => 4',
		'PersonalFileDamagedLinesTold() => 7',
		'PersonalFileDamagedLinesLog() => "Lines {1} `"```; left $& out."',
		'PersonalFileReadableTextsKept() => 3',
		'PersonalFileValuePattern() => "^[\\x22`;``]$&"',
		'\tExtension := ".toml", Infix := ".save-"',
		'\tIdentity := "my-own_2:", Label := ""',
		'\t\tIdentity .= (Position > 1 ? ":" : "") . Hex',
		'\t\tLabel .= (Position > 1 ? " `"```;› " : "") . Part',
		'\tNamespace := "my-own_2:"'
	])
		assert.ok(ahk.split('\n').includes(line), line);
	assert.doesNotMatch(ahk + lua, /@[A-Z_]+@/);
});

test('main writes both modules of the chosen root, the AHK one with a BOM', (t) => {
	const box = sandbox(t, [], { [codegen.SOURCE]: JSON.stringify(POLICY) });
	codegen.main(box.root);
	const { lua, ahk } = codegen.render(POLICY);
	assert.equal(box.read(codegen.LUA_OUTPUT), lua);
	assert.equal(box.read(codegen.AHK_OUTPUT), '\uFEFF' + ahk);
});

test('running the file refuses an invalid policy before writing', (t) => {
	const script = 'hotstrings/codegen-personal-file-descriptors.cjs';
	const good = sandbox(t, [script], { [codegen.SOURCE]: JSON.stringify(POLICY) });
	assert.equal(good.run(script).status, 0);
	assert.ok(good.exists(codegen.LUA_OUTPUT) && good.exists(codegen.AHK_OUTPUT));
	const bad = sandbox(t, [script], {
		[codegen.SOURCE]: JSON.stringify({ ...POLICY, version: 9 })
	});
	assert.notEqual(bad.run(script).status, 0);
	assert.equal(bad.exists(codegen.LUA_OUTPUT), false);
});
