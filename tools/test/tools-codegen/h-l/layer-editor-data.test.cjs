// tools/test/tools-codegen/h-l/layer-editor-data.test.cjs

/**
 * ==============================================================================
 * MODULE: Layer Editor Data Codegen Behaviour Tests
 * DESCRIPTION:
 * A copy of the generator reads a five-key fictional vocabulary, so what the
 * editor page is told (availability per OS, reasons, labels, legends, order,
 * file shape) and every refusal are checked against hand-written expectations.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const test = require('node:test');
const assert = require('node:assert/strict');
const path = require('node:path');
const { SOURCE_REL: PLATFORMS } = require('../../../lib/platform-stages.cjs');
const { makeTree } = require('../helpers/script-tree-native.cjs');

const SCRIPT = `${repoPath('{tools.codegen}')}/layouts/codegen-layer-editor-data-js.cjs`;
const SHARED = repoPath('{ergoptia.shared}');
const OUTPUT = `${repoPath('{editor}')}/_generated/layer_editor/layer_data.js`;

// ============================
// ============================
// ======= 1/ Fixtures ========
// ============================
// ============================

const geometry = (col) => ({ row: 1, col, width: 1 });

/** Every source file of the generator, as editable objects and lines. */
function fixture() {
	return {
		registry: {
			forms: ['iso'],
			keys: {
				KeyA: {
					kind: 'key',
					group: 'alphanumeric',
					ahk_send: null,
					geometry: { iso: geometry(1) }
				},
				Home: { kind: 'key', group: 'navigation', ahk_send: 'Home' },
				MouseLeft: { kind: 'mouse_button', group: 'mouse', ahk_send: null },
				WheelUp: { kind: 'wheel', group: 'wheel' }
			}
		},
		forms: { schema_version: 1, forms: { jis: { base: 'iso', absent: [], keys: {} } } },
		vocabulary: [
			'[_meta]',
			'layers_schema_version = 3',
			'user_file = "mine.toml"',
			'platforms = ["windows", "macos", "linux"]',
			'modifier_order = ["ctrl", "fn"]',
			'[primary_modifier]',
			'windows = "ctrl"',
			'macos = "fn"',
			'linux = "ctrl"',
			'[modifiers.fn]',
			'platforms = ["macos"]',
			'reason_key = "reason.fn"',
			'[source_kinds.wheel]',
			'platforms = ["windows"]',
			'reason_key = "reason.wheel"',
			'[editor]',
			'groups = ["g2", "g1"]',
			'[parameters.repeat_count]',
			'platforms = ["windows", "linux"]',
			'reason_key = "reason.repeat"',
			'min = 2',
			'max = 5',
			'[actions.go_home]',
			'group = "g1"',
			'all = "keystroke:ctrl+Home"',
			'repeatable = true',
			'[actions.shut]',
			'group = "g2"',
			'catalogue = true',
			'sign = "→"',
			'windows = "none"',
			'reason_key = "reason.shut"',
			'[actions.none]',
			'group = "g1"',
			'all = "none"',
			'repeatable = "yes"'
		],
		recommended: ['[_meta]', 'schema_version = 3', '[layers.nav.all]', '"KeyA" = "go_home"'],
		tapHold: ['[tap_hold.hold_picker]', 'layers = ["other", "nav"]'],
		english: {
			'layer_actions.go_home': 'Home',
			'sg_actions.shut': 'Shut',
			'layer_actions.none': 'Nothing',
			'layer_short.go_home': 'home',
			'layer_short.shut': 'shut',
			'layer_short.none': 'none',
			'layer_editor.group.g1': 'One',
			'layer_editor.group.g2': 'Two'
		}
	};
}

/** Writes a fixture into a fresh tree holding the generator. */
function plant(t, data) {
	const tree = makeTree(t, [SCRIPT]);
	const put = (rel, text) => tree.write(`${SHARED}/${rel}`, text);
	put('layouts/data/keycodes/physical_keys.json', JSON.stringify(data.registry));
	put('layouts/data/keycodes/keyboard_forms.json', JSON.stringify(data.forms));
	put('layouts/data/layer_actions.toml', data.vocabulary.join('\n'));
	put('layouts/data/layers.recommended.toml', data.recommended.join('\n'));
	put('tap_hold/data/defaults.toml', data.tapHold.join('\n'));
	// Committed locale files may start with a byte order mark.
	put('core/i18n/data/locales/en.json', `﻿${JSON.stringify(data.english)}`);
	return { tree, gen: require(path.join(tree.root, SCRIPT)) };
}

/** Plants the fixture after one change and returns the loaded generator. */
function broken(t, mutate) {
	const data = fixture();
	mutate(data);
	return plant(t, data).gen;
}

/** Replaces one vocabulary line. */
const line = (data, before, after) => {
	const at = data.vocabulary.indexOf(before);
	assert.ok(at >= 0, before);
	data.vocabulary[at] = after;
};

const ALL = ['windows', 'macos', 'linux'];

// =============================
// =============================
// ======= 2/ Page Data ========
// =============================
// =============================

