// tools/test/tools-codegen/m-s/onboarding-catalogue.test.cjs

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
const { expand: repoPath } = require('#paths');
const { fixture, writeFixture, entry, setting } = require('../helpers/onboarding-fixture.cjs');
const {
	tree,
	generator,
	build,
	pageOf,
	itemsOf,
	itemOf,
	k,
	PLUS
} = require('../helpers/onboarding-catalogue-fixture.cjs');

// ======================================
// ======================================
// ======= 1/ Catalogue shape ===========
// ======================================
// ======================================

test('the catalogue carries every driver with its manifest platform and ordered pages', () => {
	const catalogue = build();
	assert.equal(catalogue.schema_version, 1);
	assert.equal(catalogue.value_separator, '➔');
	assert.deepEqual(catalogue.order, ['shortcuts', 'hotstrings', 'tap_holds', 'privacy']);
	assert.deepEqual(
		Object.entries(catalogue.platforms).map(([driver, data]) => [driver, data.manifest_platform]),
		[
			['windows', 'ahk'],
			['macos', 'hs'],
			['linux', 'linux']
		]
	);
	for (const data of Object.values(catalogue.platforms))
		assert.deepEqual(
			data.pages.map((page) => page.id),
			catalogue.order
		);
});

test('a page omits the fields it does not have and keeps the per-platform ones', () => {
	const catalogue = build();
	const windows = pageOf(catalogue, 'windows', 'shortcuts');
	assert.equal(windows.hint_key, 'hint.ahk');
	assert.equal(windows.consent, false);
	assert.deepEqual(windows.master, { path: 'shortcuts.enabled', default: false });
	assert.ok(!('hint_key' in pageOf(catalogue, 'linux', 'shortcuts')));
	assert.ok(!('sub_switch' in windows));
	assert.ok(!('controls' in windows));
	assert.equal(pageOf(catalogue, 'linux', 'privacy').note_key, 'note.linux');
	assert.ok(!('note_key' in windows));
	assert.equal(pageOf(catalogue, 'windows', 'privacy').consent, true);
	assert.equal(pageOf(catalogue, 'windows', 'hotstrings').hotstrings_off_key, 'label.off');
});

// ======================================
// ======================================
// ======= 2/ Recommended items =========
// ======================================
// ======================================

test('a keyboard slot is labelled by its chord with the action apart', () => {
	const catalogue = build();
	assert.deepEqual(
		itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.keyboard.primary_shift_v'),
		{
			path: 'shortcuts.keyboard.primary_shift_v',
			value: 'paste_plain',
			default: 'none',
			recommended: true,
			label: [k('key_name.ctrl'), PLUS, k('key_name.shift'), PLUS, { text: 'V' }],
			value_label: [k('sg_actions.paste_plain')]
		}
	);
	assert.deepEqual(
		itemOf(catalogue, 'macos', 'shortcuts', 'shortcuts.keyboard.primary_shift_v').label,
		[k('key_name.cmd'), PLUS, k('key_name.shift'), PLUS, { text: 'V' }]
	);
});

test('a chord key shows its sign, its name or the trigger character', () => {
	const catalogue = build();
	const label = (id) =>
		itemOf(catalogue, 'linux', 'shortcuts', `shortcuts.keyboard.${id}`).label.at(-1);
	assert.deepEqual(label('primary_period'), { text: '.' });
	assert.deepEqual(label('primary_space'), k('key_name.space'));
	assert.deepEqual(label('primary_star'), { text: '★' });
});

test('a modifier prefix a platform does not have falls back to the feature label', () => {
	const catalogue = build();
	assert.deepEqual(itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.keyboard.meta_k').label, [
		k('key_name.win'),
		PLUS,
		{ text: 'K' }
	]);
	assert.deepEqual(itemOf(catalogue, 'linux', 'shortcuts', 'shortcuts.keyboard.meta_k').label, [
		k('key_name.super'),
		PLUS,
		{ text: 'K' }
	]);
	assert.deepEqual(itemOf(catalogue, 'macos', 'shortcuts', 'shortcuts.keyboard.meta_k').label, [
		k('label.meta_k')
	]);
});

