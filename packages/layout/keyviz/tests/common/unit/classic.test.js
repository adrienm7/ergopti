// packages/layout/keyviz/tests/common/unit/classic.test.js

/**
 * The classic look (LOOKS): Ergopti's first site drew one large character
 * centred on each key at 0.4 of a key, the other layers small in the corners,
 * Win and Option as words, a deeper key edge and shadows kept outside the
 * translucent keys; the contrast look keeps its slots and symbols.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	CLASSIC_TYPE_SCALE,
	DRAWING,
	LOOKS,
	TYPE_SCALE,
	buildViewModel,
	getGeometry,
	legend,
	parseKeylayout,
	renderSvg
} from '../../../src/common/index.js';
import { NARROW_NO_BREAK_MARK, NO_BREAK_MARK } from '../../../src/common/text.js';

const AZERTY = parseKeylayout(
	fs.readFileSync(new URL('./fixtures/azerty_mini.keylayout', import.meta.url), 'utf8'),
	{ convention: 'iso' }
);
const ISO = getGeometry('iso');

/** The markup of one key's group. */
function keyMarkup(svg, id) {
	const start = svg.lastIndexOf('<g ', svg.indexOf(`data-key-id="${id}"`));
	assert.ok(start > 0, `key ${id} is drawn`);
	const end = svg.indexOf('<g class="keyviz-key', start + 1);
	return svg.slice(start, end === -1 ? undefined : end);
}

/** The legends of one key's markup: their classes, size and text. */
function legendsOf(markup) {
	return [
		...markup.matchAll(
			/<text class="([^"]+)" x="[^"]+" y="[^"]+" font-size="([^"]+)"[^>]*>([^<]*)</g
		)
	].map(([, classes, size, text]) => ({ classes: classes.split(' '), size: Number(size), text }));
}

test('the looks are contrast (the default) and classic', () => {
	assert.deepEqual(LOOKS, ['contrast', 'classic']);
	assert.match(renderSvg(buildViewModel(AZERTY, ISO)), /class="keyviz [^"]*keyviz-look-contrast/);
	assert.throws(() => renderSvg(buildViewModel(AZERTY, ISO), { look: 'retro' }), /unknown look/);
	assert.throws(() => buildViewModel(AZERTY, ISO, { look: 'retro' }), /unknown look/);
});

test('the classic look spells Win, Option and a padlock, the contrast look its symbols', () => {
	assert.equal(legend('meta', {}, 'classic').symbol, 'Win');
	assert.equal(legend('option', {}, 'classic').symbol, 'Option');
	assert.equal(legend('caps_lock', {}, 'classic').symbol, '🔒');
	assert.equal(legend('meta').symbol, '⊞');
	assert.equal(
		legend('control', {}, 'classic').symbol,
		'Ctrl',
		'a legend without a classic spelling keeps its symbol'
	);
	const view = buildViewModel(AZERTY, ISO, { look: 'classic' });
	const meta = view.keys.find((key) => key.id === 'MetaLeft');
	assert.equal(meta.legends[0].text, 'Win');
	assert.equal(meta.name, 'Windows', 'the accessible name stays the word');
});

test('function keys carry keyviz-function, character keys do not', () => {
	const view = buildViewModel(AZERTY, ISO, { slots: ['base', 'shift'], keycap: true });
	const classes = (id) => view.keys.find((key) => key.id === id).classes;
	for (const id of ['Tab', 'CapsLock', 'ShiftLeft', 'Backspace', 'Enter', 'Space', 'ControlLeft'])
		assert.ok(classes(id).includes('keyviz-function'), `${id} is a function key`);
	assert.ok(!classes('KeyQ').includes('keyviz-function'));
});

