// tools/test/test-editor-mutation-targetexport.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Target Export Behaviour Tests
 * DESCRIPTION:
 * Calls LayoutTargetExport the way the editor and the repository tool do, with a
 * stand-in KLC generator that records what it is given and answers what each
 * check needs: the XKB request, files and report, the KLC admission rules, its
 * report, and the MSKLC byte encoding. Reserved characters are kbd.h's
 * WCH_NONE, WCH_DEAD and WCH_LGTR.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const vm = require('node:vm');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { loadEditorPackage, runScript, SRC } = require('./lib/layout-editor-package.cjs');

loadEditorPackage();
runScript(path.join(SRC, 'web', 'layout_composer', 'target_export.js'));
const E = vm.runInThisContext('LayoutTargetExport');
const clone = (value) => JSON.parse(JSON.stringify(value));

const NOT_GIVEN = Symbol('no details');
/** The call must refuse with this reason, and these details or none. */
function refused(call, reason, details = NOT_GIVEN) {
	assert.throws(call, (error) => {
		assert(error instanceof E.TargetExportError, String(error));
		assert.equal(error.name, 'TargetExportError');
		assert.equal(error.message, reason);
		if (details === NOT_GIVEN) assert(!('details' in error), 'no details');
		else assert.deepEqual(clone(error.details), details);
		return true;
	});
}

// ============================
// ======= 1/ XKB request =====
// ============================

const ASSETS = {
	keycodes: { keys: ['k'] },
	keysyms: { keysyms: { a: 'a' }, locale_extended_prefixes: ['x_'] },
	template: 'TEMPLATE',
	types: 'TYPES'
};
const document = (more = {}) => ({ layout: { id: 'probe', name: 'Probe name' }, ...more });
const shared = {
	keycodes: ASSETS.keycodes,
	keysyms: { a: 'a' },
	locale_extended_prefixes: ['x_'],
	template: 'TEMPLATE',
	types: 'TYPES'
};

{
	const request = E.xkbRequest(document(), { canonical: { c: 1 }, convention: 'iso' }, ASSETS);
	assert.deepEqual(request, {
		id: 'probe',
		description: 'Probe name',
		input: {
			canonical: { c: 1 },
			convention: 'iso',
			layout_id: 'probe',
			display_name: 'Probe name',
			...shared
		}
	});
}
{
	// The export metadata wins over the layout's, and a preserved import goes as XML.
	const request = E.xkbRequest(
		document({ exports: { linux: { name: 'other_1', description: 'Été (é)' } } }),
		{ text: '<keyboard/>', convention: 'ansi', plan: { level5: null } },
		ASSETS
	);
	assert.deepEqual(request.input, {
		xml: '<keyboard/>',
		convention: 'ansi',
		layout_id: 'other_1',
		display_name: 'Été (é)',
		...shared
	});
	assert.equal(request.id, 'other_1');
}
assert.equal(E.xkbRequest(document({ exports: {} }), { plan: {}, text: 'x' }, ASSETS).id, 'probe');

const LEVEL5 = {
	modifier: 'nav',
	mode: 'held',
	keys: [
		{ key: 'CapsLock', xkb: 'CAPS', keysym: 'ISO_Level5_Shift' },
		{ key: 'ContextMenu', xkb: 'MENU', keysym: 'ISO_Level5_Shift' }
	]
};
assert.deepEqual(
	E.xkbRequest(document(), { canonical: {}, plan: { level5: LEVEL5 } }, ASSETS).input.level5,
	{
		keys: [
			{ xkb: 'CAPS', keysym: 'ISO_Level5_Shift' },
			{ xkb: 'MENU', keysym: 'ISO_Level5_Shift' }
		]
	}
);

for (const name of ['', 'A', '1a', '_a', 'a-b', 'a b', 'aB'])
	refused(
		() => E.xkbRequest(document({ exports: { linux: { name } } }), { text: '' }, ASSETS),
		'exports.linux.name must be a source identifier'
	);
