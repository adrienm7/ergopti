// tools/test/web-layout-editor-mutation/keyboard_map_board.test.cjs

/**
 * ==============================================================================
 * MODULE: Keyboard Map Board Test
 * DESCRIPTION:
 * What each key of « My keyboard » shows and says in each view: its action, its
 * color, the keys held for it, its warning, its marks and its links.
 *
 * ROOT CAUSE ENCODED:
 * The drawing is the only place a user sees what a key does now. A hold drawn as
 * a tap, or a key named without its warning, is believed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { test } = require('node:test');
const { openPage } = require('../lib/mutation-keyboard-map-page.cjs');
const { LEVELS, ROWS, row, snapshot } = require('../lib/mutation-keyboard-map-snapshot.cjs');

const plain = (value) => JSON.parse(JSON.stringify(value));
/** The page on some rows, in a view. */
function open(view, rows = ROWS, more = {}) {
	const page = openPage(snapshot({ rows, ...more }));
	page.choose(`view-${view}`);
	return page;
}
const look = (page, code) => page.key(code).classes.join(' ');
const says = (page, code) => plain(page.key(code)).name;
const runs = (page, code) => plain(page.key(code)).action;
const title = (kind) => `keyboard_map.kind.${kind}`;
const WARNING = 'keyboard_map.conflict.title';

// ==================================
// ======= 1/ Everything ============
// ==================================

test('a key has the color of its strongest kind, and says them all', () => {
	const page = open('all');
	assert.equal(look(page, 'AltLeft'), 'km-marked km-layer');
	assert.equal(
		says(page, 'AltLeft'),
		`key_name.left_alt, ${title('layer')}, ${title('combination')}, ${WARNING}`
	);
	assert.deepEqual(plain(page.key('KeyA')), {
		classes: ['km-quiet'],
		name: 'Q',
		tooltip: 'Q',
		caption: 'Q',
		captionSize: 'word'
	});
});

test('a kind chosen colors its keys alone', () => {
	const page = open('all');
	page.click(page.find('#kinds [data-kind="shortcut"]'));
	assert.equal(look(page, 'KeyS'), 'km-marked km-shortcut', 'not its strongest kind');
	assert.equal(look(page, 'CapsLock'), 'km-quiet');
});

test('a key the driver could not read is bare when it types a character, else named', () => {
	const page = open('all');
	assert.deepEqual([page.key('KeyG').caption, page.key('KeyG').captionSize], ['\u00a0', undefined]);
	const unknown = open('all', [row('key', ['IntlRo'], { action: 'copy' })]);
	assert.equal(unknown.key('Backquote').caption, '\u00a0');
	assert.equal(page.key('Tab').caption, 'layer_editor.key.tab');
	assert.equal(page.key('Quote').caption, '^', 'a dead key shows its accent');
});

test('the marks and the warnings are drawn where everything is', () => {
	const keysOf = (page, mark) => {
		const found = page.all(`#board .${mark}`).map((node) => {
			let at = node;
			while (!at.getAttribute('data-key-id')) at = at.parentNode;
			return at.getAttribute('data-key-id');
		});
		return found.sort();
	};
	const page = open('all');
	assert.deepEqual(keysOf(page, 'km-warning'), ['AltLeft', 'CapsLock']);
	assert.equal(keysOf(page, 'km-marks').length, 10);
	assert.equal(page.all('#board .km-numbers').length, 0);
	for (const view of ['presses', 'layers', 'shortcuts']) {
		page.choose(`view-${view}`);
		for (const mark of ['km-warning', 'km-marks', 'km-numbers'])
			assert.equal(page.all(`#board .${mark}`).length, 0, `${view}: ${mark}`);
	}
	page.choose('view-combinations');
	assert.equal(page.all('#board .km-numbers').length, 5);
	assert.equal(page.all('#board .km-marks').length, 0);
});

// ==================================
// ======= 2/ Short and long ========
// ==================================

test('a key shows its tap over its hold, whichever row comes first', () => {
	const page = open('presses', [
		row('tap_hold', ['caps_lock'], { hold: true, action: 'paste' }),
		row('tap_hold', ['caps_lock'], { taps: 2, action: 'undo' }),
		row('tap_hold', ['caps_lock'], { action: 'copy' }),
		row('pair', ['tab', 'KeyS'], { action: 'copy' }),
		row('tap_hold', ['tab'], { taps: 2, action: 'undo' }),
		row('tap_hold', ['left_alt'], { hold: true, opens: 'nav' }),
		row('key', ['KeyS'], { action: 'find' })
	]);
	assert.deepEqual(runs(page, 'CapsLock'), { words: 'Copy', name: 'Copy', held: 'Paste' });
	assert.equal(says(page, 'CapsLock'), 'key_name.caps_lock, Copy, Hold: Paste');
	assert.equal(look(page, 'CapsLock'), 'km-marked km-press');
	assert.deepEqual(runs(page, 'AltLeft'), {
		words: 'layer_editor.key.alt',
		name: 'key_name.left_alt',
		held: 'keyboard_map.nav_short'
	});
	assert.deepEqual(
		runs(page, 'KeyS'),
		{ words: 'Énorme Search', name: 'Énorme Search', corner: 'S' },
		'the usual character stays in the corner'
	);
	assert.equal(page.key('KeyS').tooltip, 'Énorme Search');
	assert.equal(runs(page, 'Tab'), undefined, 'neither a pair nor two taps are a press');
	assert.equal(look(page, 'Tab'), 'km-quiet');
});

test('no corner for a key that types several characters', () => {
	const levels = { base: { ...LEVELS.base, KeyE: 'qu' } };
	const page = open('presses', [row('key', ['KeyE'], { action: 'copy' })], { levels });
	assert.deepEqual(runs(page, 'KeyE'), { words: 'Copy', name: 'Copy' });
});

