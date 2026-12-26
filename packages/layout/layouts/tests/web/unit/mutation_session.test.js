// packages/layout/layouts/tests/web/unit/mutation_session.test.js

/**
 * ==============================================================================
 * MODULE: Web Typing Session Tests
 * DESCRIPTION:
 * Types on one small layout written here, whose every keyMap differs, so each
 * decision of the browser emulation can be told from its neighbour: which
 * modifier wins a chord, what CapsLock does to the number-row ordering, when a
 * waiting dead key survives a press the OS keeps, and what each refusal says.
 * The expected answers follow the Lua twin's documented rules
 * (_shared/layouts/engine/composer/keylayout_emulation.lua) and the README.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import test from 'node:test';
import {
	LAYOUT_DEFAULTS,
	NEUTRAL,
	NUMBER_ROW_MODES,
	PASS,
	PHYSICAL_KEYS,
	ROW_IDS,
	SHORTCUT,
	TYPE,
	TYPE_PASS,
	catalogueEntry,
	emulation,
	layoutSettings
} from '../../../src/web/index.js';
import {
	DIGITS,
	SYMBOLS,
	PASSED,
	typed,
	chord,
	layout,
	MODEL,
	typist,
	waiting
} from './mutation_session_helpers.js';

// =========================
// ======= 1/ Levels =======
// =========================

test('each held modifier set types its own level', () => {
	const live = typist();
	for (const [held, text] of [
		[undefined, 'a'],
		[{}, 'a'],
		[{ shift: true }, 'A'],
		[{ caps: true }, 'Ⓐ'],
		[{ shift: true, caps: true }, 'ⓐ'],
		[{ option: true }, 'æ'],
		[{ option: true, shift: true }, 'Æ'],
		[{ option: true, caps: true }, 'α']
	])
		assert.deepEqual(live.press('KeyA', held), typed(text), JSON.stringify(held));
});

test('a key off the four rows stays emulated whatever the row switches say', () => {
	const off = Object.fromEntries(ROW_IDS.map((id) => [`emulate_${id}`, false]));
	const live = typist({ layout: off });
	assert.deepEqual(live.press('Space'), typed(' '));
	assert.equal(live.legend('Space'), ' ');
	for (const held of [{}, { option: true }, { ctrl: true }])
		assert.deepEqual(live.press('KeyA', held), PASSED);
});

test('the AltGr switch only silences the AltGr levels', () => {
	const live = waiting({ alt_gr: false });
	assert.deepEqual(live.press('KeyA', { option: true }), PASSED);
	assert.equal(live.pending(), true, 'a press left to the OS keeps the dead key');
	assert.deepEqual(live.press('KeyA'), typed('´a'));
});

test('a legend shows the resting text, and nothing for a key the OS types', () => {
	const live = waiting();
	assert.equal(live.legend('KeyA'), 'a');
	assert.equal(live.legend('KeyD'), '´');
	assert.equal(live.pendingText(), '´', 'a legend leaves the waiting dead key alone');
	assert.equal(live.legend('KeyZ'), '', 'a key the layout leaves empty');
	assert.equal(live.legend('F1'), '', 'a key outside the layout');
	assert.equal(typist({ base: false }).legend('KeyA'), '');
	assert.equal(typist({ layout: { emulate_home_row: false } }).legend('KeyA'), '');
	assert.equal(typist({ number_row: 'digits' }).legend('Digit1'), '1');
});

// ============================
// ======= 2/ Dead Keys =======
// ============================

test('a navigation or editing key drops the waiting dead key and passes', () => {
	for (const code of [
		'Backspace',
		'Escape',
		'Enter',
		'Tab',
		'Delete',
		'ArrowLeft',
		'ArrowRight',
		'ArrowUp',
		'ArrowDown',
		'Home',
		'End',
		'PageUp',
		'PageDown'
	]) {
		const live = waiting();
		assert.deepEqual(live.press(code), PASSED, code);
		assert.equal(live.pending(), false, code);
		assert.equal(live.pendingText(), null, code);
	}
	const live = waiting();
	assert.deepEqual(live.press('F1'), PASSED);
	assert.equal(live.pending(), true, 'a key outside the layout is not one of them');
});

test('reset drops the dead key, flush types its terminator', () => {
	const live = waiting();
	assert.equal(live.pendingText(), '´');
	live.reset();
	assert.equal(live.pending(), false);
	assert.equal(live.flush(), '', 'nothing waits');
	live.press('KeyD');
	assert.equal(live.flush(), '´');
	assert.equal(live.pending(), false);
	live.press('KeyH');
	assert.equal(live.pendingText(), '', 'an unprintable terminator is never shown');
	assert.equal(live.flush(), '', 'nor typed');
	assert.equal(live.pending(), false);
});

test('a key left to the OS completes the dead key with what the OS types', () => {
	const settings = { base: false };
	const start = (code) => {
		const live = typist(settings, layout({ 2: { KeyD: '@grave', KeyF: '@acute', KeyH: '@hush' } }));
		assert.deepEqual(live.press(code, { option: true }), typed(''));
		return live;
	};
	let live = start('KeyF');
	assert.deepEqual(live.press('KeyZ', {}, 'e'), typed('é'));
	assert.deepEqual(live.press('KeyZ', {}, 'e'), PASSED, 'at rest the OS types it');

	live = start('KeyD');
	assert.deepEqual(live.press('KeyZ', {}, 'e'), typed(''), 'a chain waits again');
	assert.equal(live.pendingText(), '´');
	assert.deepEqual(live.press('KeyZ', {}, 'e'), typed('é'));

	live = start('KeyF');
	assert.deepEqual(live.press('KeyZ', {}, 'z'), typed('´z'), 'no rule: the terminator, then it');
	assert.equal(live.pending(), false);

	for (const native of [undefined, '']) {
		live = start('KeyF');
		assert.deepEqual(live.press('KeyZ', {}, native), { decision: TYPE_PASS, text: '´' });
		assert.equal(live.pending(), false);
	}

	live = start('KeyH');
	assert.deepEqual(live.press('KeyZ', {}, 'e'), typed(''), 'a control output types nothing');
	assert.equal(live.pending(), false);
	live = start('KeyH');
	assert.deepEqual(live.press('KeyZ', {}, 'z'), typed('z'), 'an unprintable terminator is dropped');
});

test('a dead key no action follows still ends on its terminator', () => {
	const live = typist({ layout: { emulate_bottom_row: false } }, layout({ 0: { KeyL: '@lone' } }));
	assert.deepEqual(live.press('KeyL'), typed(''));
	assert.deepEqual(live.press('KeyZ', {}, 'e'), typed('~e'));
	assert.equal(live.pending(), false);
});

// =========================
// ======= 3/ Chords =======
// =========================

test('a chord sends the one character of the Command level', () => {
	const live = typist();
	for (const held of [{ ctrl: true }, { alt: true }, { win: true }]) {
		assert.deepEqual(live.press('KeyA', held), chord('q'), JSON.stringify(held));
		assert.deepEqual(live.press('KeyG', held), chord('😀'), 'one code point, two units');
		assert.deepEqual(live.press('KeyF', held), PASSED, 'two characters are no chord');
		assert.deepEqual(live.press('KeyD', held), PASSED, 'nor is a dead key');
		assert.deepEqual(live.press('KeyZ', held), PASSED, 'nor an empty key');
		assert.deepEqual(live.press('F1', held), PASSED);
	}
});

test('the composed layout gives Ctrl, Alt and Win their own characters, Ctrl first', () => {
	const live = typist({}, layout({}, { composer: true }));
	assert.deepEqual(live.press('KeyA', { ctrl: true }), chord('c'));
	assert.deepEqual(live.press('KeyA', { alt: true }), chord('m'));
	assert.deepEqual(live.press('KeyA', { win: true }), chord('q'));
	assert.deepEqual(live.press('KeyA', { ctrl: true, alt: true, win: true }), chord('c'));
	assert.deepEqual(live.press('KeyA', { alt: true, win: true }), chord('m'));
});

test('an emulated chord ends a waiting dead key, a native one keeps it', () => {
	for (const code of ['KeyA', 'KeyF', 'KeyZ']) {
		const live = waiting();
		live.press(code, { ctrl: true });
		assert.equal(live.pending(), false, code);
	}
	const picked = waiting({ accented: { a: 'w' } });
	assert.deepEqual(picked.press('KeyA', { ctrl: true }), chord('w'));
	assert.equal(picked.pending(), false, 'a picked letter is an emulated chord too');
	for (const [code, settings] of [
		['Space', {}],
		['F1', {}],
		['KeyZ', { layout: { emulate_bottom_row: false } }]
	]) {
		const live = waiting(settings);
		assert.deepEqual(live.press(code, { ctrl: true }), PASSED, code);
		assert.equal(live.pending(), true, code);
	}
	const live = typist({ base: false });
	live.press('KeyD', { option: true });
	assert.deepEqual(live.press('KeyA', { ctrl: true }), PASSED, 'no base layer, no chord');
	assert.equal(live.pending(), true);
});

test('the key typing an accented letter sends the letter picked for it', () => {
	const live = typist({ accented: { é: 'z', a: 'w', '´': 'dead', toString: 'v' } });
	assert.deepEqual(live.press('Digit2', { ctrl: true }), chord('z'));
	assert.deepEqual(live.press('KeyA', { win: true, shift: true }), chord('w'), 'read unshifted');
	assert.deepEqual(live.press('KeyE', { ctrl: true }), chord('x'), 'a letter without a pick');
	assert.deepEqual(live.press('KeyD', { ctrl: true }), PASSED, 'a dead key is no letter');
	assert.deepEqual(live.press('KeyZ', { ctrl: true }), PASSED);
	const ordered = typist({ number_row: 'digits', accented: { é: 'z' } });
	assert.deepEqual(ordered.press('Digit2', { ctrl: true }), chord('z'), 'whatever the ordering');
	// A text named like an inherited property is not a pick.
	const inherited = layout({ 0: { KeyA: 'toString' } });
	assert.deepEqual(typist({ accented: {} }, inherited).press('KeyA', { ctrl: true }), chord('q'));
});

test('a picked accented letter wins over the letter the layout defines', () => {
	const letters = { e_grave: 'è', e_acute: 'é', a_grave: 'à', star: '★', e_circumflex: 'ê' };
	const choices = {
		e_grave: { letter: 'k' },
		e_acute: { letter: null },
		a_grave: {},
		star: {},
		e_circumflex: { letter: undefined }
	};
	assert.deepEqual(emulation.accentedChoices(choices, letters), { è: 'k' });
	assert.deepEqual(
		emulation.accentedChoices(choices, letters, { e_grave: 'x', e_acute: 'y', a_grave: null }),
		{ è: 'k', é: 'y' }
	);
	const NEEDS = 'The accented shortcuts need the choices and their letters.';
	for (const [bad, table] of [
		[null, letters],
		[undefined, letters],
		['k', letters],
		[choices, null],
		[choices, undefined],
		[choices, 'è']
	])
		assert.throws(() => emulation.accentedChoices(bad, table), { message: NEEDS });
	for (const bad of [null, 'k'])
		assert.throws(() => emulation.accentedChoices(choices, letters, bad), {
			message: "The layout's accented shortcut letters are a table."
		});
	for (const choice of [undefined, null, 'k', { letter: 5 }, { letter: false }])
		assert.throws(() => emulation.accentedChoices({ star: choice }, { star: '★' }), {
			message: 'The accented shortcut star has no resolved choice.'
		});
});

// =============================
// ======= 4/ Number Row =======
// =============================

test('the ordering follows what each CapsLock state types unshifted', () => {
	const live = typist({ number_row: 'digits' });
	assert.deepEqual(live.numberRow, {
		false: { mode: 'digits', reason: '' },
		true: { mode: 'native', reason: 'already_digits_first' }
	});
	for (const [position, digit] of DIGITS.entries()) {
		const code = `Digit${digit}`;
		assert.deepEqual(live.press(code), typed(digit));
		assert.deepEqual(live.press(code, { shift: true }), typed(SYMBOLS[position]));
		assert.deepEqual(live.press(code, { caps: true }), typed(digit));
		assert.deepEqual(live.press(code, { caps: true, shift: true }), typed(SYMBOLS[position]));
	}
	assert.deepEqual(live.press('KeyA'), typed('a'), 'only the number row trades its levels');
});

test('configure applies another ordering and forgets the waiting dead key', () => {
	const live = waiting({ number_row: 'digits' });
	const symbols = {
		false: { mode: 'native', reason: 'already_symbols_first' },
		true: { mode: 'symbols', reason: '' }
	};
	assert.deepEqual(live.configure({ number_row: 'symbols' }), symbols);
	assert.deepEqual(live.numberRow, symbols);
	assert.equal(live.pending(), false);
	assert.deepEqual(live.press('Digit1'), typed('&'));
	assert.deepEqual(live.press('Digit1', { caps: true }), typed('&'));
	assert.equal(live.model, MODEL);
});

test('the edge keys join an applied ordering only when asked with true', () => {
	const edges = (value, model) => {
		const live = typist({ number_row: 'digits', edges: value }, model);
		return ['Backquote', 'Minus', 'Equal'].map((code) => live.press(code).text).join('');
	};
	assert.equal(edges(true), '³°+');
	assert.equal(edges(false), '²)=');
	assert.equal(edges('true'), '²)=');
	assert.equal(edges(true, layout({ 1: { Minus: ')' } })), '²)=', 'an edge key typing one thing');
	assert.equal(typist({ edges: true }).press('Minus').text, ')', 'no ordering to join');
	const swaps = (value) => emulation.numberRowSwaps(MODEL, 'digits', value, false).swaps;
	assert.deepEqual(
		[...swaps(true)].sort(),
		[...emulation.DIGIT_KEYS, ...emulation.EDGE_KEYS].sort()
	);
	assert.deepEqual([...swaps(1)].sort(), [...emulation.DIGIT_KEYS].sort());
	assert.deepEqual(emulation.numberRowSwaps(MODEL, 'digits', true, true), {
		swaps: new Set(),
		effective: { mode: 'native', reason: 'already_digits_first' }
	});
});

test('a dead key on the number row is a symbol, an empty key refuses the ordering', () => {
	const ordering = (cells) => typist({ number_row: 'digits' }, layout(cells)).numberRow.false;
	assert.deepEqual(ordering({ 0: { Digit6: '@acute' } }), { mode: 'digits', reason: '' });
	const empty = Object.fromEntries(DIGITS.map((digit) => [`Digit${digit}`, '\u0010']));
	assert.deepEqual(ordering({ 0: empty }), { mode: 'native', reason: 'incomplete' });
});

test('a dead key showing the digit of its key is a symbol, not that digit', () => {
	const live = typist({ number_row: 'digits', edges: true }, layout({ 0: { Digit1: '@one' } }));
	assert.deepEqual(live.numberRow.false, { mode: 'digits', reason: '' });
	// Minus shows ° as a dead key and types it with Shift: two different levels.
	const edge = layout({ 0: { Minus: '@ring' } });
	const swapped = typist({ number_row: 'digits', edges: true }, edge);
	assert.deepEqual(swapped.press('Minus'), typed('°'));
	assert.deepEqual(swapped.press('Minus', { shift: true }), typed(''));
	assert.equal(swapped.pendingText(), '°');
});

test('an ordering has no effect while the emulation leaves the number row to the OS', () => {
	const native = { mode: 'native', reason: '' };
	for (const settings of [
		{ number_row: 'digits', base: false },
		{ number_row: 'digits', layout: { emulate_number_row: false } },
		{}
	])
		assert.deepEqual(typist(settings).numberRow, { false: native, true: native });
});

// ==========================================
// ======= 5/ Entry Points and Refusals =====
// ==========================================

test('the settings are the defaults under the given values', () => {
	assert.deepEqual(layoutSettings(), LAYOUT_DEFAULTS);
	assert.deepEqual(layoutSettings({ edges: true, layout: { emulate_top_row: false } }), {
		...LAYOUT_DEFAULTS,
		edges: true,
		layout: { ...LAYOUT_DEFAULTS.layout, emulate_top_row: false }
	});
});

test('the entry publishes the decisions, the modes and the registry', () => {
	assert.deepEqual([PASS, TYPE, TYPE_PASS, SHORTCUT], ['pass', 'type', 'type_pass', 'shortcut']);
	assert.equal(NEUTRAL, 'none');
	assert.deepEqual([...NUMBER_ROW_MODES], ['native', 'digits', 'symbols']);
	assert.equal(catalogueEntry('ergol').id, 'ergol');
	assert.throws(() => catalogueEntry('qwerty_unknown'), {
		message: 'The layout registry holds no layout qwerty_unknown.'
	});
	assert.deepEqual(
		[...emulation.DIGIT_KEYS],
		DIGITS.map((digit) => `Digit${digit}`)
	);
	assert.deepEqual([...emulation.EDGE_KEYS], ['Backquote', 'Minus', 'Equal']);
	const rows = emulation.rowMap(PHYSICAL_KEYS);
	assert.equal(rows.get('Digit1'), 'number_row');
	assert.equal(rows.get('IntlBackslash'), 'bottom_row');
	assert.equal(rows.has('Space'), false);
});

test('a session refuses anything but a compiled layout and a row map', () => {
	const rows = emulation.rowMap(PHYSICAL_KEYS);
	for (const model of [null, undefined, {}, { levels: 'none' }])
		assert.throws(() => emulation.newSession(model, rows), {
			message: 'A session needs a compiled layout.'
		});
	for (const bad of [undefined, null, {}, [['KeyA', 'home_row']]])
		assert.throws(() => emulation.newSession(MODEL, bad), {
			message: 'A session needs the physical row map.'
		});
	const session = emulation.newSession(MODEL, rows);
	const refusal = { message: 'The emulation session is not configured.' };
	assert.throws(() => emulation.decide(session, 'KeyA'), refusal);
	assert.throws(() => emulation.legend(session, 'KeyA'), refusal);
	assert.equal(emulation.pending(session), false);
});

test('settings without boolean switches or with malformed picks are refused', () => {
	const session = emulation.newSession(MODEL, emulation.rowMap(PHYSICAL_KEYS));
	const NEEDS = 'The emulation settings need the base and AltGr switches.';
	for (const settings of [
		null,
		undefined,
		{},
		{ ...LAYOUT_DEFAULTS, base: 'true' },
		{ ...LAYOUT_DEFAULTS, alt_gr: 1 }
	])
		assert.throws(() => emulation.configure(session, settings), { message: NEEDS });
	for (const accented of [null, 'e'])
		assert.throws(() => typist({ accented }), {
			message: 'The accented shortcut choices are a table of letters.'
		});
});
