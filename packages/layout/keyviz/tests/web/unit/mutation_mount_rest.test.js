// packages/layout/keyviz/tests/web/unit/mutation_mount_rest.test.js

/**
 * ==============================================================================
 * MODULE: Mount Remaining Rules Tests
 * DESCRIPTION:
 * The ink a board measures on its page, to the hundredth of an em; a character
 * name asked for once while it is on its way; what destroying a board stops
 * watching; and how the legend of a later board opens.
 * ==============================================================================
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { getGeometry, mountKeyviz, renderSvg } from '../../../src/web/index.js';
import { AZERTY, openPage, send, settled } from './mutation_dom.js';
import { mounted } from './mutation_mount_keys_helpers.js';

const ISO = getGeometry('iso');

/** A classic board whose circumflex and diaeresis have ink of this height, in hundredths. */
function marksOfHeight(t, height) {
	const document = openPage(t);
	document.measure = ({ text }) =>
		['^', '¨'].includes(text)
			? { ascent: 70, descent: height - 70, width: 0 }
			: { ascent: 61, descent: 13, width: 0 };
	const board = mountKeyviz(document.createElement('div'), {
		model: AZERTY,
		geometry: ISO,
		look: 'classic'
	});
	return board.element.querySelectorAll('.keyviz-stack-mark').map((mark) => mark.textContent);
}

test('a symbol is a mark only under half an em of ink', (t) => {
	assert.deepEqual(marksOfHeight(t, 50), []);
});

test('a symbol just under half an em of ink is a mark', (t) => {
	assert.deepEqual(marksOfHeight(t, 49), ['^', '¨']);
});

test('a caption wider than its estimate shrinks by its measured width', (t) => {
	const document = openPage(t);
	const caption = 'A long caption for a space bar';
	// 80 px wide at 100 px per character: 24 em in all.
	document.measure = ({ text }) => ({ ascent: 61, descent: 13, width: 80 * text.length });
	const board = mountKeyviz(document.createElement('div'), {
		model: AZERTY,
		geometry: ISO,
		options: { keys: { Space: { caption } } }
	});
	const reference = document.createElement('div');
	reference.innerHTML = renderSvg(board.view(), {
		width: ({ kind }) => (kind === 'caption' ? 0.8 * caption.length : null)
	});
	const size = (root) =>
		root.querySelectorAll('.keyviz-kind-caption').map((legend) => legend.getAttribute('font-size'));
	assert.equal(size(reference).length, 1);
	assert.deepEqual(size(board.element), size(reference));
});

test('a name still on its way is not asked for again', async (t) => {
	const asked = [];
	const { hover } = mounted(t, {
		characterName: (char) => {
			asked.push(char);
			return Promise.resolve(`NAME ${char}`);
		}
	});
	hover('KeyQ');
	hover('KeyW');
	hover('KeyQ');
	await settled();
	assert.equal(new Set(asked).size, asked.length, asked.join(' '));
});

test('a page that redraws the board while it names a character loses the magnifier only', (t) => {
	let redrawn = false;
	const { board, hover, magnifier } = mounted(t, {
		characterName: () => {
			if (!redrawn) {
				redrawn = true;
				board.update({});
			}
			return 'NAME';
		}
	});
	assert.doesNotThrow(() => hover('KeyQ'));
	assert.equal(redrawn, true);
	hover('KeyW');
	assert.equal(magnifier.hidden, false, 'the next key is magnified as before');
});

test('a destroyed board watches nothing of the page', (t) => {
	const document = openPage(t);
	const watching = new Set();
	globalThis.MutationObserver = class extends globalThis.MutationObserver {
		observe(...args) {
			watching.add(this);
			super.observe(...args);
		}

		disconnect() {
			watching.delete(this);
			super.disconnect();
		}
	};
	const board = mountKeyviz(document.createElement('div'), { model: AZERTY, geometry: ISO });
	assert.equal(watching.size, 1);
	board.destroy();
	assert.equal(watching.size, 0);
});

/** Mounts one more board on the page already open, and returns its legend. */
function nextLegend() {
	const board = mountKeyviz(document.createElement('div'), { model: AZERTY, geometry: ISO });
	return board.element.querySelector('.keyviz-key-legend');
}

test('a board opened later in the session shows its legend as the reader left it', (t) => {
	openPage(t);
	const legend = nextLegend();
	assert.equal(legend.open, false);
	const leave = (open) => {
		legend.open = open;
		send(legend, 'toggle', { bubbles: false });
	};
	leave(true);
	assert.equal(nextLegend().open, true);
	leave(false);
	assert.equal(nextLegend().open, false);
});

test('a page without a session store opens every board with its legend folded', (t) => {
	openPage(t);
	delete globalThis.sessionStorage;
	assert.equal(nextLegend().open, false);
});
