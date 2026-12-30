// tools/test/tools-codegen/m-s/onboarding-catalogue-3.test.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue Codegen Sources And Labels
 * DESCRIPTION:
 * How the first-run wizard generator reads its sources (locales, sections,
 * dynamic defaults), spells the chord of each shortcut slot, and names the
 * page, path or row in every refusal.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const {
	SHARED,
	fixture,
	writeFixture,
	entry,
	setting
} = require('../helpers/onboarding-fixture.cjs');
const {
	tree,
	generator,
	build,
	itemsOf,
	itemOf,
	pageOf,
	k,
	PLUS
} = require('../helpers/onboarding-catalogue-fixture.cjs');
const { pages, feature, control, magic } = require('../helpers/onboarding-catalogue-mutators.cjs');

const LOCALES = `${SHARED}/core/i18n/data/locales`;

const addKey = (data, key, text = key) => {
	data.locales.en[key] = `E:${text}`;
	data.locales.fr[key] = `F:${text}`;
};

const refuses = (mutate, message) => assert.throws(() => build(mutate), { message });

// ======================================
// ======================================
// ======= 1/ Sources ===================
// ======================================
// ======================================

test('only the locale files are read, with or without a byte order mark', () => {
	const data = fixture();
	writeFixture(tree, data);
	tree.write(`${LOCALES}/README.txt`, 'not a locale');
	tree.write(`${LOCALES}/fr.json`, `\uFEFF${JSON.stringify(data.locales.fr)}`);
	assert.deepEqual(generator.buildCatalogue().order, data.manifest.onboarding.order);
});

test('a feature without platforms takes those of its one-segment section', () => {
	refuses(
		(d) => (d.manifest.sections.privacy = { platforms: ['ahk'] }),
		'privacy.metrics is not declared for hs'
	);
});

test('a sub-key of a feature is never read as a dynamic default', () => {
	const catalogue = build((d) => {
		d.manifest.scopes.shortcuts.dynamic_defaults.push({
			prefix: 'shortcuts.keys',
			depth: 2,
			suffix: 'enabled',
			default: 'closed',
			recommended: 'open'
		});
	});
	const item = itemOf(catalogue, 'macos', 'shortcuts', 'shortcuts.keys.cmd_g.enabled');
	assert.deepEqual([item.default, item.value], [false, true]);
});

test('an empty translation passes the label over to the next candidate key', () => {
	const catalogue = build((d) => {
		d.locales.en['label.wrap'] = '';
		addKey(d, 'shortcuts.behaviour.wrap');
		d.manifest.onboarding.pages.shortcuts.exclude = ['shortcuts.behaviour.hidden'];
	});
	const item = itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.behaviour.wrap');
	assert.deepEqual(item.label, [k('shortcuts.behaviour.wrap')]);
});

test('a description key that folds to nothing never labels a feature', () => {
	const catalogue = build((d) => {
		feature(d, 'wrap').description_key = 'menu._';
		addKey(d, '');
		addKey(d, 'shortcuts.behaviour.wrap');
	});
	const item = itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.behaviour.wrap');
	assert.deepEqual(item.label, [k('shortcuts.behaviour.wrap')]);
});

test('a feature without a description key is labeled by its path', () => {
	const catalogue = build((d) => {
		delete feature(d, 'wrap').description_key;
		addKey(d, 'shortcuts.behaviour.wrap');
	});
	const item = itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.behaviour.wrap');
	assert.deepEqual(item.label, [k('shortcuts.behaviour.wrap')]);
});

// ======================================
// ======================================
// ======= 2/ Chord labels ==============
// ======================================
// ======================================

const SLOTS = {
	ahk: ['alt_v', 'primary_comma'],
	hs: ['secondary_shift_v', 'alt_v', 'ctrl_v'],
	linux: ['meta_shift_v', 'alt_shift_v', 'alt_v']
};

function withSlots(data) {
	const platformsOf = {};
	for (const [platform, slots] of Object.entries(SLOTS))
		for (const slot of slots) (platformsOf[slot] ||= []).push(platform);
	for (const [slot, platforms] of Object.entries(platformsOf))
		data.manifest.entries.push(
			entry(`shortcuts.keyboard.${slot}`, 'action', 'none', 'zoom', { platforms })
		);
}

