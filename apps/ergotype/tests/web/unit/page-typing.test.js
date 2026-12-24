// apps/ergotype/tests/web/unit/page-typing.test.js

/**
 * ==============================================================================
 * MODULE: Typing Trainer Page Typing Tests
 * DESCRIPTION:
 * What a key, a system's text or a driver's text does in the typing field: the
 * keys read through the layout, the keys left to the browser, dead keys,
 * Backspace, wrong keys and their sentence, the marks on the board and the
 * words of the next key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { openPage, plain, say, settle } = require('./page-fixture.cjs');

// How long a wrong key waits for a driver's Backspace, and a key stays lit.
const REPLACE_MS = 60;
const HIT_HOLD_MS = 120;

/** The « Next » line of a character. */
const next = (char, finger, level) =>
	say('.next', { char, finger: say(`.finger.${finger}`), level: say(`.level.${level}`) });

/** The classes the board was last asked to give each key. */
function marks(page) {
	const out = {};
	for (const [code, key] of Object.entries(plain(page.drawn().keys)))
		if (key.classes) out[code] = key.classes;
	return out;
}

/** Types a wrong key and waits until the page says it, the key still held. */
function wrong(page, code) {
	page.down(code);
	page.clock.advance(REPLACE_MS);
	page.paint();
}

// ============================
// ======= 1/ Keys ============
// ============================

test('a key types its layout character, whatever the system says it is', async () => {
	const page = await openPage({ text: 'ab.' });
	assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	assert.equal(page.down('KeyA', { key: 'q' }).defaultPrevented, true);
	assert.deepEqual(page.progress(), ['a', '', 'b', '.']);
	page.press('KeyQ');
	assert.deepEqual(page.progress(), ['ab', '', '.', '']);
});

test('Shift, AltGr and Caps Lock reach their levels', async () => {
	const page = await openPage({ text: 'Aæææ€Ax' });
	page.down('KeyA', { shiftKey: true });
	assert.equal(page.text('tr-next'), next('æ', 'lp', 'altgr'));
	// Windows holds Ctrl with AltGr.
	page.down('KeyA', { altKey: true, ctrlKey: true });
	page.down('KeyA', { mods: ['AltGraph'] });
	// Right Alt on a system layout without AltGr.
	assert.equal(page.down('AltRight').defaultPrevented, true);
	page.down('KeyA');
	assert.equal(page.progress()[0], 'Aæææ');
	page.down('KeyD');
	page.up('AltRight');
	page.down('KeyA', { mods: ['CapsLock'] });
	assert.equal(page.progress()[0], 'Aæææ€A');
	// A key the browser uses still types what the layout gives it on AltGr.
	assert.equal(page.down('Tab', { altKey: true }).defaultPrevented, true);
	assert.equal(page.progress()[0], 'Aæææ€Ax');
});

test('releasing another key keeps right Alt held, leaving the field does not', async () => {
	const page = await openPage({ text: 'ææa.' });
	page.down('AltRight');
	page.press('KeyA');
	page.down('KeyA');
	assert.equal(page.progress()[0], 'ææ');
	page.$('tr-drill').focus();
	page.down('KeyA');
	assert.equal(page.progress()[0], 'ææa');
});

test('a modifier alone types nothing and only Alt is kept from the browser', async () => {
	const page = await openPage({ text: 'ab.' });
	for (const code of [
		'ShiftLeft',
		'ShiftRight',
		'ControlLeft',
		'ControlRight',
		'MetaLeft',
		'MetaRight',
		'CapsLock'
	])
		assert.equal(page.down(code).defaultPrevented, false, code);
	assert.equal(page.down('AltLeft').defaultPrevented, true);
	assert.equal(page.down('AltRight').defaultPrevented, true);
	assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	assert.deepEqual(page.stats(), ['0', '0', '100 %', '0', '0.0 s']);
});

