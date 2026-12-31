// tools/test/tools-codegen/helpers/onboarding-fixture.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue Fixture (group 2 tests)
 * DESCRIPTION:
 * A small synthetic project: a manifest with one page of every checklist kind,
 * two locales, one bundled and one extension hotstring file and tap-hold presets.
 * A test mutates the returned object, writes it in a temporary tree and builds.
 * ==============================================================================
 */

'use strict';

const { expand: repoPath } = require('#paths');
const fs = require('node:fs');
const TOML = require('smol-toml');

const SHARED = repoPath('{ergoptia.shared}');
const PACKAGE = repoPath('{hotstrings.catalog}');
const EXTENSION = `${repoPath('{layouts.registry}')}/ergopti`;
const ALL = ['ahk', 'hs', 'linux'];

const same = (value) => ({ ahk: value, hs: value, linux: value });
const tr = (text) => ({ en: `${text} en`, fr: `${text} fr` });

// ================================
// ================================
// ======= 1/ Manifest ============
// ================================
// ================================

function entry(featurePath, type, neutral, recommended, extra = {}) {
	const dot = featurePath.lastIndexOf('.');
	return {
		path_prefix: featurePath.slice(0, dot),
		id: featurePath.slice(dot + 1),
		type,
		family: 'feature',
		default: neutral,
		recommended,
		...extra
	};
}

const setting = (featurePath, type, neutral, recommended, extra = {}) =>
	entry(featurePath, type, neutral, recommended, { family: 'setting', ...extra });

function entries() {
	const hotstring = (featurePath, recommended) =>
		setting(`${featurePath}.enabled`, 'boolean', false, recommended);
	const action = (featurePath, recommended, extra = {}) =>
		entry(featurePath, 'action', 'none', recommended, extra);
	return [
		action('shortcuts.keyboard.primary_shift_v', 'paste_plain'),
		action('shortcuts.keyboard.primary_period', 'zoom'),
		action('shortcuts.keyboard.primary_star', 'zoom'),
		action('shortcuts.keyboard.primary_space', 'zoom'),
		action('shortcuts.keyboard.meta_k', 'zoom', {
			platforms: ['ahk', 'linux', 'hs'],
			description_key: 'label.meta_k'
		}),
		action('shortcuts.key_combination_taps.alt_gr_then_left_alt', 'zoom'),
		entry(
			'shortcuts.keys.cmd_g',
			'feature',
			{ enabled: false },
			{ enabled: true },
			{
				platforms: ['hs'],
				description_key: 'label.find'
			}
		),
		entry(
			'shortcuts.keys.layer_toggle',
			'feature',
			{ enabled: false },
			{ enabled: true },
			{
				description_key: 'label.layer'
			}
		),
		entry('shortcuts.behaviour.wrap', 'boolean', false, true, { description_key: 'label.wrap' }),
		entry('shortcuts.behaviour.unchanged', 'boolean', true, true),
		entry('shortcuts.behaviour.hidden', 'boolean', false, true, { description_key: 'label.wrap' }),
		setting('shortcuts.behaviour.other', 'boolean', false, true),
		setting('shortcuts.bubbles', 'boolean', false, true),
		setting('shortcuts.neutral', 'boolean', true, true),
		setting('shortcuts.sub', 'boolean', false, true),
		setting('shortcuts.enabled', 'boolean', false, true),
		setting('hotstrings.enabled', 'boolean', false, true),
		setting('hotstrings.trigger_char', 'string', '★', '★'),
		setting('hotstrings.languages', 'list', [], ['en'], { enum_values: ['fr', 'en'] }),
		hotstring('hotstrings.autocorrection', true),
		hotstring('hotstrings.autocorrection.names', true),
		hotstring('hotstrings.autocorrection.errors', false),
		hotstring('hotstrings.autocorrection.repeats', true),
		hotstring('hotstrings.ergopti_sfb', true),
		hotstring('hotstrings.ergopti_sfb.bigrams', true),
		hotstring('hotstrings.frenchrolls', true),
		hotstring('hotstrings.frenchrolls.arrows', false),
		setting('tap_holds.active', 'boolean', false, true),
		setting('privacy.metrics', 'boolean', false, true),
		setting('privacy.blur', 'boolean', false, true),
		setting('privacy.mode', 'string', 'soft', 'hard', { enum_values: ['soft', 'hard'] }),
		setting('privacy.language', 'string', 'fr', 'fr', { enum_values: ['fr', 'en'] }),
		setting('privacy.note_text', 'string', 'a', 'b')
	];
}

