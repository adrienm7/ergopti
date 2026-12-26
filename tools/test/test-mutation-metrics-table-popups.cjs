// tools/test/test-mutation-metrics-table-popups.cjs

/**
 * ==============================================================================
 * MODULE: Typing Metrics Heatmap Popups
 * DESCRIPTION:
 * A key's popup opens on hover beside the pointer and on focus beside the key,
 * stays inside the window, closes on Escape, and the arrows move between keys.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { loadHeatmapPage } = require('./support/metrics-table-mutation-heatmap.cjs');
const { listeningNode } = require('./support/metrics-table-mutation-page.cjs');

const page = loadHeatmapPage('mac');
const { run, node, context } = page;
context.window.keycode_layout = {};
context.window.innerWidth = 1000;
context.window.innerHeight = 800;

/** A heatmap's container wired by its drawing, and the popups of two keys. */
function board(containerId, id, draw) {
	const tips = {};
	for (const kc of ['0', '1']) {
		const tip = node(`${id}_${kc}`);
		Object.assign(tip, { style: { display: 'none' }, offsetWidth: 100, offsetHeight: 50 });
		tips[kc] = tip;
	}
	const buttons = {};
	const container = listeningNode({ id: containerId });
	container.querySelectorAll = (selector) =>
		selector === '.hm-tooltip' ? Object.values(tips) : [];
	container.querySelector = (selector) => {
		const match = /^\[data-key-id="(kc\d+)"\] > \.keyviz-button$/.exec(selector);
		assert.ok(match, selector);
		return (buttons[match[1]] ??= listeningNode());
	};
	let html = '';
	Object.defineProperty(container, 'innerHTML', {
		get: () => html,
		set: (value) => (html = value)
	});
	page.elements.set(containerId, container);
	draw();
	return { container, tips, buttons };
}

/** The part of a key an event is on; `kc` null is the board between keys. */
function target(kc, box = { right: 0, bottom: 0 }) {
	const key = kc === null ? null : { dataset: { keyId: `kc${kc}` } };
	return {
		attributes: {},
		closest: (selector) => (selector === '[data-key-id]' ? key : null),
		getBoundingClientRect: () => box,
		setAttribute(name, value) {
			this.attributes[name] = value;
		}
	};
}

page.setData({ kc_physical: { 0: { count: 3 } } });
const kc = board('kc_heatmap_container', 'hm_kc', () =>
	run('render_kc_heatmap(physical_heatmap_presses())')
);
const { container, tips } = kc;
const at = (tip) => [tip.style.display, tip.style.left, tip.style.top];
const point = (name, key, clientX = 0, clientY = 0) =>
	container.emit(name, { target: target(key), clientX, clientY });

// Hover: beside the pointer; only one popup at a time.
point('pointerover', '0', 100, 200);
assert.deepEqual(at(tips['0']), ['block', '114px', '214px']);
point('pointermove', '0', 300, 100);
assert.deepEqual(at(tips['0']), ['block', '314px', '114px']);
point('pointerover', '1', 10, 20);
assert.deepEqual([at(tips['0'])[0], at(tips['1'])], ['none', ['block', '24px', '34px']]);
point('pointermove', '0', 500, 500);
assert.deepEqual(at(tips['0']), ['none', '314px', '114px'], 'a closed popup does not follow');
point('pointerout', '1');
assert.equal(tips['1'].style.display, 'none');

// Near the right or bottom edge it opens the other way, never off the window.
const shown = (clientX, clientY) => {
	point('pointerover', '0', clientX, clientY);
	return [tips['0'].style.left, tips['0'].style.top];
};
assert.deepEqual(shown(878, 728), ['892px', '742px'], 'up to 8 px from the edges');
assert.deepEqual(shown(879, 729), ['763px', '663px']);
tips['0'].offsetWidth = 990;
tips['0'].offsetHeight = 790;
assert.deepEqual(shown(100, 100), ['8px', '8px']);
tips['0'].offsetWidth = 0;
tips['0'].offsetHeight = 0;
assert.deepEqual(shown(778, 698), ['792px', '712px'], 'a popup not yet laid out counts 200 by 80');
assert.deepEqual(shown(779, 699), ['563px', '603px']);
tips['0'].offsetWidth = 100;
tips['0'].offsetHeight = 50;

