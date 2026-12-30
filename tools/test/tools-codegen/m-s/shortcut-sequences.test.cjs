// tools/test/tools-codegen/m-s/shortcut-sequences.test.cjs

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Generator Behaviour
 * DESCRIPTION:
 * The four engines and pages must receive one grammar, and a grammar that
 * would misparse a trigger id or name an impossible chord must be refused. The
 * generator writes on load, so it runs as a copy in a temp tree; its Lua and
 * page outputs are executed, not read as text.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const vm = require('node:vm');
const { SHARED_REL, TREES_REL } = require('../../../lib/paths.cjs');
const { makeTree, loadLua } = require('../helpers/script-tree-theme.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/actions/codegen-shortcut-sequences.cjs`;
const DATA = `${SHARED_REL}/shortcuts/data`;
const GRAMMAR = `${DATA}/shortcut_sequences.json`;
const CHORDS = `${DATA}/actions/modifier_chords.json`;
const ROLES = `${DATA}/actions/slot_roles.json`;
const TAPS = `${SHARED_REL}/tap_hold/data/shared_file.toml`;
const LUA = `${repoPath('{shortcuts}')}/_generated/common/sequences/sequences_data.lua`;
const AHK = `${TREES_REL}/windows/_generated/shortcut_sequences.ahk`;
const JAVA = `${repoPath('{shortcuts}')}/_generated/android/engine/SequenceData.java`;
const JS = `${SHARED_REL}/ui/_generated/shortcut_sequences_data.js`;

// =================================
// =================================
// ======= 1/ Fixtures =============
// =================================
// =================================

const grammar = () => ({
	separator: '-',
	kinds: { double: 'double', taps: 'tap{n}', sequence: 'seq', release: 'release' },
	leader_token: 'leader',
	cancel_key: 'escape',
	release_keys: ['left ctrl', 'leftShift'],
	key_signs: { period: '.', quote: '"`' },
	max_steps: 2,
	no_action: 'none',
	no_modifier_reason: 'un_available',
	editor: { text_max: 1, apps_max: 1 },
	unknown_continuation: ['pass', 'report'],
	scope_modes: ['all'],
	os_reserved: { windows: ['meta_l', 'ctrl_shift_period'], linux: ['meta_quote'] }
});

const roles = () => ({
	modifier_order: ['ctrl', 'meta', 'shift'],
	roles: {
		ctrl: { windows: 'ctrl', macos: 'cmd', linux: 'ctrl' },
		meta: { windows: 'win', macos: null, linux: 'super' },
		shift: { windows: 'shift', macos: 'shift', linux: 'shift' }
	},
	extra_keys: { windows: [{ id: 'sc029' }, { id: 'l' }], linux: [{ id: 'sc029' }] }
});

const chords = () => ({ keys: [{ id: 'l' }, { id: 'period' }, { id: 'quote' }] });

function project(t, { g = grammar(), r = roles(), c = chords(), toml } = {}) {
	return makeTree(t, {
		copy: [
			SCRIPT,
			`${repoPath('{tools.lib}')}/paths.cjs`,
			`${repoPath('{tools.lib}')}/repo-paths.cjs`,
			'manifest/paths.json'
		],
		files: {
			[GRAMMAR]: g,
			[CHORDS]: c,
			[ROLES]: r,
			[TAPS]: toml ?? '[tap_dance]\nmax_tap_count = 4\n'
		}
	});
}

function generate(t, fixtures) {
	const tree = project(t, fixtures);
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	return tree;
}

/** The page script's data, as a page would see it. */
function pageData(tree) {
	const window = {};
	vm.runInNewContext(tree.read(JS), { window });
	assert.ok(Object.isFrozen(window.SHORTCUT_SEQUENCES_DATA));
	return JSON.parse(JSON.stringify(window.SHORTCUT_SEQUENCES_DATA));
}

// =================================
// =================================
// ======= 2/ Projections ==========
// =================================
// =================================

test('the page receives the whole model with derived kinds, keys and role names', (t) => {
	const data = pageData(generate(t));
	const g = grammar();
	assert.deepEqual(data, {
		separator: '-',
		tap_kinds: ['double', 'tap3', 'tap4'],
		tap_kind_prefix: 'tap',
		max_taps: 4,
		sequence_kind: 'seq',
		release_kind: 'release',
		release_keys: g.release_keys,
		leader_token: 'leader',
		cancel_key: 'escape',
		max_steps: 2,
		no_action: 'none',
		no_modifier_reason: 'un_available',
		editor: g.editor,
		unknown_continuation: ['pass', 'report'],
		scope_modes: ['all'],
		// Chord keys first, then each driver's extra keys, each id once.
		keys: ['l', 'period', 'quote', 'sc029'],
		key_signs: g.key_signs,
		role_keys: {
			windows: { ctrl: 'ctrl', meta: 'win', shift: 'shift' },
			macos: { ctrl: 'cmd', shift: 'shift' },
			linux: { ctrl: 'ctrl', meta: 'super', shift: 'shift' }
		},
		os_reserved: { windows: g.os_reserved.windows, macos: [], linux: ['meta_quote'] }
	});
});

test('two taps as the maximum yield only the double kind', (t) => {
	const data = pageData(generate(t, { toml: '[tap_dance]\nmax_tap_count = 2\n' }));
	assert.deepEqual(data.tap_kinds, ['double']);
	assert.equal(data.max_taps, 2);
});

test('the Lua table holds the same grammar as the page', (t) => {
	const tree = generate(t);
	const lua = loadLua(tree.read(LUA));
	const expected = pageData(tree);
	delete expected.role_keys;
	expected.os_reserved.macos = [];
	assert.deepEqual(lua, expected);
	assert.ok(
		tree.read(LUA).startsWith('--- common/shortcuts/engine/sequences/sequences_data.lua\n')
	);
});

test('the AHK table holds escaped values and ordered maps, with a BOM', (t) => {
	const text = generate(t).read(AHK);
	assert.ok(text.startsWith('\ufeff; _generated/shortcut_sequences.ahk\n'));
	const lines = text.split('\n');
	for (const line of [
		'\t\tSeparator: "-",',
		'\t\tTapKinds: ["double", "tap3", "tap4"],',
		'\t\tMaxTaps: 4,',
		'\t\tReleaseKeys: ["left ctrl", "leftShift"],',
		'\t\tMaxSteps: 2,',
		'\t\tEditorTextMax: 1,',
		'\t\tEditorAppsMax: 1,',
		'\t\tKeys: ["l", "period", "quote", "sc029"],',
		'\t\tKeySigns: Map("period", ".", "quote", "`"``"),',
		'\t\tOsReserved: Map("windows", ["meta_l", "ctrl_shift_period"], "macos", [], "linux", ["meta_quote"])'
	])
		assert.ok(lines.includes(line), line);
});

test('the Java class of the phone holds the same grammar as the page', (t) => {
	const tree = generate(t);
	const java = tree.read(JAVA);
	const page = pageData(tree);
	const value = (name) => {
		const found = java.match(new RegExp(`final \\S+ ${name} = ([\\s\\S]*?);\\n`));
		assert.ok(found, name);
		const list = found[1].match(/^Arrays\.asList\(([\s\S]*)\)$/);
		return JSON.parse(list ? `[${list[1]}]` : found[1]);
	};
	assert.equal(value('SEPARATOR'), page.separator);
	assert.deepEqual(value('TAPS'), page.tap_kinds);
	assert.equal(value('MOST_TAPS'), page.max_taps);
	assert.deepEqual(value('RELEASED'), page.release_keys);
	assert.deepEqual(value('KEYS'), ['l', 'period', 'quote', 'sc029']);
	assert.equal(value('MOST_STEPS'), page.max_steps);
});

// =================================
// =================================
// ======= 3/ Refusals =============
// =================================
// =================================

test('a grammar that would misparse or name an impossible chord is refused', (t) => {
	const reserved = (slot, driver = 'windows') => ({
		g: (g) => (g.os_reserved = { [driver]: [slot] })
	});
	const set = (name, value) => ({ g: (g) => (g[name] = value) });
	const cases = [
		[{ toml: '[tap_dance]\nmax_tap_count = 1\n' }, /max_tap_count must be a whole number/],
		[{ toml: '[tap_dance]\nmax_tap_count = 2.5\n' }, /max_tap_count/],
		[{ toml: '[other]\nx = 1\n' }, /max_tap_count/],
		[{ g: (g) => (g.kinds.taps = 'tap') }, /kinds\.taps must be a lower-case word/],
		[{ g: (g) => (g.kinds.taps = 'Tap{n}') }, /kinds\.taps/],
		[{ g: (g) => (g.kinds.taps = 'tap{n}x') }, /kinds\.taps/],
		[{ g: (g) => (g.kinds.taps = '1tap{n}') }, /kinds\.taps/],
		[set('separator', '_'), /separator must be one character/],
		[set('separator', '--'), /separator must be one character/],
		[set('separator', ''), /separator must be one character/],
		[set('separator', 5), /separator must be one character/],
		[{ c: (c) => c.keys.push({ id: 'a-b' }) }, /key id "a-b" carries a separator/],
		[{ c: (c) => c.keys.push({ id: 'a_b' }) }, /key id "a_b" carries a separator/],
		[{ r: (r) => r.extra_keys.linux.push({ id: 'x_y' }) }, /key id "x_y"/],
		[reserved('shift_ctrl_l'), /reserved windows chord "shift_ctrl_l" is misordered/],
		[reserved('ctrl_ctrl_l'), /is misordered/],
		[reserved('hyper_l'), /is misordered/],
		[reserved('meta_l', 'macos'), /"meta_l" uses meta, absent there/],
		[reserved('l'), /"l" is not a neutral slot/],
		[reserved('ctrl_zz', 'linux'), /reserved linux chord "ctrl_zz" is not a neutral slot/],
		[set('max_steps', 1), /max_steps must be/],
		[set('max_steps', 2.5), /max_steps must be/],
		[set('release_keys', ['left-ctrl']), /release key "left-ctrl" is not a physical modifier/],
		[set('release_keys', ['l']), /release key "l" is not a physical modifier/],
		[set('key_signs', { nope: 'x' }), /key_signs names "nope", which is no step key/],
		[set('editor', undefined), /editor\.text_max must be/],
		[set('editor', { text_max: 0, apps_max: 1 }), /editor\.text_max must be/],
		[set('editor', { text_max: 1.5, apps_max: 1 }), /editor\.text_max must be/],
		[set('editor', { text_max: 1, apps_max: 0 }), /editor\.apps_max must be/],
		[set('no_action', 'No action'), /no_action must name an action/],
		[set('no_action', ''), /no_action must name an action/],
		[set('no_modifier_reason', 'x y'), /no_modifier_reason must be a reason code/],
		[set('no_modifier_reason', 'A'), /no_modifier_reason must be a reason code/]
	];
	for (const [edit, message] of cases) {
		const fixtures = { g: grammar(), r: roles(), c: chords(), toml: edit.toml };
		for (const name of ['g', 'r', 'c']) edit[name]?.(fixtures[name]);
		const tree = project(t, fixtures);
		const run = tree.run(SCRIPT);
		assert.notEqual(run.status, 0, String(message));
		assert.match(run.stderr, message);
		for (const output of [LUA, AHK, JS]) assert.equal(tree.exists(output), false);
	}
});