test("the browser's own keys are left to it", async () => {
	const page = await openPage({ text: 'ab.' });
	for (const [code, how] of [
		['Tab', {}],
		['KeyA', { ctrlKey: true }],
		['KeyA', { metaKey: true }],
		['KeyA', { metaKey: true, altKey: true }],
		['KeyA', { isComposing: true }],
		['', { key: 'a' }],
		['Unidentified', { key: 'a' }]
	]) {
		assert.equal(page.down(code, how).defaultPrevented, false, `${code} ${JSON.stringify(how)}`);
		assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	}
	// A key no layout has types nothing, and the page draws nothing for it.
	page.paint();
	const before = page.board.updates.length;
	assert.equal(page.down('F5').defaultPrevented, true);
	page.paint();
	assert.equal(page.board.updates.length, before);
	assert.deepEqual(page.stats(), ['0', '0', '100 %', '0', '0.0 s']);
});

test('no key is read before a text is there', async () => {
	const page = await openPage({ wait: false });
	assert.equal(page.down('KeyA').defaultPrevented, false);
	page.insert('a');
	assert.deepEqual(page.stats(), ['0', '0', '100 %', '0', '0.0 s']);
	await settle();
	assert.equal(page.progress()[0], '');
});

test('a dead key waits, then composes; the next stroke follows it', async () => {
	const page = await openPage({ text: 'êa.' });
	assert.equal(page.text('tr-next'), next('ê', 'rm', 'base'));
	page.paint();
	assert.deepEqual(marks(page), { KeyK: ['tr-next-key'] });
	page.press('KeyK');
	assert.deepEqual(page.progress(), ['', '', 'ê', 'a.']);
	assert.equal(page.text('tr-next'), next('ê', 'lm', 'base'));
	page.paint();
	assert.equal(page.drawn().deadKey, '^');
	assert.deepEqual(marks(page), { KeyD: ['tr-next-key'] });
	page.press('KeyD');
	page.paint();
	assert.equal(page.progress()[0], 'ê');
	assert.equal(page.drawn().deadKey, null);
	// A dead key opened for a plain character leaves that character's own key next.
	page.press('KeyK');
	assert.equal(page.text('tr-next'), next('a', 'lp', 'base'));
});

test('a text started again forgets the dead key that waited', async () => {
	const page = await openPage({ text: 'ea.' });
	page.press('KeyK');
	page.click('tr-restart');
	page.press('KeyD');
	assert.equal(page.progress()[0], 'e');
	page.press('KeyK');
	page.click('tr-new');
	await settle();
	page.press('KeyD');
	assert.equal(page.progress()[0], 'e');
});

// ============================
// ======= 2/ Commands ========
// ============================

test('Escape starts the same text again, over or not', async () => {
	const page = await openPage({ text: 'ab' });
	page.press('KeyA');
	assert.equal(page.down('Escape').defaultPrevented, true);
	assert.deepEqual(page.progress(), ['', '', 'a', 'b']);
	page.press('KeyA', 'KeyQ');
	assert.notEqual(page.text('tr-results'), '');
	page.down('Escape');
	assert.deepEqual(page.progress(), ['', '', 'a', 'b']);
	assert.equal(page.text('tr-results'), '');
	assert.equal(page.$('tr-results').getAttribute('aria-labelledby'), null);
});

test('Enter starts a new text once the text is over, by any of its keys', async () => {
	for (const how of [{ code: 'Fn', key: 'Enter' }, { code: 'Enter' }, { code: 'NumpadEnter' }]) {
		const page = await openPage({ text: 'ab' });
		const { code, ...init } = { key: 'Unidentified', ...how };
		page.press('KeyA');
		assert.equal(page.down(code, init).defaultPrevented, true);
		assert.equal(page.field().disabled, false, 'the text goes on');
		assert.equal(page.progress()[0], 'a');
		page.press('KeyQ');
		page.texts['texts/fr_swann.txt'] = 'sa.';
		assert.equal(page.down(code, init).defaultPrevented, true);
		assert.equal(page.field().disabled, true);
		assert.equal(page.text('tr-results'), '');
		// The text was asked for from the field: it takes the keyboard back.
		page.$('tr-drill').focus();
		await settle();
		assert.deepEqual(page.progress(), ['', '', 's', 'a.']);
		assert.equal(page.document.activeElement, page.field());
	}
});