// ==================================
// ======= 3/ Under a held key ======
// ==================================

test('a layer shows its keys, and the key that holds it', () => {
	const page = open('layers');
	assert.equal(look(page, 'CapsLock'), 'km-marked km-layer');
	assert.equal(says(page, 'CapsLock'), `key_name.caps_lock, sg_actions.arrow_up, ${WARNING}`);
	assert.equal(look(page, 'AltLeft'), 'km-marked km-held');
	assert.deepEqual(runs(page, 'AltLeft'), { words: 'Ho\u00adld' });
	assert.equal(says(page, 'AltLeft'), `key_name.left_alt, Hold, ${WARNING}`);
	assert.equal(page.key('AltLeft').tooltip, 'key_name.left_alt');
	assert.equal(look(page, 'KeyS'), 'km-quiet');
});

test('a level of the layout shows what each key types there', () => {
	const page = open('layers');
	page.choose('layer-base');
	const { model, options } = page.drawn();
	assert.deepEqual(plain(options.keys), {});
	assert.deepEqual(plain(model.keys.KeyA), { base: { kind: 'text', text: 'q' } });
	assert.deepEqual(plain(model.keys.Quote), {
		base: { kind: 'dead', state: '^', terminator: '^' }
	});
	page.choose('layer-altgr');
	assert.deepEqual(Object.keys(page.drawn().model.keys), ['KeyA']);
	page.choose('view-all');
	assert.deepEqual(plain(page.drawn().model.keys), {}, 'no character of a level elsewhere');
});

test('the shortcuts of a modifier hold it, on the side drawn for either', () => {
	const held = {
		ctrl: 'ControlLeft',
		shift: 'ShiftLeft',
		alt: 'AltLeft',
		option: 'AltLeft',
		cmd: 'MetaLeft',
		super: 'MetaLeft',
		win: 'MetaLeft'
	};
	for (const [modifier, code] of Object.entries(held)) {
		const page = open('shortcuts', [
			row('gesture', [], { where: 'Swipe up', action: 'undo' }),
			row('shortcut', ['KeyS'], { modifiers: [modifier], action: 'copy' })
		]);
		assert.equal(look(page, code), 'km-marked km-held', modifier);
		assert.equal(look(page, 'KeyS'), 'km-marked km-shortcut');
		assert.equal(says(page, 'KeyS'), 'S, Copy');
		assert.equal(look(page, 'KeyA'), 'km-quiet', 'a gesture is on no key');
	}
});

test('a key keeps the color of the shortcuts there, and nothing is held elsewhere', () => {
	const page = open('shortcuts');
	assert.equal(look(page, 'KeyS'), 'km-marked km-shortcut', 'it is in a combination too');
	assert.equal(look(page, 'ControlLeft'), 'km-marked km-held');
	page.choose('view-all');
	assert.equal(look(page, 'ControlLeft'), 'km-quiet');
	const gesture = open('shortcuts', [row('gesture', [], { where: 'Swipe up', action: 'undo' })]);
	assert.equal(look(gesture, 'KeyS'), 'km-quiet', 'no modifier to hold');
});

test('two modifiers are both held, and a script shortcut holds its first key', () => {
	const page = open('shortcuts', [
		row('shortcut', ['KeyS'], { modifiers: ['shift', 'ctrl'], action: 'copy' })
	]);
	assert.deepEqual(
		[look(page, 'ControlLeft'), look(page, 'ShiftLeft')],
		Array(2).fill('km-marked km-held')
	);
	const script = open('shortcuts', [row('script', ['alt_gr', 'backspace'], { action: 'undo' })]);
	assert.equal(look(script, 'AltRight'), 'km-marked km-held');
	assert.equal(says(script, 'Backspace'), 'key_name.backspace, Undo');
});

// ==================================
// ======= 4/ Combinations ==========
// ==================================

test('a combination is linked with an arrow only when its order matters', () => {
	const page = open('combinations', [
		row('chord', ['KeyS', 'KeyE'], { action: 'copy' }),
		row('release', ['KeyK', 'KeyA'], { action: 'copy' }),
		row('pair', ['left_alt', 'tab'], { action: 'paste' })
	]);
	assert.equal(page.all('#board .km-line').length, 3);
	assert.equal(page.all('#board .km-head').length, 1, 'the pair');
	assert.equal(page.all('#board .km-gap').length, 2, 'the chord and the release');
	assert.equal(look(page, 'KeyS'), 'km-marked km-combination');
	assert.equal(look(page, 'KeyG'), 'km-quiet');
	assert.equal(says(page, 'KeyS'), `S, ${title('combination')}`);
	assert.deepEqual(
		['KeyS', 'KeyE'].map((code) => runs(page, code)),
		[undefined, undefined]
	);
	page.choose('view-all');
	assert.equal(page.all('#board .km-line').length, 0, 'no link in another view');
});

test('a key with another kind too keeps the color of the combinations there', () => {
	const page = open('combinations');
	assert.equal(look(page, 'AltLeft'), 'km-marked km-combination');
	assert.equal(look(page, 'Backquote'), 'km-quiet');
});

// ==================================
// ======= 5/ The board =============
// ==================================

test('the board takes the focus on the key chosen, else on its first', () => {
	const page = open('all');
	const { focusKey, layerKeys, options } = page.drawn();
	assert.deepEqual(
		[focusKey, layerKeys, options.name, options.single],
		['Backquote', false, 'Ergo', 'base']
	);
	page.press('KeyS');
	assert.equal(page.drawn().focusKey, 'KeyS');
	assert.deepEqual(
		['KeyS', 'KeyA'].map((code) => page.key(code).classes.includes('km-chosen')),
		[true, false]
	);
});