test('the classic look centres the first layer at 0.4 of a key and stacks a different Shift above it', () => {
	const view = buildViewModel(AZERTY, ISO, { slots: ['base', 'shift'], keycap: true });
	const svg = renderSvg(view, { look: 'classic' });
	assert.match(svg, /class="keyviz [^"]*keyviz-look-classic/);
	const unit = DRAWING.unit;
	const height = (1 - DRAWING.gap) * unit;
	// KeyQ types â and Â: the keycap merges them into the capital, centred.
	const [single] = legendsOf(keyMarkup(svg, 'KeyQ'));
	assert.ok(single.classes.includes('keyviz-slot-single'));
	assert.equal(single.size, Number((CLASSIC_TYPE_SCALE.single * unit).toFixed(3)));
	assert.equal(CLASSIC_TYPE_SCALE.single, 0.4);
	// A key with two different characters: Shift stacked over the base, both at
	// 0.28 of a key, centred across, 0.329 and 0.639 down the key (the first
	// site's punctuation), and no corner legend anywhere.
	const twoLayers = view.keys.find(
		(key) => key.legends.length === 2 && key.legends.every((entry) => entry.kind === 'text')
	);
	assert.ok(twoLayers, 'the fixture has a key with two characters');
	const markup = keyMarkup(svg, twoLayers.id);
	const anchors = [
		...markup.matchAll(/<text class="([^"]+)" x="([^"]+)" y="([^"]+)" font-size="([^"]+)"/g)
	].map(([, classes, x, y, size]) => ({
		classes: classes.split(' '),
		x: Number(x),
		y: Number(y),
		size: Number(size)
	}));
	const top = anchors.find((entry) => entry.classes.includes('keyviz-stack-top'));
	const bottom = anchors.find((entry) => entry.classes.includes('keyviz-stack-bottom'));
	assert.ok(top && bottom, 'a stacked pair');
	const text = (slot) => twoLayers.legends.find((entry) => entry.slot === slot).text;
	const unescape = (value) =>
		value
			.replace(/&lt;/g, '<')
			.replace(/&gt;/g, '>')
			.replace(/&quot;/g, '"')
			.replace(/&amp;/g, '&');
	const drawn = legendsOf(markup).map((entry) => ({ ...entry, text: unescape(entry.text) }));
	assert.equal(
		drawn.find((entry) => entry.classes.includes('keyviz-stack-top')).text,
		text('shift')
	);
	assert.equal(
		drawn.find((entry) => entry.classes.includes('keyviz-stack-bottom')).text,
		text('base')
	);
	assert.equal(CLASSIC_TYPE_SCALE.stacked, 0.28);
	for (const entry of [top, bottom]) {
		assert.ok(entry.size <= CLASSIC_TYPE_SCALE.stacked * unit);
		assert.equal(entry.x, Number((((twoLayers.w - DRAWING.gap) * unit) / 2).toFixed(3)));
	}
	assert.equal(top.y, Number((0.329 * height).toFixed(3)));
	assert.equal(bottom.y, Number((0.639 * height).toFixed(3)));
	assert.doesNotMatch(svg, /keyviz-corner/, 'no Shift corner legend');
	// The contrast look keeps the slots: no stack, the slot size.
	const contrast = legendsOf(keyMarkup(renderSvg(view), twoLayers.id));
	assert.ok(contrast.every((entry) => !entry.classes.includes('keyviz-stacked')));
	assert.ok(contrast.every((entry) => entry.size <= TYPE_SCALE.slot * unit));
});

test('the classic look leaves a no-break space unmarked in a stack, and a Shift equal once it is left out', () => {
	const view = buildViewModel(AZERTY, ISO, { slots: ['base', 'shift'], keycap: true });
	const key = (id, base, shift) => ({
		...view.keys.find((candidate) => candidate.id === id),
		legends: [
			{ slot: 'base', layer: 'base', kind: 'text', text: base, value: base },
			{ slot: 'shift', layer: 'shift', kind: 'text', text: shift, value: shift }
		]
	});
	const custom = {
		...view,
		keys: [key('KeyG', '.', `${NARROW_NO_BREAK_MARK}:`), key('Minus', '%', `${NO_BREAK_MARK}%`)]
	};
	const svg = renderSvg(custom, { look: 'classic' });
	assert.deepEqual(
		legendsOf(keyMarkup(svg, 'KeyG')).map((entry) => entry.text),
		[':', '.'].reverse(),
		'« : » stacked over « . », its narrow no-break space unmarked'
	);
	assert.deepEqual(
		legendsOf(keyMarkup(svg, 'Minus')).map((entry) => [
			entry.text,
			entry.classes.includes('keyviz-stacked')
		]),
		[['%', false]],
		'a Shift that only adds a no-break space leaves the base alone'
	);
});

test('the classic look sizes words and the space bar caption as its first site did', () => {
	const view = buildViewModel(AZERTY, ISO, {
		look: 'classic',
		keys: { Space: { caption: 'Ergopti v2.2' } }
	});
	const svg = renderSvg(view, { look: 'classic' });
	const unit = DRAWING.unit;
	const [ctrl] = legendsOf(keyMarkup(svg, 'ControlLeft'));
	assert.equal(ctrl.text, 'Ctrl');
	assert.equal(ctrl.size, Number((CLASSIC_TYPE_SCALE.word * unit).toFixed(3)));
	const [caption] = legendsOf(keyMarkup(svg, 'Space'));
	assert.equal(caption.size, Number((CLASSIC_TYPE_SCALE.caption * unit).toFixed(3)));
	assert.deepEqual([CLASSIC_TYPE_SCALE.word, CLASSIC_TYPE_SCALE.caption], [0.3, 0.28]);
});

