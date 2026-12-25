// tools/test/analyzer-formats/keyviz_board.mount.test.cjs

/**
 * ==============================================================================
 * MODULE: Lab Keyboard Mount, Redraw and Marks Tests
 * DESCRIPTION:
 * What board/keyviz_board.js promises of a board in a container: how it is
 * mounted, redrawn, found again and marked. The interactive keyboard is a
 * controller of mountKeyviz's shape over the real view model, so the keys a
 * mark reaches are keyviz's own.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { load } = require('./load.cjs');
const { createDocument } = require('./dom.cjs');

/** The board script over a controller of mountKeyviz's shape, which keeps what it is asked. */
function setup() {
	const K = load('../_generated/keyviz_bundle.js', 'KEYVIZ');
	const document = createDocument();
	const mounted = [];
	/** The controller of mountKeyviz: element, view, update and destroy. */
	const mountKeyviz = (container, config) => {
		const element = document.createElement('div');
		container.append(element);
		let state = { ...config };
		const controller = {
			element,
			config,
			updates: [],
			destroyed: 0,
			view: () => K.buildViewModel(state.model, state.geometry, state.options),
			layerState: () => state.layerState ?? K.INITIAL_LAYER_STATE,
			update(change) {
				controller.updates.push(change);
				state = { ...state, ...change, options: { ...state.options, ...change.options } };
			},
			destroy() {
				controller.destroyed++;
				element.remove();
			}
		};
		mounted.push(controller);
		return controller;
	};
	const window = {
		KEYVIZ: { ...K, mountKeyviz },
		_i18n_strings: { 'keyviz.dead_key': 'touche morte' }
	};
	const board = load('board/keyviz_board.js', 'LAYOUT_KEYVIZ', { window });
	const words = board.labels();
	const model = board.model({ id: 'lay', rows: { KeyQ: ['q'], KeyW: ['w'], KeyE: ['e'] } });
	const geometry = board.shippedGeometry('iso');
	return { document, mounted, board, words, model, geometry };
}

/** What a container is mounted with. */
function assertMounting({ document, mounted, board, words, model, geometry }) {
	// ==============================
	// ======= 1/ Mounting ==========
	// ==============================

	const first = document.createElement('div');
	board.mount(first, { model, geometry });
	assert.deepStrictEqual(mounted[0].config, {
		legend: false,
		table: false,
		magnifier: false,
		model,
		geometry,
		options: { labels: words }
	});
	const second = document.createElement('div');
	board.mount(second, {
		model,
		geometry,
		legend: true,
		table: true,
		magnifier: true,
		options: { labels: { key: 'Touche' }, keycap: true }
	});
	assert.deepStrictEqual(
		[mounted[1].config.legend, mounted[1].config.table, mounted[1].config.magnifier],
		[true, true, true]
	);
	assert.deepStrictEqual(mounted[1].config.options, { labels: { key: 'Touche' }, keycap: true });
}

/** A redraw updates the board drawn before. */
function assertDrawing({ document, mounted, board, words, model, geometry }) {
	// ==============================
	// ======= 2/ Drawing ===========
	// ==============================

	const box = document.createElement('div');
	assert.equal(board.controllerOf(box), null);
	assert.equal(board.controllerOf(null), null);
	const options = { keys: { KeyQ: { classes: ['mine'], badge: '9' } }, keycap: true };
	const drawn = board.draw(box, { model, geometry, options });
	assert.equal(mounted.length, 3);
	assert.equal(board.controllerOf(box), drawn);
	const next = { model, geometry, options: { keys: { KeyW: { classes: ['w'] } } } };
	assert.equal(board.draw(box, next), drawn);
	assert.equal(mounted.length, 3);
	// The new options replace the last draw's, keycap set aside by keyviz's merge.
	assert.deepStrictEqual(drawn.updates.at(-1), {
		model,
		geometry,
		options: {
			remap: undefined,
			keys: next.options.keys,
			single: undefined,
			labels: words
		}
	});
	board.draw(box, { model, geometry });
	assert.deepStrictEqual(drawn.updates.at(-1).options, {
		remap: undefined,
		keys: undefined,
		single: undefined,
		labels: words
	});
	return { box, drawn };
}

/** Marks over the page's own key options. */
function assertMarks({ document, board, model, geometry }, { box, drawn }) {
	// ==============================
	// ======= 3/ Marks =============
	// ==============================

	const base = {
		KeyQ: { classes: ['mine'], badge: '9', pressed: true },
		KeyW: { description: 'w' }
	};
	const config = { model, geometry, options: { keys: base, keycap: true } };
	board.draw(box, config);
	board.mark(box, {
		KeyQ: { classes: ['hit'] },
		KeyW: { badge: '2' },
		KeyE: {},
		// A code this board does not draw keeps to its page's table.
		NoSuchKey: { classes: ['hit'] }
	});
	assert.deepStrictEqual(drawn.updates.at(-1), {
		options: {
			keycap: true,
			keys: {
				KeyQ: { classes: ['mine', 'hit'], badge: '9', pressed: true },
				KeyW: { description: 'w', classes: [], badge: '2' },
				KeyE: { classes: [] }
			}
		}
	});
	// Taking the marks away restores the page's own options.
	board.mark(box, null);
	assert.deepStrictEqual(drawn.updates.at(-1), { options: config.options });
	// A page without key options of its own can be marked.
	board.draw(box, { model, geometry, options: {} });
	board.mark(box, { KeyQ: { classes: ['hit'] } });
	assert.deepStrictEqual(drawn.updates.at(-1).options.keys, { KeyQ: { classes: ['hit'] } });
	// A board drawn without any options, as mount() allows, can be marked too.
	board.draw(box, { model, geometry });
	board.mark(box, { KeyQ: { classes: ['hit'] } });
	assert.deepStrictEqual(drawn.updates.at(-1).options.keys, { KeyQ: { classes: ['hit'] } });
	assert.throws(() => board.mark(document.createElement('div'), null), {
		message: 'layout keyboards: mark on a container draw() never filled'
	});
	return config;
}

/** An emptied container is mounted again. */
function assertEmptied(board, { box, drawn }, config) {
	// ==============================
	// ======= 4/ Emptied ===========
	// ==============================

	box.replaceChildren();
	assert.equal(board.controllerOf(box), null);
	const again = board.draw(box, config);
	assert.notEqual(again, drawn);
	assert.equal(drawn.destroyed, 1);
	assert.equal(board.controllerOf(box), again);
	assert.equal(again.destroyed, 0);
}

module.exports = async () => {
	const page = setup();
	assertMounting(page);
	const shown = assertDrawing(page);
	const config = assertMarks(page, shown);
	assertEmptied(page.board, shown, config);
};
