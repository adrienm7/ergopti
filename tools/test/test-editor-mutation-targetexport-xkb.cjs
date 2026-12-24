// tools/test/test-editor-mutation-targetexport-xkb.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Target Export Tests, XKB
 * DESCRIPTION:
 * Calls LayoutTargetExport the way the editor and the repository tool do: the
 * XKB request, its files and its report.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { E, refused } = require('./lib/editor-mutation-targetexport.cjs');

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

console.log('[OK] editor mutation: target export, XKB');