const page = (id, checklist, extra = {}) => ({
	title_key: `page.${id}.title`,
	question_key: `page.${id}.question`,
	description_key: `page.${id}.description`,
	checklist,
	...extra
});

const MANIFEST_DATA = {
	scopes: {
		global: { includes: ['shortcuts', 'hotstrings', 'tap_holds', 'privacy'] },
		shortcuts: {
			prefixes: ['shortcuts'],
			dynamic_defaults: [
				{
					prefix: 'shortcuts.custom',
					depth: 2,
					suffix: 'enabled',
					default: false,
					recommended: true
				}
			]
		},
		hotstrings: { prefixes: ['hotstrings'] },
		tap_holds: { prefixes: ['tap_holds'] },
		privacy: { prefixes: ['privacy'] }
	},
	sections: {
		hotstrings: { subsections: ['autocorrection', 'ergopti_sfb', 'frenchrolls'] },
		shortcuts: { behaviour: { order: 1 } }
	},
	entries: entries(),
	onboarding: {
		order: ['shortcuts', 'hotstrings', 'tap_holds', 'privacy'],
		practice: {
			path: same('hotstrings.autocorrection.names.enabled'),
			trigger: 'js★'
		},
		pages: {
			shortcuts: page('shortcuts', 'recommended', {
				master: same('shortcuts.enabled'),
				exclude: ['shortcuts.behaviour.hidden'],
				triggers: { 'shortcuts.keys.layer_toggle.enabled': 'trigger.layer' },
				settings: { 'shortcuts.bubbles': 'label.bubbles' },
				settings_label_key: 'label.settings',
				sub_switch: {
					hs: { path: 'shortcuts.sub', sections: ['shortcuts.behaviour'] }
				},
				hint_key: { ahk: 'hint.ahk' }
			}),
			hotstrings: page('hotstrings', 'hotstrings', {
				master: same('hotstrings.enabled'),
				file_path: same('hotstrings.{group}.enabled'),
				section_path: same('hotstrings.{group}.{section}.enabled'),
				neutral_label_key: 'label.neutral',
				hotstrings_off_key: 'label.off',
				members: {
					'hotstrings.languages': { label_key: 'label.english', member: 'en' }
				},
				magic_key: {
					path: 'hotstrings.trigger_char',
					platforms: [...ALL],
					options: [
						{ value: '★', label_key: 'magic.star' },
						{ value: ';', label_key: 'magic.semicolon', platforms: ['linux'] }
					],
					validation: { linux: 'one_character' },
					max_characters: 1,
					label_key: 'magic.label',
					hint_key: 'magic.hint',
					custom_label_key: 'magic.custom'
				}
			}),
			tap_holds: page('tap_holds', 'tap_holds', {
				state: { hs: 'tap_holds.active' }
			}),
			privacy: page('privacy', 'none', {
				consent: true,
				master: same('privacy.metrics'),
				note_key: { linux: 'note.linux' },
				controls: [
					{ id: 'blur', label_key: 'control.blur', path: 'privacy.blur' },
					{
						id: 'mode',
						label_key: 'control.mode',
						path: 'privacy.mode',
						choice_label_prefix: 'mode.',
						platforms: ['ahk', 'hs'],
						reason_key: 'reason.linux',
						capability: 'can_blur',
						capability_platforms: ['hs'],
						examples: {
							data: 'fixture/examples.json',
							typed_key: 'example.typed',
							shown_key: 'example.shown'
						}
					},
					{
						id: 'language',
						label_key: 'control.language',
						path: 'privacy.language',
						language_names: true
					},
					{
						id: 'pair',
						label_key: 'control.pair',
						choices: [
							{
								value: 'on',
								label_key: 'pair.on',
								writes: { 'privacy.note_text': 'x' }
							},
							{
								value: 'off',
								label_key: 'pair.off',
								writes: { 'privacy.note_text': 'y' }
							}
						]
					}
				]
			})
		}
	}
};