test('a key combination names its two keys, held one first, per platform', () => {
	const catalogue = build();
	const itemPath = 'shortcuts.key_combination_taps.alt_gr_then_left_alt';
	assert.deepEqual(itemOf(catalogue, 'windows', 'shortcuts', itemPath).label, [
		k('key_name.alt_gr'),
		PLUS,
		k('key_name.left_alt')
	]);
	assert.deepEqual(itemOf(catalogue, 'macos', 'shortcuts', itemPath).label.at(-1), {
		key: 'key_name.left_option'
	});
});

test('a built-in shortcut is one enabled switch named by trigger then effect', () => {
	const catalogue = build();
	const item = itemOf(catalogue, 'macos', 'shortcuts', 'shortcuts.keys.cmd_g.enabled');
	assert.deepEqual(item.label, [k('key_name.cmd'), PLUS, { text: 'G' }]);
	assert.deepEqual(item.value_label, [k('label.find')]);
	assert.equal(item.value, true);
	assert.equal(item.default, false);
	assert.equal(
		itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.keys.cmd_g.enabled'),
		undefined
	);
	const toggled = itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.keys.layer_toggle.enabled');
	assert.deepEqual(toggled.label, [k('trigger.layer')]);
	assert.deepEqual(toggled.value_label, [k('label.layer')]);
});

test('the checklist keeps only features that differ from neutral and are not excluded', () => {
	const catalogue = build();
	const paths = itemsOf(pageOf(catalogue, 'windows', 'shortcuts').groups).map((item) => item.path);
	assert.ok(paths.includes('shortcuts.behaviour.wrap'));
	for (const absent of [
		'shortcuts.behaviour.unchanged',
		'shortcuts.behaviour.hidden',
		'shortcuts.behaviour.other',
		'shortcuts.enabled'
	])
		assert.ok(!paths.includes(absent), absent);
	assert.deepEqual(itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.behaviour.wrap').label, [
		k('label.wrap')
	]);
});