for (const bad of ['"', '\\', '\u0000', 'a\n', '\u001f', '\u007f', '\u009f'])
	refused(
		() =>
			E.xkbRequest(
				document({ exports: { linux: { description: `d${bad}` } } }),
				{ text: '' },
				ASSETS
			),
		'exports.linux.description contains an unsupported XKB string character'
	);
assert.equal(
	E.xkbRequest(document({ exports: { linux: { description: ' ~\u00a0' } } }), { text: '' }, ASSETS)
		.description,
	' ~\u00a0'
);

// ============================
// ======= 2/ XKB files =======
// ============================

const OUTPUT = {
	ok: true,
	symbols: 'SYMBOLS',
	compose: 'COMPOSE',
	types: 'OUTTYPES',
	projection: { levels: 7, empty: ['x'] },
	system_key_codes: [36, 48]
};
const REQUEST = { id: 'probe', description: 'Probe name' };

refused(() => E.xkbFiles({}, REQUEST, { ok: false, reason: 'lua says no', at: 3 }), 'lua says no', {
	ok: false,
	reason: 'lua says no',
	at: 3
});

for (const target of [{ omitted: [{ path: 'p' }] }, { omitted: [], plan: { level5: LEVEL5 } }]) {
	const level5 = target.plan ? LEVEL5 : null;
	const { report, files } = E.xkbFiles(target, REQUEST, OUTPUT);
	const { limitations, ...rest } = report;
	assert.deepEqual(rest, {
		target: 'linux',
		status: 'partial',
		artifact: 'xkb',
		reason: level5 ? 'eleven_level_character_projection' : 'seven_level_character_projection',
		blockers: [],
		omitted: target.omitted,
		name: 'probe',
		description: 'Probe name',
		level5,
		levels: 7,
		empty: ['x'],
		system_key_codes: [36, 48]
	});
	// Each known loss is disclosed, the fifth level's when there is one.
	const DISCLOSED = [
		/^Only the character-key table is generated.*system\/keypad codes keep their installed behavior/,
		/^Option, right Alt and Kana map to AltGr; Linux Alt, Control and Super use the Command/,
		/shortcut_key is written on that level.*Ctrl\+Alt included.*AltGr/,
		...(level5
			? [
					/^nav holds the fifth level: CapsLock, ContextMenu type ISO_Level5_Shift and no longer act as their own modifier\.$/
				]
			: []),
		/^Listed empty cells emit NoSymbol.*key disabling is not compiled/,
		/^Listed unbound character actions use the converter Unicode keysym fallback/,
		/^Listed unreachable actions.*left out with their dead-key transitions/,
		/^XCompose requires client support.*not certified/,
		/^Registry-specific keysym hints.*outside this source export/
	];
	assert.equal(limitations.length, DISCLOSED.length);
	DISCLOSED.forEach((expected, i) => assert.match(limitations[i], expected));
	assert.deepEqual(files.slice(0, 3), [
		{ path: 'probe.xkb', text: 'SYMBOLS' },
		{ path: 'probe.XCompose', text: 'COMPOSE' },
		{ path: 'xkb_types.txt', text: 'OUTTYPES' }
	]);
	assert.equal(files.length, 4);
	assert.equal(files[3].path, 'export.json');
	assert.equal(files[3].text, `${JSON.stringify(report, null, 2)}\n`);
}
assert.equal(E.xkbFiles({ omitted: [], plan: {} }, REQUEST, OUTPUT).report.level5, null);

// ================================
// ======= 3/ KLC metadata ========
// ================================

const WINDOWS = { locale: 'fr-FR', layout_id: '0000040c', dll_name: 'kbdprobe' };
const klcDocument = (windows = {}, layout = {}) => ({
	layout: { id: 'probe', name: 'Probe', ...layout },
	exports: { windows: { ...WINDOWS, ...windows } }
});

assert.deepEqual(E.klcMetadata(klcDocument()), {
	...WINDOWS,
	name: 'Probe',
	author: '',
	description: 'Probe'
});
assert.deepEqual(
	E.klcMetadata(
		klcDocument({ layout_id: '0000040C' }, { author: 'Someone', description: 'Long text' })
	),
	{
		...WINDOWS,
		layout_id: '0000040C',
		name: 'Probe',
		author: 'Someone',
		description: 'Long text'
	}
);
assert.equal(E.klcMetadata(klcDocument({}, { description: '' })).description, '');