test('each platform spells the modifiers of a slot prefix in its own order', () => {
	const catalogue = build(withSlots);
	const chord = (driver, slot) =>
		itemOf(catalogue, driver, 'shortcuts', `shortcuts.keyboard.${slot}`)
			.label.filter((segment) => !segment.text || segment.text !== ' + ')
			.map((segment) => segment.key || segment.text);
	const names = (...ids) => ids.map((id) => `key_name.${id}`);
	assert.deepEqual(chord('windows', 'alt_v'), [...names('alt'), 'V']);
	assert.deepEqual(chord('windows', 'primary_comma'), [...names('ctrl'), ',']);
	assert.deepEqual(chord('macos', 'secondary_shift_v'), [...names('ctrl', 'shift'), 'V']);
	assert.deepEqual(chord('macos', 'alt_v'), [...names('option'), 'V']);
	assert.deepEqual(chord('macos', 'ctrl_v'), [...names('ctrl'), 'V']);
	assert.deepEqual(chord('linux', 'meta_shift_v'), [...names('super', 'shift'), 'V']);
	assert.deepEqual(chord('linux', 'alt_shift_v'), [...names('alt', 'shift'), 'V']);
	assert.deepEqual(chord('linux', 'alt_v'), [...names('alt'), 'V']);
});

test('a slot that names a prefix and no key spells no chord', () => {
	const catalogue = build((d) => {
		d.manifest.entries.push(entry('shortcuts.keyboard.primary_', 'action', 'none', 'zoom'));
		addKey(d, 'shortcuts.keyboard.primary_');
	});
	const item = itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.keyboard.primary_');
	assert.deepEqual(item.label, [k('shortcuts.keyboard.primary_')]);
});

test('a key combination with an empty half is refused', () => {
	refuses(
		(d) =>
			d.manifest.entries.push(
				entry('shortcuts.key_combination_taps.left_alt_then_', 'action', 'none', 'zoom')
			),
		'onboarding page shortcuts item shortcuts.key_combination_taps.left_alt_then_: ' +
			'left_alt_then_ names no pair of tap-hold keys'
	);
});

// ======================================
// ======================================
// ======= 3/ Named refusals ============
// ======================================
// ======================================

const missing = (context, key) => `${context}: locale key ${key} is missing from en.json`;

const drop = (data, key) => {
	delete data.locales.en[key];
	delete data.locales.fr[key];
};

for (const [name, mutate, message] of [
	[
		'a page not listed in the order',
		(d) => (pages(d).extra = { scope: 'privacy' }),
		'[onboarding.pages.extra] is not in [onboarding] order'
	],
	[
		'an unlabeled hotstrings-off key',
		(d) => drop(d, 'label.off'),
		missing('onboarding page hotstrings', 'label.off')
	],
	[
		'an unlabeled page title',
		(d) => drop(d, 'page.privacy.title'),
		missing('onboarding page privacy', 'page.privacy.title')
	],
	[
		'an unlabeled settings header',
		(d) => drop(d, 'label.settings'),
		missing('onboarding page shortcuts settings', 'label.settings')
	],
	[
		'an unlabeled setting',
		(d) => drop(d, 'label.bubbles'),
		missing('onboarding page shortcuts setting shortcuts.bubbles', 'label.bubbles')
	],
	[
		'an unlabeled label override',
		(d) => (pages(d).shortcuts.labels = { 'shortcuts.behaviour.wrap': 'label.ghost' }),
		missing('onboarding page shortcuts label for shortcuts.behaviour.wrap', 'label.ghost')
	],
	[
		'an unlabeled trigger',
		(d) => drop(d, 'trigger.layer'),
		missing(
			'onboarding page shortcuts trigger for shortcuts.keys.layer_toggle.enabled',
			'trigger.layer'
		)
	],
	[
		'an unlabeled platform reason',
		(d) => {
			control(d, 1).platforms = ['ahk', 'hs'];
			control(d, 1).reason_key = 'reason.ghost';
		},
		missing('[onboarding.pages.privacy.controls] mode', 'reason.ghost')
	],
	[
		'a magic key option that is not a table',
		(d) => (magic(d).options = ['★']),
		'hotstrings.trigger_char option must be a table'
	],
	...['note_key', 'file_path', 'section_path', 'sub_switch', 'state'].map((field) => [
		`a ${field} naming an unknown platform`,
		(d) => (pages(d).privacy[field] = { beos: 'x' }),
		`[onboarding.pages.privacy] ${field} names unknown platform beos`
	]),
	[
		'a setting path that only shares the scope prefix',
		(d) => {
			d.manifest.entries.push(setting('shortcutsfoo.flag', 'boolean', false, true));
			pages(d).shortcuts.settings['shortcutsfoo.flag'] = 'label.bubbles';
		},
		'onboarding page shortcuts setting shortcutsfoo.flag belongs to another scope'
	],
	[
		'a sub-switch section that only shares the item prefix',
		(d) => {
			d.manifest.sections.shortcuts.key = {};
			pages(d).shortcuts.sub_switch.hs.sections = ['shortcuts.key'];
		},
		'onboarding page shortcuts: shortcuts.key has no checklist item on hs'
	]
]) {
	test(`refuses ${name}, naming it`, () => refuses(mutate, message));
}

