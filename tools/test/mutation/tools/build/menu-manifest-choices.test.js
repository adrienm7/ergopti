// tools/test/mutation/tools/build/menu-manifest-choices.test.js

/**
 * ==============================================================================
 * MODULE: Menu Choice Rows Mutation Suite
 * DESCRIPTION:
 * Pins projectChoices() of build-menu-manifest.js: the values and
 * labels each choice row gains, from its enum feature or from each registered
 * owner, and every row the build refuses, read by its message.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';

import { KEY, loadMenuBuilder, TIMING } from './lib/menu-manifest.js';

const ALL = ['ahk', 'hs', 'linux'];
const builder = loadMenuBuilder();

/** One feature block of the manifest, given its dotted path and its fields. */
function block(path, fields) {
	const at = path.lastIndexOf('.');
	const lines = Object.entries(fields).map(([key, value]) => `${key} = ${JSON.stringify(value)}`);
	return [`[[features.${path.slice(0, at)}]]`, `id = "${path.slice(at + 1)}"`, ...lines, ''].join(
		'\n'
	);
}

const MODE = block('a.b.mode', { type: 'enum', enum_values: ['x', 'y', 'z'], platforms: ALL });

/** Projects one row; undefined fields are removed first. */
function project(fields, raw = MODE, run = builder) {
	const row = Object.fromEntries(
		Object.entries({ type: 'choice', id: 'mode', path: 'a.b.mode', i18n: 'm', ...fields }).filter(
			([, value]) => value !== undefined
		)
	);
	run.projectChoices({ main: [row] }, raw);
	return row;
}

/** Checks that a row is refused with this message, after its place. */
function refuses(fields, message, raw) {
	assert.throws(() => project(fields, raw), { message: `menu.main choice "mode"${message}` });
}

test('a choice row gains its enum values, labelled below its own key', () => {
	assert.deepEqual(project({}), {
		type: 'choice',
		id: 'mode',
		path: 'a.b.mode',
		i18n: 'm',
		choices: [
			{ value: 'x', i18n: 'm.x' },
			{ value: 'y', i18n: 'm.y' },
			{ value: 'z', i18n: 'm.z' }
		]
	});
	assert.deepEqual(project({}, MODE.replaceAll('\n', '\r\n')).choices.length, 3);
});

test('a declared subset keeps its order and an explicit label prefix', () => {
	const row = project({ choice_values: ['z', 'x'], choice_label_prefix: 'other_' });
	assert.deepEqual(row.choices, [
		{ value: 'z', i18n: 'other_z' },
		{ value: 'x', i18n: 'other_x' }
	]);
	assert.deepEqual(Object.keys(row), ['type', 'id', 'path', 'i18n', 'choices']);
});

test('other rows and tables are left alone', () => {
	const menu = {
		order: 'text',
		table: { type: 'choice' },
		main: [null, 'choice', { type: 'label', path: 'nowhere' }, { type: 'choice', id: 'mode' }]
	};
	Object.assign(menu.main[3], { path: 'a.b.mode', i18n: 'm' });
	builder.projectChoices(menu, MODE);
	assert.deepEqual(menu.main.slice(0, 3), [null, 'choice', { type: 'label', path: 'nowhere' }]);
	assert.deepEqual(menu.table, { type: 'choice' });
	// Only a table is a row: anything else is left to the availability rules.
	const other = Object.assign(() => {}, { type: 'choice' });
	assert.equal(builder.projectChoices({ main: [other] }, MODE), undefined);
	assert.equal(menu.main[3].choices.length, 3);
});

test('the path names an enum feature declared by a whole header line', () => {
	const refusal = ' names "a.b.mode", which is no enum feature';
	refuses({}, refusal, '');
	refuses(
		{},
		refusal,
		block('a.b.mode', { type: 'number', enum_values: ['x', 'y'], platforms: ALL })
	);
	refuses({}, refusal, block('a.b.other', { type: 'enum' }));
	refuses({}, refusal, `# ${MODE.replaceAll('\n', '\n# ')}`);
	// A header after some indentation is no feature header, and TOML reads it as its own table.
	refuses({}, refusal, ` ${MODE}`);
	refuses({}, refusal, MODE.replace(']]', ']] # note'));
});

