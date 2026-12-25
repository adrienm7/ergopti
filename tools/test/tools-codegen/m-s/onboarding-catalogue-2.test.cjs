// tools/test/tools-codegen/m-s/onboarding-catalogue-2.test.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue Codegen Behaviour
 * DESCRIPTION:
 * What the first-run wizard data promises: the pages, items, labels and controls
 * each platform gets from a declaration, and the refusal of every declaration
 * that would ship a broken page. A copy of the generator runs on a synthetic
 * project in a temporary folder.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const vm = require('node:vm');
const {
	SHARED,
	fixture,
	writeFixture,
	entry,
	setting
} = require('../helpers/onboarding-fixture.cjs');
const {
	SCRIPT,
	tree,
	build,
	pageOf,
	itemsOf,
	k,
	PLUS,
	controlsOf,
	REFUSALS
} = require('../helpers/onboarding-catalogue-fixture.cjs');

// ======================================
// ======================================
// ======= 1/ Tap-holds =================
// ======================================
// ======================================

test('tap-hold keys are listed by hand with their shipped tap and hold', () => {
	const groups = pageOf(build(), 'windows', 'tap_holds').groups;
	assert.deepEqual(
		groups.map((group) => [group.label, group.items.map((item) => item.tap_hold_key)]),
		[
			[[k('menu.tapholds.left_hand_tap_hold')], ['caps_lock', 'left_alt']],
			[[k('menu.tapholds.right_hand_tap_hold')], ['space']]
		]
	);
	const [caps, alt] = groups[0].items;
	const assignment = (tap, hold) => [
		{ template: 'onboarding.checklist.tap_hold', args: [tap, hold] }
	];
	assert.deepEqual(caps, {
		path: 'tap_holds.keys.caps_lock',
		value: true,
		default: false,
		recommended: true,
		tap_hold_key: 'caps_lock',
		customised_value: 'customised',
		label: [k('key_name.caps_lock')],
		value_label: assignment(
			[k('sg_actions.enter')],
			[k('key_name.ctrl'), PLUS, k('key_name.shift')]
		)
	});
	assert.deepEqual(
		alt.value_label,
		assignment(
			[k('tap_hold.tap.none'), { text: ' / ×2 ' }, k('sg_actions.copy')],
			[k('tap_hold.hold.nav_layer')]
		)
	);
	assert.deepEqual(
		groups[1].items[0].value_label,
		assignment([k('tap_hold.tap.none')], [k('tap_hold.hold.none')])
	);
});

test('macOS tap-holds use the Karabiner slots and labels, skipping an empty one', () => {
	const items = itemsOf(pageOf(build(), 'macos', 'tap_holds').groups);
	assert.deepEqual(
		items.map((item) => item.tap_hold_key),
		['caps_lock', 'space']
	);
	const [caps, space] = items.map((item) => item.value_label[0].args);
	assert.deepEqual(caps, [[k('sg_actions.escape')], [k('tap_hold.hold.nav_layer')]]);
	const mods = [k('key_name.cmd'), PLUS, k('key_name.shift')];
	assert.deepEqual(space, [
		[...mods, { text: ' / ×2 ' }, { text: 'Short' }],
		[{ template: 'sg_actions.sticky_cmd_shift', args: [mods] }]
	]);
});

test('a Boolean control is a checkbox writing true or false', () => {
	const { blur } = controlsOf(build(), 'windows');
	const write = (value) => ({
		value,
		writes: [{ path: 'privacy.blur', value, default: false }]
	});
	assert.deepEqual(blur, {
		id: 'blur',
		kind: 'check',
		label_key: 'control.blur',
		available: true,
		choices: [write(true), write(false)]
	});
});

test('an enum control offers one labelled choice per value, with its examples', () => {
	const catalogue = build();
	const mac = controlsOf(catalogue, 'macos').mode;
	assert.equal(mac.kind, 'choice');
	assert.equal(mac.capability, 'can_blur');
	assert.equal(mac.reason_key, 'reason.linux');
	assert.deepEqual(mac.example_labels, {
		typed_key: 'example.typed',
		shown_key: 'example.shown'
	});
	assert.deepEqual(mac.choices[1], {
		value: 'hard',
		label_key: 'mode.hard',
		writes: [{ path: 'privacy.mode', value: 'hard', default: 'soft' }],
		example: { typed: 'c', shown: 'd' }
	});
	const windows = controlsOf(catalogue, 'windows').mode;
	assert.equal(windows.available, true);
	assert.ok(!('capability' in windows));
	assert.ok(!('reason_key' in windows));
});

test('a control left out of a platform is greyed with its reason and writes nothing', () => {
	const { mode } = controlsOf(build(), 'linux');
	assert.equal(mode.available, false);
	assert.equal(mode.reason_key, 'reason.linux');
	assert.ok(!('capability' in mode));
	for (const choice of mode.choices) assert.ok(!('writes' in choice));
});

test('a language control names each interface language in menu order', () => {
	const { language } = controlsOf(build(), 'linux');
	assert.equal(language.kind, 'language');
	assert.deepEqual(
		language.choices.map((choice) => [choice.value, choice.name, 'label_key' in choice]),
		[
			['fr', 'Français', false],
			['en', 'English', false]
		]
	);
});

test('a control with explicit choices writes each choice set', () => {
	const { pair } = controlsOf(build(), 'windows');
	assert.deepEqual(
		pair.choices.map((choice) => [choice.value, choice.label_key, choice.writes]),
		[
			['on', 'pair.on', [{ path: 'privacy.note_text', value: 'x', default: 'a' }]],
			['off', 'pair.off', [{ path: 'privacy.note_text', value: 'y', default: 'a' }]]
		]
	);
});

for (const [name, mutate, message] of REFUSALS) {
	test(`refuses ${name}`, () => {
		assert.throws(() => build(mutate), { message });
	});
}

// ======================================
// ======================================
// ======= 2/ Emitted files =============
// ======================================
// ======================================

test('running it writes the page script and the host data, then leaves them alone', () => {
	const catalogue = build();
	const page = `${SHARED}/ui/_generated/onboarding_catalogue.js`;
	const host = `${SHARED}/ui/_generated/onboarding_catalogue.json`;
	const first = tree.run(SCRIPT);
	assert.equal(first.status, 0, first.stderr);
	assert.match(first.stdout, /wrote .*onboarding_catalogue\.js\n.*wrote .*catalogue\.json/s);
	const window = {};
	vm.runInNewContext(tree.read(page), { window });
	const plain = JSON.parse(JSON.stringify(catalogue));
	assert.deepEqual(JSON.parse(JSON.stringify(window.ONBOARDING_CATALOGUE)), plain);
	assert.ok(tree.read(host).endsWith('}\n'));
	assert.deepEqual(JSON.parse(tree.read(host)), plain);
	assert.match(tree.read(page), /^\/\/ _shared\/ui\/_generated\/onboarding_catalogue\.js\n/);
	const second = tree.run(SCRIPT);
	assert.equal(second.stdout.match(/^unchanged /gm).length, 2);
});