test('once the text is over, keys and text change nothing', async () => {
	const page = await openPage({ text: 'ab' });
	page.press('KeyA', 'KeyQ');
	page.clock.advance(HIT_HOLD_MS);
	page.paint();
	assert.deepEqual(page.progress(), ['ab', '', '', '']);
	assert.equal(page.text('tr-next'), say('.finished'));
	assert.deepEqual(marks(page), {});
	const stats = page.stats();
	assert.equal(page.down('KeyA').defaultPrevented, true);
	assert.equal(page.down('KeyK').defaultPrevented, true);
	page.down('');
	page.insert('a');
	page.paint();
	assert.equal(page.drawn().deadKey, null, 'no dead key opens');
	assert.deepEqual(page.stats(), stats);
	assert.deepEqual(page.progress(), ['ab', '', '', '']);
});

// ============================
// ======= 3/ Backspace =======
// ============================

test('Backspace erases a shown wrong character; its error stays', async () => {
	const page = await openPage({ text: 'ab.', prefs: { mode: 'insert' } });
	page.press('KeyD', 'KeyS');
	assert.deepEqual(page.progress(), ['', 'es', 'a', 'b.']);
	assert.equal(page.text('tr-next'), say('.erase_first'));
	page.paint();
	assert.equal(marks(page).KeyA, undefined, 'the next key is Backspace, not the expected one');
	page.clock.advance(500);
	assert.equal(page.down('Backspace').defaultPrevented, true);
	assert.deepEqual(page.progress(), ['', 'e', 'a', 'b.']);
	// A held Backspace is the visitor's, however fast it repeats.
	page.clock.advance(30);
	page.down('Backspace', { repeat: true });
	assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	assert.equal(page.stats()[3], '2');
	assert.equal(page.text('tr-next'), next('a', 'lp', 'base'));
});

test('Backspace with nothing to erase leaves the text and the measures', async () => {
	const page = await openPage({ text: 'ab.' });
	page.press('KeyA');
	page.clock.advance(300);
	page.down('Backspace');
	assert.equal(page.progress()[0], 'a');
	assert.equal(page.stats()[4], '0.0 s');
});

test("a driver's Backspace right after a character takes it back, with its error", async () => {
	const page = await openPage({ text: 'ab.' });
	page.press('KeyD');
	assert.equal(page.stats()[3], '1');
	page.clock.advance(3);
	page.down('Backspace');
	assert.equal(page.stats()[3], '0');
	page.clock.advance(REPLACE_MS);
	assert.equal(page.text('tr-announce'), '', 'a replaced character is no wrong key');
	assert.equal(page.$('tr-text').classList.contains('tr-flash'), false);
});

// ============================
// ======= 4/ System text =====
// ============================

test('the system text is taken as it is, its Backspace too', async () => {
	const page = await openPage({ text: 'ab.', prefs: { native: true, mode: 'insert' } });
	assert.equal(page.down('KeyD', { key: 'a' }).defaultPrevented, false);
	assert.equal(page.insert('a').defaultPrevented, true);
	page.up('KeyD');
	assert.equal(page.progress()[0], 'a');
	page.paint();
	assert.deepEqual(marks(page).KeyD, ['tr-key-right'], 'the pressed key lights, right');
	page.clock.advance(200);
	page.down('KeyA');
	page.insert('x');
	page.up('KeyA');
	assert.deepEqual(page.progress(), ['a', 'x', 'b', '.']);
	page.clock.advance(200);
	assert.equal(page.down('Backspace').defaultPrevented, true);
	assert.deepEqual(page.progress(), ['a', '', 'b', '.']);
	assert.equal(page.stats()[3], '1');
	// Held, it stays the visitor's Backspace: the error is not taken back.
	page.down('KeyA');
	page.insert('x');
	page.clock.advance(10);
	page.down('Backspace', { repeat: true });
	assert.equal(page.stats()[3], '2');
});

