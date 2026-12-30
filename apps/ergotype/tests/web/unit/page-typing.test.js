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
const { openPage, plain, say, sayNext, settle } = require('./page-fixture.cjs');

// How long a wrong key waits for a driver's Backspace, and a key stays lit.
const REPLACE_MS = 60;
const HIT_HOLD_MS = 120;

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
	assert.equal(page.text('tr-next'), sayNext('æ', 'lp', 'altgr'));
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

test('Alt opens no browser menu while the system text is read either', async () => {
	const page = await openPage({ text: 'ab.', prefs: { native: true } });
	assert.equal(page.down('AltRight').defaultPrevented, true);
	assert.equal(page.down('AltLeft').defaultPrevented, true);
	assert.equal(page.down('ShiftLeft').defaultPrevented, false);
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
	assert.equal(page.text('tr-next'), sayNext('ê', 'rm', 'base'));
	page.paint();
	assert.deepEqual(page.marks(), { KeyK: ['tr-next-key'] });
	page.press('KeyK');
	assert.deepEqual(page.progress(), ['', '', 'ê', 'a.']);
	assert.equal(page.text('tr-next'), sayNext('ê', 'lm', 'base'));
	page.paint();
	assert.equal(page.drawn().deadKey, '^');
	assert.deepEqual(page.marks(), { KeyD: ['tr-next-key'] });
	page.press('KeyD');
	page.paint();
	assert.equal(page.progress()[0], 'ê');
	assert.equal(page.drawn().deadKey, null);
	// A dead key opened for a plain character leaves that character's own key next.
	page.press('KeyK');
	assert.equal(page.text('tr-next'), sayNext('a', 'lp', 'base'));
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
		assert.equal(page.holder(), 'tr-input');
	}
});

test('once the text is over, keys and text change nothing', async () => {
	const page = await openPage({ text: 'ab' });
	page.press('KeyA', 'KeyQ');
	page.clock.advance(HIT_HOLD_MS);
	page.paint();
	assert.deepEqual(page.progress(), ['ab', '', '', '']);
	assert.equal(page.text('tr-next'), say('.finished'));
	assert.deepEqual(page.marks(), {});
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
	assert.equal(page.marks().KeyA, undefined, 'the next key is Backspace, not the expected one');
	page.clock.advance(500);
	assert.equal(page.down('Backspace').defaultPrevented, true);
	assert.deepEqual(page.progress(), ['', 'e', 'a', 'b.']);
	// A held Backspace is the visitor's, however fast it repeats.
	page.clock.advance(30);
	page.down('Backspace', { repeat: true });
	assert.deepEqual(page.progress(), ['', '', 'a', 'b.']);
	assert.equal(page.stats()[3], '2');
	assert.equal(page.text('tr-next'), sayNext('a', 'lp', 'base'));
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
	assert.deepEqual(page.marks().KeyD, ['tr-key-right'], 'the pressed key lights, right');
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
	assert.deepEqual(page.marks().KeyD, ['tr-key-right']);
	// A composition given up types nothing.
	page.clock.advance(300);
	page.field().dispatch('compositionend', { data: '' });
	assert.equal(page.progress()[0], 'ê');
	assert.equal(page.stats()[4], '0.0 s');
	// A keyboard on the screen composes without telling a key: the text is typed all the same.
	const touch = await openPage({ text: 'êa.', prefs: { native: true } });
	touch.field().dispatch('compositionend', { data: 'ê' });
	assert.equal(touch.progress()[0], 'ê');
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
	assert.deepEqual(page.marks(), { Period: ['tr-next-key'] }, 'no key is lit for it');
});

test('a wrong text without a key flashes and lights no key', async () => {
	const page = await openPage({ text: 'ab.' });
	page.insert('x');
	page.clock.advance(REPLACE_MS);
	page.paint();
	assert.equal(page.text('tr-announce'), say('.announce.error', { char: 'a' }));
	assert.deepEqual(page.marks(), { KeyA: ['tr-next-key'] });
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
	assert.equal(page.text('tr-next'), sayNext(say('.space'), 'lt', 'base'));
	wrong(page, 'KeyD');
	assert.equal(page.text('tr-announce'), say('.announce.error', { char: say('.space') }));
	page.press('Space');
	assert.equal(page.$('tr-text').querySelector('mark').classList.contains('tr-space'), false);
});