const REQUIRED = 'exports.windows requires locale, layout_id and dll_name';
refused(() => E.klcMetadata({ layout: {} }), REQUIRED);
refused(() => E.klcMetadata({ layout: {}, exports: {} }), REQUIRED);
for (const field of ['locale', 'layout_id', 'dll_name'])
	refused(() => E.klcMetadata(klcDocument({ [field]: '' })), REQUIRED);

for (const dll_name of ['1abc', 'Abc', 'abcdefghi', 'ab_c', 'ab-'])
	refused(
		() => E.klcMetadata(klcDocument({ dll_name })),
		'exports.windows.dll_name must contain 1 to 8 lowercase letters/digits'
	);
for (const dll_name of ['a', 'abcdefg8'])
	assert.equal(E.klcMetadata(klcDocument({ dll_name })).dll_name, dll_name);

for (const layout_id of ['00000000', 'x0000040c', '0000040cx', 'a001040c', '000040c', '0000040g'])
	refused(
		() => E.klcMetadata(klcDocument({ layout_id })),
		'exports.windows.layout_id must be a nonzero language LCID (0000xxxx); custom KLIDs require an installer'
	);

refused(
	() => E.klcMetadata(klcDocument({ locale: 'fr_FR!' })),
	'exports.windows.locale must be a language tag'
);
for (const locale of [5, 'fr"', 'fr\\', 'fr\u0000', 'fr\u001f', 'fr\u007f', 'fr\u009f'])
	refused(
		() => E.klcMetadata(klcDocument({ locale })),
		'exports.windows.locale: unsupported quoted metadata'
	);
for (const field of ['name', 'author', 'description'])
	refused(
		() => E.klcMetadata(klcDocument({}, { [field]: 'a"b' })),
		`layout.${field}: unsupported quoted metadata`
	);

// ===============================
// ======= 4/ KLC export =========
// ===============================

const TABLES = {
	keycodes: {
		keys: [
			{ code: 'KeyA', mac: 0 },
			{ code: 'Backquote', mac: { iso: 10, ansi: 50 } }
		],
		extra_keys: [{ code: 'IntlYen', mac: 93 }]
	},
	physicalKeys: { keys: {} }
};

/** A canonical form of keyMaps given as arrays of keys, one per map set. */
const canonical = (keys, more = {}) => ({
	key_map_sets: [{ id: 's', key_maps: [{ index: 0, keys }] }],
	...more
});

/**
 * A generator that records its input and returns the given model. `cells` maps
 * "modifiers|mac" or "mapIndex|mac" answers of resolveCell.
 */
function fakeGenerator(model = {}, options = {}) {
	const calls = { generate: [], caps: [] };
	return {
		calls,
		generate(layout, context) {
			calls.generate.push({ layout, context });
			if (options.error) throw new Error(options.error);
			return {
				klc: options.klc ?? 'KBD\tx\n',
				model: {
					keys: [
						{ code: 'KeyA', scanCode: 30, vk: 'A', cells: { base: { action: 'used' } } },
						{ code: 'Backquote', scanCode: 41, vk: 'OEM_7', cells: {} },
						{ code: 'IntlYen', scanCode: 125, vk: 'OEM_8', cells: {} }
					],
					omitted: [],
					deadKeys: [{ state: 'dead' }],
					columns: [
						{ klc: 0, mac: [] },
						{ klc: 1, mac: ['shift'] }
					],
					ligatures: [1, 2],
					shortcutKeys: { carried: [], refused: [], displaced: [] },
					...model
				}
			};
		},
		indexLayout: (layout) => ({ indexed: layout }),
		keyMapIndex: (layout, pressed) => ({ layout, pressed: pressed.join('+') }),
		resolveCell(layout, index, mac) {
			assert.deepEqual(index.layout, layout);
			calls.caps.push(`${index.pressed}|${mac}`);
			const answer = (options.cells || {})[`${index.pressed}|${mac}`];
			return answer ?? { kind: 'none' };
		}
	};
}
const TARGET = { convention: 'iso', omitted: [] };
const run = (
	form,
	Windows = fakeGenerator(),
	target = TARGET,
	doc = klcDocument(),
	tables = TABLES
) => E.klcExport(doc, target, form, tables, Windows);