test('a label showing the value separator is refused with the row that shows it', () => {
	assert.throws(
		() => build((d) => (d.locales.en['menu.tapholds.left_hand_tap_hold'] = 'Left ➔ hand')),
		{ message: /^windows\/tap_holds menu\.tapholds\.left_hand_tap_hold shows "➔": Left ➔ hand$/ }
	);
	assert.throws(() => build((d) => (d.locales.en['label.wrap'] = 'Wrap ➔')), {
		message: /^windows\/shortcuts\.behaviour\.wrap label\.wrap shows "➔": Wrap ➔$/
	});
	assert.throws(() => build((d) => (d.locales.en['ax_actions.zoom'] = 'Zoom ➔')), {
		message: /^windows\/shortcuts\.[a-z_.]+ ax_actions\.zoom shows "➔": Zoom ➔$/
	});
});

// ======================================
// ======================================
// ======= 4/ Source edge cases =========
// ======================================
// ======================================

const pathsOf = (catalogue, driver, id) =>
	itemsOf(pageOf(catalogue, driver, id).groups).map((item) => item.path);

test('a macOS key with only one of its two slots set is still a tap-hold preset', () => {
	const rows = (slots) =>
		pathsOf(
			build((d) => {
				d.karabiner.push({ id: 'none', short_label: 'Nothing' });
				d.defaults.hs_tap_hold.left_alt = slots;
			}),
			'macos',
			'tap_holds'
		);
	const listed = (slots) => rows(slots).some((id) => id.includes('left_alt'));
	assert.ok(listed({ tap: 'none', hold: 'nav_hold' }));
	assert.ok(listed({ tap: 'esc_action', hold: 'none' }));
	assert.ok(!listed({ tap: 'none', hold: 'none' }));
});

test('the files of each language pack are listed on the hotstrings page', () => {
	const paths = pathsOf(build(), 'windows', 'hotstrings');
	assert.ok(paths.includes('hotstrings.frenchrolls.arrows.enabled'), paths.join(', '));
});

test('a dynamic feature without a description key is labeled by its section', () => {
	const catalogue = build((d) => {
		d.manifest.entries.push(entry('shortcuts.behaviour.dynamic.today', 'boolean', false, true));
		addKey(d, 'dynamichotstrings.today');
	});
	const item = itemOf(catalogue, 'windows', 'shortcuts', 'shortcuts.behaviour.dynamic.today');
	assert.deepEqual(item.label, [k('dynamichotstrings.today')]);
});

test('an empty translation of a data description is refused', () => {
	refuses(
		(d) => (d.hotstrings.autocorrection._meta.description.fr = ''),
		'hotstrings/autocorrection.toml: description has no fr translation'
	);
});

test('a sub-switch governs the items of nested groups too', () => {
	const catalogue = build((d) => {
		d.manifest.entries.push(setting('hotstrings.sub', 'boolean', false, true));
		d.manifest.sections.hotstrings.autocorrection = {};
		pages(d).hotstrings.sub_switch = {
			hs: { path: 'hotstrings.sub', sections: ['hotstrings.autocorrection'] }
		};
	});
	const { items } = pageOf(catalogue, 'macos', 'hotstrings').sub_switch;
	assert.ok(items.includes('hotstrings.autocorrection.names.enabled'), items.join(', '));
});

test('an empty translation does not count as a label for a Karabiner action', () => {
	assert.throws(() => build((d) => (d.locales.en['sg_actions.escape'] = '')), {
		message: /Karabiner action esc_action has no label$/
	});
});

test('a null coming from a data file is refused where the catalogue carries it', () => {
	assert.throws(() => build((d) => (d.localeNames.locales.fr.name = null)), {
		message: /^the catalogue carries a null at platforms\.windows\.pages\.\d\..*\.name$/
	});
});