test('a row may not list its choices nor miss its label', () => {
	refuses({ choices: [] }, ' lists its choices by hand; they come from the feature');
	for (const i18n of [undefined, '', 5]) refuses({ i18n }, ' has no i18n key');
});

test('the feature exists on every platform that shows the row', () => {
	const enumeration = (platforms) =>
		block('a.b.mode', {
			type: 'enum',
			enum_values: ['x', 'y'],
			...(platforms === undefined ? {} : { platforms })
		});
	for (const platforms of [undefined, 'ahk'])
		assert.throws(() => project({}, enumeration(platforms)), {
			message: '"a.b.mode" must declare its platforms to back a choice row'
		});
	assert.equal(project({ platforms: ['hs'] }, enumeration(['hs'])).choices.length, 2);
	for (const missing of ALL) {
		const others = ALL.filter((platform) => platform !== missing);
		const refusal = ` is shown on ${missing}, where "a.b.mode" does not exist`;
		// A row without platforms is shown everywhere.
		refuses({}, refusal, enumeration(others));
		refuses({ platforms: [others[0], missing] }, refusal, enumeration(others));
		assert.equal(project({ platforms: others }, enumeration(others)).choices.length, 2);
	}
});

test('a label prefix is a non-empty text', () => {
	for (const choice_label_prefix of ['', 5, null])
		refuses({ choice_label_prefix }, ': choice_label_prefix must be a non-empty locale-key prefix');
});

test('show_current_choice is a boolean', () => {
	for (const show_current_choice of [true, false])
		assert.equal(project({ show_current_choice }).show_current_choice, show_current_choice);
	for (const show_current_choice of ['true', 1, null])
		refuses({ show_current_choice }, ': show_current_choice must be a boolean');
});

test('a placeholder is one token, and only with the current choice shown', () => {
	const refusal = ': current_choice_placeholder needs one token and show_current_choice';
	const shown = { show_current_choice: true };
	for (const token of ['{1}', '{10}', '{123}', '{a}', '{value_2}'])
		assert.equal(
			project({ ...shown, current_choice_placeholder: token }).current_choice_placeholder,
			token
		);
	for (const token of [
		'',
		'1',
		'{}',
		'{0}',
		'{01}',
		'{1x}',
		'{A}',
		'{aB}',
		'{_a}',
		' {1}',
		'{1} ',
		'{1}{2}',
		5,
		['{1}']
	])
		refuses({ ...shown, current_choice_placeholder: token }, refusal);
	refuses({ current_choice_placeholder: '{1}' }, refusal);
	refuses({ show_current_choice: false, current_choice_placeholder: '{1}' }, refusal);
});

test('a joined label is true, with the current choice shown and no placeholder', () => {
	const refusal =
		': current_choice_label_value is true, with show_current_choice and no placeholder';
	const joined = { show_current_choice: true, current_choice_label_value: true };
	assert.equal(project(joined).current_choice_label_value, true);
	refuses({ ...joined, current_choice_label_value: false }, refusal);
	refuses({ ...joined, show_current_choice: undefined }, refusal);
	refuses({ ...joined, show_current_choice: false }, refusal);
	refuses({ ...joined, current_choice_placeholder: '{1}' }, refusal);
});

test('the values are two or more different values of the enum', () => {
	const refusal = ': choice_values must be a unique enum subset with at least two values';
	assert.equal(project({ choice_values: ['x', 'y'] }).choices.length, 2);
	for (const choice_values of [
		[],
		['x'],
		['x', 'x'],
		['x', 'w'],
		['w', 'x'],
		'xy',
		null,
		{ length: 2, size: 2 }
	])
		refuses({ choice_values }, refusal);
	refuses({}, refusal, block('a.b.mode', { type: 'enum', platforms: ALL }));
	refuses({}, refusal, block('a.b.mode', { type: 'enum', enum_values: ['x'], platforms: ALL }));
});

