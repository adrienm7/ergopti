// tools/test/web-layout-editor-mutation/test-mutation-layout-editor-layers.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Page, the Layer Tabs and the Layers Tool
 * DESCRIPTION:
 * How the arrows walk the layer tabs, what a missing level offers, and what
 * the « Layers » tool shows, moves, copies and removes.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const test = require('node:test');
const { boot } = require('../lib/mutation-layout-editor-page.cjs');
const { exported } = require('../lib/mutation-layout-editor-open-save.cjs');
const { layer, openSource } = require('../lib/mutation-layout-editor-tools.cjs');

const BASE = layer('base', [], 'KeyA = { text = "a" }');
const SHIFT = layer('shift', ['shift'], 'KeyB = { text = "B" }');
const EXTRA = layer('extra', [], 'KeyC = { text = "c" }');

const tab = (id) => `#le-layerbar [data-layer="${id}"]`;
const shown = (page) =>
	page
		.$$('#le-layerbar [role="tab"]')
		.filter((node) => node.getAttribute('aria-selected') === 'true')
		.map((node) => node.getAttribute('data-layer'));
const keysOf = (page, id) => Object.keys(page.doc().layers.find((entry) => entry.id === id).keys);

async function layersTool(source) {
	const page = await openSource(source);
	await page.openTool('layers');
	return page;
}

// ================================
// ======= 1/ The arrows ==========
// ================================

test('the arrows, Home and End walk the layer tabs and show the one reached', async () => {
	const page = await openSource(BASE + SHIFT + layer('altgr', ['alt_right'], ''));
	const steps = [
		['base', 'ArrowRight', 'shift'],
		['shift', 'ArrowLeft', 'base'],
		['base', 'ArrowLeft', 'altgr'],
		['altgr', 'ArrowRight', 'base'],
		['base', 'End', 'altgr'],
		['altgr', 'Home', 'base']
	];
	for (const [from, key, to] of steps) {
		const event = page.press(tab(from), key, { code: key });
		assert.equal(event.defaultPrevented, true, key);
		assert.deepEqual(shown(page), [to], `${from} ${key}`);
		assert.equal(page.active.getAttribute('data-layer'), to, `${from} ${key}`);
	}
});

test('a held modifier or another key leaves the arrows to the browser', async () => {
	const page = await openSource(BASE + SHIFT);
	for (const [key, mods] of [
		['ArrowRight', { alt: true }],
		['ArrowRight', { ctrl: true }],
		['ArrowRight', { meta: true }],
		['ArrowRight', { shift: true }],
		['a', {}]
	]) {
		const event = page.press(tab('base'), key, { code: key, ...mods });
		assert.equal(event.defaultPrevented, false, JSON.stringify(mods));
		assert.deepEqual(shown(page), ['base']);
	}
});

test('reaching the tab already shown keeps the chosen key', async () => {
	const page = await openSource(BASE + SHIFT);
	await page.selectKey('KeyS');
	page.press(tab('base'), 'Home', { code: 'Home' });
	assert.ok(page.key('KeyS').classList.contains('le-selected'));
});

// ====================================
// ======= 2/ Missing and other =======
// ====================================

test('a missing level is added and shown, or stays offered when refused', async () => {
	const added = await openSource(BASE);
	added.click('#le-layerbar [data-level="shift"]');
	assert.deepEqual(shown(added), ['shift']);
	const refused = await openSource(BASE + EXTRA);
	refused.run(
		`LayoutEditorModel.addLayer = () => { throw { code: 'file_unreadable', path: 'z' }; };`
	);
	refused.click('#le-layerbar [data-level="shift"]');
	assert.deepEqual(shown(refused), ['base']);
	assert.equal(refused.message().kind, 'error');
});

test('a layer no modifier reaches is named by its id and says so', async () => {
	const page = await openSource(BASE + EXTRA);
	const other = page.get(tab('extra'));
	assert.equal(other.textContent, 'extra');
	assert.equal(other.getAttribute('title'), `extra (${page.t('layout_editor.layer.no_modifier')})`);
});

// ================================
// ======= 3/ The tool ============
// ================================

test('the tool offers a new layer by its id and modifiers', async () => {
	const page = await layersTool(BASE + SHIFT);
	const form = page.get('#le-layer-add-form');
	assert.equal(form.getAttribute('class'), 'le-subpanel le-add');
	assert.equal(form.querySelector('h3').textContent, page.t('layout_editor.layer.add'));
	const id = page.get('#le-layer-id');
	assert.equal(id.getAttribute('type'), 'text');
	assert.equal(id.getAttribute('placeholder'), page.t('layout_editor.layer.id_placeholder'));
	const required = page.get('#le-layer-required');
	assert.equal(required.getAttribute('class'), 'le-checks');
	assert.equal(required.children[0].getAttribute('class'), 'le-check');
	const add = page.get('#le-layer-add');
	assert.deepEqual(
		[add.getAttribute('type'), add.textContent],
		['button', page.t('layout_editor.btn.add')]
	);
});