test('an exclusion covers a whole subtree but not a sibling sharing its prefix', () => {
	const catalogue = build((data) => {
		data.manifest.onboarding.pages.shortcuts.exclude = ['shortcuts.behaviour.wra'];
		delete data.manifest.onboarding.pages.shortcuts.sub_switch;
	});
	assert.ok(itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.behaviour.wrap'));
	const without = build((data) => {
		data.manifest.onboarding.pages.shortcuts.exclude = ['shortcuts.behaviour'];
		delete data.manifest.onboarding.pages.shortcuts.sub_switch;
	});
	assert.equal(itemOf(without, 'windows', 'shortcuts', 'shortcuts.behaviour.wrap'), undefined);
});

test('a declared label replaces the derived one', () => {
	const catalogue = build((data) => {
		data.manifest.onboarding.pages.shortcuts.labels = {
			'shortcuts.behaviour.wrap': 'label.off'
		};
	});
	assert.deepEqual(itemOf(catalogue, 'linux', 'shortcuts', 'shortcuts.behaviour.wrap').label, [
		k('label.off')
	]);
});

test('the page settings form a labelled group after the checklist', () => {
	const groups = pageOf(build(), 'windows', 'shortcuts').groups;
	assert.deepEqual(groups.at(-1), {
		label: [k('label.settings')],
		select_all: true,
		items: [
			{
				path: 'shortcuts.bubbles',
				value: true,
				default: false,
				recommended: true,
				label: [k('label.bubbles')]
			}
		]
	});
});

test('a setting of another platform leaves no settings group', () => {
	const catalogue = build((data) => {
		data.manifest.entries.find((e) => e.id === 'bubbles').platforms = ['hs'];
	});
	const labelled = pageOf(catalogue, 'windows', 'shortcuts').groups.filter((g) => g.label);
	assert.deepEqual(labelled, []);
});

test('a sub-switch governs the items of its sections only on its platform', () => {
	const page = pageOf(build(), 'macos', 'shortcuts');
	assert.deepEqual(page.sub_switch, {
		path: 'shortcuts.sub',
		default: false,
		independent: false,
		items: ['shortcuts.behaviour.wrap']
	});
	const independent = pageOf(
		build((data) => {
			data.manifest.onboarding.pages.shortcuts.sub_switch.hs.independent = true;
		}),
		'macos',
		'shortcuts'
	);
	assert.equal(independent.sub_switch.independent, true);
});

test('a state reads the switch in force on a platform without a category switch', () => {
	const catalogue = build();
	assert.deepEqual(pageOf(catalogue, 'macos', 'tap_holds').state, {
		path: 'tap_holds.active',
		default: false
	});
	assert.ok(!('state' in pageOf(catalogue, 'linux', 'tap_holds')));
});

test('features inherit the platforms of the nearest declaring section', () => {
	const catalogue = build((data) => {
		data.manifest.sections.shortcuts.keyboard = { platforms: ['ahk', 'linux'] };
		data.manifest.sections.shortcuts.behaviour.platforms = ['ahk', 'hs'];
	});
	const slot = 'shortcuts.keyboard.primary_period';
	assert.ok(itemOf(catalogue, 'linux', 'shortcuts', slot));
	assert.ok(!itemOf(catalogue, 'macos', 'shortcuts', slot));
	const wrap = 'shortcuts.behaviour.wrap';
	assert.ok(itemOf(catalogue, 'macos', 'shortcuts', wrap));
	assert.ok(!itemOf(catalogue, 'linux', 'shortcuts', wrap));
});

test('per-platform values replace the single default and recommendation', () => {
	const catalogue = build((data) => {
		const wrap = data.manifest.entries.find((e) => e.id === 'primary_period');
		delete wrap.recommended;
		wrap.recommended_per_platform = { ahk: 'paste_plain', hs: 'zoom', linux: 'none' };
	});
	const itemPath = 'shortcuts.keyboard.primary_period';
	assert.equal(itemOf(catalogue, 'windows', 'shortcuts', itemPath).value, 'paste_plain');
	assert.equal(itemOf(catalogue, 'macos', 'shortcuts', itemPath).value, 'zoom');
	assert.equal(itemOf(catalogue, 'linux', 'shortcuts', itemPath), undefined);
});

test('headers written as [[features.x.y]] are read as features of that section', () => {
	const data = fixture();
	writeFixture(tree, data);
	const rel = `${repoPath('{ergoptia.catalog}')}/settings/manifest.toml`;
	const text = tree
		.read(rel)
		.replace(/\[\[entries\]\]\npath_prefix = "([^"]+)"/g, '[[features.$1]]');
	assert.match(text, /\[\[features\.shortcuts\.behaviour\]\]/);
	tree.write(rel, text.replace(/\n/g, '\r\n'));
	const catalogue = generator.buildCatalogue();
	assert.ok(itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.behaviour.wrap'));
});

test('a slot id containing a modifier word elsewhere than first spells no chord', () => {
	const catalogue = build((data) => {
		data.manifest.entries.push(
			entry('shortcuts.keyboard.my_primary_v', 'action', 'none', 'zoom', {
				description_key: 'label.wrap'
			})
		);
	});
	const item = itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.keyboard.my_primary_v');
	assert.deepEqual(item.label, [k('label.wrap')]);
});

test('a page naming a scope asks its own question about that scope', () => {
	const catalogue = build((data) => {
		data.manifest.entries.push(setting('privacy.extra', 'boolean', false, true));
		data.manifest.onboarding.order.push('privacy_extra');
		data.manifest.onboarding.pages.privacy_extra = {
			scope: 'privacy',
			title_key: 'page.privacy.title',
			question_key: 'page.privacy.question',
			description_key: 'page.privacy.description',
			checklist: 'none',
			master: { ahk: 'privacy.extra', hs: 'privacy.extra', linux: 'privacy.extra' }
		};
	});
	const page = pageOf(catalogue, 'windows', 'privacy_extra');
	assert.deepEqual(page.master, { path: 'privacy.extra', default: false });
	assert.deepEqual(page.groups, []);
});

test('the category switch is asked by the question, never listed as an item', () => {
	const catalogue = build((data) => {
		data.manifest.entries.find((e) => e.path_prefix === 'shortcuts' && e.id === 'enabled').family =
			'feature';
	});
	assert.equal(itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.enabled'), undefined);
});

test('a dynamic default answers for a path with its depth and suffix', () => {
	const catalogue = build((data) => {
		data.manifest.onboarding.pages.shortcuts.master.ahk = 'shortcuts.custom.mine.enabled';
	});
	assert.deepEqual(pageOf(catalogue, 'windows', 'shortcuts').master, {
		path: 'shortcuts.custom.mine.enabled',
		default: false
	});
});

for (const [name, dynamicPath] of [
	['too deep', 'shortcuts.custom.a.b.enabled'],
	['with an empty part', 'shortcuts.custom..enabled'],
	['with another suffix', 'shortcuts.custom.mine.active']
]) {
	test(`a dynamic path ${name} is no manifest path`, () => {
		assert.throws(
			() =>
				build((data) => {
					data.manifest.onboarding.pages.shortcuts.master.ahk = dynamicPath;
				}),
			{ message: `${dynamicPath} is not a manifest path` }
		);
	});
}

test('a section keeps its own recommendation wherever its platform persists it', () => {
	const catalogue = build((data) => {
		data.manifest.onboarding.pages.hotstrings.section_path.hs = 'hotstrings.mac.{stem}.{section}';
		data.manifest.scopes.hotstrings.dynamic_defaults = [
			{ prefix: 'hotstrings.mac', depth: 2, default: false, recommended: false }
		];
		delete data.manifest.onboarding.practice.path.hs;
		data.manifest.onboarding.practice.path.hs = 'hotstrings.mac.autocorrection.names';
	});
	const names = itemOf(catalogue, 'macos', 'hotstrings', 'hotstrings.mac.autocorrection.names');
	assert.equal(names.recommended, true);
	const arrows = itemOf(catalogue, 'macos', 'hotstrings', 'hotstrings.mac.french_rolls.arrows');
	assert.equal(arrows.recommended, false);
});

// ======================================
// ======================================
// ======= 3/ Hotstrings ================
// ======================================
// ======================================

test('hotstrings are grouped by language, then file, then section', () => {
	const catalogue = build();
	const groups = pageOf(catalogue, 'windows', 'hotstrings').groups;
	const [ticks, neutral, french] = groups;
	assert.deepEqual(ticks, {
		select_all: false,
		items: [
			{
				path: 'hotstrings.languages',
				value: ['en'],
				default: [],
				recommended: true,
				member: 'en',
				members: ['fr', 'en'],
				label: [k('label.english')]
			}
		]
	});
	assert.deepEqual(neutral.label, [k('label.neutral')]);
	assert.equal(neutral.select_all, true);
	assert.deepEqual(french.label, [{ text: 'FR Français' }]);
	assert.deepEqual(
		neutral.groups.map((group) => group.path),
		['hotstrings.autocorrection.enabled', 'hotstrings.ergopti_sfb.enabled']
	);
	assert.deepEqual(
		french.groups.map((group) => group.path),
		['hotstrings.frenchrolls.enabled']
	);
	const file = neutral.groups[0];
	assert.equal(file.value, true);
	assert.equal(file.default, false);
	assert.deepEqual(file.label, [{ text_ref: 'hotstrings/autocorrection.toml' }]);
	assert.deepEqual(
		file.items.map((item) => [item.path, item.recommended]),
		[
			['hotstrings.autocorrection.names.enabled', true],
			['hotstrings.autocorrection.errors.enabled', false],
			['hotstrings.autocorrection.repeats.enabled', true]
		]
	);
	assert.deepEqual(file.items[1].label, [{ text: 'Errors' }]);
	// The bound section is described by the extension file that carries its rules.
	assert.deepEqual(file.items[2].label, [{ text: 'Repeats' }]);
	assert.deepEqual(catalogue.texts['hotstrings/autocorrection.toml#names'], {
		en: 'Names en',
		fr: 'Names fr'
	});
});

test('the magic key choice keeps only the options and validation of its platform', () => {
	const catalogue = build();
	const windows = pageOf(catalogue, 'windows', 'hotstrings').magic_key;
	assert.deepEqual(windows, {
		path: 'hotstrings.trigger_char',
		default: '★',
		recommended: '★',
		label_key: 'magic.label',
		hint_key: 'magic.hint',
		custom_label_key: 'magic.custom',
		max_characters: 1,
		options: [{ value: '★', label_key: 'magic.star' }]
	});
	const linux = pageOf(catalogue, 'linux', 'hotstrings').magic_key;
	assert.equal(linux.validation, 'one_character');
	assert.deepEqual(
		linux.options.map((option) => option.value),
		['★', ';']
	);
});

test('the practice exercise takes its output from the hotstring file', () => {
	const catalogue = build();
	for (const data of Object.values(catalogue.platforms))
		assert.deepEqual(data.practice, {
			page: 'hotstrings',
			path: 'hotstrings.autocorrection.names.enabled',
			trigger: 'js★',
			marker: '★',
			output: 'JavaScript'
		});
});
