// tools/test/tools-codegen/helpers/onboarding-catalogue-refusals-2.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Catalogue Refusals 2
 * ==============================================================================
 */

'use strict';

const { SHARED, fixture, writeFixture, entry, setting } = require('./onboarding-fixture.cjs');
const { pages, feature, control, magic } = require('./onboarding-catalogue-mutators.cjs');

const REFUSALS = [
	[
		'a section without description',
		(d) => delete d.hotstrings.rolls._meta.sections.arrows,
		/french\/rolls\.toml has no description for arrows/
	],
	[
		'a malformed extension binding',
		(d) => delete d.hotstrings.extension.extension.hotstring_bindings.repeat.category,
		/binding repeat needs a category and optional sections/
	],
	[
		'a binding whose sections are no list',
		(d) => (d.hotstrings.extension.extension.hotstring_bindings.repeat.sections = 'repeats'),
		/needs a category and optional sections/
	],
	[
		'a description missing a translation',
		(d) => delete d.hotstrings.autocorrection._meta.description.fr,
		/description has no fr translation/
	],
	[
		'a description of the wrong type',
		(d) => (d.hotstrings.rolls._meta.description = 3),
		/neither text nor translations/
	],
	[
		'a file switch that defaults on',
		(d) =>
			(d.manifest.entries.find(
				(e) => e.path_prefix === 'hotstrings.autocorrection' && e.id === 'enabled'
			).default = true),
		/hotstrings\.autocorrection\.enabled must default to false/
	],
	[
		'a section that defaults on',
		(d) =>
			(d.manifest.entries.find(
				(e) => e.path_prefix === 'hotstrings.autocorrection.errors'
			).default = true),
		/autocorrection\.errors\.enabled must default to false/
	],
	['no magic key', (d) => delete pages(d).hotstrings.magic_key, /magic_key\] needs a path/],
	['magic key without options', (d) => delete magic(d).options, /needs a path and options/],
	[
		'magic key on an unknown platform',
		(d) => magic(d).platforms.push('bsd'),
		/platforms must list known platforms/
	],
	[
		'magic key on no platform',
		(d) => (magic(d).platforms = []),
		/platforms must list known platforms/
	],
	[
		'a magic key default that is empty',
		(d) => {
			d.manifest.entries = d.manifest.entries.filter((e) => e.id !== 'primary_star');
			feature(d, 'trigger_char').default = 1;
		},
		/trigger_char must default to a character/
	],
	[
		'duplicate option platforms',
		(d) => (magic(d).options[1].platforms = ['linux', 'linux']),
		/option platforms must be a nonempty known subset/
	],
	[
		'empty option platforms',
		(d) => (magic(d).options[1].platforms = []),
		/option platforms must be a nonempty known subset/
	],
	[
		'validation on another platform',
		(d) => (magic(d).validation = { hs: 'one_character' }),
		/unsupported validation policy/
	],
	[
		'an unknown validation policy',
		(d) => (magic(d).validation = { linux: 'two' }),
		/unsupported validation policy/
	],
	[
		'validation that is no table',
		(d) => (magic(d).validation = 'one_character'),
		/validation must be per platform/
	],
	['an option without value', (d) => (magic(d).options[0].value = ''), /option needs a value/],
	[
		'options without the default',
		(d) => (magic(d).options[0].value = '#'),
		/options must include its default ★/
	],
	['max_characters zero', (d) => (magic(d).max_characters = 0), /positive max_characters/],
	['max_characters fraction', (d) => (magic(d).max_characters = 1.5), /positive max_characters/],
	[
		'a list setting of another scope',
		(d) =>
			(pages(d).hotstrings.members = {
				'privacy.blur': { label_key: 'label.english', member: 'en' }
			}),
		/list privacy\.blur is not a setting of its scope/
	],
	[
		'a member the list cannot hold',
		(d) => (pages(d).hotstrings.members['hotstrings.languages'].member = 'de'),
		/cannot hold de/
	],
	[
		'controls that are empty',
		(d) => (pages(d).privacy.controls = []),
		/controls must be a non-empty array/
	],
	['a control without id', (d) => delete control(d, 0).id, /controls\] needs an id/],
	['an unknown control field', (d) => (control(d, 0).size = 1), /blur has unknown field size/],
	['a control declared twice', (d) => (control(d, 2).id = 'blur'), /blur is declared twice/],
	[
		'an unknown control platform',
		(d) => (control(d, 0).platforms = ['ahk', 'bsd']),
		/platforms must list known platforms/
	],
	[
		'a partial control without reason',
		(d) => delete control(d, 1).reason_key,
		/needs the reason_key the other platforms show/
	],
	[
		'a control with path and choices',
		(d) => (control(d, 0).choices = []),
		/declares either a path or choices/
	],
	['a control with neither', (d) => delete control(d, 0).path, /declares either a path or choices/],
	[
		'a control of an unknown path',
		(d) => (control(d, 0).path = 'privacy.nope'),
		/privacy\.nope is not a manifest feature/
	],
	[
		'a control of a free string',
		(d) => (control(d, 0).path = 'privacy.note_text'),
		/is neither a Boolean nor an enum/
	],
	[
		'an enum without label prefix',
		(d) => delete control(d, 1).choice_label_prefix,
		/needs the choice_label_prefix/
	],
	[
		'languages out of menu order',
		(d) => (d.localeOrder.order = ['en', 'fr']),
		/must offer every interface language/
	],
	['a single choice', (d) => control(d, 3).choices.pop(), /offers at least two choices/],
	[
		'a choice without writes',
		(d) => delete control(d, 3).choices[1].writes,
		/choice without a value and its writes/
	],
	[
		'a choice without value',
		(d) => (control(d, 3).choices[1].value = 2),
		/choice without a value and its writes/
	],
	[
		'choices writing different paths',
		(d) => (control(d, 3).choices[1].writes = { 'privacy.blur': true }),
		/every choice writes the same paths/
	],
	[
		'a repeated choice value',
		(d) => (control(d, 3).choices[1].value = 'on'),
		/offers one value twice/
	],
	[
		'a write of a wrong type',
		(d) => (control(d, 3).choices[1].writes = { 'privacy.note_text': true }),
		/privacy\.note_text cannot take true/
	],
	[
		'a write outside an enum',
		(d) => {
			for (const choice of control(d, 3).choices) choice.writes = { 'privacy.mode': 'zzz' };
		},
		/privacy\.mode cannot take "zzz"/
	],
	[
		'a non-Boolean write to a switch',
		(d) => {
			for (const choice of control(d, 3).choices) choice.writes = { 'privacy.blur': 'on' };
		},
		/privacy\.blur cannot take "on"/
	],
	[
		'a write to an unknown path',
		(d) => {
			for (const choice of control(d, 3).choices) choice.writes = { 'privacy.nope': 'x' };
		},
		/privacy\.nope is not a manifest feature/
	],
	[
		'a write to another scope',
		(d) => {
			for (const choice of control(d, 3).choices) choice.writes = { 'shortcuts.sub': true };
		},
		/shortcuts\.sub belongs to another scope/
	],
	[
		'a capability that is no lower-case name',
		(d) => (control(d, 1).capability = 'CanBlur'),
		/capability must be a lower-case name/
	],
	[
		'a capability without platforms',
		(d) => (control(d, 1).capability_platforms = []),
		/capability_platforms must list platforms of the control/
	],
	[
		'a capability on a platform the control leaves out',
		(d) => (control(d, 1).capability_platforms = ['linux']),
		/capability_platforms must list platforms of the control/
	],
	[
		'a capability without reason',
		(d) => {
			control(d, 0).capability = 'x';
			control(d, 0).capability_platforms = ['ahk'];
		},
		/needs the reason_key shown when the host lacks the capability/
	],
	[
		'capability platforms without capability',
		(d) => (control(d, 0).capability_platforms = ['ahk']),
		/capability_platforms needs a capability/
	],
	[
		'a choice without an example',
		(d) => delete d.examples.languages.hard.example.shown,
		/fixture\/examples\.json has no example for hard/
	],
	[
		'one path written by two rows',
		(d) => (control(d, 2).path = 'privacy.blur') && delete control(d, 2).language_names,
		/privacy\.blur is written by two wizard rows/
	],
	[
		'a numeric answer',
		(d) =>
			d.manifest.entries.push(
				entry('shortcuts.behaviour.count', 'number', 1, 2, {
					description_key: 'label.wrap'
				})
			),
		/shortcuts\.behaviour\.count value must be a Boolean or a string/
	],
	[
		'a label showing the separator',
		(d) => (d.locales.fr['label.wrap'] = 'a ➔ b'),
		/label\.wrap shows "➔"/
	],
	[
		'a tray template spelling its own separator',
		(d) => (d.locales.fr['label.wrap'] = 'Wrap: %s'),
		/shows "%s"/
	],
	[
		'a hotstring description showing the separator',
		(d) => (d.hotstrings.autocorrection._meta.sections.names.fr = 'a ➔ b'),
		/shows "➔"/
	],
	[
		'a literal description showing the separator',
		(d) => (d.hotstrings.rolls._meta.sections.arrows = '➔'),
		/shows "➔"/
	],
	[
		'a tap-hold template dropping the hold',
		(d) => (d.locales.fr['onboarding.checklist.tap_hold'] = '{1} only'),
		/does not show \{2\}/
	],
	[
		'a sticky label showing the separator',
		(d) => (d.locales.en['sg_actions.sticky_cmd_shift'] = '➔ {1}'),
		/shows "➔"/
	],
	[
		'an unlabelled Karabiner action',
		(d) => delete d.karabiner[2].short_label && delete d.karabiner[2].label,
		/Karabiner action named has no label/
	],
	[
		'no tap-hold catalogue',
		(d) => (d.defaults.tap_hold.catalog.keys = []),
		/declares no \[tap_hold\.catalog\] keys/
	],
	[
		'an unknown hand',
		(d) => (d.defaults.tap_hold.catalog.keys[0].hand = 'foot'),
		/caps_lock names unknown hand foot/
	],
	[
		'a preset key the catalogue lacks',
		(d) => d.defaults.tap_hold.catalog.keys.splice(1, 1),
		/preset recommends space, which \[tap_hold\.catalog\] does not list/
	],
	[
		'a platform with no recommended key',
		(d) => (d.defaults.hs_tap_hold = {}),
		/tap_holds recommends no tap-hold key on hs/
	],
	[
		'a preset without a key',
		(d) => delete d.defaults.tap_hold.keys,
		/tap_holds recommends no tap-hold key on (?:ahk|linux)/
	],
	[
		'a practice without path',
		(d) => delete d.manifest.onboarding.practice.path,
		/needs a path per platform and a trigger/
	],
	[
		'a practice item not listed',
		(d) => (d.manifest.onboarding.practice.path.hs = 'hotstrings.nope'),
		/hotstrings\.nope names no checklist item on hs/
	],
	[
		'a practice trigger that left its file',
		(d) => (d.manifest.onboarding.practice.trigger = 'zz★'),
		/zz★ is no hotstring/
	],
	[
		'a practice trigger without the magic key',
		(d) => (d.manifest.onboarding.practice.trigger = 'bad'),
		/bad must end with the magic key ★/
	],
	[
		'a practice trigger that is the magic key alone',
		(d) => (d.manifest.onboarding.practice.trigger = '★'),
		/must end with the magic key/
	]
];

module.exports = {
	REFUSALS
};