test('the fields of the former log-level selector are refused', () => {
	for (const retired of ['choice_label_kind', 'choice_icons'])
		refuses({ [retired]: false }, `: ${retired} was retired with the log-level selector`);
});

/** A numeric feature block. */
const numeric = (path, fields) => block(path, { type: 'number', ...fields });

/** The registries whose values are the presets of a number feature. */
const NUMERIC = {
	'caps_word.idle_timeout': {
		path: KEY.SHORTCUTS_CAPS_WORD_IDLE_TIMEOUT_SECONDS,
		message:
			'caps_word.idle_timeout: presets need ascending whole seconds from 0 containing the defaults',
		values: [0, 5, 60],
		choices: [
			{ value: 0, i18n: 'menu.caps_word.idle_timeout_never' },
			{ value: 5, i18n: 'menu.caps_word.idle_timeout_unit', label_prefix: '5 ' },
			{ value: 60, i18n: 'menu.caps_word.idle_timeout_unit', label_prefix: '60 ' }
		],
		refused: [[0], [], [5, 60], [0, 5, 5], [0, 60, 5], [0, 5, 60.5], [-1, 0, 5, 60]],
		pair: [0, 5]
	},
	[KEY.HOTSTRINGS_CASCADE_MAX_ARROWS]: {
		path: KEY.HOTSTRINGS_CASCADE_MAX_ARROWS,
		message:
			'hotstrings.cascade_max_arrows: presets need ascending whole numbers from 1 containing the defaults',
		values: [1, 5, 60],
		choices: [
			{ value: 1, i18n: 'menu.hotstrings.cascade_max_arrows_single', label_prefix: '1 ' },
			{ value: 5, i18n: 'menu.hotstrings.cascade_max_arrows_unit', label_prefix: '5 ' },
			{ value: 60, i18n: 'menu.hotstrings.cascade_max_arrows_unit', label_prefix: '60 ' }
		],
		refused: [[1], [], [5, 60], [1, 5, 5], [1, 60, 5], [1, 5, 60.5], [0, 1, 5, 60]],
		pair: [1, 5]
	},
	'hotstrings.idle_reset': {
		path: KEY.HOTSTRINGS_IDLE_RESET_SECONDS,
		message:
			'hotstrings.idle_reset: presets need ascending non-negative values from 0 containing the defaults',
		values: [0, 0.5, 60],
		choices: [
			{ value: 0, i18n: 'menu.hotstrings.idle_reset_off' },
			{ value: 0.5, i18n: 'menu.hotstrings.idle_reset_unit', label_prefix: '0.5 ' },
			{ value: 60, i18n: 'menu.hotstrings.idle_reset_unit', label_prefix: '60 ' }
		],
		refused: [[0], [], [5, 60], [0, 5, 5], [0, 60, 5], [0, 5, '60'], [-1, 0, 5, 60]],
		pair: [0, 5]
	},
	'hotstrings.backspace_restore_window': {
		path: KEY.HOTSTRINGS_BACKSPACE_RESTORE_WINDOW_MS,
		message:
			'hotstrings.backspace_restore_window: presets need ascending positive whole numbers containing the defaults',
		values: [1, 500, 2000],
		choices: [
			{ value: 1, i18n: 'hs_config.unit_ms', label_prefix: '1 ' },
			{ value: 500, i18n: 'hs_config.unit_ms', label_prefix: '500 ' },
			{ value: 2000, i18n: 'hs_config.unit_ms', label_prefix: '2000 ' }
		],
		refused: [[1], [], [0, 500], [1, 5, 5], [1, 60, 5], [1, 5, 60.5]],
		pair: [250, 500]
	},
	'llm.indentation': {
		path: KEY.LLM_DISPLAY_PRED_INDENT,
		field: 'choice_values',
		message:
			'llm.indentation: numeric choices need ordered integral values containing the defaults',
		values: [-2, -1, 0, 1, 2],
		choices: [
			{ value: -2, i18n: 'menu.llm.indent_spaces', label_prefix: '-2 ' },
			{ value: -1, i18n: 'menu.llm.indent_space', label_prefix: '-1 ' },
			{ value: 0, i18n: 'menu.llm.indent_none', label_prefix: '' },
			{ value: 1, i18n: 'menu.llm.indent_space', label_prefix: '+1 ' },
			{ value: 2, i18n: 'menu.llm.indent_spaces', label_prefix: '+2 ' }
		],
		refused: [[0], [], [0, 0], [0, 2], [1, 0], [0.5, 1.5]],
		pair: [0, 1]
	}
};