test('the other layers are the targets of a move, the first one chosen', async () => {
	const page = await layersTool(BASE + SHIFT + EXTRA);
	const panel = page.get('#le-move-all');
	assert.equal(panel.getAttribute('class'), 'le-subpanel le-add');
	assert.equal(panel.querySelector('h3').textContent, page.t('layout_editor.layer.move_all'));
	const target = page.get('#le-move-target');
	assert.deepEqual(
		target.options.map((option) => option.value),
		['shift', 'extra']
	);
	assert.equal(target.value, 'shift');
	const label = target.parentNode;
	assert.equal(label.getAttribute('class'), 'le-inline');
	assert.equal(label.textContent.startsWith(page.t('layout_editor.layer.move_target')), true);
	const buttons = ['#le-move-layer', '#le-copy-layer'].map((selector) => {
		const button = page.get(selector);
		return [button.getAttribute('type'), button.textContent, button.parentNode.className];
	});
	assert.deepEqual(buttons, [
		['button', page.t('layout_editor.btn.move'), 'le-buttons'],
		['button', page.t('layout_editor.btn.copy'), 'le-buttons']
	]);
	// The base layer cannot be removed.
	assert.equal(page.$('#le-layer-remove'), null);
});

test('a layout of one layer offers no move', async () => {
	const page = await layersTool(BASE);
	assert.equal(page.$('#le-move-all'), null);
});

test('moving empties the layer left, copying keeps it, and both can be undone', async () => {
	for (const [button, left] of [
		['#le-move-layer', []],
		['#le-copy-layer', ['KeyA']]
	]) {
		const page = await layersTool(BASE + SHIFT + EXTRA);
		page.choose('#le-move-target', 'extra');
		page.click(button);
		assert.deepEqual(keysOf(page, 'base'), left, button);
		assert.ok(keysOf(page, 'extra').includes('KeyA'), button);
		const step = page.t('edit_history.step.move_level', { level: 'base' });
		assert.ok(page.get('#le-undo').getAttribute('title').includes(step), button);
	}
});

test('removing a layer shows the base one and can be undone by name', async () => {
	const page = await layersTool(BASE + SHIFT);
	page.click(tab('shift'));
	const remove = page.get('#le-layer-remove');
	assert.deepEqual(
		[remove.getAttribute('type'), remove.getAttribute('class')],
		['button', 'danger']
	);
	assert.equal(remove.textContent, page.t('layout_editor.layer.remove', { id: 'shift' }));
	page.click(remove);
	assert.deepEqual(shown(page), ['base']);
	const step = page.t('edit_history.step.remove_level', { level: 'shift' });
	assert.ok(page.get('#le-undo').getAttribute('title').includes(step));
});

test('a layer that cannot be removed stays shown', async () => {
	const page = await layersTool(BASE + SHIFT);
	page.click(tab('shift'));
	page.run(
		`LayoutEditorModel.removeLayer = () => { throw { code: 'file_unreadable', path: 'w' }; };`
	);
	page.click('#le-layer-remove');
	assert.deepEqual(shown(page), ['shift']);
});

// ====================================
// ======= 4/ The open layouts ========
// ====================================

test('the arrows move the focus round the open layouts without showing them', async () => {
	const page = await openSource(BASE);
	page.click('#le-tab-add');
	await page.settle();
	page.click('#le-tab-add');
	await page.settle();
	const count = page.tabs().length;
	const layout = (index) => `.le-layout-tab[data-tab="${index}"]`;
	const last = count - 1;
	const steps = [
		[0, 'ArrowRight', 1],
		[1, 'ArrowLeft', 0],
		[0, 'ArrowLeft', last],
		[last, 'ArrowRight', 0],
		[0, 'End', last],
		[last, 'Home', 0]
	];
	const shownTab = () => page.tabs().findIndex((entry) => entry.current);
	const before = shownTab();
	for (const [from, key, to] of steps) {
		const event = page.press(layout(from), key, { code: key });
		assert.equal(event.defaultPrevented, true, key);
		assert.equal(page.active.getAttribute('data-tab'), String(to), `${from} ${key}`);
		assert.equal(shownTab(), before, key);
	}
	for (const mods of [{ alt: true }, { ctrl: true }, { meta: true }, { shift: true }]) {
		const event = page.press(layout(0), 'ArrowRight', { code: 'ArrowRight', ...mods });
		assert.equal(event.defaultPrevented, false, JSON.stringify(mods));
		assert.equal(page.active.getAttribute('data-tab'), '0');
	}
});

// ================================
// ======= 5/ The layer bar =======
// ================================

