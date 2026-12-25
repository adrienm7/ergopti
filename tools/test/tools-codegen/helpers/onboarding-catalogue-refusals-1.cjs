// tools/test/tools-codegen/helpers/onboarding-catalogue-refusals-1.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue Refusals 1
 * ==============================================================================
 */

'use strict';

const { SHARED, fixture, writeFixture, entry, setting } = require('./onboarding-fixture.cjs');
const { pages, feature } = require('./onboarding-catalogue-mutators.cjs');

const REFUSALS = [
	['no onboarding table', (d) => delete d.manifest.onboarding, /must declare \[onboarding\]/],
	['no scopes', (d) => delete d.manifest.scopes, /must declare \[onboarding\]/],
	['no sections', (d) => delete d.manifest.sections, /must declare \[onboarding\]/],
	['no features', (d) => delete d.manifest.entries, /must declare \[onboarding\]/],
	[
		'a duplicate feature',
		(d) => d.manifest.entries.push(setting('shortcuts.bubbles', 'boolean', false, true)),
		/duplicate manifest feature shortcuts\.bubbles/
	],
	[
		'a feature colliding with tap-hold answers',
		(d) => d.manifest.entries.push(setting('tap_holds.keys.x', 'boolean', false, true)),
		/tap_holds\.keys\.x would make a tap-hold key answer/
	],
	['no en locale', (d) => delete d.locales.en, /canonical en\.json locale is missing/],
	[
		'a label missing from one locale',
		(d) => delete d.locales.fr['label.wrap'],
		/locale key label\.wrap is missing from fr\.json/
	],
	[
		'an empty translation',
		(d) => (d.locales.fr['page.shortcuts.title'] = ''),
		/page\.shortcuts\.title is missing from fr\.json/
	],
	[
		'a feature no locale labels',
		(d) => {
			delete d.locales.en['label.wrap'];
			delete d.locales.fr['label.wrap'];
		},
		/no locale key labels shortcuts\.behaviour\.wrap/
	],
	[
		'an action without a picker label',
		(d) => (feature(d, 'primary_period').recommended = 'fly'),
		/action fly has no picker label/
	],
	['an empty order', (d) => (d.manifest.onboarding.order = []), /needs an order/],
	[
		'a page missing from the order',
		(d) => (pages(d).extra = { scope: 'privacy' }),
		/\[onboarding\.pages\.extra\] is not in \[onboarding\] order/
	],
	[
		'an ordered page without declaration',
		(d) => d.manifest.onboarding.order.push('gestures'),
		/\[onboarding\.pages\.gestures\] is missing/
	],
	[
		'a root scope without a page',
		(d) => d.manifest.scopes.global.includes.push('gestures'),
		/configuration scope gestures has no onboarding page/
	],
	[
		'an unknown page field',
		(d) => (pages(d).shortcuts.colour = 1),
		/shortcuts\] has unknown field colour/
	],
	[
		'a page of no scope',
		(d) => (pages(d).shortcuts.scope = 'nothing'),
		/onboarding page shortcuts is not a scope/
	],
	['the global scope as a page', (d) => (pages(d).shortcuts.scope = 'global'), /is not a scope/],
	[
		'an unknown checklist kind',
		(d) => (pages(d).shortcuts.checklist = 'all'),
		/checklist must be one of recommended, hotstrings, tap_holds, none/
	],
	['no title', (d) => delete pages(d).shortcuts.title_key, /needs title_key/],
	['no question', (d) => delete pages(d).shortcuts.question_key, /needs question_key/],
	['no description', (d) => delete pages(d).shortcuts.description_key, /needs description_key/],
	[
		'a master that is not per platform',
		(d) => (pages(d).shortcuts.master = 'shortcuts.enabled'),
		/master must be per platform/
	],
	[
		'an unknown platform in a per-platform field',
		(d) => (pages(d).shortcuts.hint_key.bsd = 'hint.ahk'),
		/hint_key names unknown platform bsd/
	],
	['consent false', (d) => (pages(d).privacy.consent = false), /consent is either true or absent/],
	[
		'a consent page with a checklist',
		(d) => (pages(d).privacy.checklist = 'recommended'),
		/a consent page imports nothing else/
	],
	[
		'tap-hold keys on another page',
		(d) => (pages(d).shortcuts.checklist = 'tap_holds'),
		/only the tap_holds page lists tap-hold keys/
	],
	[
		'empty settings',
		(d) => (pages(d).shortcuts.settings = {}),
		/settings maps setting paths to label keys/
	],
	[
		'settings without a heading',
		(d) => delete pages(d).shortcuts.settings_label_key,
		/settings need a settings_label_key/
	],
	[
		'a heading without settings',
		(d) => delete pages(d).shortcuts.settings,
		/settings_label_key names no settings/
	],
	[
		'a setting label in no locale',
		(d) => (pages(d).shortcuts.settings['shortcuts.bubbles'] = 'label.nope'),
		/label\.nope is missing/
	],
	[
		'a setting that is no feature',
		(d) => (pages(d).shortcuts.settings = { 'shortcuts.nope': 'label.bubbles' }),
		/setting shortcuts\.nope is not a manifest feature/
	],
	[
		'a setting of another scope',
		(d) => (pages(d).shortcuts.settings = { 'privacy.blur': 'label.bubbles' }),
		/setting privacy\.blur belongs to another scope/
	],
	[
		'a setting recommending its default',
		(d) => (pages(d).shortcuts.settings = { 'shortcuts.neutral': 'label.bubbles' }),
		/recommends its neutral default/
	],
	[
		'a master whose neutral value is true',
		(d) => (feature(d, 'metrics').default = true),
		/privacy\.metrics must be a boolean whose neutral value is false/
	],
	[
		'a master recommending no Boolean',
		(d) => (feature(d, 'metrics').recommended = 'yes'),
		/must be a boolean/
	],
	[
		'a master of another scope',
		(d) => (pages(d).shortcuts.master.ahk = 'privacy.blur'),
		/privacy\.blur belongs to another scope/
	],
	[
		'a consent switch not recommended',
		(d) => (feature(d, 'metrics').recommended = false),
		/must carry the manifest recommendation/
	],
	[
		'a master that is no manifest path',
		(d) => (pages(d).shortcuts.master.ahk = 'shortcuts.nope'),
		/shortcuts\.nope is not a manifest path/
	],
	[
		'a master of another platform',
		(d) => (feature(d, 'metrics').platforms = ['hs']),
		/privacy\.metrics is not declared for ahk/
	],
	[
		'a missing platform value',
		(d) => (feature(d, 'metrics').default_per_platform = { hs: false }),
		/privacy\.metrics has no default for ahk/
	],
	[
		'a missing recommendation',
		(d) => delete feature(d, 'metrics').recommended,
		/privacy\.metrics has no recommended/
	],
	[
		'a sub-key that does not exist',
		(d) => (pages(d).shortcuts.master.ahk = 'shortcuts.keys.layer_toggle.nope'),
		/layer_toggle\.nope is not a manifest path/
	],
	[
		'a sub-switch without sections',
		(d) => (pages(d).shortcuts.sub_switch.hs.sections = []),
		/sub_switch needs a path and its sections/
	],
	[
		'a sub-switch with an empty section',
		(d) => (pages(d).shortcuts.sub_switch.hs.sections = ['']),
		/sub_switch needs a path and its sections/
	],
	[
		'a sub-switch without a path',
		(d) => delete pages(d).shortcuts.sub_switch.hs.path,
		/sub_switch needs a path and its sections/
	],
	[
		'a non-Boolean independent',
		(d) => (pages(d).shortcuts.sub_switch.hs.independent = 'yes'),
		/independent must be a boolean/
	],
	[
		'a sub-switch without category switch',
		(d) => delete pages(d).shortcuts.master.hs,
		/a sub-switch needs the category switch on hs/
	],
	[
		'a non-Boolean sub-switch',
		(d) => (pages(d).shortcuts.sub_switch.hs.path = 'shortcuts.keyboard.primary_star'),
		/primary_star must be a boolean/
	],
	[
		'a sub-switch of another scope',
		(d) => (pages(d).shortcuts.sub_switch.hs.path = 'privacy.blur'),
		/privacy\.blur belongs to another scope/
	],
	[
		'a sub-switch section that does not exist',
		(d) => (pages(d).shortcuts.sub_switch.hs.sections = ['shortcuts.nope']),
		/sub_switch names no feature section shortcuts\.nope/
	],
	[
		'a sub-switch section with no item',
		(d) => {
			d.manifest.sections.shortcuts.empty = { order: 1 };
			pages(d).shortcuts.sub_switch.hs.sections = ['shortcuts.empty'];
		},
		/shortcuts\.empty has no checklist item on hs/
	],
	[
		'a state beside a category switch',
		(d) => (pages(d).shortcuts.state = { ahk: 'shortcuts.sub' }),
		/asks through a category switch, not a state/
	],
	[
		'a non-Boolean state',
		(d) => {
			d.manifest.entries.push(setting('tap_holds.name', 'string', 'a', 'b'));
			pages(d).tap_holds.state.hs = 'tap_holds.name';
		},
		/tap_holds\.name must be a boolean/
	],
	[
		'a state of another scope',
		(d) => (pages(d).tap_holds.state.hs = 'privacy.blur'),
		/privacy\.blur belongs to another scope/
	],
	[
		'a page that asks nothing',
		(d) => delete pages(d).privacy.master.ahk,
		/privacy asks nothing on ahk: declare a note_key/
	],
	[
		'a hint in no locale',
		(d) => (pages(d).shortcuts.hint_key.ahk = 'hint.nope'),
		/hint\.nope is missing/
	],
	[
		'a note in no locale',
		(d) => (pages(d).privacy.note_key.linux = 'note.nope'),
		/note\.nope is missing/
	],
	[
		'a label override naming no item',
		(d) => (pages(d).shortcuts.labels = { 'shortcuts.nope': 'label.off' }),
		/labels\] shortcuts\.nope names no checklist item/
	],
	[
		'a trigger override naming no item',
		(d) => (pages(d).shortcuts.triggers['shortcuts.nope'] = 'trigger.layer'),
		/triggers\] shortcuts\.nope names no checklist item/
	],
	[
		'a built-in shortcut that spells no chord',
		(d) => delete pages(d).shortcuts.triggers,
		/layer_toggle\.enabled: its id spells no chord/
	],
	[
		'a combination of one key',
		(d) => (feature(d, 'alt_gr_then_left_alt').id = 'alt_gr'),
		/alt_gr names no pair of tap-hold keys/
	],
	[
		'a trigger character that is empty',
		(d) => (feature(d, 'trigger_char').default = ''),
		/hotstrings\.trigger_char has no default character/
	],
	[
		'no hotstring paths',
		(d) => delete pages(d).hotstrings.file_path.hs,
		/hotstrings has no hotstring paths for hs/
	],
	[
		'no section path',
		(d) => delete pages(d).hotstrings.section_path.ahk,
		/has no hotstring paths for ahk/
	],
	[
		'no category order',
		(d) => (d.hotstrings.index.menu.categories_order = []),
		/needs \[menu\] categories_order/
	],
	[
		'a language pack without locale',
		(d) => delete d.hotstrings.index.languages.french.locale,
		/language french needs a locale and categories_order/
	],
	[
		'a language of an unknown locale',
		(d) => (d.hotstrings.index.languages.french.locale = 'xx'),
		/french names unknown locale xx/
	],
	[
		'a file without a manifest section',
		(d) => (d.manifest.sections.hotstrings.subsections = ['autocorrection', 'ergopti_sfb']),
		/hotstring file french_rolls has no manifest section/
	],
	[
		'a file without sections_order',
		(d) => delete d.hotstrings.rolls._meta.sections_order,
		/french\/rolls\.toml needs _meta\.sections_order/
	]
];

module.exports = {
	REFUSALS
};