function manifest() {
	return structuredClone(MANIFEST_DATA);
}

// ================================
// ================================
// ======= 2/ Other sources =======
// ================================
// ================================

const LOCALE_KEYS = [
	...['shortcuts', 'hotstrings', 'tap_holds', 'privacy'].flatMap((id) =>
		['title', 'question', 'description'].map((field) => `page.${id}.${field}`)
	),
	...['ctrl', 'shift', 'cmd', 'win', 'option', 'super', 'alt', 'alt_gr', 'space'].map(
		(key) => `key_name.${key}`
	),
	...['left_alt', 'left_option', 'caps_lock'].map((key) => `key_name.${key}`),
	...['meta_k', 'find', 'layer', 'wrap', 'bubbles', 'settings', 'neutral', 'off', 'english'].map(
		(key) => `label.${key}`
	),
	'shortcuts.keyboard.primary_shift_v',
	'trigger.layer',
	'hint.ahk',
	'note.linux',
	'magic.star',
	'magic.semicolon',
	'magic.label',
	'magic.hint',
	'magic.custom',
	'sg_actions.paste_plain',
	'ax_actions.zoom',
	'sg_actions.enter',
	'sg_actions.copy',
	'sg_actions.escape',
	'tap_hold.tap.none',
	'tap_hold.hold.none',
	'tap_hold.hold.nav_layer',
	'menu.tapholds.left_hand_tap_hold',
	'menu.tapholds.right_hand_tap_hold',
	'control.blur',
	'control.mode',
	'control.language',
	'control.pair',
	'mode.soft',
	'mode.hard',
	'pair.on',
	'pair.off',
	'reason.linux',
	'example.typed',
	'example.shown'
];

function locale(prefix) {
	const strings = Object.fromEntries(LOCALE_KEYS.map((key) => [key, `${prefix}:${key}`]));
	strings['onboarding.checklist.tap_hold'] = `${prefix} {1} / {2}`;
	strings['sg_actions.sticky_cmd_shift'] = `${prefix} sticky {1}`;
	return strings;
}

function hotstringFiles() {
	return {
		index: {
			menu: { categories_order: ['autocorrection'] },
			languages: { order: ['french'], french: { locale: 'fr', categories_order: ['rolls'] } }
		},
		autocorrection: {
			_meta: {
				description: tr('Autocorrection'),
				sections_order: ['names', '-', 'errors', 'repeats'],
				sections: { names: tr('Names'), errors: 'Errors' }
			},
			names: [{ 'js★': { output: 'JavaScript' }, bad: { output: 'x' } }, { '★': { output: 'y' } }]
		},
		rolls: {
			_meta: {
				description: 'French rolls',
				sections_order: ['arrows'],
				sections: { arrows: 'Arrows' }
			}
		},
		sfb: {
			_meta: {
				description: 'SFB',
				sections_order: ['bigrams'],
				sections: { bigrams: 'Bigrams' }
			}
		},
		repeat: {
			_meta: {
				description: 'Repeat',
				sections_order: ['repeats'],
				sections: { repeats: 'Repeats' }
			}
		},
		extension: {
			extension: {
				hotstring_bindings: {
					ergopti_sfb: { category: 'ergopti_sfb' },
					repeat: { category: 'autocorrection', sections: ['repeats'] }
				}
			}
		}
	};
}

