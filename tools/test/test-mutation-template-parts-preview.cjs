// tools/test/test-mutation-template-parts-preview.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Template Picker Previews And Chords
 * DESCRIPTION:
 * What the picker model renders with its sample values (every operation, the
 * sample providers, the date tokens) and the key chord it reads from a keyboard
 * event, key by key and modifier by modifier.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert');
const { loadScript } = require('./lib/mutation-template-parts-load.cjs');
const { loadTemplatePage } = require('./lib/hotstring-template-scripts.cjs');

const PICKER = loadScript('hotstring_template_picker.js', 'HOTSTRING_TEMPLATE_PICKER');
const page = loadTemplatePage();
const plain = (value) => JSON.parse(JSON.stringify(value));
const registry = plain(page.registry);
const engine = page.Template.create(page.registry);
const model = PICKER.create(registry, engine);

/** Every operation as a readable mark. */
function operations() {
	const ops = [
		[{ text: 'a b' }, 'a b'],
		[{ text: '' }, ''],
		[{ key: 'ctrl+v' }, '[ctrl+v]'],
		[{ wait: 500 }, '[500 ms]'],
		[{ paste: 'p' }, '[paste: p]'],
		[{ notify: 'n' }, '[notify: n]'],
		[{ beep: true }, '[beep]'],
		[{ open: 'https://x.test' }, '[open: https://x.test]'],
		[{ workflow: 'w' }, '[workflow: w]'],
		[{ cursor: true }, '[cursor]']
	];
	for (const [operation, expected] of ops)
		assert.strictEqual(model.describeOps([operation]), expected);
	assert.strictEqual(model.describeOps([]), '');
	assert.strictEqual(
		model.describeOps(ops.map((entry) => entry[0])),
		ops.map((entry) => entry[1]).join('')
	);
}

/** A preview, its draw and its two refusals. */
function previews() {
	const preview = (template) => plain(model.previewOf(template, 'linux'));
	assert.deepStrictEqual(preview('a{tab}b'), {
		ok: true,
		ops: [{ text: 'a' }, { key: 'tab' }, { text: 'b' }],
		text: 'a[tab]b'
	});
	assert.deepStrictEqual(preview('{palette:#magickey}'), {
		ok: true,
		ops: [],
		text: '[#magickey]'
	});
	const compiled = preview('{nope}');
	assert.deepStrictEqual(
		[compiled.ok, compiled.reason, compiled.name],
		[false, 'unknown_variable', 'nope']
	);
	const rendered = preview('{file:other.txt}');
	assert.deepStrictEqual(
		[rendered.ok, rendered.reason, rendered.name],
		[false, 'provider_unavailable', 'file']
	);
	assert.strictEqual(preview('{click}').ok, false);
}

/** The sample values never come from the machine. */
function sampleValues() {
	const custom = {
		...registry,
		preview: {
			...registry.preview,
			random_offset: 7,
			secure_step: 7,
			values: {
				'clipboard:': { value: '' },
				'url:': { reason: 'no_browser_url' },
				'pi:first_name': { value: 'Ada' }
			}
		}
	};
	const env = PICKER.create(custom, engine).sampleEnv('macos');
	assert.strictEqual(env.os, 'macos');
	assert.strictEqual(env.now, custom.preview.now);
	assert.strictEqual(env.timestamp, registry.preview.timestamp);
	assert.strictEqual(env.lang, registry.preview.lang);
	assert.strictEqual(env.uuid(), registry.preview.uuid);
	assert.strictEqual(env.provider('clipboard'), '');
	assert.strictEqual(env.provider('clipboard', ''), '');
	assert.strictEqual(env.provider('pi', 'first_name'), 'Ada');
	assert.deepStrictEqual(plain(env.provider('url')), { reason: 'no_browser_url' });
	assert.deepStrictEqual(plain(env.provider('title')), { reason: 'unavailable' });
	assert.strictEqual(env.random(10, 12), 11);
	assert.strictEqual(env.random(10, 17), 17);
	assert.strictEqual(env.random(5, 5), 5);
	assert.deepStrictEqual(
		[env.secureRandom(1, 6), env.secureRandom(1, 6), env.secureRandom(10, 12)],
		[2, 3, 10]
	);
	assert.strictEqual(env.counter('invoice'), 7);
	assert.strictEqual(env.counter('other'), null);
	const french = PICKER.create(registry, engine, 'fr');
	assert.strictEqual(french.sampleEnv('linux').lang, 'fr');
	assert.strictEqual(french.previewOf('{date:MMMM}', 'linux').text, 'décembre');
}

