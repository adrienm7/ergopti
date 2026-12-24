// tools/test/test-editor-mutation-compiler-canonical.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (canonical form)
 * DESCRIPTION:
 * Compiles small structured sources to the canonical form the converters read
 * and compares it with expectations written by hand.
 *
 * FEATURES & RATIONALE:
 * 1. Package sources in this realm (lib/layout-editor-package.cjs), so a
 *    mutation run on the compiler reaches these assertions.
 * 2. The whole form is compared: a field too many is a difference too.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Compiler,
	TABLES,
	SYSTEM,
	DEAD_KEYS,
	LETTERS,
	X_AS_C,
	base,
	layer,
	document,
	shortcutSource,
	refuses
} = require('./lib/editor-mutation-compiler.cjs');

// =================================
// ======= 1/ Canonical form =======
// =================================

const TOKENS = {
	shift: 'shift',
	alt: 'option',
	alt_right: 'option',
	control: 'control',
	meta: 'command',
	caps_lock: 'caps',
	kana: null,
	roya: 'level5'
};
const canonical = (source, options) =>
	Compiler.compileCanonical(source, TABLES, { platform: 'linux', tokens: TOKENS, ...options });

{
	const source = document(
		[
			layer('base', [], {
				Digit1: { text: '1' },
				KeyD: { text: 'd' },
				KeyE: { text: 'e' },
				KeyC: { dead_key: 'circ' },
				KeyO: { dead_key: 'grave' }
			}),
			layer(
				'altgr',
				['shift', 'alt'],
				{ KeyD: { text: 'D' } },
				{
					optional: ['meta', 'caps_lock', 'alt_right'],
					alternatives: [{ required: ['roya'], optional: [] }]
				}
			),
			layer('nav', ['loya'], {}),
			layer('kana', ['kana'], {})
		],
		{
			modifiers: [
				{ id: 'roya', mode: 'held', keys: ['ControlRight'] },
				{ id: 'loya', mode: 'held', keys: ['MetaLeft'] }
			],
			dead_keys: [
				{ ...DEAD_KEYS[0], rules: DEAD_KEYS[0].rules.slice(0, 1) },
				{ ...DEAD_KEYS[1], rules: [{ input: 'e', next: 'circ' }] }
			],
			keys: { KeyD: { shortcut_key: 'Digit1' } }
		}
	);
	const system = Object.entries(SYSTEM).map(([code, output]) => ({ code: Number(code), output }));
	const result = canonical(source, {
		format: 'xkb',
		strict: true,
		layerReason: (left) => `no_level_for_${left.id}`
	});
	assert.deepEqual(result, {
		canonical: {
			schema: 1,
			name: 'demo',
			map_set: 'layout',
			default_index: 0,
			selects: [
				{ index: 0, modifiers: [{ required: [], optional: [] }] },
				{
					index: 1,
					// Both Alt ids are one token here, required: it is not optional too.
					modifiers: [
						{ required: ['option', 'shift'], optional: ['caps', 'command'] },
						{ required: ['level5'], optional: [] }
					]
				},
				{
					index: 2,
					modifiers: [
						['control'],
						['control', 'shift'],
						['command'],
						['command', 'shift'],
						['command', 'control'],
						['command', 'control', 'shift'],
						['command', 'option']
					].map((required) => ({ required, optional: ['caps'] }))
				}
			],
			key_map_sets: [
				{
					id: 'layout',
					key_maps: [
						{
							index: 0,
							keys: [
								{ code: 2, output: 'd' },
								{ code: 8, action: '^' },
								{ code: 14, action: 'e' },
								{ code: 18, output: '1' },
								{ code: 31, action: 'g"' },
								...system
							]
						},
						{ index: 1, keys: [{ code: 2, output: 'D' }, ...system] },
						{ index: 2, base: { set: 'layout', index: 0 }, keys: [{ code: 2, output: '1' }] }
					]
				}
			],
			actions: [
				{
					id: 'e',
					whens: [
						{ state: 'none', output: 'e' },
						{ state: 'circ', output: 'ê' },
						{ state: 'State 2', next: 'circ' }
					]
				},
				{ id: '^', whens: [{ state: 'none', next: 'circ' }] },
				{ id: 'g"', whens: [{ state: 'none', next: 'State 2' }] }
			],
			terminators: [
				{ state: 'circ', output: '^' },
				{ state: 'State 2', output: '' }
			]
		},
		convention: 'iso',
		omitted: [
			{ path: 'modifiers.loya', reason: 'custom_modifier_not_in_xkb' },
			{ path: 'layers.nav', reason: 'no_level_for_nav' },
			{ path: 'layers.kana', reason: 'no_level_for_kana' },
			{ path: 'keys.KeyD.shortcut_key', reason: 'shortcut_level_types_text_in_xkb' }
		]
	});
}

