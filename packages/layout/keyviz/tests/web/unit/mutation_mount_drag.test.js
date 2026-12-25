// packages/layout/keyviz/tests/web/unit/mutation_mount_drag.test.js

/**
 * Keys a page lets the reader move: a press becomes a drag after a few
 * pixels, marks where it comes from and where it would land, and asks the
 * page for the move at the drop; the click that ends it activates nothing.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { getGeometry, mountKeyviz } from '../../../src/web/index.js';
import { AZERTY, buttonOf, keyOf, openPage, send } from './mutation_dom.js';

const ISO = getGeometry('iso');
const START = { clientX: 100, clientY: 50 };

/** A board whose keys move, and a pointer that hits what `over` names. */
function mounted(t, config = {}) {
	const document = openPage(t);
	const container = document.createElement('div');
	document.body.append(container);
	const moves = [];
	const keys = [];
	const board = mountKeyviz(container, {
		model: AZERTY,
		geometry: ISO,
		onMove: (move) => moves.push(move),
		onKey: ({ key }) => keys.push(key.id),
		...config
	});
	const root = board.element;
	let hit = null;
	// The pointer is over an element only where it really is.
	let at = null;
	document.pointed = (x, y) => (at && at.clientX === x && at.clientY === y ? hit : null);
	const pointer = (type, point, over, init) => {
		at = point;
		hit = typeof over === 'string' ? buttonOf(root, over) : over;
		return send(document, type, { ctrlKey: false, altKey: false, ...point, ...init });
	};
	const marks = (name) =>
		root.querySelectorAll(`.${name}`).map((key) => key.getAttribute('data-key-id'));
	return {
		document,
		board,
		root,
		moves,
		keys,
		down: (id, init) => send(buttonOf(root, id), 'pointerdown', { button: 0, ...START, ...init }),
		move: (point, over) => pointer('pointermove', point, over),
		up: (point, over, init) => pointer('pointerup', point, over, init),
		click: (id) => send(buttonOf(root, id), 'click'),
		drag: () => ({
			dragging: root.classList.contains('keyviz-dragging'),
			source: marks('keyviz-drag-source'),
			target: marks('keyviz-drop-target')
		})
	};
}

const NONE = { dragging: false, source: [], target: [] };
const FAR = { clientX: 200, clientY: 80 };

test('a key dragged onto another asks the page for the move, and clicks nothing', (t) => {
	const { root, moves, keys, down, move, up, click, drag } = mounted(t);
	const magnifier = root.querySelector('.keyviz-magnifier');
	send(buttonOf(root, 'KeyQ'), 'pointerover');
	assert.equal(magnifier.hidden, false);
	down('KeyQ');
	assert.deepEqual(drag(), NONE);
	assert.equal(move(FAR, 'KeyW').defaultPrevented, true, 'no text is selected');
	assert.equal(magnifier.hidden, true);
	assert.deepEqual(drag(), { dragging: true, source: ['KeyQ'], target: ['KeyW'] });
	move({ clientX: 240, clientY: 80 }, 'KeyE');
	assert.deepEqual(drag(), { dragging: true, source: ['KeyQ'], target: ['KeyE'] });
	move(START, 'KeyQ');
	assert.deepEqual(drag(), { dragging: true, source: ['KeyQ'], target: [] }, 'not onto itself');
	move(FAR, 'KeyW');
	up(FAR, 'KeyW');
	assert.deepEqual(moves, [{ from: 'KeyQ', to: 'KeyW', copy: false }]);
	assert.deepEqual(drag(), NONE);
	click('KeyW');
	assert.deepEqual(keys, [], 'the click that ends the drag is the drop');
	click('KeyW');
	assert.deepEqual(keys, ['KeyW'], 'the next one is a click');
	move(FAR, 'KeyE');
	up(FAR, 'KeyE');
	assert.equal(moves.length, 1, 'the drag is over');
});