/** The sample of each date token. */
function dateTokens() {
	const samples = {
		dddd: 'Tuesday',
		ddd: 'Tue',
		YYYY: '2026',
		MMMM: 'December',
		MMM: 'Dec',
		DDD: '335',
		YY: '26',
		MM: '12',
		DD: '01',
		HH: '09',
		hh: '09',
		mm: '05',
		ss: '07',
		WW: '49',
		D: '1',
		M: '12',
		H: '9',
		h: '9',
		Q: '4',
		A: 'AM',
		a: 'am'
	};
	assert.deepStrictEqual(
		plain(model.dateTokens('linux')),
		registry.date_tokens.map((token) => ({ token, sample: samples[token] }))
	);
	// A token that breaks its sample shows none rather than the refusal.
	const broken = PICKER.create(
		{ ...registry, date_tokens: ['}', '{'], twelve_hour_tokens: ['{'] },
		engine
	);
	assert.deepStrictEqual(plain(broken.dateTokens('linux')), [
		{ token: '}', sample: '' },
		{ token: '{', sample: '' }
	]);
}

const event = (code, flags = {}) => ({
	code,
	ctrlKey: false,
	altKey: false,
	shiftKey: false,
	metaKey: false,
	...flags
});
const chord = (code, flags, os = 'linux') => plain(model.chordOf(event(code, flags), os));

/** Every key of the registry from its browser code, and nothing else. */
function keys() {
	const codes = {
		Enter: 'enter',
		Tab: 'tab',
		Space: 'space',
		Backspace: 'backspace',
		Delete: 'delete',
		Escape: 'escape',
		Home: 'home',
		End: 'end',
		PageUp: 'page_up',
		PageDown: 'page_down',
		ArrowUp: 'up',
		ArrowDown: 'down',
		ArrowLeft: 'left',
		ArrowRight: 'right',
		Insert: 'insert',
		Minus: 'minus',
		Equal: 'equal',
		Comma: 'comma',
		Period: 'period',
		Slash: 'slash',
		Backslash: 'backslash',
		Semicolon: 'semicolon',
		Quote: 'quote',
		BracketLeft: 'bracket_left',
		BracketRight: 'bracket_right',
		Backquote: 'backquote',
		KeyA: 'a',
		KeyZ: 'z',
		Digit0: '0',
		Digit9: '9',
		F1: 'f1',
		F9: 'f9',
		F10: 'f10',
		F19: 'f19',
		F20: 'f20',
		F24: 'f24'
	};
	for (const [code, key] of Object.entries(codes))
		assert.deepStrictEqual(chord(code), { specific: key, portable: key }, code);
	for (const code of [
		'F0',
		'F25',
		'F01',
		'XF1',
		'F1x',
		'KeyAB',
		'AKeyB',
		'XxxA',
		'XyzEnd',
		'Digit10',
		'Other5',
		'Numpa7',
		'a',
		'7',
		'AltTab',
		'ShiftLeft',
		''
	])
		assert.strictEqual(model.chordOf(event(code), 'linux'), null, `${code} is no key`);
	assert.strictEqual(model.chordOf(event(undefined), 'linux'), null);
	const few = PICKER.create({ ...registry, keys: ['a'] }, engine);
	assert.strictEqual(few.chordOf(event('KeyB'), 'linux'), null);
}

/** Modifiers, in the registry's order, and the portable `mod` of each system. */
function modifiers() {
	const all = { ctrlKey: true, altKey: true, shiftKey: true, metaKey: true };
	assert.deepStrictEqual(chord('KeyK', all, 'windows'), {
		specific: 'ctrl+alt+shift+super+k',
		portable: 'mod+alt+shift+super+k'
	});
	assert.deepStrictEqual(chord('KeyK', all, 'linux'), {
		specific: 'ctrl+alt+shift+super+k',
		portable: 'mod+alt+shift+super+k'
	});
	assert.deepStrictEqual(chord('KeyK', all, 'macos'), {
		specific: 'ctrl+alt+shift+cmd+k',
		portable: 'ctrl+alt+shift+mod+k'
	});
	for (const [flag, name] of [
		['altKey', 'alt'],
		['shiftKey', 'shift']
	])
		assert.deepStrictEqual(chord('KeyK', { [flag]: true }), {
			specific: `${name}+k`,
			portable: `${name}+k`
		});
}

operations();
previews();
sampleValues();
dateTokens();
keys();
modifiers();
console.log('template picker: operations, previews, sample values and chords hold');