for (const [registry, owner] of Object.entries(NUMERIC)) {
	const field = owner.field ?? 'preset_values';
	const run = (raw, fields = {}) =>
		project({ path: owner.path, choice_registry: registry, id: registry, ...fields }, raw);
	const feature = (values, fields = {}) =>
		numeric(owner.path, {
			[field]: values,
			default: Array.isArray(values) ? values[0] : 0,
			recommended: Array.isArray(values) ? values.at(-1) : 0,
			...fields
		});

	test(`${registry}: the values are those of its number feature`, () => {
		const row = run(feature(owner.values));
		assert.deepEqual(row, {
			type: 'choice',
			id: registry,
			path: owner.path,
			i18n: 'm',
			choices: owner.choices
		});
		assert.equal(run(feature(owner.pair)).choices.length, 2);
	});

	test(`${registry}: values out of its rule are refused`, () => {
		const refusal = { message: owner.message };
		for (const values of owner.refused) {
			// Defaults the list holds, so only its own shape is at fault.
			const raw = feature(values.length ? values : [0], {
				default: values[0] ?? 0,
				recommended: values[0] ?? 0
			});
			assert.throws(() => run(values.length ? raw : raw.replace('[0]', '[]')), refusal);
		}
		const [first, second] = owner.pair;
		const outside = 7777;
		assert.throws(() => run(feature(owner.pair, { default: outside })), refusal);
		assert.throws(() => run(feature(owner.pair, { recommended: outside })), refusal);
		assert.throws(() => run(''), refusal);
		assert.throws(() => run(feature(owner.pair, { type: 'integer' })), refusal);
		assert.throws(() => run(numeric(owner.path, { default: first, recommended: second })), refusal);
		// A text has a length and items too, but it is no list.
		assert.throws(() => run(feature('01', { default: '0', recommended: '1' })), refusal);
	});
}

test('an idle reset is finite', () => {
	const raw = numeric(KEY.HOTSTRINGS_IDLE_RESET_SECONDS, { default: 0, recommended: 0 });
	for (const last of ['inf', 'nan'])
		assert.throws(
			() =>
				project(
					{ path: KEY.HOTSTRINGS_IDLE_RESET_SECONDS, choice_registry: 'hotstrings.idle_reset' },
					`${raw}preset_values = [0, ${last}]\n`
				),
			{ message: NUMERIC['hotstrings.idle_reset'].message }
		);
});

test('the update channels come from the validated registry, short label and full label', () => {
	const row = project({ path: KEY.UPDATER_CHANNEL, choice_registry: 'updater.channels' });
	assert.deepEqual(row.choices, [
		{ value: 'stable', i18n: 'menu.stable', current_i18n: 'full.stable' },
		{ value: 'dev', i18n: 'menu.dev', current_i18n: 'full.dev' }
	]);
	assert.ok(!Object.hasOwn(row, 'choice_registry'));
});

test('an error of the channel validator names its file', () => {
	const failing = loadMenuBuilder({
		sources: { '/shared/ui/update_channels.js': 'throw new Error("refused registry")' }
	});
	assert.throws(
		() =>
			project({ path: KEY.UPDATER_CHANNEL, choice_registry: 'updater.channels' }, MODE, failing),
		(error) =>
			error.message === 'refused registry' && error.stack.includes('/shared/ui/update_channels.js')
	);
});