test('each tab list has one Tab stop, on the chosen tab, else on the first', async () => {
	const page = await openSource(BASE + SHIFT + EXTRA + layer('other', [], ''));
	const stops = () =>
		page.$$('#le-layerbar [role="tab"]').map((node) => [node.dataset.layer, node.tabIndex]);
	assert.deepEqual(stops(), [
		['base', 0],
		['shift', -1],
		['extra', 0],
		['other', -1]
	]);
	page.click(tab('other'));
	assert.deepEqual(stops(), [
		['base', 0],
		['shift', -1],
		['extra', -1],
		['other', 0]
	]);
});

test('the layer bar names its tabs, its missing levels and its view choices', async () => {
	const page = await openSource(BASE + EXTRA);
	const bar = page.get('#le-layerbar');
	assert.equal(bar.getAttribute('class'), 'le-layerbar');
	assert.equal(bar.children[0].getAttribute('class'), 'le-layer-pick');
	const heading = page.get('#le-layers-label');
	assert.equal(heading.getAttribute('class'), 'le-label');
	assert.equal(heading.textContent, page.t('layout_editor.layer.selector'));
	const lists = page.$$('#le-layerbar [role="tablist"]');
	assert.deepEqual(
		lists.map((list) => list.getAttribute('aria-labelledby')),
		['le-layers-label', 'le-layers-label']
	);
	const look = (selector) => {
		const node = page.get(selector);
		return ['type', 'class', 'data-level', 'aria-controls'].map((name) => node.getAttribute(name));
	};
	assert.deepEqual(look(tab('base')), ['button', 'le-tab active', 'base', 'le-board']);
	assert.deepEqual(look(tab('extra')), ['button', 'le-tab', null, 'le-board']);
	assert.deepEqual(look('#le-layerbar [data-level="shift"]'), [
		'button',
		'le-tab missing',
		'shift',
		null
	]);
	const shortcuts = page.get('#le-shortcut-view');
	assert.equal(shortcuts.getAttribute('type'), 'button');
	assert.equal(shortcuts.textContent, page.t('layout_editor.shortcut.view'));
	assert.equal(shortcuts.getAttribute('title'), page.t('layout_editor.shortcut.view_title'));
	const manage = page.get('#le-manage-layers');
	assert.deepEqual(
		[manage.getAttribute('type'), manage.getAttribute('class'), manage.textContent],
		['button', 'le-link', page.t('layout_editor.layer.manage')]
	);
});

test('the view choices are labeled, and the chosen key format is kept', async () => {
	const page = await openSource(BASE);
	assert.equal(page.get('.le-view').parentNode.id, 'le-layerbar');
	const labels = ['#le-scope', '#le-board-form', '#le-board-format'].map((selector) => {
		const label = page.get(selector).parentNode;
		return [label.getAttribute('class'), label.textContent];
	});
	const starts = ['layout_editor.scope.label', 'layout_editor.board.label'];
	starts.push('layout_analysis.format.label');
	labels.forEach(([name, text], index) => {
		assert.equal(name, 'le-inline');
		assert.ok(text.startsWith(page.t(starts[index])), starts[index]);
	});
	const forms = page.get('#le-board-form').options;
	for (const option of forms) assert.doesNotMatch(option.textContent, /^$|undefined/);
	assert.ok(forms.some((option) => option.textContent === page.t('layout_editor.physical.iso')));
	const list = page.get('#le-board-format');
	for (const option of list.options)
		assert.equal(option.textContent, page.t(`layout_analysis.format.${option.value}`));
	const other = list.options.find((option) => option.value !== list.value).value;
	page.choose('#le-board-format', other);
	assert.equal(page.env.storage.getItem('ergopti.studio.keyboard_format.v1'), other);
	assert.notEqual(page.get('#le-board-format'), list, 'the page is drawn again');
	assert.equal(page.get('#le-board-format').value, other);
});

test('the layers tool is a titled panel', async () => {
	const page = await layersTool(BASE);
	const panel = page.get('#le-layers');
	assert.equal(panel.getAttribute('class'), 'le-panel');
});

test('a refused level leaves the shortcut view where it was', async () => {
	const page = await openSource(BASE);
	page.click('#le-shortcut-view');
	page.run(`LayoutEditorModel.addLayer = () => { throw { code: 'file_unreadable', path: 'z' }; };`);
	page.click('#le-layerbar [data-level="shift"]');
	assert.equal(page.get('#le-shortcut-view').getAttribute('aria-pressed'), 'true');
});

test('one layer makes one tab list, and a preserved file has no layer actions', async () => {
	const page = await openSource(BASE);
	assert.equal(page.$$('#le-layerbar [role="tablist"]').length, 1);
	const file = await exported(await boot(), 'macos_iso');
	const preserved = await boot();
	await preserved.openFile('k.keylayout', file.bytes);
	assert.equal(preserved.$('#le-shortcut-view'), null);
	assert.equal(preserved.$('#le-manage-layers'), null);
});
