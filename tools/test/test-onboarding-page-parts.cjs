// tools/test/test-onboarding-page-parts.cjs

/**
 * ==============================================================================
 * MODULE: Parts Of The Onboarding Pages
 * DESCRIPTION:
 * The generators behind the pages of the first-run wizard, each on a planted
 * page: the tick that adds one member to a list setting, the language choices
 * and their examples, the exercise of the closing step, and the tap and hold a
 * key ships with. A declaration that names something else than the application
 * has must stop the generation, so each refusal is reached here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const TOML = require('smol-toml');
const { catalog, shared, FEATURES_MANIFEST_REL } = require('../lib/paths.cjs');
const { listTickGroups, answerKind } = require('../lib/features/onboarding-list-ticks.cjs');
const pageOptions = require('../lib/features/onboarding-page-options.cjs');
const { attachPractice } = require('../lib/features/onboarding-practice.cjs');
const tapHolds = require('../lib/features/onboarding-tap-holds.cjs');
const { tapActions, tapSegments, load } = require('../lib/features/tap-dance-fields.cjs');

/** Label helpers that know every key but « absent » and note where each was asked. */
function labelHelpers(known = (key) => key !== 'absent') {
	const asked = [];
	return {
		asked,
		hasKey: known,
		requireKey(key, where) {
			asked.push([key, where]);
			if (!known(key)) throw new Error(`${where}: ${key} is unknown`);
			return key;
		},
		actionLabelKey: (action, where) => `action.${action} (${where})`
	};
}

// ==============================
// ======= 1/ List ticks =======
// ==============================

const FEATURE = {
	path: 'list.of.apps',
	platforms: ['ahk', 'linux'],
	enum_values: ['a', 'b', 'c']
};
const projection = {
	scopeOf: (path) => (path === 'other.scope' ? 'elsewhere' : 'page'),
	project: (path, platform) => ({
		default: [`${path} on ${platform}`],
		recommended: platform === 'ahk' ? ['b', 'c'] : ['c']
	})
};
const features = new Map([
	['list.of.apps', FEATURE],
	['other.scope', FEATURE],
	['no.values', { platforms: ['ahk'] }]
]);
const ticks = (members, platform = 'ahk', labels = labelHelpers()) =>
	listTickGroups('page', { members }, platform, features, projection, labels);

assert.deepEqual(listTickGroups('page', {}, 'ahk', features, projection, labelHelpers()), []);
const member = { 'list.of.apps': { label_key: 'label.b', member: 'b' } };
assert.deepEqual(ticks(member), [
	{
		select_all: false,
		items: [
			{
				path: 'list.of.apps',
				value: ['b'],
				default: ['list.of.apps on ahk'],
				recommended: true,
				member: 'b',
				members: ['a', 'b', 'c'],
				label: [{ key: 'label.b' }]
			}
		]
	}
]);
assert.equal(ticks(member, 'linux')[0].items[0].recommended, false);
assert.deepEqual(ticks(member, 'hs'), [], 'a platform without the setting has no tick');
{
	const labels = labelHelpers();
	ticks(member, 'hs', labels);
	assert.deepEqual(labels.asked, [['label.b', 'onboarding page page list list.of.apps']]);
}
const TICK_REFUSALS = [
	['unknown', 'b', /^Error: onboarding page page list unknown is not a setting of its scope$/],
	['other.scope', 'b', /list other\.scope is not a setting of its scope$/],
	['list.of.apps', 'd', /list list\.of\.apps cannot hold d$/],
	['no.values', 'b', /list no\.values cannot hold b$/]
];
for (const [path, name, message] of TICK_REFUSALS)
	assert.throws(() => ticks({ [path]: { label_key: 'l', member: name } }), message);
assert.throws(() => ticks({ 'list.of.apps': { label_key: 'absent', member: 'b' } }), /is unknown/);

assert.equal(answerKind({ value: true, default: false }, 'value'), 'boolean');
assert.equal(answerKind({ value: 'x' }, 'value'), 'string');
assert.equal(answerKind({ value: ['x'] }, 'value'), 'object', 'a list without a member is a list');
assert.equal(answerKind({ member: 'a', value: ['a', 'b'] }, 'value'), 'string');
assert.equal(answerKind({ member: 'a', value: ['a'], default: ['a', 1] }, 'default'), 'object');

// ==================================
// ======= 2/ Language choices =======
// ==================================