test('Ctrl or Alt held at the drop copies', (t) => {
	const { moves, down, move, up } = mounted(t);
	for (const init of [{ ctrlKey: true }, { altKey: true }, {}]) {
		down('KeyQ');
		move(FAR, 'KeyW');
		up(FAR, 'KeyW', init);
	}
	assert.deepEqual(
		moves.map(({ copy }) => copy),
		[true, true, false]
	);
});

test('a press that travels less than six pixels is a click', (t) => {
	const { moves, keys, down, move, up, click, drag } = mounted(t);
	const near = { clientX: 104, clientY: 54 };
	down('KeyQ');
	assert.equal(move(near, 'KeyW').defaultPrevented, false);
	assert.deepEqual(drag(), NONE);
	up(near, 'KeyW');
	click('KeyQ');
	assert.deepEqual(moves, []);
	assert.deepEqual(keys, ['KeyQ']);
	for (const point of [
		{ clientX: 106, clientY: 50 },
		{ clientX: 100, clientY: 44 }
	]) {
		down('KeyQ');
		move(point, 'KeyQ');
		assert.equal(drag().dragging, true, 'six pixels on either axis start a drag');
		send(document, 'pointercancel');
	}
});

test('a drop outside the keys, or on the key itself, moves nothing', (t) => {
	const { document, root, moves, down, move, up, drag } = mounted(t);
	const elsewhere = document.createElement('div');
	elsewhere.setAttribute('data-key-id', 'KeyW');
	document.body.append(elsewhere);
	for (const over of [null, elsewhere, root, 'KeyQ']) {
		down('KeyQ');
		move(FAR, over);
		assert.deepEqual(drag(), { dragging: true, source: ['KeyQ'], target: [] });
		assert.equal(elsewhere.classList.contains('keyviz-drop-target'), false);
		up(FAR, over);
		assert.deepEqual(drag(), NONE);
	}
	assert.deepEqual(moves, []);
});

test('only the main button, on a key, of a board that moves keys starts a drag', (t) => {
	const { board, root, moves, down, move, up, drag } = mounted(t);
	const text = keyOf(root, 'KeyQ').querySelector('text').firstChild;
	const starts = [
		() => down('KeyQ', { button: 2 }),
		() => send(root.querySelector('.keyviz-board'), 'pointerdown', { button: 0, ...START }),
		() => send(text, 'pointerdown', { button: 0, ...START }),
		() => {
			board.update({ onMove: undefined });
			down('KeyQ');
		}
	];
	for (const start of starts) {
		start();
		assert.equal(move(FAR, 'KeyW').defaultPrevented, false);
		assert.deepEqual(drag(), NONE);
		up(FAR, 'KeyW');
	}
	assert.deepEqual(moves, []);
});

test('a drop without its click does not swallow the next one', (t) => {
	const { keys, down, move, up, click } = mounted(t);
	down('KeyQ');
	move(FAR, 'KeyW');
	up(FAR, 'KeyW');
	down('KeyE');
	up(START, 'KeyE');
	click('KeyE');
	assert.deepEqual(keys, ['KeyE']);
});

test('a cancelled pointer ends the drag, and touches nothing when there is none', (t) => {
	const { document, root, moves, down, move, up, drag } = mounted(t);
	down('KeyQ');
	move(FAR, 'KeyW');
	send(document, 'pointercancel');
	assert.deepEqual(drag(), NONE);
	up(FAR, 'KeyW');
	assert.deepEqual(moves, []);
	const observer = new MutationObserver(() => {});
	observer.observe(root, { attributes: true, subtree: true });
	send(document, 'pointercancel');
	assert.equal(observer.takeRecords().length, 0);
	observer.disconnect();
});

test('a key the page removes under the pointer does not break the drag', (t) => {
	const { board, moves, down, move, up, drag } = mounted(t);
	down('KeyQ');
	board.update({ options: { keys: { KeyQ: { hidden: true } } } });
	move(FAR, 'KeyW');
	assert.deepEqual(drag(), { dragging: true, source: [], target: ['KeyW'] });
	up(FAR, 'KeyW');
	assert.deepEqual(moves, [{ from: 'KeyQ', to: 'KeyW', copy: false }]);
});
