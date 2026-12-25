// tools/test/editor-package/targetexport-klc.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Target Export Tests, KLC Metadata and Report
 * DESCRIPTION:
 * Checks the Windows metadata LayoutTargetExport admits, what it gives a
 * stand-in KLC generator, the report of an export and the MSKLC byte encoding.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { E, refused, WINDOWS, klcDocument } = require('../lib/editor-mutation-targetexport.cjs');
const {
	TABLES,
	canonical,
	fakeGenerator,
	TARGET,
	run
} = require('../lib/editor-mutation-targetexport-klc.cjs');

// ================================
// ======= 1/ KLC metadata ========
// ================================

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

// =============================
// ======= 2/ KLC export =======
// =============================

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
		const loader = require(${JSON.stringify(path.join(__dirname, '..', 'lib', 'layout-editor-package.cjs'))});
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

// ===============================
// ======= 3/ MSKLC bytes ========
// ===============================

const text = 'KBD\té€😀\n\nEND\n';
const bytes = E.encodeKlc(text);
assert(bytes instanceof Uint8Array);
assert.deepEqual(
	Buffer.from(bytes),
	Buffer.from(`\ufeff${text.split('\n').join('\r\n')}`, 'utf16le')
);
assert.deepEqual([...E.encodeKlc('')], [0xff, 0xfe]);

console.log('[OK] editor mutation: target export, KLC metadata and report');