// What the generator is given.
{
	const Windows = fakeGenerator();
	const form = canonical([{ code: 0, output: 'a' }]);
	const plan = {
		modifier_bits: [{ modifier: 'nav', bit: 'roya', key: 'CapsLock', vk: 'OEM_FJ_ROYA' }],
		shortcut_keys: [{ key: 'KeyA', shortcut_key: 'KeyQ' }]
	};
	const result = run(form, Windows, { convention: 'ansi', omitted: [], plan });
	assert.equal(Windows.calls.generate[0].layout, form);
	assert.deepEqual(Windows.calls.generate[0].context, {
		meta: {
			name: 'Probe',
			author: '',
			version: '1.0.0',
			licence: '',
			keycode_convention: 'ansi'
		},
		spec: {
			dll_name: 'kbdprobe',
			language_id: '040C',
			locale_name: 'fr-FR',
			language_name: 'French (France)',
			layout_text: 'Probe',
			layout_description: 'Probe'
		},
		keycodes: TABLES.keycodes,
		physicalKeys: TABLES.physicalKeys,
		sourceRel: 'layout-source:probe',
		modifierBits: plan.modifier_bits,
		shortcutKeys: plan.shortcut_keys
	});
	assert.deepEqual(result.report.modifier_bits, plan.modifier_bits);
	assert(
		result.report.limitations.includes(
			'nav holds the roya bit: CapsLock types VK_OEM_FJ_ROYA and no longer acts as its own key.'
		)
	);
}
for (const plan of [undefined, {}]) {
	const Windows = fakeGenerator();
	const { report } = run(canonical([]), Windows, { ...TARGET, plan });
	const { context } = Windows.calls.generate[0];
	assert.deepEqual(
		[context.modifierBits, context.shortcutKeys, report.modifier_bits],
		[[], [], []]
	);
}

