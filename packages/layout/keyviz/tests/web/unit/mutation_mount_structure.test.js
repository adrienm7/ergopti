// packages/layout/keyviz/tests/web/unit/mutation_mount_structure.test.js

/**
 * What mountKeyviz puts in a page and takes away: the elements and their
 * roles, the options each part follows, the toolbar's selectors and export
 * buttons, the legend's remembered state, and one lifecycle per container.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import { getGeometry, mountKeyviz, renderTable } from '../../../src/web/index.js';
import {
	AZERTY,
	buttonOf,
	focusedKey,
	keyOf,
	openPage,
	send,
	settled,
	tabStops,
	assertSame
} from './mutation_dom.js';
import {
	ISO,
	mounted,
	shape,
	optionsOf,
	pick,
	EMPTY,
	rowOf,
	LAYERS,
	DEAD
} from './mutation_mount_structure_helpers.js';

// ========================
// ===== The elements =====
// ========================

test('the board, its status line, its panels and its table replace the content', (t) => {
	const document = openPage(t);
	const container = document.createElement('div');
	container.textContent = 'loading';
	const { element: root } = mountKeyviz(container, { model: AZERTY, geometry: ISO });
	assert.equal(container.childNodes.length, 1);
	assertSame(container.firstChild, root);
	assert.equal(root.className, 'keyviz-root');
	assert.deepEqual(
		root.children.map((child) => shape(child, 'role')),
		[
			'div | keyviz-toolbar | ',
			'div | keyviz-board | ',
			'div | keyviz-dead-panel | ',
			'div | keyviz-magnifier | tooltip',
			'p | keyviz-status | status',
			'div | keyviz-legend-host | ',
			'details | keyviz-details | '
		]
	);
	const [toolbar, , deadPanel, magnifier, status, , details] = root.children;
	assert.equal(toolbar.hidden, true, 'an empty toolbar is hidden');
	assert.equal(magnifier.hidden, true);
	assert.equal(status.textContent, '');
	assert.deepEqual(
		deadPanel.children.map((child) => shape(child, 'type')),
		['p |  | ', 'button |  | button']
	);
	assert.equal(deadPanel.hidden, true);
	assert.deepEqual(
		details.children.map((child) => shape(child)),
		['summary | ', 'div | keyviz-table-host']
	);
	assert.equal(details.children[0].textContent, 'Table view');
});

test('each board has its own ids', (t) => {
	const document = openPage(t);
	const ids = [0, 1].map(() => {
		const { element } = mountKeyviz(document.createElement('div'), {
			model: AZERTY,
			geometry: ISO,
			controls: { layers: true, geometries: ['iso'] }
		});
		const own = element.querySelector('.keyviz-magnifier').id;
		const id = own.slice(0, -'-magnifier'.length);
		assert.match(own, /^keyviz-\d+-magnifier$/);
		assert.deepEqual(
			element.querySelectorAll('select').map((select) => select.id),
			[`${id}-layer`, `${id}-geometry`]
		);
		assert.equal(element.querySelector('desc').id, `${id}-instructions`);
		return id;
	});
	assert.notEqual(ids[0], ids[1]);
});

test('the magnifier is hidden before the first drawing', (t) => {
	const document = openPage(t);
	const container = document.createElement('div');
	const hidden = [];
	const customize = (view) => {
		hidden.push(container.querySelector('.keyviz-magnifier').hidden);
		return view;
	};
	mountKeyviz(container, { model: AZERTY, geometry: ISO, options: { customize } });
	assert.deepEqual(hidden, [true]);
});

test('the table follows the view, and a board without one writes none', (t) => {
	const { board, one } = mounted(t);
	const expected = () => {
		const host = document.createElement('div');
		host.innerHTML = renderTable(board.view());
		return host.innerHTML;
	};
	assert.equal(one('.keyviz-table-host').innerHTML, expected());
	board.update({ options: { name: 'Other' } });
	assert.match(one('.keyviz-table-host').innerHTML, /Other/);
	assert.equal(one('.keyviz-table-host').innerHTML, expected());

	let written = 0;
	const customize = (view) => ({
		...view,
		labels: {
			...view.labels,
			get tableCaption() {
				written++;
				return '';
			}
		}
	});
	const mount = (table) => {
		const container = document.createElement('div');
		const config = { model: AZERTY, geometry: ISO, table, options: { customize } };
		return mountKeyviz(container, config).element;
	};
	assertSame(mount(false).querySelector('.keyviz-details'), null);
	assert.equal(written, 0);
	assert.ok(mount(true).querySelector('.keyviz-details'));
	assert.equal(written, 1);
});

test('the look is the first one until the page picks another, and an unknown one is refused', (t) => {
	const { board, root, one } = mounted(t);
	assert.equal(root.dataset.look, 'contrast');
	board.update({ look: 'classic' });
	assert.equal(root.dataset.look, 'classic');
	assert.ok(one('svg').classList.contains('keyviz-look-classic'));
	assert.equal(keyOf(root, 'MetaLeft').querySelector('text').textContent, 'Win');
	assert.throws(() => board.update({ look: 'retro' }), /unknown look/);
});

// =======================
// ===== The options =====
// =======================

test("the page's options are merged at each update, and never written to", (t) => {
	const options = { name: 'Mine', single: 'base' };
	const { board, root } = mounted(t, { options });
	assert.equal(board.view().name, 'Mine');
	assert.deepEqual(
		board.view().slots.map(({ slot }) => slot),
		['single']
	);
	board.update({ options: { single: 'shift' } });
	assert.equal(board.view().name, 'Mine', 'an option not given stays');
	assert.equal(keyOf(root, 'KeyQ').querySelector('text').textContent, 'A');
	board.update({ look: 'contrast' });
	assert.equal(keyOf(root, 'KeyQ').querySelector('text').textContent, 'A');
	assert.deepEqual(options, { name: 'Mine', single: 'base' });
});

test('small keys are figures unless the page listens to its keys', (t) => {
	const { board, root } = mounted(t, { geometry: getGeometry('apple_iso') });
	const role = () => buttonOf(root, 'ArrowUp').getAttribute('role');
	assert.equal(role(), 'img');
	board.update({ onKey() {} });
	assert.equal(role(), 'button');
	board.update({ onKey: undefined, onMove() {} });
	assert.equal(role(), 'button');
	board.update({ onMove: undefined });
	assert.equal(role(), 'img');
	board.update({ options: { keys: { KeyQ: { caption: 'mine' } } } });
	assert.equal(role(), 'img', "beside the page's own marks");
	assert.equal(keyOf(root, 'KeyQ').querySelector('text').textContent, 'mine');
});

test('the root says that keys move only while the page takes the moves', (t) => {
	const { board, root } = mounted(t);
	assert.equal(root.dataset.movable, undefined);
	board.update({ onMove() {} });
	assert.equal(root.dataset.movable, 'true');
	board.update({ onMove: null });
	assert.equal(root.dataset.movable, undefined);
});

test('the tab stop is the first key that shows something, or the one the page names', (t) => {
	const { board, root } = mounted(t);
	assert.deepEqual(tabStops(root), ['Backquote']);
	board.update({ focusKey: 'KeyE' });
	assert.deepEqual(tabStops(root), ['KeyE']);
	board.update({ look: 'contrast' });
	assert.deepEqual(tabStops(root), ['KeyE'], 'it stays through another update');
	board.update({ options: { keys: { KeyE: { hidden: true }, Backquote: { figure: true } } } });
	assert.deepEqual(tabStops(root), ['Digit1'], 'a figure takes no focus');
	board.update({ options: { keys: {}, remap: { Backquote: null } }, focusKey: 'Nowhere' });
	assert.deepEqual(tabStops(root), ['Digit1'], 'a blank key is passed over');
});

test('a mount starts on the key the page names, and takes no focus', (t) => {
	const { document, root } = mounted(t, { focusKey: 'KeyW' });
	assert.deepEqual(tabStops(root), ['KeyW']);
	assertSame(document.activeElement, document.body);
});

test('a board that shows no character has no tab stop until the reader walks it', (t) => {
	const { root } = mounted(t, { model: EMPTY, geometry: rowOf('One', 'Two') });
	const stops = () => ['One', 'Two'].map((id) => buttonOf(root, id).getAttribute('tabindex'));
	assert.deepEqual(stops(), ['-1', '-1']);
	buttonOf(root, 'One').focus();
	send(buttonOf(root, 'One'), 'keydown', { key: 'ArrowRight' });
	assert.equal(focusedKey(), 'Two');
	assert.deepEqual(stops(), ['-1', '0']);
	send(buttonOf(root, 'Two'), 'keydown', { key: 'ArrowLeft' });
	assert.deepEqual(stops(), ['0', '-1'], 'the key left takes no Tab');
});

test('a key named null is not taken for a missing one', (t) => {
	const { document, board, root, one } = mounted(t, {
		model: EMPTY,
		geometry: rowOf('One', 'null', 'Two'),
		layerState: { layer: 'all', deadKey: 'd' }
	});
	assert.deepEqual(tabStops(root), []);
	send(one('.keyviz-dead-panel').children[1], 'click');
	assert.equal(board.layerState().deadKey, null);
	assertSame(document.activeElement, document.body, 'no key had the tab stop');
	const kept = keyOf(root, 'null');
	board.update({});
	board.update({});
	assertSame(keyOf(root, 'null'), kept, 'it is drawn again no more than another');
});

// =======================
// ===== The toolbar =====
// =======================

test('the toolbar holds only what the page asks for', (t) => {
	const { board, one } = mounted(t);
	const parts = () => one('.keyviz-toolbar').children.map((child) => shape(child, 'type'));
	const layers = 'div | keyviz-control keyviz-layer-control | ';
	const geometries = 'div | keyviz-control keyviz-geometry-control | ';
	const exports = [
		'button | keyviz-export keyviz-export-svg | button',
		'button | keyviz-export keyviz-export-png | button'
	];
	assert.deepEqual(parts(), []);
	for (const [change, expected] of [
		[{ controls: { layers: true } }, [layers]],
		[{ controls: { geometries: ['iso', 'ansi'] } }, [geometries]],
		[{ controls: { geometries: [] } }, []],
		[{ controls: null, exports: true }, exports],
		[
			{ controls: { layers: true, geometries: ['iso'] }, exports: true },
			[layers, geometries, ...exports]
		],
		[{ controls: {}, exports: false }, []]
	]) {
		board.update(change);
		assert.deepEqual(parts(), expected);
		assert.equal(one('.keyviz-toolbar').hidden, expected.length === 0);
	}
});

test('each selector has its label, and the export buttons their words', (t) => {
	const { one } = mounted(t, { controls: { layers: true, geometries: ['iso'] }, exports: true });
	for (const [control, text] of [
		['.keyviz-layer-control', 'Layer shown'],
		['.keyviz-geometry-control', 'Keyboard']
	]) {
		const [label, select] = one(control).children;
		assert.equal(label.localName, 'label');
		assert.equal(label.textContent, text);
		assert.equal(select.localName, 'select');
		assert.equal(label.htmlFor, select.id);
	}
	assert.equal(one('.keyviz-export-svg').textContent, 'Download as SVG');
	assert.equal(one('.keyviz-export-png').textContent, 'Download as PNG');
});

test('the layer selector lists the states of the layout and shows the one picked', (t) => {
	const { document, board, one } = mounted(t, { controls: { layers: true } });
	const select = one('.keyviz-layer-control select');
	assert.deepEqual(optionsOf(select), [...LAYERS, ...DEAD]);
	assert.equal(select.value, 'all');
	select.focus();
	pick(select, 'shift');
	assert.deepEqual(board.layerState(), { layer: 'shift', deadKey: null });
	assert.equal(select.value, 'shift');
	assertSame(document.activeElement, select, 'the focus stays on the selector');
	assert.equal(one('.keyviz-status').textContent, 'Showing the layer Shift.');
	pick(select, 'dead:diaeresis');
	assert.deepEqual(board.layerState(), { layer: 'all', deadKey: 'diaeresis' });
});

test('the selector also names a state it does not list', (t) => {
	const { board, one } = mounted(t, {
		controls: { layers: true },
		layerState: { layer: 'shift', deadKey: 'circumflex' }
	});
	const select = one('.keyviz-layer-control select');
	const extra = () => optionsOf(select).slice(LAYERS.length + DEAD.length);
	assert.deepEqual(extra(), [['dead:circumflex+shift', 'Dead key ^ + Shift']]);
	assert.equal(select.value, 'dead:circumflex+shift');
	board.update({ layerState: { layer: 'caps_shift', deadKey: null } });
	assert.deepEqual(extra(), [['caps_shift', 'Caps Lock Shift']]);
	board.update({ onLayerState() {}, layerState: { layer: 'custom', deadKey: null } });
	assert.deepEqual(extra(), [['custom', 'custom']]);
	board.update({ layerState: { layer: 'base', deadKey: null } });
	assert.deepEqual(extra(), []);
	assert.equal(select.value, 'base');
});

test('the geometry selector changes the board itself', (t) => {
	const { document, board, one } = mounted(t, { controls: { geometries: ['iso', 'ansi'] } });
	const select = one('.keyviz-geometry-control select');
	assert.deepEqual(optionsOf(select), [
		['iso', ISO.name],
		['ansi', getGeometry('ansi').name]
	]);
	assert.equal(select.value, 'iso');
	select.focus();
	pick(select, 'ansi');
	assert.equal(board.view().geometry.id, 'ansi');
	assert.ok(one('svg').classList.contains('keyviz-geometry-ansi'));
	assert.equal(select.value, 'ansi');
	assertSame(document.activeElement, select);
	board.update({ options: { labels: { geometries: { iso: 'European' } } } });
	assert.deepEqual(optionsOf(select), [
		['iso', 'European'],
		['ansi', getGeometry('ansi').name]
	]);
});

test('a page that owns the geometry is asked, and draws it itself', (t) => {
	const asked = [];
	const { board, one } = mounted(t, {
		controls: { geometries: ['iso', 'ansi'] },
		onGeometry: (id) => asked.push(id)
	});
	pick(one('.keyviz-geometry-control select'), 'ansi');
	assert.deepEqual(asked, ['ansi']);
	assert.equal(board.view().geometry.id, 'iso');
});

// =======================
// ===== The exports =====
// =======================

test('the export buttons download the board as drawn, under its name', async (t) => {
	const { document, board, one } = mounted(t, { exports: true, options: { name: 'Béta 2' } });
	document.computed = (element, name) =>
		name === 'background-color' ? `paint of ${element.className}` : '';
	const svg = board.exportSvg();
	assert.match(svg, /^<svg[^>]*><rect [^>]*fill="paint of keyviz-board">/);
	assert.match(svg, /data-key-id="KeyQ"/);
	send(one('.keyviz-export-svg'), 'click');
	const [file] = document.downloads;
	assert.equal(file.name, 'beta-2.svg');
	assert.equal(file.blob.type, 'image/svg+xml');
	assert.equal(await file.blob.text(), svg);
	send(one('.keyviz-export-png'), 'click');
	// Asked for after the button's, it is drawn after it.
	const png = await board.exportPng();
	await settled();
	assert.equal(document.downloads.length, 2);
	assert.equal(document.downloads[1].name, 'beta-2.png');
	assert.equal(document.downloads[1].blob.type, 'image/png');
	assert.equal(await png.text(), await document.downloads[1].blob.text());
	assert.deepEqual(JSON.parse(await png.text()).drawn[1], ['image', svg, 0, 0]);
});

// ======================
// ===== The legend =====
// ======================

test('the legend follows the page: its colours, and whether it shows', (t) => {
	const { board, one } = mounted(t);
	const host = one('.keyviz-legend-host');
	assert.ok(host.querySelector('details.keyviz-key-legend'));
	assertSame(host.querySelector('.keyviz-legend-colors'), null);
	board.update({ colorLegend: 'fingers' });
	assert.equal(host.querySelectorAll('.keyviz-legend-colors li').length, 5);
	board.update({ legend: false });
	assert.equal(host.childNodes.length, 0);
});

test('the legend stays unfolded for the session once the reader opened it', (t) => {
	const { board, one } = mounted(t);
	const details = () => one('.keyviz-key-legend');
	const toggle = (element, open) => {
		element.open = open;
		send(element, 'toggle', { bubbles: false });
	};
	assert.equal(details().open, false);
	toggle(details(), true);
	assert.equal(sessionStorage.getItem('keyviz.legend.open'), 'true');
	board.update({});
	assert.equal(details().open, true);
	const inner = document.createElement('details');
	details().append(inner);
	toggle(inner, false);
	assert.equal(sessionStorage.getItem('keyviz.legend.open'), 'true', 'only the legend counts');
	toggle(details(), false);
	assert.equal(sessionStorage.getItem('keyviz.legend.open'), 'false');
	board.update({});
	assert.equal(details().open, false);
});

test('a view chosen before the browser tells the unfolding leaves the legend open', (t) => {
	const { board, one } = mounted(t);
	one('.keyviz-key-legend').open = true;
	board.update({});
	assert.equal(one('.keyviz-key-legend').open, true);
	one('.keyviz-key-legend').open = false;
	board.update({});
	assert.equal(one('.keyviz-key-legend').open, false);
});

test('without a session store the legend keeps its state on its board alone', (t) => {
	const { board, one } = mounted(t);
	delete globalThis.sessionStorage;
	const legend = one('.keyviz-key-legend');
	legend.open = true;
	send(legend, 'toggle', { bubbles: false });
	board.update({});
	assert.equal(one('.keyviz-key-legend').open, true);
	assert.equal(mounted(t).one('.keyviz-key-legend').open, false, 'a new board starts folded');
});

// =========================
// ===== The lifecycle =====
// =========================

test('a container holds one keyboard at a time', (t) => {
	const { container, board } = mounted(t);
	const again = () => mountKeyviz(container, { model: AZERTY, geometry: ISO });
	assert.throws(again, { message: 'keyviz: this container already holds a keyboard' });
	board.destroy();
	assert.equal(container.childElementCount, 0);
	assert.ok(again().element.isConnected, 'a freed container takes a new one');
});

test('a destroyed board refuses to be used and hears nothing more', async (t) => {
	const keys = [];
	const { document, board, root, one } = mounted(t, { onKey: ({ key }) => keys.push(key.id) });
	send(buttonOf(root, 'KeyQ'), 'click');
	assert.deepEqual(keys, ['KeyQ']);
	const listening = () =>
		[document, document.fonts, root, ...root.querySelectorAll('*')].flatMap((target) =>
			target.listeners.map(({ type }) => type)
		);
	assert.ok(listening().length > 15);
	const drawn = one('.keyviz-board').innerHTML;
	board.destroy();
	assert.deepEqual(listening(), []);
	send(buttonOf(root, 'KeyQ'), 'click');
	send(document.fonts, 'loadingdone');
	await settled();
	assert.deepEqual(keys, ['KeyQ']);
	assert.equal(one('.keyviz-board').innerHTML, drawn);
	assert.throws(() => board.update({}), { message: 'keyviz: update after destroy' });
	assert.throws(() => board.destroy(), { message: 'keyviz: destroyed twice' });
});

test('a page that stops an event on a key keeps it from the board', (t) => {
	const keys = [];
	const { root } = mounted(t, { onKey: ({ key }) => keys.push(key.id) });
	const button = buttonOf(root, 'KeyQ');
	button.addEventListener('click', (event) => event.stopPropagation());
	send(button, 'click');
	assert.deepEqual(keys, []);
});