test('typed, pasted and replaced text is read; anything else is kept out', async () => {
	const page = await openPage({ text: 'abest.', prefs: { native: true } });
	for (const type of ['insertText', 'insertFromPaste', 'insertReplacementText']) {
		const [before] = page.progress();
		assert.equal(page.insert(page.progress()[2], type).defaultPrevented, true);
		assert.equal(page.progress()[0].length, before.length + 1, type);
	}
	assert.equal(page.insert('s', 'insertFromDrop').defaultPrevented, true);
	assert.equal(page.insert(null, 'deleteContentBackward').defaultPrevented, true);
	assert.equal(page.insert(null).defaultPrevented, true);
	assert.equal(page.insert('s', 'insertCompositionText').defaultPrevented, false);
	assert.equal(page.progress()[0], 'abe');
	assert.equal(page.stats()[3], '0');
});

test('a composition is read once it ends, and nothing stays in the field', async () => {
	const page = await openPage({ text: 'êa.', prefs: { native: true } });
	page.field().value = '^';
	page.clock.advance(100);
	page.down('KeyD', { isComposing: true });
	page.field().dispatch('compositionend', { data: 'ê' });
	assert.equal(page.field().value, '');
	assert.equal(page.progress()[0], 'ê');
	page.paint();
	assert.deepEqual(marks(page).KeyD, ['tr-key-right']);
	// A composition given up types nothing.
	page.clock.advance(300);
	page.field().dispatch('compositionend', { data: '' });
	assert.equal(page.progress()[0], 'ê');
	assert.equal(page.stats()[4], '0.0 s');
	const emulated = await openPage({ text: 'êa.' });
	emulated.field().value = 'ê';
	emulated.field().dispatch('compositionend', { data: 'ê' });
	assert.equal(emulated.field().value, '');
	assert.equal(emulated.progress()[0], '');
});

test("a driver's text without a key is typed as it is under emulation", async () => {
	const page = await openPage({ text: 'abes.' });
	page.insert('a');
	assert.equal(page.progress()[0], 'a', 'no key was pressed');
	page.down('KeyQ');
	page.insert('e');
	assert.equal(page.progress()[0], 'ab', "the system's text of an emulated key is dropped");
	for (const code of ['Unidentified', '']) {
		page.down(code);
		page.insert(page.progress()[2]);
	}
	assert.equal(page.progress()[0], 'abes');
	page.clock.advance(HIT_HOLD_MS);
	page.paint();
	assert.deepEqual(marks(page), { Period: ['tr-next-key'] }, 'no key is lit for it');
});

test('a wrong text without a key flashes and lights no key', async () => {
	const page = await openPage({ text: 'ab.' });
	page.insert('x');
	page.clock.advance(REPLACE_MS);
	page.paint();
	assert.equal(page.text('tr-announce'), say('.announce.error', { char: 'a' }));
	assert.deepEqual(marks(page), { KeyA: ['tr-next-key'] });
	const before = page.board.updates.length;
	page.clock.advance(HIT_HOLD_MS);
	page.paint();
	assert.equal(page.board.updates.length, before, 'no key is there to put out');
});

test('a hotstring types several characters at once, up to the end of the text', async () => {
	const page = await openPage({ text: 'abes', prefs: { native: true } });
	page.insert('ab');
	assert.equal(page.progress()[0], 'ab');
	assert.equal(page.clock.intervals(), 1, 'one clock for the live measures');
	page.insert('esat');
	assert.deepEqual(page.progress(), ['abes', '', '', '']);
	assert.equal(page.stats()[3], '0', 'what follows the end is not typed');
});

// ============================
// ======= 5/ Wrong keys ======
// ============================