// The whole report of a plain export.
{
	const doc = klcDocument({ layout_id: '0000040C' });
	const form = canonical(
		[
			{ code: 0, output: 'a' },
			{ code: 10, action: 'used' },
			{ code: 93 },
			{ code: 115, output: '\u0001' },
			{ code: 36, output: '\r' },
			{ code: 48 },
			{ code: 71, output: '' }
		],
		{ actions: [{ id: 'used', whens: [{ state: 'none', output: 'u' }] }] }
	);
	form.key_map_sets.push({
		id: 't',
		key_maps: [{ index: 3, keys: [{ code: 36, output: '\n' }] }]
	});
	const Windows = fakeGenerator(
		{},
		{
			klc: 'THE KLC\n',
			cells: {
				'control|0': { kind: 'text', text: 'c' },
				'command|10': { kind: 'text', text: 'd' }
			}
		}
	);
	const omitted = [{ path: 'x', reason: 'y' }];
	const result = run(form, Windows, { convention: 'iso', omitted }, doc);
	const { limitations, uncompiled_modifiers, ...report } = result.report;
	assert.deepEqual(report, {
		target: 'windows',
		status: 'partial',
		artifact: 'klc',
		reason: 'msklc_character_columns',
		blockers: [],
		omitted,
		name: 'kbdprobe',
		locale: 'fr-FR',
		language_lcid: '0000040c',
		artifact_version: '1.0.0',
		columns: [
			{ shift_state: 0, source_modifiers: [] },
			{ shift_state: 1, source_modifiers: ['shift'] }
		],
		modifier_bits: [],
		system_keys: [
			{
				code: 36,
				source_mappings: [
					{ set: 's', map: 0, output: '\r' },
					{ set: 't', map: 3, output: '\n' }
				]
			},
			{ code: 48, source_mappings: [{ set: 's', map: 0, output: undefined }] },
			{ code: 71, source_mappings: [{ set: 's', map: 0, output: '' }] },
			{ code: 115, source_mappings: [{ set: 's', map: 0, output: '\u0001' }] }
		],
		character_keys: 3,
		virtual_keys: [
			{ key: 'KeyA', scan_code: 30, virtual_key: 'A' },
			{ key: 'Backquote', scan_code: 41, virtual_key: 'OEM_7' },
			{ key: 'IntlYen', scan_code: 125, virtual_key: 'OEM_8' }
		],
		shortcut_keys: { carried: [], displaced: [] },
		dead_keys: 1,
		ligatures: 2
	});
	// Every Control or Command combination keeps its source cells for review.
	const COMBINATIONS = [];
	for (let mask = 0; mask < 32; mask++)
		if (mask & 24)
			COMBINATIONS.push(
				['shift', 'caps', 'option', 'control', 'command'].filter((_, bit) => mask & (1 << bit))
			);
	assert.equal(COMBINATIONS.length, 24);
	assert.deepEqual(
		uncompiled_modifiers.map((entry) => entry.modifiers),
		COMBINATIONS
	);
	for (const entry of uncompiled_modifiers) {
		assert.equal(entry.source_map_index.pressed, entry.modifiers.join('+'));
		const only = entry.modifiers.join();
		const expected =
			only === 'control'
				? [{ key: 'KeyA', code: 0, kind: 'text', text: 'c' }]
				: only === 'command'
					? [{ key: 'Backquote', code: 10, kind: 'text', text: 'd' }]
					: [];
		assert.deepEqual(entry.source_cells, expected, only);
	}
	const DISCLOSED = [
		/^Ctrl and Shift\+Ctrl cells are left empty.*source Command mappings are not compiled/,
		/^Virtual keys follow the existing generator allocation/,
		/^Listed system\/keypad mappings are not compiled.*decimal point/,
		/^KLC uses a language LCID.*not certified/,
		/^No DLL or installer is produced.*starts at version 1\.0/
	];
	assert.equal(limitations.length, DISCLOSED.length);
	DISCLOSED.forEach((expected, i) => assert.match(limitations[i], expected));
	assert.equal(result.klc, 'THE KLC\n');
	assert.deepEqual(result.files[0], { path: 'kbdprobe.klc', text: 'THE KLC\n' });
	assert.equal(result.files[1].path, 'export.json');
	assert.equal(result.files[1].text, `${JSON.stringify(result.report, null, 2)}\n`);
	assert.equal(result.files.length, 2);
}
// The KLC language name is English on every machine, a French one included
// (Node reads its default locale from the environment at start).
{
	const script = `
		const vm = require('node:vm');
		const loader = require(${JSON.stringify(path.join(__dirname, 'lib', 'layout-editor-package.cjs'))});
		loader.loadEditorPackage();
		loader.runScript(require('node:path').join(loader.SRC, 'web', 'layout_composer', 'target_export.js'));
		const Stop = new Error('seen');
		try {
			vm.runInThisContext('LayoutTargetExport').klcExport(
				${JSON.stringify(klcDocument())}, { convention: 'iso', omitted: [] }, {},
				{ keycodes: { keys: [] } },
				{ generate: (form, context) => { process.stdout.write(context.spec.language_name); throw Stop; } }
			);
		} catch (error) {
			if (error.message !== 'seen') throw error;
		}`;
	const child = spawnSync(process.execPath, ['-e', script], {
		encoding: 'utf8',
		env: { ...process.env, LANG: 'fr_FR.UTF-8', LC_ALL: 'fr_FR.UTF-8' }
	});
	assert.equal(child.status, 0, child.stderr);
	assert.equal(child.stdout, 'French (France)');
}
// Tables without JIS/ABNT keys place only the others.
{
	const tables = { keycodes: { keys: TABLES.keycodes.keys }, physicalKeys: {} };
	const Windows = fakeGenerator({}, { cells: {} });
	const { report } = run(canonical([]), Windows, TARGET, klcDocument(), tables);
	assert(Windows.calls.caps.every((call) => /\|(0|10)$/.test(call)));
	assert(report.uncompiled_modifiers.every((entry) => entry.source_cells.length === 0));
}
// A form without any list is an empty layout.
run({});
run({ key_map_sets: [{ id: 's' }] });
run({ key_map_sets: [{ id: 's', key_maps: [{ index: 0 }] }] });
run({ actions: 'none', terminators: {}, key_map_sets: {} });