const readShared = (rel) => JSON.parse(fs.readFileSync(shared(rel), 'utf8'));
const { order } = readShared('core/i18n/data/locale_order.json');
const { locales, variants } = readShared('core/i18n/data/locale_names.json');
// French of Canada stands right after French.
const offered = order.flatMap((code) => (code === 'fr' ? ['fr', 'fr-CA'] : [code]));
const choices = pageOptions.languageChoices({ path: 'ui.language', enum_values: offered }, 'here');
assert.deepEqual(
	choices.map((choice) => choice.value),
	offered
);
assert.deepEqual(choices[order.indexOf('fr')], {
	value: 'fr',
	name: locales.fr.name,
	writes: { 'ui.language': 'fr' }
});
assert.deepEqual(choices[offered.indexOf('fr-CA')], {
	value: 'fr-CA',
	name: variants['fr-CA'].name,
	writes: { 'ui.language': 'fr-CA' }
});
for (const values of [order, offered.slice(1), [...offered].reverse(), undefined])
	assert.throws(() => pageOptions.languageChoices({ enum_values: values }, 'here'), {
		message: 'here must offer every interface language and its variants, in the order of the menus'
	});

{
	const manifest = TOML.parse(fs.readFileSync(catalog(FEATURES_MANIFEST_REL), 'utf8'));
	const declarations = [];
	(function find(value) {
		if (value === null || typeof value !== 'object') return;
		if (value.examples && value.examples.data) declarations.push(value);
		for (const child of Object.values(value)) find(child);
	})(manifest);
	assert.equal(declarations.length > 0, true, 'no setting of the manifest declares examples');
	const [declared] = declarations;
	const { languages } = readShared(declared.examples.data);
	const [first] = Object.keys(languages).filter((id) => languages[id].example);
	const control = { choices: [{ value: first, kept: 1 }] };
	pageOptions.addExamples(control, declared, labelHelpers(), 'here');
	assert.deepEqual(control, {
		example_labels: {
			typed_key: declared.examples.typed_key,
			shown_key: declared.examples.shown_key
		},
		choices: [
			{
				value: first,
				kept: 1,
				example: {
					typed: languages[first].example.typed,
					shown: languages[first].example.shown
				}
			}
		]
	});
	assert.throws(
		() => pageOptions.addExamples({ choices: [{ value: 'xx' }] }, declared, labelHelpers(), 'here'),
		{ message: `here: ${declared.examples.data} has no example for xx` }
	);
	const absent = { examples: { ...declared.examples, shown_key: 'absent' } };
	assert.throws(
		() => pageOptions.addExamples({ choices: [] }, absent, labelHelpers(), 'here'),
		/^Error: here: absent is unknown$/
	);
	const plain = { choices: [{ value: 'xx' }] };
	pageOptions.addExamples(plain, {}, labelHelpers(), 'here');
	assert.deepEqual(plain, { choices: [{ value: 'xx' }] }, 'nothing declared, nothing added');
}
{
	// A data file whose example lacks one of its two texts.
	const { readFileSync } = fs;
	const EXAMPLES = {
		none: {},
		untyped: { example: { shown: 'b' } },
		unshown: { example: { typed: 'a' } }
	};
	fs.readFileSync = (file, ...rest) =>
		file === shared('planted', 'examples.json')
			? JSON.stringify({ languages: EXAMPLES })
			: readFileSync(file, ...rest);
	try {
		const examples = { data: 'planted/examples.json', typed_key: 't', shown_key: 's' };
		for (const value of Object.keys(EXAMPLES))
			assert.throws(
				() =>
					pageOptions.addExamples({ choices: [{ value }] }, { examples }, labelHelpers(), 'here'),
				{ message: `here: planted/examples.json has no example for ${value}` }
			);
	} finally {
		fs.readFileSync = readFileSync;
	}
}

assert.equal(pageOptions.scopeOfPage('id', {}), 'id');
assert.equal(pageOptions.scopeOfPage('id', { scope: 'other' }), 'other');

// ==============================
// ======= 3/ The exercise =======
// ==============================

