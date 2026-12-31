// packages/layout/keyviz/tests/web/unit/mutation_mount_keys.test.js

/**
 * What a reader does on a mounted board: arrows, Home and End, Enter, Space,
 * Escape and clicks; the layers and dead keys they open, what the status line
 * says of it, and the magnifier that shows the key under the pointer or focus.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import {
	AZERTY,
	buttonOf,
	focusedKey,
	keyOf,
	send,
	settled,
	tabStops,
	assertOther,
	assertSame
} from './mutation_dom.js';
import { ALL, mounted, ghost, nameOf } from './mutation_mount_keys_helpers.js';

// =============================
// ===== Walking the board =====
// =============================

test('arrows, Home and End move the focus, the tab stop and the magnifier', (t) => {
	const { root, press, marked, shown } = mounted(t);
	buttonOf(root, 'Backquote').focus();
	for (const [key, id] of [
		['ArrowRight', 'Digit1'],
		['ArrowDown', 'KeyQ'],
		['ArrowRight', 'KeyW'],
		['ArrowUp', 'Digit2'],
		['ArrowLeft', 'Digit1'],
		['End', 'Backspace'],
		['Home', 'Backquote']
	]) {
		const event = press(key);
		assert.equal(focusedKey(), id, key);
		assert.deepEqual(tabStops(root), [id]);
		assert.deepEqual(marked(), [[id], [id]]);
		assert.equal(event.defaultPrevented, true, 'the page does not scroll');
	}
	assert.equal(shown(), '<');
	assert.equal(press('ArrowLeft').defaultPrevented, true, 'nor at the edge');
	assert.equal(focusedKey(), 'Backquote');
});

test('the magnifier follows the arrows even where the focus is not drawn', (t) => {
	const { document, root, press, marked } = mounted(t);
	document.focusVisible = false;
	buttonOf(root, 'Backquote').focus();
	assert.deepEqual(marked(), [[], []]);
	press('ArrowRight');
	assert.deepEqual(marked(), [['Digit1'], ['Digit1']]);
});

test('arrows and row edges pass over figures', (t) => {
	const keys = { Digit1: { figure: true }, Backspace: { figure: true } };
	const { root, press } = mounted(t, { options: { keys } });
	buttonOf(root, 'Backquote').focus();
	press('ArrowRight');
	assert.equal(focusedKey(), 'Digit2');
	press('End');
	assert.equal(focusedKey(), 'Equal');
});

test('other keys, and keys pressed beside the keyboard, are left to the page', (t) => {
	const keys = [];
	const { host, root, press } = mounted(t, { onKey: ({ key }) => keys.push(key.id) });
	buttonOf(root, 'ShiftLeft').focus();
	for (const key of ['a', 'Tab', 'constructor']) assert.equal(press(key).defaultPrevented, false);
	assert.equal(focusedKey(), 'ShiftLeft');
	for (const key of ['ArrowRight', 'Enter', 'Escape'])
		assert.equal(send(host, 'keydown', { key }).defaultPrevented, false);
	send(host, 'click');
	assert.deepEqual(keys, []);
});

// ================================
// ===== Layers and dead keys =====
// ================================

for (const key of ['Enter', ' '])
	test(`« ${key} » on a dead key opens what it gives, then closes it`, (t) => {
		const { board, root, press, status } = mounted(t);
		buttonOf(root, 'BracketLeft').focus();
		assert.equal(press(key).defaultPrevented, true);
		assert.deepEqual(board.layerState(), { layer: 'all', deadKey: 'circumflex' });
		assert.equal(keyOf(root, 'KeyQ').querySelector('text').textContent, 'â');
		assert.equal(status(), 'Showing what follows the dead key ^. Press Escape to go back.');
		assert.equal(focusedKey(), 'BracketLeft', 'the focus stays through the drawing');
		const [text, close] = root.querySelector('.keyviz-dead-panel').children;
		assert.equal(root.querySelector('.keyviz-dead-panel').hidden, false);
		assert.equal(text.textContent, 'Dead key ^: what each key gives after it');
		assert.equal(close.textContent, 'Back to the layout');
		press(key);
		assert.deepEqual(board.layerState(), ALL);
		assert.equal(status(), 'Back to the layout.');
		assert.equal(root.querySelector('.keyviz-dead-panel').hidden, true);
	});

test('a click on a modifier latches it, moves the tab stop there, and releases it', (t) => {
	const { board, root, click, status } = mounted(t);
	click('ShiftLeft');
	assert.deepEqual(board.layerState(), { layer: 'shift', deadKey: null });
	assert.equal(status(), 'Showing the layer Shift.');
	assert.equal(focusedKey(), 'ShiftLeft');
	assert.deepEqual(tabStops(root), ['ShiftLeft']);
	assert.equal(buttonOf(root, 'ShiftLeft').getAttribute('aria-pressed'), 'true');
	assert.equal(keyOf(root, 'KeyQ').querySelectorAll('text').length, 1);
	click('ShiftLeft');
	assert.deepEqual(board.layerState(), ALL);
	assert.equal(status(), 'Back to the layout.');
});

test('Shift under a dead key says its layer, and another dead key its name', (t) => {
	const { board, click, status } = mounted(t, { controls: { layers: true } });
	click('BracketLeft');
	click('ShiftLeft');
	assert.deepEqual(board.layerState(), { layer: 'shift', deadKey: 'circumflex' });
	assert.equal(status(), 'Showing the layer Shift.');
	const select = board.element.querySelector('select');
	select.value = 'dead:diaeresis';
	send(select, 'change');
	assert.equal(status(), 'Showing what follows the dead key ¨. Press Escape to go back.');
	select.value = 'option';
	send(select, 'change');
	assert.equal(status(), 'Back to the layout.', 'a layer that closes the dead key says so');
	assert.deepEqual(board.layerState(), { layer: 'option', deadKey: null });
});

test('an overlay is said by its own name, else by its label, else by its id', (t) => {
	const nav = { name: 'Navigation', keys: { KeyQ: { symbol: '↖', name: 'Home' } } };
	class Overlays {
		constructor(own) {
			Object.assign(this, own);
		}
	}
	Overlays.prototype.shift = { name: 'Not an overlay of this board' };
	const { board, root, status } = mounted(t, {
		controls: { layers: true },
		overlays: new Overlays({ layer: nav, mine: { keys: {} }, drawn: null, command: null })
	});
	const select = root.querySelector('select');
	for (const [layer, said] of [
		['layer', 'Navigation'],
		['mine', 'mine'],
		['drawn', 'drawn'],
		['command', 'Command'],
		['shift', 'Shift']
	]) {
		select.value = layer;
		send(select, 'change');
		assert.equal(status(), `Showing the layer ${said}.`);
	}
	board.update({ layerState: { layer: 'layer', deadKey: null } });
	assert.equal(keyOf(root, 'KeyQ').querySelector('text').textContent, '↖');
});

test('a layer without a label is said by its id', (t) => {
	const combinations = { ...AZERTY.combinations, odd: 'shift' };
	const { root, status } = mounted(t, {
		model: { ...AZERTY, combinations },
		controls: { layers: true },
		onLayerState() {},
		layerState: { layer: 'odd', deadKey: null }
	});
	const select = root.querySelector('select');
	select.value = 'odd';
	send(select, 'change');
	assert.equal(status(), 'Showing the layer odd.');
});

test('Escape goes back to every layer, on the key it was pressed on', (t) => {
	const { board, root, click, press, status, magnifier } = mounted(t);
	click('ShiftLeft');
	buttonOf(root, 'KeyQ').focus();
	assert.equal(magnifier.hidden, false);
	assert.equal(press('Escape').defaultPrevented, true);
	assert.deepEqual(board.layerState(), ALL);
	assert.equal(status(), 'Back to the layout.');
	assert.equal(focusedKey(), 'KeyQ');
	assert.deepEqual(tabStops(root), ['KeyQ']);
});

test('Escape belongs to the board only when it closes something', (t) => {
	const { board, root, click, press, status, marked, magnifier } = mounted(t);
	buttonOf(root, 'KeyQ').focus();
	assert.deepEqual(marked(), [['KeyQ'], ['KeyQ']]);
	assert.equal(press('Escape').defaultPrevented, true, 'it closes the magnifier');
	assert.equal(magnifier.hidden, true);
	assert.deepEqual(marked(), [[], []]);
	assert.equal(press('Escape').defaultPrevented, false, 'a dialog around it may close');
	assert.equal(status(), '', 'nothing changed, nothing is said');
	board.update({ magnifier: false });
	click('ShiftLeft');
	assert.equal(press('Escape').defaultPrevented, true, 'it leaves a layer');
	assert.equal(press('Escape').defaultPrevented, false);
});

test('the button of an open dead key closes it and gives the focus to the board', (t) => {
	const { board, root, click, status } = mounted(t);
	click('BracketLeft');
	const close = root.querySelector('.keyviz-dead-panel button');
	close.focus();
	send(close, 'click');
	assert.deepEqual(board.layerState(), ALL);
	assert.equal(status(), 'Back to the layout.');
	assert.equal(focusedKey(), 'BracketLeft');
});

test('a page that owns the layers is asked, and draws them itself', (t) => {
	const asked = [];
	const { board, root, host, click } = mounted(t, {
		onLayerState: (state) => asked.push(state),
		options: { single: 'base' }
	});
	const before = host.innerHTML;
	click('ShiftLeft');
	assert.deepEqual(asked, [{ layer: 'shift', deadKey: null }]);
	assert.deepEqual(board.layerState(), ALL);
	assert.equal(host.innerHTML, before);
	board.update({ layerState: asked[0] });
	assert.equal(keyOf(root, 'KeyQ').querySelector('text').textContent, 'a', 'its options draw');
	assert.equal(buttonOf(root, 'ShiftLeft').getAttribute('aria-pressed'), 'true');
	assert.equal(buttonOf(root, 'AltRight').getAttribute('aria-pressed'), 'false');
});

test('a board on every layer keeps the slots its page chose, and leaves them for a layer', (t) => {
	const { root, click } = mounted(t, { options: { single: 'base' } });
	const texts = (id) =>
		keyOf(root, id)
			.querySelectorAll('text')
			.map((text) => text.textContent);
	assert.deepEqual(texts('KeyE'), ['e']);
	click('AltRight');
	assert.deepEqual(texts('KeyE'), ['€']);
	click('AltRight');
	assert.deepEqual(texts('KeyE'), ['e']);
	click('BracketLeft');
	assert.deepEqual(texts('KeyE'), ['ê', 'Ê']);
});

test('the page hears of every key with the view it leaves', (t) => {
	const heard = [];
	const { board, click } = mounted(t, { onKey: (event) => heard.push(event) });
	click('KeyQ');
	click('ShiftLeft');
	assert.deepEqual(
		heard.map(({ key }) => key.id),
		['KeyQ', 'ShiftLeft']
	);
	assertOther(heard[0].view, heard[1].view);
	assertSame(heard[1].view, board.view());
	assert.equal(board.layerState().layer, 'shift');
});

test('a board whose keys the page selects changes no layer', (t) => {
	const heard = [];
	const { board, click, status } = mounted(t, {
		layerKeys: false,
		onKey: ({ key }) => heard.push(key.id)
	});
	click('ShiftLeft');
	click('BracketLeft');
	assert.deepEqual(heard, ['ShiftLeft', 'BracketLeft']);
	assert.deepEqual(board.layerState(), ALL);
	assert.equal(status(), '');
});

test('a board that explains one layer keeps it, and shows no button', (t) => {
	const layerState = { layer: 'shift', deadKey: null };
	const { board, root, press, click, status } = mounted(t, { layerKeys: false, layerState });
	const said = (id) =>
		['role', 'aria-pressed'].map((name) => buttonOf(root, id).getAttribute(name));
	const instructions = () => root.querySelector('desc').textContent;
	for (const id of ['ShiftLeft', 'BracketLeft']) {
		assert.deepEqual(said(id), ['img', null], id);
		click(id);
		buttonOf(root, id).focus();
		for (const key of ['Enter', 'Escape']) press(key);
		assert.deepEqual(board.layerState(), layerState);
	}
	assert.equal(status(), '');
	assert.equal(instructions(), '', 'nothing to press is named');

	// The same board, its keys given back to the reader.
	board.update({ layerKeys: true });
	assert.deepEqual(said('ShiftLeft'), ['button', 'true']);
	assert.notEqual(instructions(), '');
	click('ShiftLeft');
	assert.notDeepEqual(board.layerState(), layerState);
});

test('a dead key a board explains has no button to leave it', (t) => {
	const dead = Object.keys(AZERTY.deadKeys)[0];
	const layerState = { layer: 'all', deadKey: dead };
	const { board, root } = mounted(t, { layerKeys: false, layerState });
	const close = root.querySelector('.keyviz-dead-panel').querySelector('button');
	assert.equal(close.hidden, true);
	board.update({ layerKeys: true });
	assert.equal(close.hidden, false);
});

test('a figure, or an element of the page, activates nothing', (t) => {
	const heard = [];
	const { board, root, host, click } = mounted(t, {
		onKey: ({ key }) => heard.push(key.id),
		options: { keys: { ShiftLeft: { figure: true } } }
	});
	click('ShiftLeft');
	send(ghost(host, true), 'click');
	assert.deepEqual(heard, []);
	assert.deepEqual(board.layerState(), ALL);
	board.update({});
	assert.deepEqual(tabStops(root), ['Backquote'], 'nor takes the tab stop');
});

test("closing a dead key after Escape on the page's own element does not fail", (t) => {
	const asked = [];
	const { document, root, host } = mounted(t, {
		layerState: { layer: 'all', deadKey: 'circumflex' },
		onLayerState: (state) => asked.push(state)
	});
	send(ghost(host, false), 'keydown', { key: 'Escape' });
	send(root.querySelector('.keyviz-dead-panel button'), 'click');
	assert.deepEqual(asked, [ALL, ALL]);
	assertSame(document.activeElement, document.body);
});

// =========================
// ===== The magnifier =====
// =========================

test('hovering a key magnifies it alone, until the pointer leaves the board', (t) => {
	const { root, hover, marked, shown, magnifier } = mounted(t);
	assert.equal(shown(), null);
	hover('KeyQ');
	assert.deepEqual(marked(), [['KeyQ'], ['KeyQ']]);
	assert.equal(shown(), 'a');
	hover('KeyW');
	assert.deepEqual(marked(), [['KeyW'], ['KeyW']]);
	assert.equal(shown(), 'z');
	send(root, 'pointerleave', { bubbles: false });
	assert.deepEqual(marked(), [[], []]);
	assert.equal(magnifier.hidden, true);
});

test('a pointer moving inside one key never takes its description away', (t) => {
	const { root, hover, magnifier } = mounted(t);
	hover('KeyQ');
	const observer = new MutationObserver(() => {});
	const button = buttonOf(root, 'KeyQ');
	observer.observe(button, { attributes: true });
	hover('KeyQ');
	assert.deepEqual(
		observer.takeRecords().map(({ oldValue }) => oldValue),
		[magnifier.id]
	);
	observer.disconnect();
});

test('a drawing hides the magnifier, a key it removes included', (t) => {
	const { board, hover, marked, magnifier } = mounted(t);
	hover('KeyQ');
	board.update({ options: { keys: { KeyQ: { hidden: true } } } });
	assert.equal(magnifier.hidden, true);
	hover('KeyW');
	board.update({});
	assert.equal(magnifier.hidden, true);
	assert.deepEqual(marked(), [[], []]);
});

test('a page may do without the magnifier', (t) => {
	const { root, hover, marked, magnifier } = mounted(t, { magnifier: false });
	hover('KeyQ');
	buttonOf(root, 'KeyW').focus();
	assert.equal(magnifier.hidden, true);
	assert.deepEqual(marked(), [[], []]);
});

test('the pointer over anything but a key magnifies nothing', (t) => {
	const { host, root, marked, magnifier } = mounted(t);
	send(host, 'pointerover');
	const text = keyOf(root, 'KeyQ').querySelector('text').firstChild;
	send(text, 'pointerover');
	send(text, 'focusin');
	send(ghost(host, false), 'pointerover');
	assert.equal(magnifier.hidden, true);
	send(ghost(host, true), 'pointerover');
	assert.deepEqual(marked(), [[], []]);
});

test('the focus magnifies a key where it is drawn, and leaving the board hides it', (t) => {
	const { document, root, host, marked, magnifier } = mounted(t);
	const outside = document.createElement('button');
	const inside = document.createElement('button');
	document.body.append(outside);
	host.append(inside);
	document.focusVisible = false;
	buttonOf(root, 'KeyQ').focus();
	assert.equal(magnifier.hidden, true, 'a click is no reason to magnify');
	document.focusVisible = true;
	buttonOf(root, 'KeyW').focus();
	assert.deepEqual(marked(), [['KeyW'], ['KeyW']]);
	inside.focus();
	assert.equal(magnifier.hidden, false, 'the focus is still in the board');
	buttonOf(root, 'KeyW').focus();
	outside.focus();
	assert.equal(magnifier.hidden, true);
	assert.deepEqual(marked(), [[], []]);
});

test('the magnifier names each character, asking the page once for each', (t) => {
	const asked = [];
	const names = { a: 'LETTER A', b: 'LETTER B', '!': undefined };
	const single = (text) => ({ base: { kind: 'text', text } });
	const model = {
		...AZERTY,
		keys: { KeyQ: single('ab'), KeyW: single('a!'), KeyE: single('ba') }
	};
	const { board, hover, magnifier } = mounted(t, { model, options: { single: 'base' } });
	hover('KeyQ');
	assert.equal(nameOf(magnifier), 'U+0061 U+0062', 'without names, code points alone');
	board.update({
		characterName(char) {
			asked.push(char);
			return names[char];
		}
	});
	hover('KeyQ');
	assert.equal(nameOf(magnifier), 'LETTER A + LETTER B · U+0061 U+0062');
	hover('KeyW');
	assert.equal(nameOf(magnifier), 'U+0061 U+0021', 'a name is whole or not given');
	hover('KeyE');
	assert.equal(nameOf(magnifier), 'LETTER B + LETTER A · U+0062 U+0061');
	hover('KeyW');
	assert.deepEqual(asked, ['a', 'b', '!']);
});

test('a name that comes later is shown when it comes, and the magnifier placed again', async (t) => {
	const { document, root, hover, magnifier } = mounted(t, {
		characterName: (char) => Promise.resolve(char === 'a' ? 'LETTER A' : undefined)
	});
	document.layout = (element) => {
		if (element === magnifier)
			return { width: 100, height: /LETTER/.test(magnifier.innerHTML) ? 50 : 20 };
		if (element === root) return { width: 1000, height: 400 };
		return { left: 200, top: 100, width: 40, height: 40 };
	};
	hover('KeyQ');
	assert.equal(nameOf(magnifier), 'U+0061');
	const top = magnifier.style.top;
	await settled();
	assert.equal(nameOf(magnifier), 'LETTER A · U+0061');
	assert.notEqual(magnifier.style.top, top);
	hover('KeyW');
	await settled();
	assert.equal(nameOf(magnifier), 'U+007A', 'a character without a name');
});

test('a name that comes too late changes nothing', async (t) => {
	const { board, root, hover, magnifier } = mounted(t, {
		characterName: async (char) => `NAME ${char}`
	});
	hover('KeyQ');
	send(root, 'pointerleave', { bubbles: false });
	await settled();
	assert.equal(magnifier.hidden, true);
	hover('KeyW');
	const before = magnifier.innerHTML;
	board.destroy();
	await settled();
	assert.equal(magnifier.innerHTML, before);
});
