// tools/test/svelte-site/lib/site-keyboard-options-colours.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Keyboard — Colours And Typing
 * DESCRIPTION:
 * The colours of a drawing and their legends, and the registry the typing
 * animation reads, which runs on timers the test fires itself.
 * ==============================================================================
 */

import assert from 'node:assert/strict';

import { run, test } from '../support/site-lib-loader.mjs';
import {
	site,
	text,
	STANDARD,
	TAP_HOLD,
	ALONE,
	options,
	FUNCTION_KEYS
} from '../support/site-keyboard-options-fixture.mjs';

// ===================================
// ======= 4/ Colours ================
test('the heat of the ErgoDox follows the key each position shows', () => {
	const keys = {
		IntlBackslash: { base: text('a') },
		KeyZ: { base: text('b') },
		KeyO: { base: text('d'), option: text('c') },
		KeyB: { base: text('d') }
	};
	const moved = { ...ALONE, standard: { ...STANDARD, keys } };
	assert.deepEqual(
		options({ color: 'freq', layer: 'Primary', type: 'ergodox' }, moved).options.keys,
		{
			...FUNCTION_KEYS,
			// Each position: the key of the ISO layout it shows, on the layer it shows.
			KeyZ: heat(9),
			KeyX: heat(6),
			// A position nothing moved keeps its own key.
			KeyO: heat(0),
			R_B3: heat(2),
			L_B4: heat(0)
		}
	);
});

// ===================================

test('each colour has its value, and the fingers their own legend', () => {
	const legends = { yes: ['fingers', 'fingers'], ergopti: ['ergopti', null], no: ['none', null] };
	for (const [color, [colors, colorLegend]] of Object.entries(legends)) {
		const drawn = options({ color, layer: 'Primary' });
		assert.equal(drawn.colors, colors);
		assert.equal(drawn.colorLegend, colorLegend);
		assert.deepEqual(drawn.options.keys, {});
	}
});

const heat = (step) => ({ classes: [`site-heat-${step}`] });

test('the frequencies heat the keys that type a counted character alone', () => {
	const drawn = options({ color: 'freq', layer: 'Primary' });
	assert.equal(drawn.colors, 'freq');
	// Over 4 to 24: 24 is the whole scale, 9 a quarter, 5 a twentieth, 4 nothing;
	// ln(1 + 40 x) / ln 41 gives 1, 0.65, 0.30 and 0.
	assert.deepEqual(drawn.options.keys, {
		Digit1: heat(9),
		KeyA: heat(9),
		KeyB: heat(6),
		KeyC: heat(2),
		KeyD: heat(0)
	});
	assert.deepEqual(drawn.colorLegend, {
		title: 'Fréquence',
		items: [
			{ classes: ['site-heat-0'], label: 'rare' },
			...[1, 2, 3, 4, 5, 6, 7, 8].map((step) => ({ ...heat(step), label: '' })),
			{ classes: ['site-heat-9'], label: 'fréquent' }
		]
	});
});

test('the heat joins what a key already shows', () => {
	const { keys } = options({ color: 'freq', layer: 'Primary', plus: 'yes' }).options;
	assert.deepEqual(keys, {
		KeyA: { tap: 'cut', classes: ['own', 'site-heat-0'] },
		KeyB: heat(9),
		Space: { tap: 'tab' }
	});
	assert.deepEqual(TAP_HOLD.apple_iso.KeyA.classes, ['own']);
});

test('the heat of the ErgoDox leaves its function keys alone', () => {
	const digits = { ...ALONE, standard: { ...STANDARD, keys: { Digit1: { base: text('a') } } } };
	assert.deepEqual(
		options({ color: 'freq', layer: 'Primary', type: 'ergodox' }, digits).options.keys,
		{ ...FUNCTION_KEYS, Digit1: heat(9) }
	);
});

// ===================================
// ======= 5/ Typing animation =======
// ===================================

test('a drawing registers once and can only be forgotten once', () => {
	const again = { message: 'Keyboard twice is already registered' };
	const unknown = { message: 'Keyboard twice is not registered' };
	assert.throws(() => site.unregisterKeyboard('twice'), unknown);
	site.registerKeyboard('twice', {});
	assert.throws(() => site.registerKeyboard('twice', {}), again);
	site.unregisterKeyboard('twice');
	assert.throws(() => site.unregisterKeyboard('twice'), unknown);
	site.registerKeyboard('twice', {});
	assert.throws(() => site.registerKeyboard('twice', {}), again);
});

/** One key's element, whose class list is a set. */
function keyElement(...classes) {
	const held = new Set(classes);
	return {
		held,
		classList: { add: (name) => held.add(name), remove: (name) => held.delete(name) }
	};
}

test('a text lights its keys one after another, after the last one went out', () => {
	const legend = (value, kind = 'text') => ({ kind, value });
	const keys = [
		{ id: 'dead', legends: [legend('a', 'dead')] },
		{ id: 'one', legends: [legend('b'), legend('a')] },
		{ id: 'two', legends: [legend('A')] },
		{ id: 'capital', legends: [legend('E')] },
		{ id: 'wide', legends: [legend('\u{1F600}')] },
		{ id: 'hidden', legends: [legend('h')] }
	];
	const elements = Object.fromEntries(
		['dead', 'one', 'two', 'capital', 'wide'].map((id) => [id, keyElement('key')])
	);
	elements.two = keyElement('key', 'site-typed');
	const root = {
		querySelectorAll: (selector) => {
			assert.equal(selector, '.site-typed');
			return Object.values(elements).filter(({ held }) => held.has('site-typed'));
		},
		querySelector: (selector) => {
			const [, id] = /^\[data-key-id="(\w+)"\]$/.exec(selector);
			return elements[id] ?? null;
		}
	};
	const lit = () => Object.keys(elements).filter((id) => elements[id].held.has('site-typed'));
	const timers = [];
	const realTimeout = globalThis.setTimeout;
	globalThis.setTimeout = (callback, delay) => timers.push({ callback, delay });
	try {
		site.registerKeyboard('typed', { element: root, view: () => ({ keys }) });
		site.typeText('typed', 'a\u{1F600}?he', 30);
		assert.throws(() => site.typeText('absent', 'a', 30), {
			message: 'Keyboard absent is not mounted'
		});
	} finally {
		globalThis.setTimeout = realTimeout;
	}
	assert.deepEqual(lit(), []);
	assert.ok(elements.two.held.has('key'));
	assert.deepEqual(
		timers.map(({ delay }) => delay),
		[0, 30, 60, 90, 120]
	);
	// An unknown character and a key the page does not draw light nothing.
	const steps = [
		['one'],
		['one', 'wide'],
		['one', 'wide'],
		['one', 'wide'],
		['one', 'capital', 'wide']
	];
	timers.forEach(({ callback }, index) => {
		callback();
		assert.deepEqual(lit(), steps[index]);
	});
	assert.ok(!elements.two.held.has('site-typed'));
});

await run('site keyboard colours and typing');
