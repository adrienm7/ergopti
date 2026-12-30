// packages/layout/keyviz/tests/common/unit/keycap.test.js

/**
 * What a key's markup says of its kind: the function keys' class, and a dead key's
 * hatching, on the half its dead output sits on or on the whole face.
 */

import { test } from 'node:test';
import assert from 'node:assert/strict';
import fs from 'node:fs';
import {
	buildViewModel,
	getGeometry,
	parseKeylayout,
	renderSvg
} from '../../../src/common/index.js';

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

test('function keys carry keyviz-function, character keys do not', () => {
	const view = buildViewModel(AZERTY, ISO, { slots: ['base', 'shift'], keycap: true });
	const classes = (id) => view.keys.find((key) => key.id === id).classes;
	for (const id of ['Tab', 'CapsLock', 'ShiftLeft', 'Backspace', 'Enter', 'Space', 'ControlLeft'])
		assert.ok(classes(id).includes('keyviz-function'), `${id} is a function key`);
	assert.ok(!classes('KeyQ').includes('keyviz-function'));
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

test('a dead output hatches its half of a key, both halves the whole face', () => {
	for (const [dead, part] of [
		[{ base: true, shift: true }, 'whole'],
		[{ base: true, shift: false }, 'lower'],
		[{ base: false, shift: true }, 'upper'],
		[{ base: false, shift: false }, null]
	]) {
		const view = buildViewModel(withDead(dead), ISO, {
			slots: ['base', 'shift'],
			keycap: true
		});
		const svg = renderSvg(view);
		const markup = keyMarkup(svg, 'BracketLeft');
		assert.equal(hatchOf(markup), part, JSON.stringify(dead));
		if (part === 'upper' || part === 'lower') {
			// The hatching fades into the face at the split, inside the key's rounded outline.
			assert.match(markup, /<clipPath id="[^"]+"><rect class="keyviz-dead-clip"[^>]*rx=/);
			assert.match(markup, /<g mask="url\(#[^)]+-hatch-mask\)"><path class="keyviz-dead-hatch"/);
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
			keycap: true
		}).keys.find((key) => key.id === 'BracketLeft').name;
	assert.equal(name({ base: false, shift: true }), '$, Shift dead key ¨');
	assert.equal(name({ base: true, shift: false }), 'dead key ^, Shift £');
	assert.equal(name({ base: true, shift: true }), 'dead key ^, Shift dead key ¨');
});

test('a view of one layer hatches the whole face of a key dead in it', () => {
	const shown = (dead, single) =>
		hatchOf(keyMarkup(renderSvg(buildViewModel(withDead(dead), ISO, { single })), 'BracketLeft'));
	const base = 'base';
	const shift = 'shift';
	assert.equal(shown({ base: true, shift: false }, base), 'whole', 'base alone, dead');
	assert.equal(shown({ base: false, shift: true }, base), null, 'base alone, plain');
	assert.equal(shown({ base: false, shift: true }, shift), 'whole', 'Shift alone, dead');
});
