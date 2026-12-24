// tools/test/test-editor-mutation-targetexport-admission.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Target Export Tests, KLC Admission
 * DESCRIPTION:
 * Checks which characters, actions and keys a KLC export of LayoutTargetExport
 * refuses or cannot carry. Reserved characters are kbd.h's WCH_NONE, WCH_DEAD
 * and WCH_LGTR.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { refused } = require('./lib/editor-mutation-targetexport.cjs');
const {
	canonical,
	fakeGenerator,
	TARGET,
	run
} = require('./lib/editor-mutation-targetexport-klc.cjs');

// ================================
// ======= 1/ KLC admission =======
// ================================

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

console.log('[OK] editor mutation: target export, KLC admission');