// Characters on a placed key.
for (const control of ['\u0000', '\u001f', '\u007f', '\u009f', 'a\t'])
	refused(() => run(canonical([{ code: 0, output: control }])), 'control_output_on_character_key', {
		code: 0
	});
for (const reserved of ['\uf000', '\uf001', 'a\uf002'])
	refused(() => run(canonical([{ code: 10, output: reserved }])), 'reserved_windows_character', {
		code: 10
	});
run(canonical([{ code: 0, output: ' \u00a0\uefff\uf003' }]));
// The key left of 1 is code 50 on an ANSI Mac.
refused(
	() =>
		run(canonical([{ code: 50, output: '\t' }]), fakeGenerator(), {
			...TARGET,
			convention: 'ansi'
		}),
	'control_output_on_character_key',
	{ code: 50 }
);
// Character keys outside the placed ones are refused, the keypad's (65 to 92) kept.
for (const code of [64, 93 + 1, 50]) {
	refused(() => run(canonical([{ code, output: 'x' }])), 'unplaced_character_key', { code });
	refused(() => run(canonical([{ code, action: 'a' }])), 'unplaced_character_key', { code });
}
for (const code of [65, 92]) {
	const { report } = run(
		canonical([
			{ code, output: 'x' },
			{ code, action: 'kp' }
		]),
		fakeGenerator()
	);
	assert.deepEqual(report.system_keys, [
		{
			code,
			source_mappings: [
				{ set: 's', map: 0, output: 'x' },
				{ set: 's', map: 0, action: 'kp' }
			]
		}
	]);
}

// An unplaced key with an empty output types nothing, outside the keypad too.
run(canonical([{ code: 117, output: '' }]));

// Actions and terminators.
const withActions = (actions, more = {}) => canonical([], { actions, ...more });
const NONE = { state: 'none', output: 'n' };
refused(() => run(withActions([{ id: 'a\n', whens: [NONE] }])), 'control_action_identifier');
for (const whens of [undefined, [], [{ state: 'dead', output: 'x' }]])
	refused(() => run(withActions([{ id: 'a', whens }])), 'action_without_neutral_transition', {
		action: 'a'
	});
refused(
	() => run(withActions([{ id: 'used', whens: [NONE, { state: 'd\n', output: 'x' }] }])),
	'control_state_identifier'
);
refused(
	() => run(withActions([{ id: 'used', whens: [{ state: 'none', next: 'd\n' }] }])),
	'control_state_identifier'
);
refused(
	() => run(withActions([{ id: 'used', whens: [{ state: 'none', output: '\b' }] }])),
	'control_output_in_action',
	{ action: 'used' }
);
refused(
	() => run(withActions([{ id: 'used', whens: [{ state: 'none', output: '\uf001' }] }])),
	'reserved_windows_character',
	{ action: 'used' }
);
for (const terminator of [
	{ state: 'd\n', output: 'x' },
	{ state: 'dead', output: '\n' }
])
	refused(() => run(canonical([], { terminators: [terminator] })), 'control_terminator');
refused(
	() => run(canonical([], { terminators: [{ state: 'dead', output: '\uf000' }] })),
	'reserved_windows_character',
	{ state: 'dead' }
);
run(canonical([], { terminators: [{ state: 'dead', output: '^' }] }));
// A transition may lead to another dead state.
run(withActions([{ id: 'used', whens: [{ state: 'none', next: 'dead' }] }]));