function defaults() {
	return {
		tap_hold: {
			keys: {
				caps_lock: { tap_action: 'enter', hold_modifier: 'ctrl+shift' },
				left_alt: { tap_action: '', tap_2_action: 'copy', hold_layer: 'nav' },
				space: {}
			},
			catalog: {
				keys: [
					{ id: 'caps_lock', hand: 'left', ahk: 'caps_lock', linux: 'caps_lock', hs: 'caps_lock' },
					{ id: 'space', hand: 'right', ahk: 'space', linux: 'space', hs: 'space' },
					{ id: 'left_alt', hand: 'left', ahk: 'left_alt', linux: 'left_alt', hs: 'left_alt' },
					{ id: 'alt_gr', hand: 'right', ahk: 'alt_gr' }
				]
			}
		},
		hs_tap_hold: {
			caps_lock: { tap: 'esc_action', hold: 'nav_hold' },
			space: { tap: 'mods', hold: 'sticky_cmd_shift', tap_2_action: 'named' },
			left_alt: { tap: 'none', hold: 'none' }
		}
	};
}

function fixture() {
	return {
		manifest: manifest(),
		locales: { en: locale('E'), fr: locale('F') },
		localeNames: {
			locales: { fr: { flag: 'FR', name: 'Français' }, en: { flag: 'GB', name: 'English' } },
			variants: {}
		},
		localeOrder: { order: ['fr', 'en'] },
		hotstrings: hotstringFiles(),
		defaults: defaults(),
		sharedFile: {
			tap_dance: { max_tap_count: 2, tap_field: 'tap_{n}_action', hold_field: 'hold_{n}_action' }
		},
		actions: { karabiner_aliases: { esc_action: 'escape' } },
		karabiner: [
			{ id: 'nav_hold', hold_layer: 'nav' },
			{ id: 'mods', modifiers: ['cmd', 'shift'] },
			{ id: 'named', short_label: 'Short', label: 'Long label' }
		],
		examples: {
			languages: {
				soft: { example: { typed: 'a', shown: 'b' } },
				hard: { example: { typed: 'c', shown: 'd' } }
			}
		}
	};
}

/**
 * Writes every source of the fixture in a temporary tree.
 * @param {object} tree A tree from script-tree-glossary.cjs.
 * @param {object} data A fixture, possibly mutated.
 */
function writeFixture(tree, data) {
	const toml = (rel, value) => tree.write(rel, TOML.stringify(value));
	toml(`${repoPath('{ergoptia.catalog}')}/settings/manifest.toml`, data.manifest);
	// A locale a mutation removed must not survive from the previous test.
	fs.rmSync(tree.abs(`${SHARED}/core/i18n/data/locales`), { recursive: true, force: true });
	for (const [code, strings] of Object.entries(data.locales))
		tree.write(`${SHARED}/core/i18n/data/locales/${code}.json`, strings);
	tree.write(`${SHARED}/core/i18n/data/locale_names.json`, data.localeNames);
	tree.write(`${SHARED}/core/i18n/data/locale_order.json`, data.localeOrder);
	const files = data.hotstrings;
	toml(`${PACKAGE}/common/catalogue/_index.toml`, files.index);
	toml(`${PACKAGE}/common/catalogue/autocorrection.toml`, files.autocorrection);
	toml(`${PACKAGE}/languages/french/rolls.toml`, files.rolls);
	// The practice step reads the mount the drivers see, not the package.
	toml(`${SHARED}/hotstrings/data/catalogue/autocorrection.toml`, files.autocorrection);
	toml(`${EXTENSION}/manifest.toml`, files.extension);
	toml(`${EXTENSION}/hotstrings/ergopti_sfb.toml`, files.sfb);
	toml(`${EXTENSION}/hotstrings/repeat.toml`, files.repeat);
	toml(`${SHARED}/tap_hold/data/defaults.toml`, data.defaults);
	toml(`${SHARED}/tap_hold/data/shared_file.toml`, data.sharedFile);
	toml(`${SHARED}/shortcuts/data/actions/actions.toml`, data.actions);
	tree.write(`${repoPath('{ergoptia.macos}')}/keyboard/data/actions.json`, data.karabiner);
	tree.write(`${SHARED}/fixture/examples.json`, data.examples);
}

module.exports = { SHARED, fixture, writeFixture, entry, setting };