test('the classic look keeps its shadows outside the key with a mask per key', () => {
	const view = buildViewModel(AZERTY, ISO);
	const svg = renderSvg(view, { look: 'classic', id: 'board' });
	const key = keyMarkup(svg, 'KeyQ');
	assert.match(key, /<mask id="board-mask-KeyQ"/);
	assert.match(
		key,
		/<g mask="url\(#board-mask-KeyQ\)"><rect class="keyviz-drop"[^>]*\/><rect class="keyviz-shadow"/
	);
	assert.match(
		key,
		/class="keyviz-shadow"[^>]*transform="translate\(0 3\.6\)"/,
		'the edge is 0.06 of a key'
	);
	// The ISO Enter, an L, is masked by its own outline.
	assert.match(
		keyMarkup(svg, 'Enter'),
		/<mask id="board-mask-Enter"[^>]*>.*<path class="keyviz-mask-cut"/
	);
	const ids = [...svg.matchAll(/<mask id="([^"]+)"/g)].map(([, id]) => id);
	assert.equal(new Set(ids).size, ids.length, 'mask ids are unique');
	assert.doesNotMatch(renderSvg(view), /<mask/, 'the contrast look has no mask');
});

test('the classic look draws flat keys with the first site corners and line boxes', () => {
	const view = buildViewModel(AZERTY, ISO, {
		slots: ['base', 'shift'],
		keycap: true,
		look: 'classic'
	});
	const svg = renderSvg(view, { look: 'classic' });
	const unit = DRAWING.unit;
	const gap = DRAWING.gap;
	// Corners a fifth of the board padding: 0.064 of a key.
	assert.match(
		keyMarkup(svg, 'KeyQ'),
		new RegExp(
			`class="keyviz-cap" width="[^"]+" height="[^"]+" rx="${Number((0.064 * unit).toFixed(3))}"`
		)
	);
	// No rim: the centred legend sits on the key's middle, raised 0.04 of its size.
	const [single] = legendsOf(keyMarkup(svg, 'KeyQ'));
	const y = Number(/<text [^>]*y="([^"]+)"/.exec(keyMarkup(svg, 'KeyQ'))[1]);
	assert.equal(y, Number(((1 - gap) * unit * 0.5 - 0.04 * single.size).toFixed(3)));
	// Backspace at 0.85 of a character, AltGr at 0.7, as the first site set them.
	const [backspace] = legendsOf(keyMarkup(svg, 'Backspace'));
	assert.equal(backspace.size, Number((0.34 * unit).toFixed(3)));
	assert.ok(backspace.classes.includes('keyviz-fn-backspace'));
	const [altGraph] = legendsOf(keyMarkup(svg, 'AltRight'));
	assert.equal(altGraph.size, Number((0.28 * unit).toFixed(3)));
	// The contrast look keeps its rim and its rounder corners.
	assert.match(
		keyMarkup(renderSvg(view), 'KeyQ'),
		new RegExp(`rx="${Number((DRAWING.radius * unit).toFixed(3))}"`)
	);
});

/** The AZERTY fixture with the ^ key's base and Shift outputs set dead or plain. */
function withDead({ base, shift }) {
	const row = AZERTY.keys.BracketLeft;
	const plain = { kind: 'text', text: '$' };
	return {
		...AZERTY,
		keys: {
			...AZERTY.keys,
			BracketLeft: {
				...row,
				base: base ? row.base : plain,
				shift: shift ? row.shift : { kind: 'text', text: '£' }
			}
		}
	};
}

/** Which part of a key is hatched, from its markup: the key's class and its drawing agree. */
function hatchOf(markup) {
	const part =
		/keyviz-dead-(whole|upper|lower)/.exec(markup.slice(0, markup.indexOf('>')))?.[1] ?? null;
	assert.equal(/class="keyviz-dead-hatch"/.test(markup), part !== null, 'hatched iff marked so');
	return part;
}