{
	const FILE = 'hotstrings/practice.toml';
	const planted = [
		'[one]',
		'"gg★" = { output = "Google" }',
		'"★" = { output = "alone" }',
		'"gg" = { output = "no key" }',
		'"empty★" = { output = "" }',
		'"number★" = { output = 3 }',
		'[[many]]',
		'"a★" = { output = "first" }',
		'[[many]]',
		'"b★" = { output = "second" }'
	].join('\n');
	const catalogue = shared('hotstrings', 'data', 'catalogue', 'practice.toml');
	const item = (path, section) => ({ path, label: [{ text_ref: `${FILE}#${section}` }] });
	const magic = { default: '★' };
	const pages = [
		{ id: 'first', groups: [{ items: [item('x', 'one')] }] },
		{
			id: 'second',
			magic_key: magic,
			groups: [
				{},
				{ items: [item('y', 'one')], groups: [{ groups: [{ items: [item('z', 'many')] }] }] },
				{ items: [item('w', 'absent')] }
			]
		},
		{ id: 'last', groups: [] }
	];
	const practice = (path, trigger) => {
		const platforms = { windows: { manifest_platform: 'ahk', pages } };
		attachPractice(platforms, { path: { ahk: path, hs: 'x' }, trigger });
		return platforms.windows.practice;
	};
	const { readFileSync } = fs;
	fs.readFileSync = (file, encoding) => {
		if (file !== catalogue) return readFileSync(file, encoding);
		return encoding ? planted : Buffer.from(planted);
	};
	try {
		assert.deepEqual(practice('y', 'gg★'), {
			page: 'second',
			path: 'y',
			trigger: 'gg★',
			marker: '★',
			output: 'Google'
		});
		assert.equal(practice('z', 'a★').output, 'first', 'a section may be a list of tables');
		assert.equal(practice('z', 'b★').output, 'second');
		const REFUSALS = [
			['none', 'gg★', 'none names no checklist item on ahk'],
			['x', 'gg★', 'needs the page that chooses the magic key'],
			['y', 'zz★', `zz★ is no hotstring of ${FILE}#one`],
			['w', 'gg★', `gg★ is no hotstring of ${FILE}#absent`],
			['y', 'empty★', `empty★ is no hotstring of ${FILE}#one`],
			['y', 'number★', `number★ is no hotstring of ${FILE}#one`],
			['y', 'gg', 'gg must end with the magic key ★'],
			['y', '★', '★ must end with the magic key ★']
		];
		for (const [path, trigger, message] of REFUSALS)
			assert.throws(() => practice(path, trigger), {
				message: `[onboarding.practice] ${message}`
			});
	} finally {
		fs.readFileSync = readFileSync;
	}
	for (const declared of [undefined, {}, { path: 'y', trigger: 'gg★' }])
		assert.throws(
			() => attachPractice({ windows: { manifest_platform: 'ahk', pages } }, declared),
			{ message: '[onboarding.practice] needs a path per platform and a trigger' }
		);
	const none = {};
	attachPractice(none, undefined);
	assert.deepEqual(none, {}, 'no platform, no exercise');
}

// ==============================
// ======= 4/ Taps and holds =======
// ==============================

assert.equal(load().max, 5);
assert.deepEqual(
	[...load().taps],
	[
		[2, 'tap_action_2'],
		[3, 'tap_action_3'],
		[4, 'tap_action_4'],
		[5, 'tap_action_5']
	]
);
assert.deepEqual(
	[...load().holds],
	[
		[1, 'hold_after_taps_1'],
		[2, 'hold_after_taps_2'],
		[3, 'hold_after_taps_3'],
		[4, 'hold_after_taps_4']
	]
);
{
	const { readFileSync } = fs;
	const spec = require('../lib/features/tap-dance-fields.cjs').SPEC_FILE;
	try {
		for (const [max, usable] of [
			['1', false],
			['0', false],
			['2.5', false],
			['"5"', false],
			['2', true]
		]) {
			fs.readFileSync = (file, ...rest) =>
				file === spec
					? `[tap_dance]\nmax_tap_count = ${max}\ntap_field = "t{n}"\nhold_field = "h{n}"`
					: readFileSync(file, ...rest);
			if (usable)
				assert.deepEqual([[...load().taps], [...load().holds]], [[[2, 't2']], [[1, 'h1']]]);
			else assert.throws(load, { message: '[tap_dance] max_tap_count is unusable' });
		}
	} finally {
		fs.readFileSync = readFileSync;
	}
}
const SLOTS = { tap_action: 'a', tap_action_2: 'cut', tap_action_3: '', tap_action_4: 3 };
assert.deepEqual(tapActions({ ...SLOTS, tap_action_5: 'paste' }), [
	[2, 'cut'],
	[5, 'paste']
]);
assert.deepEqual(
	tapSegments(SLOTS, (action, where) => [{ text: `${action} in ${where}` }], 'here'),
	[{ text: ' / ×2 ' }, { text: 'cut in here ×2' }]
);

