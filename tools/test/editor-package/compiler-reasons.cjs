// tools/test/editor-package/compiler-reasons.cjs

/**
 * ==============================================================================
 * MODULE: Layout Source Compiler Behaviour Tests (reasons and refusals)
 * DESCRIPTION:
 * The reason each compilation gives for a layer it leaves out, and the target
 * it refuses to guess, against {format}/schema/layout-source-format.md
 * (« The Kana level », « Direct XKB and KLC compilation »).
 *
 * FEATURES & RATIONALE:
 * 1. A reason is what the user is told to change: naming an Alt layer the
 *    source does not have sends them nowhere.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const {
	Compiler,
	TABLES,
	base,
	layer,
	document,
	compile
} = require('../lib/editor-mutation-compiler.cjs');

// ==================================
// ======= 1/ Layers left out =======
// ==================================

{
	const custom = { modifiers: [{ id: 'roya', mode: 'held', keys: ['Space'] }] };
	const alt = layer('altgr', ['alt']);
	/** The reasons the emulation and the .keylayout leave the layer `x` out for. */
	const reasons = (required, others, platform) => {
		const source = document([base, layer('x', required), ...others], custom);
		const of = (entries) => entries.find((entry) => entry.path === 'layers.x')?.reason;
		return [
			of(Compiler.compileEmulation(source, TABLES, { platform }).not_emulated),
			of(compile(source, { platform }).omitted)
		];
	};
	for (const platform of ['macos', 'linux', 'windows']) {
		// No Alt layer takes the Kana level: what has no native level is the custom modifier.
		assert.deepEqual(reasons(['kana', 'roya'], [], platform), [
			'modifier_not_in_keylayout',
			'modifier_not_in_keylayout'
		]);
		for (const required of [['kana', 'roya'], ['kana']])
			assert.deepEqual(reasons(required, [alt], platform), [
				'kana_level_taken_by_alt',
				'kana_level_taken_by_alt'
			]);
	}
	// A side the driver does not report is the reason, with Kana or without.
	for (const required of [
		['kana', 'shift_right'],
		['shift_right', 'roya']
	])
		assert.equal(reasons(required, [], 'linux')[0], 'sided_modifier_not_emulated');
}

console.log('layout source compiler reasons: ok');