// Off a key, nothing opens and nothing closes.
for (const name of ['pointerover', 'pointermove', 'focusin']) {
	point('pointerover', '0', 1, 1);
	point(name, null, 50, 50);
	assert.deepEqual(at(tips['0']), ['block', '15px', '15px'], `${name} between keys`);
	container.emit(name, { target: {}, clientX: 50, clientY: 50 });
	assert.deepEqual(at(tips['0']), ['block', '15px', '15px'], `${name} on text`);
}

// Keyboard focus: beside the key.
const focus = (key) =>
	container.emit('focusin', { target: target(key, { right: 40, bottom: 60 }) });
focus('1');
assert.deepEqual([at(tips['0'])[0], at(tips['1'])], ['none', ['block', '48px', '68px']]);
container.emit('focusout', {});
assert.equal(tips['1'].style.display, 'none');

// ── Keys ─────────────────────────────────────────────────────────────────────
function press(key, from, on = container) {
	const event = { key, target: target(from), prevented: false };
	event.preventDefault = () => (event.prevented = true);
	on.emit('keydown', event);
	return event;
}
focus('0');
assert.equal(press('Escape', '0').prevented, true);
assert.equal(tips['0'].style.display, 'none');
assert.deepEqual(kc.buttons, {}, 'Escape moves nothing');

// A is between Caps Lock and S, Q above, Z below; Home and End end the row.
for (const [key, code] of [
	['ArrowLeft', 57],
	['ArrowRight', 1],
	['ArrowUp', 12],
	['ArrowDown', 6],
	['Home', 57],
	['End', 42]
]) {
	Object.values(kc.buttons).forEach((button) => (button.focused = 0));
	const event = press(key, '0');
	assert.equal(event.prevented, true, key);
	assert.equal(event.target.attributes.tabindex, '-1', `${key}: the key left`);
	const reached = kc.buttons[`kc${code}`];
	assert.ok(reached, `${key} reaches kc${code}: ${Object.keys(kc.buttons)}`);
	assert.equal(reached.getAttribute('tabindex'), '0');
	assert.equal(reached.focused, 1, key);
}
// Past the edge the key is kept; other keys are the browser's.
const edge = press('ArrowUp', '18');
assert.equal(edge.prevented, true);
assert.deepEqual(edge.target.attributes, {});
for (const [key, from] of [
	['Enter', '0'],
	['ArrowLeft', null]
])
	assert.equal(press(key, from).prevented, false, `${key} on ${from}`);
const stray = { key: 'ArrowLeft', target: {}, preventDefault: () => assert.fail('not a key') };
container.emit('keydown', stray);

// Drawing again does not wire again; another heatmap cannot take the container.
run('render_kc_heatmap(physical_heatmap_presses())');
assert.equal(container.listeners.get('keydown').length, 1);
assert.equal(container.listeners.get('pointerover').length, 1);
assert.throws(
	() => run("heatmap_keyboard_wire(document.getElementById('kc_heatmap_container'), 'hm_x')"),
	/heatmap: kc_heatmap_container is wired to hm_kc/
);
// Keys of a heatmap never drawn are left alone.
const bare = listeningNode({ id: 'bare' });
context.__bare = bare;
run("heatmap_keyboard_wire(__bare, 'hm_none')");
assert.equal(press('ArrowLeft', '0', bare).prevented, false);

// The same-finger heatmap is wired the same way.
const sfb = board('sfb_heatmap_container', 'hm_sfb', () => run('render_sfb_heatmap({}, {}, {})'));
sfb.container.emit('pointerover', { target: target('0'), clientX: 1, clientY: 2 });
assert.deepEqual(at(sfb.tips['0']), ['block', '15px', '16px']);

console.log('test-mutation-metrics-table-popups: PASS');