test('a wrong key flashes, is said and shakes the next character', async () => {
	const page = await openPage({ text: 'ab.', calm: false });
	page.down('KeyD');
	assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	page.clock.advance(REPLACE_MS - 1);
	assert.equal(page.text('tr-announce'), '');
	assert.equal(page.$('tr-text').classList.contains('tr-flash'), false);
	page.clock.advance(1);
	assert.equal(page.text('tr-announce'), say('.announce.error', { char: 'a' }));
	assert.equal(page.$('tr-text').classList.contains('tr-flash'), true);
	assert.deepEqual(plain(page.$('tr-text').querySelector('mark').animations), [
		{
			frames: [
				{ transform: 'translateX(0)' },
				{ transform: 'translateX(-3px)' },
				{ transform: 'translateX(3px)' },
				{ transform: 'translateX(0)' }
			],
			timing: { duration: 160, easing: 'ease-in-out' }
		}
	]);
	const calm = await openPage({ text: 'ab.', calm: true });
	wrong(calm, 'KeyD');
	assert.equal(calm.$('tr-text').classList.contains('tr-flash'), true);
	assert.deepEqual(calm.$('tr-text').querySelector('mark').animations, []);
});

test('a burst of wrong keys is one sentence, the next one 700 ms later', async () => {
	const page = await openPage({ text: 'ab.' });
	wrong(page, 'KeyD');
	const announce = page.$('tr-announce');
	announce.textContent = '';
	page.clock.advance(699 - REPLACE_MS);
	wrong(page, 'KeyD');
	assert.equal(announce.textContent, '');
	page.clock.advance(1);
	page.down('KeyD');
	page.clock.advance(REPLACE_MS);
	assert.equal(announce.textContent, say('.announce.error', { char: 'a' }));
	announce.textContent = '';
	page.clock.advance(700 - REPLACE_MS);
	wrong(page, 'KeyD');
	assert.equal(announce.textContent, say('.announce.error', { char: 'a' }), 'at 700 ms exactly');
});

test('a wrong key of a text started again since is not said', async () => {
	const page = await openPage({ text: 'ab.' });
	page.down('KeyD');
	page.down('Escape');
	page.clock.advance(REPLACE_MS);
	assert.equal(page.text('tr-announce'), '');
	assert.equal(page.$('tr-text').classList.contains('tr-flash'), false);
});

test('a space is said by its word and marked in the text', async () => {
	const page = await openPage({ text: 'a b.' });
	assert.equal(page.$('tr-text').querySelector('mark').classList.contains('tr-space'), false);
	page.press('KeyA');
	assert.deepEqual(page.progress(), ['a', '', ' ', 'b.']);
	assert.equal(page.$('tr-text').querySelector('mark').classList.contains('tr-space'), true);
	assert.equal(page.text('tr-next'), next(say('.space'), 'lt', 'base'));
	wrong(page, 'KeyD');
	assert.equal(page.text('tr-announce'), say('.announce.error', { char: say('.space') }));
	page.press('Space');
	assert.equal(page.$('tr-text').querySelector('mark').classList.contains('tr-space'), false);
});

// ============================
// ======= 6/ Board ===========
// ============================

test('the next line names the finger and level, or the character alone', async () => {
	const page = await openPage({ text: 'Az\u2019.' });
	assert.equal(page.text('tr-next'), next('A', 'lp', 'shift'));
	page.paint();
	assert.deepEqual(marks(page), {
		KeyA: ['tr-next-key'],
		ShiftLeft: ['keyviz-pressed'],
		ShiftRight: ['keyviz-pressed']
	});
	page.down('KeyA', { shiftKey: true });
	assert.equal(
		page.text('tr-next'),
		say('.next_unknown', { char: 'z' }),
		'no finger is given its key'
	);
	page.press('IntlRo');
	// The typographic apostrophe is typed by the plain one's key.
	assert.equal(page.text('tr-next'), next('\u2019', 'rm', 'shift'));
});