{
	const plain = document([layer('base', [], LETTERS)]);
	assert.deepEqual(canonical(plain).canonical.terminators, []);
	assert.deepEqual(canonical(plain).canonical.actions, []);
	// The macOS target reads the .keylayout itself.
	refuses(() => canonical(plain, { platform: 'macos' }), 'source_platform', 'macos');
	refuses(() => canonical(plain, { platform: 'bsd' }), 'source_platform', 'bsd');

	// A custom modifier the target names as null has no level there.
	const roya = document([layer('base', []), layer('nav', ['roya'])], {
		modifiers: [{ id: 'roya', mode: 'held', keys: ['KeyR'] }]
	});
	assert.deepEqual(canonical(roya).omitted, []);
	assert.deepEqual(canonical(roya, { tokens: { ...TOKENS, roya: null } }).omitted, [
		{ path: 'modifiers.roya', reason: 'custom_modifier_not_in_keylayout' },
		{ path: 'layers.nav', reason: 'modifier_not_in_keylayout' }
	]);

	// The strict reading (the exports) refuses what the .keylayout admission refuses in a
	// transition; the plain one (an install) keeps it.
	const ruled = (rule) =>
		document([layer('base', [], { KeyE: { text: 'e' }, KeyC: { dead_key: 'circ' } })], {
			dead_keys: [{ id: 'circ', terminator: '^', rules: [{ input: 'e', ...rule }] }]
		});
	const answer = (rule) => canonical(ruled(rule)).canonical.actions[0].whens[1];
	assert.deepEqual(answer({ text: '' }), { state: 'circ' });
	assert.deepEqual(answer({ text: 'ê', next: 'circ' }), {
		state: 'circ',
		output: 'ê',
		next: 'circ'
	});
	refuses(
		() => canonical(ruled({ text: '' }), { strict: true }),
		'source_empty_transition',
		'actions.e.circ'
	);
	refuses(
		() => canonical(ruled({ text: 'ê', next: 'circ' }), { strict: true }),
		'source_output_and_next',
		'actions.e.circ'
	);
	for (const rule of [{ text: 'ê' }, { next: 'circ' }])
		assert.equal(canonical(ruled(rule), { strict: true }).canonical.actions.length, 2);

	// The shortcut level needs the target's Control, Alt, Shift and Command; Caps Lock is
	// ignored there only when the target has it.
	const shortcut = shortcutSource([base], X_AS_C);
	const { caps_lock: caps, ...uncapped } = TOKENS;
	assert.equal(caps, 'caps');
	const levels = canonical(shortcut, { tokens: uncapped }).canonical.selects[1].modifiers;
	assert.equal(levels.length, 8);
	assert.deepEqual(levels[0], { required: ['control'], optional: [] });
	refuses(
		() => canonical(shortcut, { tokens: { ...TOKENS, meta: null } }),
		'source_shortcut_level_tokens',
		'keys'
	);
}

console.log('layout source compiler canonical form: ok');
