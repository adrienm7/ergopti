// tools/test/tools-codegen/h-l/insertion-policy.test.cjs

/**
 * ==============================================================================
 * MODULE: Insertion Policy Generator Behaviour
 * DESCRIPTION:
 * The drivers decide from this table whether to type, paste or break a line, so
 * a rule a driver would reject at run time must stop the build, identities must
 * be normalised and unique, and each host must receive only what it reads.
 * ==============================================================================
 */

'use strict';

const test = require('node:test');
const assert = require('node:assert/strict');
const generator = require('../../../codegen/hotstrings/codegen-insertion-policy.cjs');
const { makeTree, loadLua } = require('../helpers/script-tree-theme.cjs');

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

const source = () => ({
	schema_version: 1,
	key_delay_ms: 1,
	pre_paste_ms: 30,
	default: {
		line_breaks: 'paste',
		paced: false,
		typed_break: 'shift_enter',
		paste_above: { windows: 0, macos: 'never', linux: 40 }
	},
	hosts: [
		{
			id: 'term_1',
			evidence: ['seen'],
			windows: ['Cmd.EXE', 'say "`hi'],
			macos: ['com.Apple.Terminal'],
			linux: [],
			paced: true,
			typed_break: { windows: 'ctrl_enter', macos: 'alt_enter', linux: 'enter' },
			paste_above: { windows: 'never', macos: 5, linux: 6 }
		},
		{
			id: 'unix_only',
			evidence: ['seen'],
			windows: [],
			macos: ['cmd.exe'],
			linux: ['xterm'],
			line_breaks: 'soft'
		}
	]
});

// =================================
// =================================
// ======= 2/ Selection ============
// =================================
// =================================

test('the drivers get lowercased identities and only the rule fields they read', () => {
	const input = source();
	input.hosts[0].note = 'not for drivers';
	input.default.note = 'not for drivers';
	assert.deepEqual(generator.select(input), {
		key_delay_ms: 1,
		pre_paste_ms: 30,
		default: source().default,
		hosts: [
			{
				id: 'term_1',
				windows: ['cmd.exe', 'say "`hi'],
				macos: ['com.apple.terminal'],
				linux: [],
				paced: true,
				typed_break: source().hosts[0].typed_break,
				paste_above: source().hosts[0].paste_above
			},
			{
				id: 'unix_only',
				windows: [],
				macos: ['cmd.exe'],
				linux: ['xterm'],
				line_breaks: 'soft'
			}
		]
	});
});

test('every line break, chord and threshold value of the grammar is accepted', () => {
	for (const value of ['paste', 'soft', 'enter'])
		assert.doesNotThrow(() => generator.select(edit((d) => (d.default.line_breaks = value))));
	for (const value of ['enter', 'shift_enter', 'alt_enter', 'ctrl_enter'])
		assert.doesNotThrow(() => generator.select(edit((d) => (d.default.typed_break = value))));
});

function edit(mutate) {
	const data = source();
	mutate(data);
	return data;
}