for (const [registry, choices] of [
	[
		'updater.check_intervals',
		[
			{ value: 300, i18n: 'menu.about.frequency.5m' },
			{ value: 0, i18n: 'menu.about.frequency.never' }
		]
	],
	[
		'updater.modes',
		[
			{ value: 77, i18n: 'menu.about.update_mode.notify' },
			{ value: 0, i18n: 'menu.about.update_mode.off' }
		]
	]
])
	test(`${registry}: the values come from the timing, once validated`, () => {
		const fields = { path: KEY.UPDATER_CHECK_INTERVAL_SECONDS, choice_registry: registry };
		const run = loadMenuBuilder();
		assert.deepEqual(project(fields, MODE, run).choices, choices);
		assert.deepEqual(
			run.calls.filter(([name]) => name === 'timing'),
			[['timing', TIMING]]
		);
		const refusing = loadMenuBuilder({
			validateTiming: () => {
				throw new Error('bad timing');
			}
		});
		assert.throws(() => project(fields, MODE, refusing), { message: 'bad timing' });
	});

test('a registry is known, owns the path of the row, its values and its labels', () => {
	const channels = { path: KEY.UPDATER_CHANNEL, choice_registry: 'updater.channels' };
	const unknown = ': unknown choice_registry or registry-owned path';
	refuses({ ...channels, choice_registry: 'updater.other' }, unknown);
	refuses({ ...channels, path: KEY.UPDATER_CHECK_INTERVAL_SECONDS }, unknown);
	const owned = ': registry choices own their values, order and label keys';
	refuses({ ...channels, choice_values: ['stable', 'dev'] }, owned);
	refuses({ ...channels, choice_label_prefix: 'x.' }, owned);
	// A registry stands on every platform.
	assert.equal(project({ ...channels, platforms: ALL }).choices.length, 2);
	refuses(
		{ ...channels, platforms: ['bsd'] },
		` is shown on bsd, where "${KEY.UPDATER_CHANNEL}" does not exist`
	);
});

test('a free entry has a command and a label, on a registry row', () => {
	const refusal = ': custom_command and custom_i18n go together on a registry-backed choice';
	const free = {
		path: KEY.UPDATER_CHANNEL,
		choice_registry: 'updater.channels',
		custom_command: 'ask_value_2',
		custom_i18n: 'm.custom'
	};
	const row = project(free);
	assert.equal(row.custom_command, 'ask_value_2');
	assert.equal(row.custom_i18n, 'm.custom');
	assert.equal(project({ ...free, custom_command: 'a' }).custom_command, 'a');
	for (const change of [
		{ custom_command: undefined },
		{ custom_i18n: undefined },
		{ custom_command: '' },
		{ custom_command: 'Ask' },
		{ custom_command: 'xAsk' },
		{ custom_command: 'ask value' },
		{ custom_command: '9ask' },
		{ custom_command: ['ask'] },
		{ custom_command: 'mode' },
		{ custom_i18n: '' },
		{ custom_i18n: 5 },
		{ choice_registry: undefined, path: 'a.b.mode' }
	])
		refuses({ ...free, ...change }, refusal);
});

test('a unit belongs to a free entry', () => {
	const refusal = ": custom_unit_i18n names the free entry's unit key";
	const free = {
		path: KEY.UPDATER_CHANNEL,
		choice_registry: 'updater.channels',
		custom_command: 'ask',
		custom_i18n: 'm.custom',
		custom_unit_i18n: 'm.unit'
	};
	assert.equal(project(free).custom_unit_i18n, 'm.unit');
	refuses({ ...free, custom_unit_i18n: '' }, refusal);
	refuses({ ...free, custom_unit_i18n: 5 }, refusal);
	refuses({ custom_unit_i18n: 'm.unit' }, refusal);
});