const EXPECTED = {
	schema_version: 3,
	user_file: 'mine.toml',
	layer: 'nav',
	platforms: ALL,
	platform_names: { windows: 'Windows', macos: 'macOS', linux: 'Linux' },
	modifier_order: ['ctrl', 'fn'],
	primary_modifier: { windows: 'ctrl', macos: 'fn', linux: 'ctrl' },
	modifiers: {
		ctrl: { platforms: ALL, reason_key: null },
		fn: { platforms: ['macos'], reason_key: 'reason.fn' }
	},
	source_kinds: {
		key: { platforms: ALL, reason_key: null },
		mouse_button: { platforms: ALL, reason_key: null },
		wheel: { platforms: ['windows'], reason_key: 'reason.wheel' }
	},
	repeat_count: {
		platforms: ['windows', 'linux'],
		reason_key: 'reason.repeat',
		min: 2,
		max: 5
	},
	groups: [
		{ id: 'g2', label_key: 'layer_editor.group.g2', actions: ['shut'] },
		{ id: 'g1', label_key: 'layer_editor.group.g1', actions: ['go_home', 'none'] }
	],
	actions: {
		go_home: {
			label_key: 'layer_actions.go_home',
			short_key: 'layer_short.go_home',
			platforms: ALL,
			reason_key: null,
			repeatable: true
		},
		shut: {
			label_key: 'sg_actions.shut',
			short_key: 'layer_short.shut',
			sign: '→',
			platforms: ['windows'],
			reason_key: 'reason.shut',
			repeatable: false
		},
		none: {
			label_key: 'layer_actions.none',
			short_key: 'layer_short.none',
			platforms: ALL,
			reason_key: null,
			repeatable: false
		}
	},
	keys: [
		{
			code: 'KeyA',
			kind: 'key',
			group: 'alphanumeric',
			character: true,
			geometry: { iso: geometry(1), jis: geometry(1) }
		},
		{ code: 'Home', kind: 'key', group: 'navigation' },
		{ code: 'MouseLeft', kind: 'mouse_button', group: 'mouse' },
		{ code: 'WheelUp', kind: 'wheel', group: 'wheel' }
	],
	recommended: { all: { KeyA: 'go_home' } }
};

test('the page data states availability, reasons, labels and legends per the sources', (t) => {
	const { gen } = plant(t, fixture());
	// Parsed TOML tables have no prototype: compare what the page will parse.
	const data = JSON.parse(JSON.stringify(gen.buildData()));
	assert.deepEqual(data, EXPECTED);
	assert.deepEqual(Object.keys(data.actions), ['go_home', 'shut', 'none']);
});

const EXPECTED_SOURCE = `// ${repoPath('{editor}')}/_generated/layer_editor/layer_data.js

// ==========================================
// AUTO-GENERATED — do not edit manually
// Source: ${SHARED}/layouts/data/keycodes/physical_keys.json
// Source: ${SHARED}/layouts/data/keycodes/keyboard_forms.json
// Source: ${SHARED}/layouts/data/layer_actions.toml
// Source: ${SHARED}/layouts/data/layers.recommended.toml
// Source: ${SHARED}/tap_hold/data/defaults.toml
// Source: ${PLATFORMS}
// Run: npm run codegen:layer-editor-data:js
// ==========================================

// Keys, actions, groups, OS availability and the recommended layer, as the
// layer editor page reads them. Loaded by a <script> tag before the page scripts.
const LAYER_EDITOR_DATA = {
	"schema_version": 3,
	"user_file": "mine.toml",
	"layer": "nav",
	"platforms": [
		"windows",
		"macos",
		"linux"
	],
	"platform_names": {
		"windows": "Windows",
		"macos": "macOS",
		"linux": "Linux"
	},
	"modifier_order": [
		"ctrl",
		"fn"
	],
	"primary_modifier": {
		"windows": "ctrl",
		"macos": "fn",
		"linux": "ctrl"
	},
	"modifiers": {
		"ctrl": {"platforms":["windows","macos","linux"],"reason_key":null},
		"fn": {"platforms":["macos"],"reason_key":"reason.fn"}
	},
	"source_kinds": {
		"key": {"platforms":["windows","macos","linux"],"reason_key":null},
		"mouse_button": {"platforms":["windows","macos","linux"],"reason_key":null},
		"wheel": {"platforms":["windows"],"reason_key":"reason.wheel"}
	},
	"repeat_count": {
		"platforms": ["windows","linux"],
		"reason_key": "reason.repeat",
		"min": 2,
		"max": 5
	},
	"groups": [
		{"id":"g2","label_key":"layer_editor.group.g2","actions":["shut"]},
		{"id":"g1","label_key":"layer_editor.group.g1","actions":["go_home","none"]}
	],
	"actions": {
		"go_home": ${JSON.stringify(EXPECTED.actions.go_home)},
		"shut": ${JSON.stringify(EXPECTED.actions.shut)},
		"none": ${JSON.stringify(EXPECTED.actions.none)}
	},
	"keys": [
		${EXPECTED.keys.map((key) => JSON.stringify(key)).join(',\n\t\t')}
	],
	"recommended": {
		"all": {"KeyA":"go_home"}
	}
};
`;