test('the board is redrawn once after the text paints, for the latest stroke', async () => {
	const page = await openPage({ text: 'abes.' });
	page.paint();
	const before = page.board.updates.length;
	page.press('KeyA', 'KeyQ', 'KeyD');
	assert.equal(page.board.updates.length, before);
	page.clock.frame();
	assert.equal(page.board.updates.length, before, 'the frame paints the text first');
	page.clock.advance(0);
	assert.equal(page.board.updates.length, before + 1);
	const { options } = page.board.updates.at(-1);
	assert.deepEqual(Object.keys(page.board.updates.at(-1)), ['options']);
	assert.deepEqual(plain(options), {
		slots: ['base', 'shift'],
		keycap: true,
		deadKey: null,
		keys: {
			KeyD: { classes: ['tr-key-right'] },
			KeyS: { classes: ['tr-next-key'] },
			Space: { caption: 'Ergopti' }
		}
	});
	page.press('KeyS');
	page.paint();
	assert.equal(page.board.updates.length, before + 2, 'the next key draws again');
});

test('a key stays lit until shortly after its release', async () => {
	const page = await openPage({ text: 'abes.' });
	page.down('KeyA');
	page.clock.advance(1000);
	page.paint();
	assert.deepEqual(marks(page).KeyA, ['tr-key-right'], 'held, it stays lit');
	page.up('KeyJ');
	page.clock.advance(HIT_HOLD_MS);
	page.paint();
	assert.deepEqual(marks(page).KeyA, ['tr-key-right'], 'another key is released');
	page.up('KeyA');
	page.clock.advance(HIT_HOLD_MS - 1);
	page.paint();
	assert.deepEqual(marks(page).KeyA, ['tr-key-right']);
	page.clock.advance(1);
	page.paint();
	assert.deepEqual(marks(page), { KeyQ: ['tr-next-key'] });
	page.up('KeyA');
	assert.equal(page.clock.timers.size, page.clock.intervals(), 'nothing more to put out');
});

test('a key pressed while the last one goes out keeps its own light', async () => {
	const page = await openPage({ text: 'abes.' });
	page.press('KeyA');
	page.clock.advance(HIT_HOLD_MS - 20);
	page.down('KeyQ');
	page.clock.advance(HIT_HOLD_MS);
	page.paint();
	assert.deepEqual(marks(page).KeyQ, ['tr-key-right']);
});

test('a wrong key lights wrong, until its release or shortly after', async () => {
	const held = await openPage({ text: 'ab.' });
	wrong(held, 'KeyD');
	assert.deepEqual(marks(held), { KeyD: ['tr-key-wrong'], KeyA: ['tr-next-key'] });
	held.clock.advance(1000);
	held.paint();
	assert.deepEqual(marks(held).KeyD, ['tr-key-wrong'], 'held, it stays lit');
	held.up('KeyD');
	held.clock.advance(HIT_HOLD_MS);
	held.paint();
	assert.equal(marks(held).KeyD, undefined);

	// Released before it was judged: it is put out by itself.
	const released = await openPage({ text: 'ab.' });
	released.press('KeyD');
	released.clock.advance(REPLACE_MS);
	released.paint();
	assert.deepEqual(marks(released).KeyD, ['tr-key-wrong']);
	released.clock.advance(HIT_HOLD_MS);
	released.paint();
	assert.equal(marks(released).KeyD, undefined);

	// A key whose release the field never hears, the focus gone elsewhere.
	const left = await openPage({ text: 'ab.' });
	left.down('KeyD');
	left.$('tr-drill').focus();
	left.clock.advance(REPLACE_MS + HIT_HOLD_MS);
	left.paint();
	assert.equal(marks(left).KeyD, undefined);
});

test('a key put out while a new text is written waits for it', async () => {
	const page = await openPage({ text: 'ab.' });
	page.press('KeyA');
	page.click('tr-new');
	page.clock.advance(HIT_HOLD_MS);
	await settle();
	page.paint();
	assert.deepEqual(marks(page), { KeyA: ['tr-next-key'] });
});
