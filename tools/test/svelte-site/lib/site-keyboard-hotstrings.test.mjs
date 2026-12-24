// tools/test/svelte-site/lib/site-keyboard-hotstrings.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Hotstring Overlays
 * DESCRIPTION:
 * The overlays hotstringOverlays.js derives from hotstring files and a layout
 * written here: what each key types after the comma or À, and every refusal.
 *
 * FEATURES & RATIONALE:
 * 1. The layout holds the cells that must not count: a dead key, a control
 *    character, a key without a base cell and a second key for one character.
 * 2. A refusal is pinned with its whole message, which names the file at fault.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { load, run, test } from '../support/site-lib-loader.mjs';

const { HOTSTRING_OVERLAYS, extensionBindings, hotstringOverlayKeys } = await load(
	'keyboard/hotstringOverlays.js'
);

const text = (value) => ({ base: { kind: 'text', text: value } });

/** A plus layout: the comma on KeyV, à on KeyX, a and b on two keys of their own. */
const model = {
	keys: {
		KeyV: text(','),
		KeyX: text('à'),
		KeyA: text('a'),
		KeyB: text('b'),
		// The second key that types a never takes its hotstrings.
		KeyQ: text('a'),
		Tab: { base: { kind: 'control', text: '\t' } },
		KeyW: { base: { kind: 'dead', state: 'circ', terminator: '^' } },
		KeyE: { shift: { kind: 'text', text: 'e' } }
	}
};

/** One hotstring file: a section and its triggers. */
const file = (entries, section = 'rolls') =>
	Object.entries(entries)
		.map(([trigger, output]) => `[[${section}]]\n"${trigger}" = { output = "${output}" }`)
		.join('\n');

/** What a drawn key shows. */
const shown = (output) => ({ symbol: output, name: output });

const BOTH = { ',a': 'ka', àa: 'aise' };

test('the overlays open with the keys of the comma and of À', () => {
	assert.deepEqual(HOTSTRING_OVERLAYS, { comma: { code: 'KeyV' }, suffixes_a: { code: 'KeyX' } });
});

test('a manifest gives the ids of the hotstring files it binds', () => {
	assert.deepEqual(
		extensionBindings('[extension.hotstring_bindings]\nrolls = true\nsuffixes = { on = true }'),
		['rolls', 'suffixes']
	);
});

test('a manifest without bindings is refused', () => {
	for (const manifest of [
		'',
		'[extension]\nname = "x"',
		'[extension.hotstring_bindings]',
		'[extension]\nhotstring_bindings = "rolls"'
	])
		assert.throws(() => extensionBindings(manifest), {
			message: 'The layout extension manifest binds no hotstring file'
		});
});

test('each two-key hotstring shows on the first key that types its end', () => {
	assert.deepEqual(
		hotstringOverlayKeys(model, {
			rolls: file({ ',a': 'ka', ',b': 'kb' }),
			suffixes: file({ àb: 'able' }, 'suffixes_')
		}),
		{
			comma: { KeyA: shown('ka'), KeyB: shown('kb') },
			suffixes_a: { KeyB: shown('able') }
		}
	);
});

test('longer and shorter triggers, and other openers, are not drawn', () => {
	assert.deepEqual(
		hotstringOverlayKeys(model, {
			rolls: file({ ...BOTH, ',': 'one', ',ab': 'three', ab: 'other', 'b,': 'reversed' })
		}),
		{ comma: { KeyA: shown('ka') }, suffixes_a: { KeyA: shown('aise') } }
	);
});

test('a character of two code units counts as one key', () => {
	const wide = { keys: { ...model.keys, KeyZ: text('\u{1F600}') } };
	assert.deepEqual(
		hotstringOverlayKeys(wide, { rolls: file({ ...BOTH, ',\u{1F600}': 'smile' }) }).comma,
		{ KeyA: shown('ka'), KeyZ: shown('smile') }
	);
});

test('private sections and plain tables hold no hotstring', () => {
	const toml = ['[meta]\ndescription = "x"', '[[_notes]]\nauthor = "y"', file(BOTH)].join('\n');
	assert.deepEqual(hotstringOverlayKeys(model, { rolls: toml }), {
		comma: { KeyA: shown('ka') },
		suffixes_a: { KeyA: shown('aise') }
	});
});

test('a hotstring without an output is refused with its file', () => {
	for (const entry of ['"output"', '{ output = 3 }', '{ out = "x" }'])
		assert.throws(() => hotstringOverlayKeys(model, { rolls: `[[a]]\n",a" = ${entry}` }), {
			message: 'rolls: the hotstring ,a has no output'
		});
});

test('one trigger may be repeated, never with another output', () => {
	assert.deepEqual(
		hotstringOverlayKeys(model, { rolls: file(BOTH), more: file({ ',a': 'ka' }) }).comma,
		{ KeyA: shown('ka') }
	);
	assert.throws(
		() => hotstringOverlayKeys(model, { rolls: file(BOTH), more: file({ ',a': 'kb' }) }),
		{ message: 'The hotstring ,a has two outputs across the extension files' }
	);
});

test('an end no key types alone passes only as another spelling of a drawn hotstring', () => {
	const rolls = file({ ...BOTH, ',b': 'kb', ',\u2019': 'kb' });
	assert.deepEqual(hotstringOverlayKeys(model, { rolls }).comma, {
		KeyA: shown('ka'),
		KeyB: shown('kb')
	});
	// Another output, and the output of the other overlay only.
	for (const output of ['zz', 'aise'])
		assert.throws(
			() =>
				hotstringOverlayKeys(model, {
					rolls: file(BOTH),
					extra: file({ ',\u2019': output })
				}),
			{ message: "extra: no key of the plus layout types the ,\u2019 trigger's end alone" }
		);
});

test('neither a control character nor a shifted letter is an end typed alone', () => {
	for (const [trigger, spelled] of [
		[',\t', ',\\t'],
		[',e', ',e'],
		[',^', ',^']
	])
		assert.throws(
			() => hotstringOverlayKeys(model, { rolls: file({ ...BOTH, [spelled]: 'zz' }) }),
			{ message: `rolls: no key of the plus layout types the ${trigger} trigger's end alone` }
		);
});

test('a layout whose opening key types no character alone is refused', () => {
	const { KeyV, KeyX, ...others } = model.keys;
	const files = { rolls: file(BOTH) };
	const cases = [
		['KeyV', { ...others, KeyX }],
		['KeyV', { ...others, KeyX, KeyV: {} }],
		['KeyX', { ...others, KeyV, KeyX: model.keys.KeyW }],
		['KeyX', { ...others, KeyV, KeyX: model.keys.Tab }]
	];
	for (const [code, keys] of cases)
		assert.throws(() => hotstringOverlayKeys({ keys }, files), {
			message: `The plus layout's ${code} types no character alone`
		});
});

test('an overlay without a hotstring is refused by its id', () => {
	assert.throws(() => hotstringOverlayKeys(model, { rolls: file({ ',a': 'ka' }) }), {
		message: 'The suffixes_a overlay has no hotstring'
	});
	assert.throws(() => hotstringOverlayKeys(model, { rolls: file({ àa: 'aise' }) }), {
		message: 'The comma overlay has no hotstring'
	});
});

await run('site keyboard hotstring overlays');