test('the generated file is a classic script with one entry per line', (t) => {
	const { gen } = plant(t, fixture());
	assert.equal(gen.buildSource(), EXPECTED_SOURCE);
});

test('an empty collection stays on its own line', (t) => {
	const gen = broken(t, (d) => (d.recommended = ['[layers.nav]']));
	assert.match(gen.buildSource(), /\n\t"recommended": \{\}\n\};\n$/);
});

test('running the generator writes the file, requiring it does not', (t) => {
	const { tree } = plant(t, fixture());
	assert.ok(!tree.exists(OUTPUT));
	const run = tree.run(SCRIPT);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(tree.read(OUTPUT), EXPECTED_SOURCE);
	assert.equal(
		run.stdout,
		'codegen:layer-editor-data:js — generating the layer editor data…\n' +
			`  Written: ${OUTPUT}\n` +
			'codegen:layer-editor-data:js — done.\n'
	);
});

// ===============================
// ===============================
// ======= 3/ Refusals ===========
// ===============================
// ===============================

const REFUSALS = [
	[
		'a probe the loader rejects for another cause',
		(d) => delete d.registry.keys.KeyA,
		/^action "go_home": the probe binding is invalid \(unknown_key: /
	],
	[
		'an unavailability without a reason',
		(d) => line(d, 'reason_key = "reason.shut"', ''),
		/^action "shut": unavailable on macos without a reason_key$/
	],
	[
		'an action no OS can run',
		(d) => line(d, 'windows = "none"', 'freebsd = "none"'),
		/^action "shut": resolves on no OS$/
	],
	[
		'a repeat count no OS has',
		(d) => line(d, 'platforms = ["windows", "linux"]', 'platforms = []'),
		/^repeat_count: resolves on no OS$/
	],
	[
		'two reasons for the missing OSes',
		(d) => {
			line(d, 'all = "keystroke:ctrl+Home"', 'windows = "none"\nreason_key = "reason.other"');
			d.vocabulary.push('[source_kinds.key]', 'platforms = ["windows", "macos"]');
			d.vocabulary.push('reason_key = "reason.key"');
		},
		/^action "go_home": 2 different reasons for the OSes it leaves out$/
	],
	[
		'a missing English label',
		(d) => delete d.english['layer_actions.go_home'],
		/^action "go_home": en\.json has no "layer_actions\.go_home"$/
	],
	[
		'a catalogue label read from the wrong namespace',
		(d) => delete d.english['sg_actions.shut'],
		/^action "shut": en\.json has no "sg_actions\.shut"$/
	],
	[
		'a blank short label',
		(d) => (d.english['layer_short.shut'] = '  '),
		/^action "shut": en\.json has no "layer_short\.shut"$/
	],
	[
		'a label that is not text',
		(d) => (d.english['layer_editor.group.g1'] = 4),
		/^group "g1": en\.json has no "layer_editor\.group\.g1"$/
	],
	[
		'no recommended layer',
		(d) => (d.recommended = ['[_meta]']),
		/layers\.recommended\.toml must define exactly one layer, found 0$/
	],
	[
		'two recommended layers',
		(d) => d.recommended.push('[layers.second.all]'),
		/must define exactly one layer, found 2$/
	],
	[
		'a layer no hold key can enter',
		(d) => (d.tapHold = ['[tap_hold.hold_picker]', 'layers = ["other"]']),
		/^layer "nav" is not one a hold key can enter \(\[tap_hold\.hold_picker\]\.layers\)$/
	],
	['no tap_hold table', (d) => (d.tapHold = []), /^layer "nav" is not one a hold key can enter/],
	[
		'no hold picker',
		(d) => (d.tapHold = ['[tap_hold]']),
		/^layer "nav" is not one a hold key can enter/
	],
	[
		'no editor table',
		(d) => {
			line(d, '[editor]', '[unused]');
		},
		/^\[editor\]\.groups is missing from the layer vocabulary$/
	],
	[
		'an empty group list',
		(d) => line(d, 'groups = ["g2", "g1"]', 'groups = []'),
		/^\[editor\]\.groups is missing from the layer vocabulary$/
	],
	[
		'a group list that is not a list',
		(d) => line(d, 'groups = ["g2", "g1"]', 'groups = "g1"'),
		/^\[editor\]\.groups is missing from the layer vocabulary$/
	],
	[
		'an action in an unlisted group',
		(d) => line(d, 'groups = ["g2", "g1"]', 'groups = ["g1"]'),
		/^\[actions\.shut\]\.group = "g2" is not one of \[editor\]\.groups$/
	],
	[
		'a group with no action',
		(d) => {
			line(d, 'groups = ["g2", "g1"]', 'groups = ["g2", "g1", "g3"]');
			d.english['layer_editor.group.g3'] = 'Three';
		},
		/^\[editor\]\.groups lists "g3" and no action belongs to it$/
	]
];

for (const [title, mutate, message] of REFUSALS)
	test(`the generation fails on ${title}`, (t) => {
		assert.throws(() => broken(t, mutate).buildData(), { message });
	});