const noMac = () => assert.fail('only macOS asks Karabiner');
const assignment = (preset, platform = 'ahk') =>
	tapHolds.tapHoldAssignment(
		platform,
		'caps',
		{ tap_hold: { keys: { caps: preset } } },
		labelHelpers(),
		noMac,
		'here'
	);
assert.deepEqual(assignment({ tap_action: 'enter', tap_action_2: 'cut', hold_layer: 'nav' }), {
	tap: [{ key: 'action.enter (here tap)' }, { text: ' / ×2 ' }, { key: 'action.cut (here ×2)' }],
	hold: [{ key: 'tap_hold.hold.nav_layer' }]
});
for (const preset of [{}, { tap_action: '', hold_layer: '', hold_modifier: '' }, { tap_action: 1 }])
	assert.deepEqual(assignment(preset), {
		tap: [{ key: 'tap_hold.tap.none' }],
		hold: [{ key: 'tap_hold.hold.none' }]
	});
const { i18n } = require('../lib/layouts/key-names.cjs');
assert.deepEqual(assignment({ hold_modifier: 'ctrl' }, 'linux').hold, [
	{ key: i18n('ctrl', 'linux') }
]);
assert.deepEqual(assignment({ hold_modifier: 'ctrl + shift' }).hold, [
	{ key: i18n('ctrl', 'ahk') },
	{ text: ' + ' },
	{ key: i18n('shift', 'ahk') }
]);
assert.deepEqual(
	tapHolds.tapHoldAssignment(
		'hs',
		'caps',
		{ hs_tap_hold: { caps: { tap: 'return', hold: 'ctrl', tap_action_2: 'cut' } } },
		labelHelpers(),
		(action, where) => [{ text: `${action} (${where})` }],
		'here'
	),
	{
		tap: [{ text: 'return (here tap)' }, { text: ' / ×2 ' }, { text: 'cut (here ×2)' }],
		hold: [{ text: 'ctrl (here hold)' }]
	}
);

/** The macOS label of an action, with the registry holding only the given keys. */
const karabiner = (action, known = []) =>
	tapHolds.createKarabinerLabels(
		labelHelpers((key) => !key.startsWith('sg_actions.') || known.includes(key))
	)(action, 'here');
assert.deepEqual(karabiner('return', ['sg_actions.enter']), [{ key: 'sg_actions.enter' }]);
assert.deepEqual(karabiner('cut', ['sg_actions.cut']), [{ key: 'sg_actions.cut' }]);
const [CMD, SHIFT] = ['cmd', 'shift'].map((id) => ({ key: i18n(id, 'hs') }));
assert.deepEqual(karabiner('sticky_cmd_shift', ['sg_actions.sticky_cmd_shift']), [
	{ template: 'sg_actions.sticky_cmd_shift', args: [[CMD, { text: ' + ' }, SHIFT]] }
]);
assert.deepEqual(karabiner('sticky_hyper', ['sg_actions.sticky_hyper']), [
	{ key: 'sg_actions.sticky_hyper' }
]);
assert.deepEqual(karabiner('shift'), [SHIFT], 'a modifier set names its modifiers');
assert.deepEqual(karabiner('layer'), [{ key: 'tap_hold.hold.nav_layer' }]);
{
	const { readFileSync } = fs;
	const catalogue = [
		{ id: 'short', short_label: 'Short', label: 'Long' },
		{ id: 'long', label: 'Long' },
		{ id: 'empty', label: '' },
		{ id: 'number', label: 3 },
		{ id: 'bare', modifiers: 'cmd', hold_layer: 3, label: 'Bare' },
		{ id: 'sticky_cmd', label: 'Sticky' }
	];
	fs.readFileSync = (file, ...rest) =>
		String(file).endsWith('actions.json')
			? JSON.stringify(catalogue)
			: String(file).endsWith('actions.toml')
				? ''
				: readFileSync(file, ...rest);
	try {
		assert.deepEqual(karabiner('short'), [{ text: 'Short' }]);
		assert.deepEqual(karabiner('long'), [{ text: 'Long' }]);
		assert.deepEqual(karabiner('bare'), [{ text: 'Bare' }]);
		assert.deepEqual(karabiner('sticky_cmd'), [{ text: 'Sticky' }]);
		for (const action of ['empty', 'number', 'absent'])
			assert.throws(() => karabiner(action), {
				message: `here: Karabiner action ${action} has no label`
			});
	} finally {
		fs.readFileSync = readFileSync;
	}
}

console.log('onboarding page parts: ok');
