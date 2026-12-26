// tools/test/tools-codegen/m-s/onboarding-catalogue-4.test.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue Codegen Row Guards
 * DESCRIPTION:
 * The first-run wizard writes one answer per path and labels every row in every
 * locale: the refusals naming a missing label or a path two rows write, and the
 * fields a page leaves out on a platform that does not ask them.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { build, pageOf, itemsOf } = require('../helpers/onboarding-catalogue-fixture.cjs');
const { pages, feature, control, magic } = require('../helpers/onboarding-catalogue-mutators.cjs');

const refuses = (mutate, message) => assert.throws(() => build(mutate), { message });

const drop = (data, key) => {
	delete data.locales.en[key];
	delete data.locales.fr[key];
};

// ======================================
// ======================================
// ======= 1/ Missing labels ============
// ======================================
// ======================================

const missing = (context, key) => `${context}: locale key ${key} is missing from en.json`;

for (const [key, context] of [
	['label.neutral', 'onboarding page hotstrings'],
	['onboarding.checklist.tap_hold', 'onboarding page tap_holds'],
	['menu.tapholds.left_hand_tap_hold', 'onboarding page tap_holds'],
	['hint.ahk', 'onboarding page shortcuts'],
	['note.linux', 'onboarding page privacy'],
	['control.blur', '[onboarding.pages.privacy.controls] blur'],
	['mode.hard', '[onboarding.pages.privacy.controls] mode choice hard']
]) {
	test(`an unlabelled ${key} is refused, naming where it shows`, () => {
		refuses((d) => drop(d, key), missing(context, key));
	});
}

test('a tap-hold action without a label names its page and key', () => {
	refuses(
		(d) => (d.locales.en['sg_actions.escape'] = ''),
		'onboarding page tap_holds key caps_lock tap: Karabiner action esc_action has no label'
	);
});

test('a control with an empty id is refused', () => {
	refuses((d) => (control(d, 0).id = ''), '[onboarding.pages.privacy.controls] needs an id');
});

test('the trigger character must default to a character', () => {
	refuses((d) => {
		d.manifest.entries.push({ ...feature(d, 'trigger_char'), id: 'blank_char', default: '' });
		magic(d).path = 'hotstrings.blank_char';
	}, 'hotstrings.blank_char must default to a character');
});

// ======================================
// ======================================
// ======= 2/ One row per path ==========
// ======================================
// ======================================

const twice = (driver, path) => `${driver}: ${path} is written by two wizard rows`;

const addSetting = (data, id, path) => {
	const page = pages(data)[id];
	page.settings = { ...page.settings, [path]: 'label.bubbles' };
	page.settings_label_key ||= 'label.settings';
};

for (const [name, page, path, driver] of [
	['a page switch', 'shortcuts', 'shortcuts.enabled', 'windows'],
	['a sub-switch', 'shortcuts', 'shortcuts.sub', 'macos'],
	['a page state', 'tap_holds', 'tap_holds.active', 'macos'],
	['a file switch', 'hotstrings', 'hotstrings.autocorrection.enabled', 'windows'],
	['a section row', 'hotstrings', 'hotstrings.autocorrection.repeats.enabled', 'windows']
]) {
	test(`a setting writing the path of ${name} is refused`, () => {
		refuses((d) => addSetting(d, page, path), twice(driver, path));
	});
}

test('a setting writing the trigger character is refused', () => {
	refuses(
		(d) => {
			feature(d, 'trigger_char').recommended = ';';
			addSetting(d, 'hotstrings', 'hotstrings.trigger_char');
		},
		twice('windows', 'hotstrings.trigger_char')
	);
});

test('a feature standing where the tap-hold answers are written is refused', () => {
	refuses(
		(d) =>
			d.manifest.entries.push({
				path_prefix: 'tap_holds',
				id: 'keys',
				type: 'boolean',
				family: 'setting',
				default: false,
				recommended: true
			}),
		'tap_holds.keys would make a tap-hold key answer read as a configuration path'
	);
});

// ======================================
// ======================================
// ======= 3/ Absent fields =============
// ======================================
// ======================================

test('a trigger character choice left out of a platform leaves its practice step unfed', () => {
	refuses((d) => {
		magic(d).platforms = ['linux'];
		magic(d).options = [{ value: '★', label_key: 'magic.star' }];
	}, '[onboarding.practice] needs the page that chooses the magic key');
});

test('a page omits the hotstrings-off label when it declares none', () => {
	assert.ok(!('hotstrings_off_key' in pageOf(build(), 'windows', 'shortcuts')));
	assert.ok(!('magic_key' in pageOf(build(), 'windows', 'shortcuts')));
});

test('a trigger character choice needs no validation table', () => {
	const catalogue = build((d) => delete magic(d).validation);
	assert.ok('magic_key' in pageOf(catalogue, 'linux', 'hotstrings'));
});

test('a page with a single recommended item still lists it', () => {
	const catalogue = build((d) => {
		const kept = 'shortcuts.behaviour.wrap';
		pages(d).shortcuts.exclude = d.manifest.entries
			.map((entry) => `${entry.path_prefix}.${entry.id}`)
			.filter((path) => path.startsWith('shortcuts.') && path !== kept);
		delete pages(d).shortcuts.sub_switch;
		delete pages(d).shortcuts.settings;
		delete pages(d).shortcuts.settings_label_key;
		delete pages(d).shortcuts.triggers;
	});
	const items = itemsOf(pageOf(catalogue, 'windows', 'shortcuts').groups);
	assert.deepEqual(
		items.map((item) => item.path),
		['shortcuts.behaviour.wrap']
	);
});

test('a file path pattern that also names a section fills it with nothing', () => {
	const catalogue = build((d) => {
		pages(d).hotstrings.file_path.ahk = 'hotstrings.{group}{section}.enabled';
	});
	const groups = pageOf(catalogue, 'windows', 'hotstrings').groups;
	const paths = JSON.stringify(groups);
	assert.ok(paths.includes('"path":"hotstrings.autocorrection.enabled"'), paths);
});
