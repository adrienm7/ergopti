// tools/test/tools-codegen/a-g/action-catalogue-output.test.cjs

/**
 * ==============================================================================
 * MODULE: Action Catalogue Codegen, Generated Catalogues
 * DESCRIPTION:
 * What each driver receives from codegen-action-catalogue.cjs: its filtered
 * actions, the picker order with empty headings dropped, the macOS tap-hold
 * spellings, the Linux slots, the shared Lua data, the availability table, and
 * the exact text in Lua and AutoHotkey. The command line runs in a throwaway
 * tree.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const toml = require('smol-toml');
const {
	generate,
	generateShared,
	NOT_AHK,
	NOT_HS,
	NOT_LINUX,
	hsOnly,
	pcOnly,
	fixture,
	source,
	model,
	heading,
	action,
	CHORDS,
	SHARED_HEADER,
	driverHeader,
	AHK_HEADER,
	spellings,
	mac,
	pc,
	both
} = require('../helpers/action-catalogue-output-fixture.cjs');

// ==========================================
// ==========================================
// ======= 1/ Models ========================
// ==========================================
// ==========================================

test('macOS keeps its rows, the chord block and only the headings with content', () => {
	const hs = model('hs');
	assert.deepEqual(hs.sgItems, [
		heading(1, 'alpha'),
		heading(2, 'filled'),
		action('copy'),
		heading(1, 'mac'),
		heading(2, 'mac_sub'),
		action('mac_only'),
		heading(1, 'pc'),
		heading(2, 'chords'),
		CHORDS,
		action('none')
	]);
	assert.deepEqual(hs.sgOrders, [0, 2, 3, 5, 6, 7, 8, 10, 11, 12]);
	assert.deepEqual(hs.axItems, ['zoom']);
});

test('a driver that does not claim the chord placeholder gets no chord block', () => {
	const ahk = model('ahk');
	assert.deepEqual(ahk.sgItems, [
		heading(1, 'alpha'),
		heading(2, 'filled'),
		action('copy'),
		heading(1, 'pc'),
		action('pc_only'),
		heading(2, 'chords'),
		action('none')
	]);
	assert.deepEqual(ahk.axItems, ['pc_axis', 'zoom']);
});

test('a level-1 heading with nothing before the next one is dropped, level-2 content counts', () => {
	const data = fixture();
	data.sg_order.items = [
		'#void',
		'#next',
		'##sub',
		'copy',
		'mac_only',
		'pc_only',
		'none',
		'_modifier_chords_placeholder'
	];
	assert.deepEqual(model('ahk', data).sgItems.slice(0, 3), [
		heading(1, 'next'),
		heading(2, 'sub'),
		action('copy')
	]);
});

test('the chord block sits one level below the heading above it', () => {
	const data = fixture();
	data.sg_order.items = [
		'#top',
		'_modifier_chords_placeholder',
		'copy',
		'mac_only',
		'pc_only',
		'none'
	];
	assert.equal(model('hs', data).sgItems[1].level, 2);
});

test('action metadata carries only what the row declares for this driver', () => {
	const hs = model('hs').actions;
	assert.deepEqual(hs.copy, {
		family: 'sg',
		labelKey: 'sg_actions.copy',
		parameter: 'key',
		confirm: true,
		requires: ['ai:on']
	});
	assert.deepEqual(hs.none, { family: 'sg', labelKey: 'sg_actions.none' });
	assert.deepEqual(hs.zoom, { family: 'ax', labelKey: 'ax_actions.zoom' });
	assert.equal(model('linux').actions.copy.requires, undefined);
	assert.deepEqual(model('linux').actions.pc_only.requires, ['tool:xdg-open', 'session:x11']);
	assert.equal(hs.pc_only, undefined);
	assert.equal(hs._modifier_chords_placeholder, undefined);
});

test('one id cannot be both a single and an axis action of a driver', () => {
	const data = fixture();
	data.ax_actions.copy = { platform: 'all' };
	data.ax_order.items.push('copy');
	assert.throws(() => model('hs', data), /"copy" is both an sg and an ax action/);
});

test('each driver receives only its own extras', () => {
	// The merge positions are working data, not part of a driver's model.
	assert.ok(!Object.keys(model('hs')).includes('sgOrders'));
	const ahk = model('ahk');
	const hs = model('hs');
	const linux = model('linux');
	assert.deepEqual(
		[ahk.slots, ahk.karabinerAliases, ahk.tapHoldSpellings],
		[undefined, undefined, undefined]
	);
	assert.deepEqual(hs.karabinerAliases, { 'z "q\\': 'copy', a_alias: 'none' });
	assert.equal(hs.slots, undefined);
	assert.deepEqual(linux.slots, { single: ['tap_2', 'tap_3'], axis: ['swipe'] });
	assert.equal(linux.tapHoldSpellings, undefined);
});

test('a PC row naming one macOS equivalent gives that spelling', () => {
	assert.deepEqual(
		spellings({ ...mac('mac_copy'), ...pc('pc_copy', { equivalent_hs: ['mac_copy'] }) }),
		{ mac_copy: 'pc_copy' }
	);
});

test('a macOS row naming one same PC equivalent on both PCs gives that spelling', () => {
	const same = { equivalent_ahk: ['pc_copy'], equivalent_linux: ['pc_copy'] };
	assert.deepEqual(
		spellings({
			...pc('pc_copy'),
			mac_copy: { platform: 'hs', reason_ahk: NOT_AHK, reason_linux: NOT_LINUX, ...same }
		}),
		{ mac_copy: 'pc_copy' }
	);
});

test('ambiguous or partial equivalents give no spelling', () => {
	const rows = {
		...mac('mac_a'),
		...mac('mac_b'),
		// Two macOS equivalents of one PC row: not one to one.
		...pc('pc_two', { equivalent_hs: ['mac_a', 'mac_b'] })
	};
	assert.deepEqual(spellings(rows), {});
	// Two PC ids named by one macOS id.
	assert.deepEqual(
		spellings({
			...mac('mac_a'),
			...pc('pc_a', { equivalent_hs: ['mac_a'] }),
			...pc('pc_b', { equivalent_hs: ['mac_a'] })
		}),
		{}
	);
	// Two macOS ids naming one PC id.
	assert.deepEqual(
		spellings(
			{ ...mac('mac_a'), ...mac('mac_b'), ...pc('pc_a', { equivalent_hs: ['mac_a'] }) },
			{ old_name: 'pc_a' }
		),
		{}
	);
});

test('a macOS row needs both PC equivalents, identical and single', () => {
	const macRow = (extra) => ({ mac_a: hsOnly(extra) });
	const targets = { ...pc('pc_a'), ...pc('pc_b') };
	for (const extra of [
		{ equivalent_ahk: ['pc_a'] },
		{ equivalent_linux: ['pc_a'] },
		{ equivalent_ahk: ['pc_a'], equivalent_linux: ['pc_b'] },
		{ equivalent_ahk: ['pc_a', 'pc_b'], equivalent_linux: ['pc_a'] },
		{ equivalent_ahk: ['pc_a'], equivalent_linux: ['pc_a', 'pc_b'] }
	])
		assert.deepEqual(spellings({ ...targets, ...macRow(extra) }), {}, JSON.stringify(extra));
});

test('a spelling targets only an action both PC drivers claim', () => {
	const linuxOnly = { platform: 'linux', reason_ahk: NOT_AHK, reason_hs: NOT_HS };
	const ahkOnly = { platform: 'ahk', reason_linux: NOT_LINUX, reason_hs: NOT_HS };
	for (const row of [linuxOnly, ahkOnly]) {
		assert.deepEqual(
			spellings({ ...mac('mac_a'), pc_a: { ...row, equivalent_hs: ['mac_a'] } }),
			{}
		);
		assert.deepEqual(spellings({ pc_a: row }, { old_a: 'pc_a' }), {});
	}
});

test('an axis named as an equivalent is no spelling', () => {
	const data = {
		mac_a: hsOnly({ equivalent_ahk: ['zoom'], equivalent_linux: ['zoom'] })
	};
	assert.deepEqual(spellings(data), {});
});

test('an action macOS itself claims is not respelled from its equivalent_hs', () => {
	assert.deepEqual(spellings({ ...both('shared_a'), ...pc('pc_b') }, { old_b: 'pc_b' }), {
		old_b: 'pc_b'
	});
});

// ==========================================
// ==========================================
// ======= 2/ Generated text ================
// ==========================================
// ==========================================

test('the generated paths are the three driver catalogues and the shared data', () => {
	const out = generate(source());
	assert.deepEqual(
		Object.fromEntries(Object.entries(out).map(([key, value]) => [key, value.path])),
		{
			ahk: `${repoPath('{ergoptia.windows}')}/_generated/action_catalogue.ahk`,
			hs: `${repoPath('{ergoptia.macos}')}/_generated/action_catalogue.lua`,
			linux: `${repoPath('{ergoptia.linux}')}/_generated/action_catalogue.lua`
		}
	);
	assert.equal(
		generateShared(source()).path,
		`${repoPath('{ergoptia.shared}')}/shortcuts/engine/actions/catalogue_data.lua`
	);
});

test('the Lua driver catalogues are one call with sorted, escaped extras', () => {
	const out = generate(source());
	const body = (text) => text.slice(text.indexOf('\nreturn ') + 1);
	assert.equal(
		body(out.hs.text),
		'return require("shortcuts.engine.actions.catalogue").for_platform("hs", {\n' +
			'\tkarabiner_aliases = {\n' +
			'\t\t["a_alias"] = "none",\n' +
			'\t\t["z \\"q\\\\"] = "copy",\n' +
			'\t},\n' +
			// An alias of an action both PC drivers claim is also a tap-hold spelling.
			'\ttap_hold_spellings = {\n' +
			'\t\t["a_alias"] = "none",\n' +
			'\t\t["z \\"q\\\\"] = "copy",\n' +
			'\t},\n' +
			'})\n'
	);
	assert.equal(
		body(out.linux.text),
		'return require("shortcuts.engine.actions.catalogue").for_platform("linux", {\n' +
			'\tslots = {\n' +
			'\t\tsingle = { "tap_2", "tap_3" },\n' +
			'\t\taxis = { "swipe" },\n' +
			'\t},\n' +
			'})\n'
	);
	assert.ok(out.hs.text.startsWith(driverHeader('macOS')), out.hs.text);
	assert.ok(out.linux.text.startsWith(driverHeader('Linux')), out.linux.text);
	assert.match(out.hs.text, /^--- _generated\/action_catalogue\.lua\n--- AUTO-GENERATED from /);
	assert.match(out.hs.text, /\n--- MODULE: Action Catalogue \(macOS\)\n/);
	assert.match(out.linux.text, /\n--- MODULE: Action Catalogue \(Linux\)\n/);
	assert.match(out.linux.text, /run `npm run codegen:action-catalogue` to refresh\./);
});

test('tap-hold spellings are emitted sorted by macOS id and empty slots stay a list', () => {
	const data = fixture();
	data.sg_actions.z_mac = hsOnly();
	data.sg_actions.a_mac = hsOnly();
	data.sg_actions.pc_z = pcOnly({ equivalent_hs: ['z_mac'] });
	data.sg_actions.pc_a = pcOnly({ equivalent_hs: ['a_mac'] });
	data.sg_order.items.push('z_mac', 'a_mac', 'pc_z', 'pc_a');
	data.slots = { single: [], axis: [] };
	delete data.karabiner_aliases;
	const out = generate(toml.stringify(data));
	assert.ok(
		out.hs.text.includes(
			'\tkarabiner_aliases = {\n\t},\n\ttap_hold_spellings = {\n' +
				'\t\t["a_mac"] = "pc_a",\n\t\t["z_mac"] = "pc_z",\n\t},\n'
		)
	);
	assert.ok(out.linux.text.includes('single = {},\n\t\taxis = {},'));
});

test('the Windows catalogue is one statement per item and action, with a BOM', () => {
	const text = generate(source()).ahk.text;
	assert.ok(text.startsWith(`${AHK_HEADER}\n`), text);
	assert.ok(text.includes('#Requires AutoHotkey v2.0\n'));
	const lines = text.slice(text.indexOf('GestureActionCatalogueData()')).split('\n');
	assert.deepEqual(lines, [
		'GestureActionCatalogueData() {',
		'\tCatalogue := { Platform: "ahk", SgItems: [], AxItems: [], Actions: Map() }',
		'\tItems := Catalogue.SgItems',
		'\tItems.Push({ Kind: "heading", Level: 1, Key: "sg_actions.sg_order.header.alpha" })',
		'\tItems.Push({ Kind: "heading", Level: 2, Key: "sg_actions.sg_order.header.filled" })',
		'\tItems.Push({ Kind: "action", Id: "copy" })',
		'\tItems.Push({ Kind: "heading", Level: 1, Key: "sg_actions.sg_order.header.pc" })',
		'\tItems.Push({ Kind: "action", Id: "pc_only" })',
		'\tItems.Push({ Kind: "heading", Level: 2, Key: "sg_actions.sg_order.header.chords" })',
		'\tItems.Push({ Kind: "action", Id: "none" })',
		'\tCatalogue.AxItems.Push("pc_axis")',
		'\tCatalogue.AxItems.Push("zoom")',
		'\tActions := Catalogue.Actions',
		'\tActions["copy"] := { Family: "sg", LabelKey: "sg_actions.copy", Parameter: "key", Confirm: true }',
		'\tActions["none"] := { Family: "sg", LabelKey: "sg_actions.none", Parameter: "", Confirm: false }',
		'\tActions["pc_axis"] := { Family: "ax", LabelKey: "ax_actions.pc_axis", Parameter: "", Confirm: false }',
		'\tActions["pc_only"] := { Family: "sg", LabelKey: "sg_actions.pc_only", Parameter: "", Confirm: false }',
		'\tActions["zoom"] := { Family: "ax", LabelKey: "ax_actions.zoom", Parameter: "", Confirm: false }',
		'\treturn Catalogue',
		'}',
		''
	]);
});

test('Windows lists the requirements of an action and the chord block when claimed', () => {
	const data = fixture();
	data.sg_actions.copy.requires_ahk = ['ai:on'];
	data.sg_actions._modifier_chords_placeholder.platform = 'ahk';
	const text = generate(toml.stringify(data)).ahk.text;
	assert.ok(text.includes('Confirm: true, Requires: ["ai:on"] }\n'));
	assert.ok(
		text.includes(
			'\tItems.Push({ Kind: "modifier_chords", Level: 3, GroupKey: "sg_actions.sg_order.header.modifier_chord_group" })\n'
		)
	);
});

test('the shared Lua data holds each item once, in registry order, with its drivers', () => {
	const text = generateShared(source()).text;
	const key = (name) => `"sg_actions.sg_order.header.${name}"`;
	const head = (level, name, platforms) =>
		`\t\t{ kind = "heading", level = ${level}, key = ${key(name)}, platforms = { ${platforms} } },`;
	const act = (id, platforms) =>
		`\t\t{ kind = "action", id = "${id}", platforms = { ${platforms} } },`;
	assert.equal(
		text.slice(text.indexOf('return {')),
		[
			'return {',
			'\tsg_items = {',
			head(1, 'alpha', '"hs", "linux"'),
			head(2, 'filled', '"hs", "linux"'),
			act('copy', '"hs", "linux"'),
			head(1, 'mac', '"hs"'),
			head(2, 'mac_sub', '"hs"'),
			act('mac_only', '"hs"'),
			head(1, 'pc', '"hs", "linux"'),
			act('pc_only', '"linux"'),
			head(2, 'chords', '"hs", "linux"'),
			`\t\t{ kind = "modifier_chords", level = 3, group_key = ${key('modifier_chord_group')}, platforms = { "hs" } },`,
			act('none', '"hs", "linux"'),
			'\t},',
			'\tax_items = {',
			'\t\t{ id = "pc_axis", platforms = { "linux" } },',
			'\t\t{ id = "zoom", platforms = { "hs", "linux" } },',
			'\t},',
			'\tactions = {',
			'\t\t["copy"] = { family = "sg", label_key = "sg_actions.copy", parameter = "key", confirm = true, platforms = { "hs", "linux" }, requires = { hs = { "ai:on" } } },',
			'\t\t["mac_only"] = { family = "sg", label_key = "sg_actions.mac_only", platforms = { "hs" } },',
			'\t\t["none"] = { family = "sg", label_key = "sg_actions.none", platforms = { "hs", "linux" } },',
			'\t\t["pc_axis"] = { family = "ax", label_key = "ax_actions.pc_axis", platforms = { "linux" } },',
			'\t\t["pc_only"] = { family = "sg", label_key = "sg_actions.pc_only", platforms = { "linux" }, requires = { linux = { "tool:xdg-open", "session:x11" } } },',
			'\t\t["zoom"] = { family = "ax", label_key = "ax_actions.zoom", platforms = { "hs", "linux" } },',
			'\t},',
			'}',
			''
		].join('\n')
	);
	assert.ok(text.startsWith(`${SHARED_HEADER}return {\n`), text);
});

test('requirements of several drivers and several tokens are all listed', () => {
	const data = fixture();
	data.sg_actions.copy.requires_linux = ['ai:on', 'session:x11'];
	data.sg_actions.copy.requires_ahk = ['ai:on', 'ai:on'];
	const shared = generateShared(toml.stringify(data)).text;
	assert.ok(
		shared.includes('requires = { hs = { "ai:on" }, linux = { "ai:on", "session:x11" } } },'),
		shared
	);
	assert.ok(generate(toml.stringify(data)).ahk.text.includes('Requires: ["ai:on", "ai:on"] }'));
});

test('an axis no Lua driver claims is left out of the shared data', () => {
	const data = fixture();
	data.ax_actions.pc_axis = {
		platform: 'ahk',
		reason_hs: NOT_HS,
		reason_linux: NOT_LINUX
	};
	assert.ok(!generateShared(toml.stringify(data)).text.includes('pc_axis'));
});
