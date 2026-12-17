// packages/keyviz/tests/view.test.js

/**
 * The customization step and the renderers: slots, single layer, dead-key
 * mode, remapped keys, functional legends and tap-hold pairs, an overlay,
 * the SVG structure (one button per key, one tab stop, accessible names) and
 * the table with the same data.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	buildViewModel,
	deadKeyText,
	getGeometry,
	nearestKey,
	parseKeylayout,
	renderSvg,
	renderTable,
	visibleText
} from '../src/index.js';

const AZERTY = parseKeylayout(
	fs.readFileSync(new URL('./fixtures/azerty_mini.keylayout', import.meta.url), 'utf8'),
	{ convention: 'iso' }
);
const ISO = getGeometry('iso');
const keyOf = (view, id) => view.keys.find((key) => key.id === id);

test('each key shows its four slots and says them in its name', () => {
	const view = buildViewModel(AZERTY, ISO);
	const e = keyOf(view, 'KeyE');
	assert.deepEqual(
		e.legends.map((entry) => [entry.slot, entry.text]),
		[
			['base', 'e'],
			['shift', 'E'],
			['option', '€']
		]
	);
	assert.equal(e.name, 'e, Shift E, AltGr €', 'Shift AltGr reaches the base keyMap: not repeated');
	assert.equal(e.description, 'Finger: middle left');
	const dead = keyOf(view, 'BracketLeft');
	assert.equal(dead.deadState, 'circumflex');
	assert.match(dead.name, /^dead key \^, Shift dead key ¨/);
	assert.equal(keyOf(view, 'Space').legends[0].text, '␣');
	assert.equal(keyOf(view, 'ShiftLeft').legends[0].legend, 'shift');
});

test('a single layer is centred; labels come from the caller', () => {
	const view = buildViewModel(AZERTY, ISO, {
		single: 'shift',
		labels: { layers: { shift: 'Maj' }, legends: { shift: 'Majuscule' } }
	});
	assert.deepEqual(
		keyOf(view, 'KeyQ').legends.map((entry) => [entry.slot, entry.text]),
		[['single', 'A']]
	);
	assert.equal(keyOf(view, 'ShiftLeft').name, 'Majuscule');
	assert.match(renderTable(view), /<th scope="col">Maj<\/th>/);
});

test('dead-key mode shows the dead key outputs and keeps the dead key itself', () => {
	const view = buildViewModel(AZERTY, ISO, { deadKey: 'circumflex' });
	assert.equal(view.deadKeyLegend, '^');
	assert.equal(keyOf(view, 'KeyQ').legends[0].text, 'â');
	assert.equal(keyOf(view, 'KeyW').legends.length, 0, 'no rule: nothing shown');
	assert.equal(keyOf(view, 'BracketLeft').deadState, 'circumflex');
	const svg = renderSvg(view);
	assert.match(svg, /data-key-id="BracketLeft"[^>]*aria-pressed="true"/);
	assert.match(svg, /class="keyviz keyviz-geometry-iso keyviz-dead-mode"/);
	assert.match(renderTable(view), /after the dead key \^/);
	assert.throws(() => buildViewModel(AZERTY, ISO, { deadKey: 'tilde' }), /no dead key/);
});

test('customization moves keys, sets legends and overlays without characters', () => {
	const view = buildViewModel(AZERTY, ISO, {
		remap: { KeyW: 'KeyQ', KeyT: { code: 'KeyE', layer: 'option' } },
		keys: {
			CapsLock: { tap: 'enter', hold: 'control', classes: ['site-special'] },
			MetaRight: { hidden: true },
			AltLeft: { legend: 'layer' }
		}
	});
	assert.equal(keyOf(view, 'KeyW').legends[0].text, 'a');
	assert.deepEqual(
		keyOf(view, 'KeyT').legends.map((entry) => entry.text),
		['€']
	);
	assert.deepEqual(
		keyOf(view, 'CapsLock').legends.map((entry) => entry.slot),
		['hold', 'tap']
	);
	assert.equal(keyOf(view, 'CapsLock').name, 'hold Control, tap Enter');
	assert.ok(keyOf(view, 'CapsLock').classes.includes('site-special'));
	assert.equal(keyOf(view, 'MetaRight'), undefined);
	assert.equal(keyOf(view, 'AltLeft').legends[0].text, 'Layer');
	assert.throws(() => buildViewModel(AZERTY, ISO, { keys: { Nope: {} } }), /not in iso/);

	const overlay = buildViewModel(AZERTY, ISO, {
		overlay: { name: 'Navigation', keys: { KeyQ: { symbol: '←', name: 'Left' } } }
	});
	assert.equal(keyOf(overlay, 'KeyQ').name, 'Left');
	assert.ok(keyOf(overlay, 'KeyE').classes.includes('keyviz-dimmed'));

	const customized = buildViewModel(AZERTY, ISO, {
		customize: (current) => ({ ...current, name: 'Renamed' })
	});
	assert.equal(customized.name, 'Renamed');
});

test('the SVG has one button per key, one tab stop and escaped names', () => {
	const view = buildViewModel(AZERTY, ISO, { name: 'A & <B>' });
	const svg = renderSvg(view, { id: 'probe' });
	assert.equal((svg.match(/role="button"/g) ?? []).length, view.keys.length);
	assert.equal((svg.match(/tabindex="0"/g) ?? []).length, 1);
	assert.match(svg, /aria-label="Keyboard A &amp; &lt;B&gt;"/);
	assert.match(svg, /aria-describedby="probe-instructions"/);
	assert.match(svg, /<path class="keyviz-cap" d="M /, 'the ISO Enter is a path');
	assert.match(svg, /style="--keyviz-units: 15"/);
	assert.doesNotMatch(svg, /undefined|NaN/);
});

test('every geometry renders with every key named', () => {
	for (const id of ['ergodox', 'kinesis_advantage', 'split_3x6_3', 'jis', 'typematrix_2030']) {
		const view = buildViewModel(AZERTY, getGeometry(id));
		const svg = renderSvg(view);
		assert.doesNotMatch(svg, /undefined|NaN/, id);
		for (const key of view.keys) assert.ok(key.name.length > 0, `${id} ${key.id}`);
	}
});

test('the table lists a row per key that types something', () => {
	const view = buildViewModel(AZERTY, ISO);
	const table = renderTable(view);
	const rows = table.match(/<tr data-key-id=/g) ?? [];
	assert.equal(
		rows.length,
		view.keys.filter((key) => key.legends.some((e) => e.kind === 'text' || e.kind === 'dead'))
			.length
	);
	assert.match(table, /<th scope="row">\^ \(dead key\)<\/th>/);
});

test('arrows move to the nearest key in their direction', () => {
	const view = buildViewModel(AZERTY, ISO);
	const from = keyOf(view, 'KeyD');
	assert.equal(nearestKey(view.keys, from, 'right').id, 'KeyF');
	assert.equal(nearestKey(view.keys, from, 'left').id, 'KeyS');
	assert.equal(nearestKey(view.keys, from, 'up').id, 'KeyE');
	assert.equal(nearestKey(view.keys, from, 'down').id, 'KeyX', 'a tie goes to the first key');
});

test('legend text shows invisible characters and dead keys as accents', () => {
	assert.equal(visibleText(' '), '␣');
	assert.equal(visibleText(' '), '⍽');
	assert.equal(visibleText('́'), '◌́');
	assert.equal(deadKeyText('̂'), '^');
	assert.equal(deadKeyText('µ'), 'µ');
});