test('a dead output hatches its half of a stacked key, both halves the whole face', () => {
	for (const look of LOOKS)
		for (const [dead, part] of [
			[{ base: true, shift: true }, 'whole'],
			[{ base: true, shift: false }, 'lower'],
			[{ base: false, shift: true }, 'upper'],
			[{ base: false, shift: false }, null]
		]) {
			const view = buildViewModel(withDead(dead), ISO, {
				slots: ['base', 'shift'],
				keycap: true,
				look
			});
			const svg = renderSvg(view, { look });
			const markup = keyMarkup(svg, 'BracketLeft');
			assert.equal(hatchOf(markup), part, `${look}, ${JSON.stringify(dead)}`);
			if (part === 'upper' || part === 'lower') {
				// The hatching fades into the face at the split, inside the key's rounded outline.
				assert.match(markup, /<clipPath id="[^"]+"><rect class="keyviz-dead-clip"[^>]*rx=/);
				assert.match(markup, /<g mask="url\(#[^)]+-hatch-mask\)"><path class="keyviz-dead-hatch"/);
				assert.equal(
					/class="keyviz-dead-live"/.test(markup),
					look === 'classic',
					'the classic look keeps the live half in its face'
				);
			}
			for (const [, ref] of markup.matchAll(/url\(#([^)]+)\)/g))
				assert.match(markup, new RegExp(`id="${ref}"`), `#${ref} is defined in the key`);
			assert.equal(hatchOf(keyMarkup(svg, 'KeyQ')), null, 'a plain key is not hatched');
		}
});

test('a dead key is named so with its layer, whichever half is hatched', () => {
	const name = (dead) =>
		buildViewModel(withDead(dead), ISO, {
			slots: ['base', 'shift'],
			keycap: true,
			look: 'classic'
		}).keys.find((key) => key.id === 'BracketLeft').name;
	assert.equal(name({ base: false, shift: true }), '$, Shift dead key ¨');
	assert.equal(name({ base: true, shift: false }), 'dead key ^, Shift £');
	assert.equal(name({ base: true, shift: true }), 'dead key ^, Shift dead key ¨');
});

test('a view of one layer hatches the whole face of a key dead in it', () => {
	for (const look of LOOKS) {
		const shown = (dead, single) =>
			hatchOf(
				keyMarkup(
					renderSvg(buildViewModel(withDead(dead), ISO, { single, look }), { look }),
					'BracketLeft'
				)
			);
		const base = 'base';
		const shift = 'shift';
		assert.equal(shown({ base: true, shift: false }, base), 'whole', `${look}: base alone, dead`);
		assert.equal(shown({ base: false, shift: true }, base), null, `${look}: base alone, plain`);
		assert.equal(shown({ base: false, shift: true }, shift), 'whole', `${look}: Shift alone, dead`);
	}
});

test('a stacked mark is drawn large, its ink centred in its slot, the pair apart and inside the key', () => {
	const view = buildViewModel(AZERTY, ISO, { slots: ['base', 'shift'], keycap: true });
	const unit = DRAWING.unit;
	const height = (1 - DRAWING.gap) * unit;
	// Ink in em, centre above the em box's middle: Noto Sans 500's « _ », « ¨ », « . », « : ».
	const INK = { _: [-0.41, 0.07], '¨': [0.4, 0.12], '.': [-0.23, 0.16], ':': [-0.07, 0.56] };
	const ink = (text) => ({ centre: INK[text][0], height: INK[text][1] });
	const key = (id, base, shift) => ({
		...view.keys.find((candidate) => candidate.id === id),
		legends: [
			{ slot: 'base', layer: 'base', kind: 'dead', text: base, value: base, state: 's' },
			{ slot: 'shift', layer: 'shift', kind: 'text', text: shift, value: shift }
		]
	});
	const custom = { ...view, keys: [key('BracketRight', '¨', '_'), key('KeyG', '.', ':')] };
	const svg = renderSvg(custom, { look: 'classic', ink });
	const anchors = (id) =>
		Object.fromEntries(
			[
				...keyMarkup(svg, id).matchAll(
					/<text class="([^"]+)" x="[^"]+" y="([^"]+)" font-size="([^"]+)"[^>]*>([^<]*)</g
				)
			].map(([, classes, y, size, text]) => [text, { y: Number(y), size: Number(size), classes }])
		);
	const marks = anchors('BracketRight');
	const inkBox = (text, { y, size }) => {
		const centre = y - INK[text][0] * size;
		return {
			top: centre - (INK[text][1] * size) / 2,
			bottom: centre + (INK[text][1] * size) / 2,
			centre
		};
	};
	const top = inkBox('_', marks._);
	const bottom = inkBox('¨', marks['¨']);
	// As large as a single character, unless the gap asks for less.
	assert.ok(
		marks['¨'].size > CLASSIC_TYPE_SCALE.stacked * unit,
		'the « ¨ » is larger than a stacked text'
	);
	assert.ok(marks['¨'].classes.includes('keyviz-stack-mark'));
	// Inks centred on the two slots, apart, inside the key.
	assert.ok(Math.abs(top.centre - 0.329 * height) < 0.01, 'the « _ » ink on the top slot');
	assert.ok(Math.abs(bottom.centre - 0.639 * height) < 0.01, 'the « ¨ » ink on the bottom slot');
	assert.ok(bottom.top - top.bottom >= 0.04 * unit - 1e-6, 'the inks keep their gap');
	assert.ok(top.top >= 0 && bottom.bottom <= height, 'both inside the key');
	// Plain punctuation keeps the first site's line boxes and size.
	const plain = anchors('KeyG');
	assert.equal(plain[':'].y, Number((0.329 * height).toFixed(3)));
	assert.equal(plain['.'].y, Number((0.639 * height).toFixed(3)));
	assert.ok(!plain['.'].classes.includes('keyviz-stack-mark'));
});
