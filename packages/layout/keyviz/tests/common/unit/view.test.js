// packages/layout/keyviz/tests/common/unit/view.test.js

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
	parseKeylayout,
	renderSvg,
	renderTable,
	visibleText
} from '../../../src/common/index.js';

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

test('a key showing only a symbol is named with a word', () => {
	const view = buildViewModel(AZERTY, ISO, { single: 'base', labels: { key: 'Touche' } });
	assert.equal(keyOf(view, 'Digit1').name, 'Touche &');
	assert.equal(keyOf(view, 'KeyQ').name, 'a', 'a letter is already a word');
	assert.match(renderSvg(view), /aria-label="Touche &amp;"/);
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
	assert.match(
		svg,
		/data-key-id="BracketLeft"[^>]*><g class="keyviz-button"[^>]*aria-pressed="true"/
	);
	assert.match(svg, /class="keyviz keyviz-geometry-iso keyviz-look-contrast keyviz-dead-mode"/);
	assert.match(renderTable(view), /after the dead key \^/);
	assert.throws(() => buildViewModel(AZERTY, ISO, { deadKey: 'tilde' }), /no dead key/);
	const starters = view.keys.filter((key) => key.classes.includes('keyviz-dead-open'));
	assert.deepEqual(
		starters.map((key) => key.id),
		['BracketLeft'],
		'the key that starts it is marked'
	);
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

test('a hold of several modifiers shows and says them all, and latches no layer', () => {
	const chord = { tap: 'delete', hold: ['command', 'shift'] };
	const view = buildViewModel(AZERTY, ISO, {
		keys: { AltLeft: chord },
		layerState: { layer: 'base', deadKey: null }
	});
	const key = keyOf(view, 'AltLeft');
	assert.equal(key.name, 'hold Command + Shift, tap Delete');
	assert.equal(key.legends[0].text, '⌘ ⇧');
	assert.equal(key.modifier, null, 'neither Command nor Shift alone');
	assert.throws(
		() => buildViewModel(AZERTY, ISO, { keys: { AltLeft: { hold: [] } } }),
		/at least one legend/
	);
});

test('a key drawn as a figure is an image no focus reaches', () => {
	const view = buildViewModel(AZERTY, ISO, {
		keys: {
			AltLeft: { figure: true, tooltip: 'For a pointer alone' },
			AltRight: { tooltip: 'With its key' }
		}
	});
	const svg = renderSvg(view);
	const button = (id) =>
		new RegExp(`data-key-id="${id}"[^>]*><g class="keyviz-button"([^>]*)>`).exec(svg)[1];
	assert.match(button('AltLeft'), /role="img"/);
	assert.doesNotMatch(button('AltLeft'), /tabindex/);
	assert.match(button('AltLeft'), /aria-label="Alt"/, 'it is still named');
	assert.match(button('AltRight'), /role="button" tabindex=/);
	assert.match(svg, /<title>With its key<\/title>/);
	assert.doesNotMatch(svg, /For a pointer alone/, 'and holds nothing only a pointer reads');
	assert.throws(
		() => buildViewModel(AZERTY, ISO, { keys: { AltLeft: { figure: 1 } } }),
		/figure must be a boolean/
	);
});

test('captions of one size name the keys beside each other', () => {
	const keys = Object.fromEntries(
		['ShiftLeft', 'CapsLock', 'Backspace'].map((id) => [
			id,
			{ caption: id === 'ShiftLeft' ? 'Maj' : 'Verr. Maj', captionSize: 'word' }
		])
	);
	const svg = renderSvg(buildViewModel(AZERTY, ISO, { keys }));
	const sizes = [...svg.matchAll(/keyviz-kind-caption[^>]*font-size="([\d.]+)"/g)].map((m) => m[1]);
	assert.equal(sizes.length, 3);
	assert.equal(new Set(sizes).size, 1);
	assert.throws(
		() => buildViewModel(AZERTY, ISO, { keys: { Space: { caption: 'x', captionSize: 'big' } } }),
		/captionSize/
	);
});

test('a keycap shows the capital the layout gives, whatever the language of the system', () => {
	const source = fs.readFileSync(
		new URL('./fixtures/azerty_mini.keylayout', import.meta.url),
		'utf8'
	);
	const upper = String.prototype.toLocaleUpperCase;
	// What a Turkish browser answers.
	String.prototype.toLocaleUpperCase = function () {
		return upper.call(this, 'tr');
	};
	try {
		for (const capital of ['I', 'İ']) {
			const layout = parseKeylayout(
				source
					.replaceAll('output="a"', 'output="i"')
					.replaceAll('output="A"', `output="${capital}"`),
				{ convention: 'iso' }
			);
			const view = buildViewModel(layout, ISO, { slots: ['base', 'shift'], keycap: true });
			assert.deepEqual(
				keyOf(view, 'KeyQ').legends.map((entry) => [entry.slot, entry.text]),
				[['single', capital]]
			);
		}
	} finally {
		String.prototype.toLocaleUpperCase = upper;
	}
});

test('keycaps, captions, hands and emptied keys', () => {
	const view = buildViewModel(AZERTY, ISO, {
		slots: ['base', 'shift'],
		keycap: true,
		remap: { KeyE: null },
		keys: { Space: { caption: 'AZERTY mini' } },
		hands: ['left']
	});
	assert.deepEqual(
		keyOf(view, 'KeyQ').legends.map((entry) => [entry.slot, entry.text]),
		[['single', 'A']]
	);
	assert.deepEqual(
		keyOf(view, 'Digit1').legends.map((entry) => entry.slot),
		['base', 'shift']
	);
	assert.equal(keyOf(view, 'KeyE').legends.length, 0);
	assert.equal(keyOf(view, 'Space').name, 'AZERTY mini');
	assert.equal(keyOf(view, 'KeyP'), undefined, 'right hand left out');
	assert.ok(keyOf(view, 'Space'), 'a thumb key of the left hand stays');
	const row = buildViewModel(AZERTY, ISO, { only: ['KeyA', 'KeyS'] });
	assert.deepEqual(
		row.keys.map((key) => key.id),
		['KeyA', 'KeyS']
	);
	assert.equal(row.geometry.width, 2, 'the drawing frames the keys it shows');
	assert.throws(() => buildViewModel(AZERTY, ISO, { only: ['Nope'] }), /only names key/);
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
	const rows = table.match(/<tr data-row-key=/g) ?? [];
	assert.equal(
		rows.length,
		view.keys.filter((key) => key.legends.some((e) => e.kind === 'text' || e.kind === 'dead'))
			.length
	);
	assert.match(table, /<th scope="row">\^ \(dead key\)<\/th>/);
});

test('legend text shows invisible characters and dead keys as accents', () => {
	assert.equal(visibleText(' '), '␣');
	assert.equal(visibleText(' '), '⍽');
	assert.equal(visibleText('\u00AB\u202F'), '\u00AB\u237D', 'a no-break space beside a character');
	assert.equal(visibleText('́'), '◌́');
	assert.equal(deadKeyText('̂'), '^');
	assert.equal(deadKeyText('µ'), 'µ');
});

test('a page styles, names, describes and presses a key of its own', () => {
	const view = buildViewModel(AZERTY, ISO, {
		keys: {
			KeyE: {
				style: { '--heat': 0.5, '--tone': 'more' },
				name: 'e, 12 % of the presses',
				description: 'Left middle finger',
				pressed: true
			},
			KeyR: { pressed: false }
		}
	});
	const e = keyOf(view, 'KeyE');
	assert.deepEqual(e.style, { '--heat': 0.5, '--tone': 'more' });
	assert.equal(e.name, 'e, 12 % of the presses');
	assert.equal(e.description, 'Left middle finger');
	assert.ok(e.classes.includes('keyviz-pressed'));
	assert.equal(keyOf(view, 'KeyT').style, null);
	const svg = renderSvg(view);
	const group = svg.match(/<g [^>]*data-key-id="KeyE"[^>]*>/)[0];
	assert.match(group, /style="--heat: 0\.5; --tone: more"/);
	assert.match(
		svg,
		/aria-label="e, 12 % of the presses" aria-description="Left middle finger" aria-pressed="true"/
	);
	assert.match(svg, /data-key-id="KeyR"[^>]*><g [^>]*aria-pressed="false"/);
	assert.doesNotMatch(svg.match(/<g [^>]*data-key-id="KeyT"[^>]*>/)[0], /style=/);
});

test('a key customization keyviz would draw wrong is refused', () => {
	const refused = (keys, pattern) =>
		assert.throws(() => buildViewModel(AZERTY, ISO, { keys }), pattern);
	refused({ KeyE: { style: { color: 'red' } } }, /not a CSS custom property/);
	refused({ KeyE: { style: { '--heat': 'red; color: blue' } } }, /invalid value/);
	refused({ KeyE: { style: { '--heat': Number.NaN } } }, /invalid value/);
	refused({ KeyE: { style: 'heat' } }, /style must be an object/);
	refused({ KeyE: { name: '' } }, /name must be a non-empty text/);
	refused({ KeyE: { description: 3 } }, /description must be a non-empty text/);
	refused({ KeyE: { pressed: 'yes' } }, /pressed must be a boolean/);
});

test('a badge marks a key in its corner, hidden from assistive technology', () => {
	const view = buildViewModel(AZERTY, ISO, { keys: { KeyE: { badge: '2' } } });
	assert.equal(keyOf(view, 'KeyE').badge, '2');
	assert.equal(keyOf(view, 'KeyR').badge, null);
	const svg = renderSvg(view);
	assert.match(
		svg,
		/data-key-id="KeyE".*?<g class="keyviz-badge" aria-hidden="true"><circle [^>]*\/><text [^>]*>2<\/text><\/g><\/g>/
	);
	assert.equal(svg.match(/keyviz-badge/g).length, 1);
	assert.throws(
		() => buildViewModel(AZERTY, ISO, { keys: { KeyE: { badge: '1234' } } }),
		/badge must be a text of 1 to 3/
	);
	assert.throws(
		() => buildViewModel(AZERTY, ISO, { keys: { KeyE: { badge: 2 } } }),
		/badge must be/
	);
});

test('a tooltip is the title of the key, its name unchanged', () => {
	const view = buildViewModel(AZERTY, ISO, {
		keys: { KeyE: { tooltip: 'e: 4 % <SFB>', name: 'e, row 2' } }
	});
	assert.equal(keyOf(view, 'KeyE').tooltip, 'e: 4 % <SFB>');
	assert.equal(keyOf(view, 'KeyR').tooltip, null);
	const svg = renderSvg(view);
	assert.match(
		svg,
		/data-key-id="KeyE".*?aria-label="e, row 2"[^>]*><title>e: 4 % &lt;SFB&gt;<\/title>/
	);
	assert.equal(svg.match(/<title>/g).length, 1);
	assert.throws(
		() => buildViewModel(AZERTY, ISO, { keys: { KeyE: { tooltip: '' } } }),
		/tooltip must be a non-empty text/
	);
});

test('a board that only shows draws its keys as images, with no toggle', () => {
	const view = buildViewModel(AZERTY, ISO, { keys: { KeyE: { pressed: true } } });
	const buttons = renderSvg(view);
	assert.match(
		buttons,
		/data-key-id="KeyE"[^>]*><g class="keyviz-button" role="button"[^>]*aria-pressed="true"/
	);
	const images = renderSvg(view, { keyRole: 'img' });
	assert.doesNotMatch(images, /role="button"|aria-pressed/);
	assert.match(images, /data-key-id="KeyE"[^>]*><g class="keyviz-button" role="img" tabindex="-1"/);
	assert.equal(
		images.match(/role="img" tabindex="0"/g).length,
		1,
		'one key is the board’s Tab stop'
	);
	assert.throws(() => renderSvg(view, { keyRole: 'link' }), /not « link »/);
});