// What the generator refuses or cannot carry.
refused(() => run(canonical([]), fakeGenerator({}, { error: 'CAPLOKALTGR' })), 'CAPLOKALTGR');
refused(() => run(canonical([]), fakeGenerator({ keys: [] })), 'no_exportable_character_keys');
refused(
	() => run(canonical([]), fakeGenerator({ omitted: [{ state: 'z' }] })),
	'unrepresentable_dead_transitions',
	[{ state: 'z' }]
);
refused(
	() => run(withActions([{ id: 'used', whens: [NONE, { state: 'lost', output: 'x' }] }])),
	'unrepresented_dead_state',
	{ action: 'used', state: 'lost' }
);
// A stateful action must sit on a key; a plain one need not.
run(
	withActions([
		{ id: 'used', whens: [NONE, { state: 'dead', output: 'x' }] },
		{ id: 'loose', whens: [NONE] }
	])
);
refused(
	() =>
		run(
			withActions([
				{ id: 'loose', whens: [NONE, { state: 'dead', output: 'x' }] },
				{ id: 'used', whens: [NONE] },
				{ id: 'loose2', whens: [{ state: 'dead', output: 'y' }, NONE] }
			])
		),
	'unbound_stateful_actions',
	['loose', 'loose2']
);

// A key the generator left out must type nothing under Caps Lock.
{
	const keys = [{ code: 'KeyA', scanCode: 30, vk: 'A', cells: {} }];
	const quiet = fakeGenerator({ keys });
	run(canonical([]), quiet);
	assert.deepEqual(
		quiet.calls.caps.filter((call) => /^(caps|shift\+caps)\|/.test(call)),
		['caps|10', 'shift+caps|10', 'caps|93', 'shift+caps|93']
	);
	for (const [pressed, modifiers] of [
		['caps', ['caps']],
		['shift+caps', ['shift', 'caps']]
	])
		refused(
			() =>
				run(
					canonical([]),
					fakeGenerator({ keys }, { cells: { [`${pressed}|10`]: { kind: 'text', text: 'Q' } } })
				),
			'unrepresented_caps_character_key',
			{ key: 'Backquote', modifiers, source: { kind: 'text', text: 'Q' } }
		);
}

// Shortcut keys: what was carried, displaced or refused is said.
{
	const shortcutKeys = {
		carried: [{ key: 'KeyA', shortcut_key: 'KeyQ', vk: 'Q' }],
		refused: [{ key: 'KeyB', reason: 'no_virtual_key' }],
		displaced: [{ key: 'KeyQ', vk: 'A', by: 'KeyA' }]
	};
	const omitted = [{ path: 'first', reason: 'r' }];
	const { report } = run(canonical([]), fakeGenerator({ shortcutKeys }), { ...TARGET, omitted });
	assert.deepEqual(report.omitted, [
		{ path: 'first', reason: 'r' },
		{ path: 'keys.KeyB.shortcut_key', reason: 'no_virtual_key_in_klc' },
		{ path: 'keys.KeyA.shortcut_key', reason: 'shortcut_key_displaces_virtual_key_in_klc' }
	]);
	assert.deepEqual(report.shortcut_keys, {
		carried: [{ key: 'KeyA', shortcut_key: 'KeyQ', virtual_key: 'Q' }],
		displaced: [{ key: 'KeyQ', virtual_key: 'A', by: 'KeyA' }]
	});
	assert(
		report.limitations.includes(
			'KeyA sends VK_Q, the virtual key of KeyQ: its Ctrl, Alt and Win shortcuts act as that key.'
		)
	);
	assert(
		report.limitations.includes(
			'KeyQ gave its virtual key to KeyA and sends VK_A: its own Ctrl, Alt and Win shortcuts act as that virtual key.'
		)
	);
}

// ===============================
// ======= 5/ MSKLC bytes ========
// ===============================

const text = 'KBD\té€😀\n\nEND\n';
const bytes = E.encodeKlc(text);
assert(bytes instanceof Uint8Array);
assert.deepEqual(
	Buffer.from(bytes),
	Buffer.from(`\ufeff${text.split('\n').join('\r\n')}`, 'utf16le')
);
assert.deepEqual([...E.encodeKlc('')], [0xff, 0xfe]);

console.log('[OK] editor mutation: target export');