test('a policy a driver would refuse stops the build', () => {
	const cases = [
		[(d) => (d.key_delay_ms = 0), /key_delay_ms must be a positive whole number/],
		[(d) => (d.key_delay_ms = 1.5), /key_delay_ms/],
		[(d) => delete d.pre_paste_ms, /pre_paste_ms must be a positive whole number/],
		[(d) => (d.pre_paste_ms = '30'), /pre_paste_ms/],
		[(d) => delete d.default.paced, /default lacks paced/],
		[(d) => delete d.default.line_breaks, /default lacks line_breaks/],
		[(d) => delete d.default.typed_break, /default lacks typed_break/],
		[(d) => delete d.default.paste_above, /default lacks paste_above/],
		[(d) => (d.default.line_breaks = 'none'), /default: invalid line_breaks "none"/],
		[(d) => (d.default.paced = 'yes'), /default: invalid paced "yes"/],
		[(d) => (d.default.typed_break = 'cmd_enter'), /default: invalid typed_break/],
		[(d) => delete d.hosts[0].typed_break.linux, /term_1: invalid typed_break/],
		[(d) => (d.hosts[0].typed_break.macos = 'x'), /term_1: invalid typed_break/],
		[(d) => delete d.default.paste_above.macos, /default: invalid paste_above/],
		[(d) => (d.default.paste_above.linux = -1), /default: invalid paste_above/],
		[(d) => (d.default.paste_above.windows = 2.5), /invalid paste_above/],
		[(d) => (d.hosts[0].paste_above.linux = 'always'), /term_1: invalid paste_above/],
		[(d) => (d.hosts[1].line_breaks = 'x'), /unix_only: invalid line_breaks/],
		[(d) => (d.hosts[0].id = 'Term'), /missing or duplicate host id Term/],
		[(d) => (d.hosts[0].id = '1t'), /missing or duplicate host id/],
		[(d) => (d.hosts[0].id = 'a-b'), /missing or duplicate host id/],
		[(d) => (d.hosts[1].id = 'term_1'), /missing or duplicate host id term_1/],
		[(d) => delete d.hosts[0].evidence, /term_1 names no evidence/],
		[(d) => (d.hosts[0].evidence = []), /term_1 names no evidence/],
		[(d) => (d.hosts[0].evidence = 'seen'), /term_1 names no evidence/],
		[(d) => delete d.hosts[0].linux, /term_1 lacks linux/],
		[(d) => (d.hosts[0].windows = 'cmd.exe'), /term_1 lacks windows/],
		[(d) => (d.hosts[0].windows = [4]), /term_1: invalid windows identity/],
		[(d) => (d.hosts[0].macos = ['']), /term_1: invalid macos identity/],
		[(d) => (d.hosts[0].macos = ['é']), /invalid macos identity/],
		[(d) => (d.hosts[0].linux = ['a\nb']), /invalid linux identity/],
		[(d) => d.hosts[0].windows.push('CMD.exe'), /CMD\.exe is declared twice on windows/],
		[(d) => d.hosts[1].macos.push('com.apple.TERMINAL'), /TERMINAL is declared twice on macos/]
	];
	for (const [mutate, message] of cases)
		assert.throws(() => generator.select(edit(mutate)), message, String(message));
});

// =================================
// =================================
// ======= 3/ Projections ==========
// =================================
// =================================

test('the Lua module returns the selected policy for every platform', () => {
	const { lua } = generator.render(source());
	const data = loadLua(lua);
	const selected = generator.select(source());
	assert.deepEqual(data, selected);
});

test('the AHK data keeps only Windows names, values and hosts, escaped', () => {
	const { ahk } = generator.render(source());
	const body = ahk.slice(ahk.indexOf('InsertionPolicyShippedData() {'));
	assert.equal(
		body,
		[
			'InsertionPolicyShippedData() {',
			'\treturn Map(',
			'\t\t"key_delay_ms", 1,',
			'\t\t"pre_paste_ms", 30,',
			'\t\t"default", Map(',
			'\t\t\t"paste_above", 0,',
			'\t\t\t"line_breaks", "paste",',
			'\t\t\t"typed_break", "shift_enter",',
			'\t\t\t"paced", false',
			'\t\t),',
			'\t\t"hosts", [',
			'\t\t\tMap(',
			'\t\t\t\t"id", "term_1",',
			'\t\t\t\t"windows", ["cmd.exe", "say `"``hi"],',
			'\t\t\t\t"paste_above", "never",',
			'\t\t\t\t"typed_break", "ctrl_enter",',
			'\t\t\t\t"paced", true',
			'\t\t\t)',
			'\t\t]',
			'\t)',
			'}',
			''
		].join('\n')
	);
});

test('a run writes both outputs, the AHK one with a BOM', (t) => {
	const tree = makeTree(t, { files: { [generator.SOURCE]: source() } });
	generator.main(tree.root);
	const expected = generator.render(source());
	assert.equal(tree.read(generator.LUA_OUTPUT), expected.lua);
	assert.equal(tree.read(generator.AHK_OUTPUT), `\ufeff${expected.ahk}`);
});

test('a refused policy writes nothing', (t) => {
	const tree = makeTree(t, { files: { [generator.SOURCE]: edit((d) => (d.pre_paste_ms = 0)) } });
	assert.throws(() => generator.main(tree.root), /pre_paste_ms/);
	assert.equal(tree.exists(generator.LUA_OUTPUT), false);
});
