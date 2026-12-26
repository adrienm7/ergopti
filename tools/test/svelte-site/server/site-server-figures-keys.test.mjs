// tools/test/svelte-site/server/site-server-figures-keys.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Figures Of Keys And Fingers
 * DESCRIPTION:
 * Runs the figures of lib/server/learn-figures.server.js that place letters:
 * vowels, fingers, chosen letters, the alphabet and the shapes of keyboards.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';
import { keyboards, words } from '../support/site-figures-world.mjs';

const t = words.t;
const FINGERS = ['lp', 'lr', 'lm', 'li', 'lt', 'rt', 'ri', 'rm', 'rr', 'rp'];
const app = {
	...Object.fromEntries(FINGERS.map((name) => [`layout_analysis.finger.${name}`, `The ${name}`])),
	'layout_analysis.finger.X': 'Odd'
};

const load = async (codes, caps, engine = {}) => {
	const world = keyboards({ caps, engine });
	const languages = [];
	const module = await loadServerModule('learn-figures.server.js', {
		'@ergopti/keyviz': { LAYOUT_CODES: codes },
		'./data.server.js': { dataValue: () => undefined, requiredValue: () => undefined },
		'./driver-files.server.js': { readLocale: (language) => (languages.push(language), app) },
		'./learn-keyboards.server.js': world.module
	});
	return { ...world, languages, draw: (line) => module.learnFigure(line, 'f', words) };
};

const all = (codes, style) => Object.fromEntries(codes.map((code) => [code, { style }]));

test('the vowels of a layout, whatever their accent, by the hand that types them', async () => {
	const caps = { l: { K1: 'É', K2: 'a', K3: 'y', K4: 'ab', K5: 'ba', K6: 'b' } };
	const hands = { é: 'ri', a: 'lp', y: 'rm' };
	const codes = [...Object.keys(caps.l), 'K7'];
	const engine = { traceText: (layout, text) => ({ keys: [{ finger: hands[text] }] }) };
	const world = await load(codes, caps, engine);
	assert.equal(world.draw('::figure{name="vowels" layout="l"}'), '[figure]');
	const keys = all(codes, 'tint0');
	for (const code of ['K1', 'K2', 'K3']) keys[code] = { style: 'tint40' };
	assert.deepEqual(world.drawn[0].keys, keys);
	const named = { layout: 'learn.figures.layouts.l', left: 'a', right: 'É y' };
	assert.deepEqual(world.figures[0], [
		'svg f',
		t('learn.figures.vowels.label', named),
		t('learn.figures.vowels.caption', named)
	]);
	const left = await load(['K2'], caps, engine);
	left.draw('::figure{name="vowels" layout="l"}');
	assert.match(left.figures[0][1], /"right":"learn\.figures\.vowels\.none"/);
});

test('each finger but the thumbs, the key it rests on then its others', async () => {
	const codes = ['rest', 'a', 'b', 'again', 'none'];
	const caps = { l: { rest: 'R', a: 'A', b: 'B', again: 'A' } };
	const engine = {
		layoutKeyboard: (layout, geometry) => {
			assert.deepEqual([layout.id, geometry], ['l', 'iso']);
			return { codes, finger: [0, 0, 0, 0, 0], homeOf: [0, 1, 2, 3, 4, 0, 0, 0, 0, 0] };
		}
	};
	const world = await load(codes, caps, engine);
	assert.equal(world.draw('::figure{name="fingers" layout="l"}'), '[figure][table]');
	assert.deepEqual(world.languages, ['en']);
	assert.deepEqual(world.drawn[0], { id: 'f', layout: 'l' });
	const named = { layout: 'learn.figures.layouts.l' };
	assert.deepEqual(world.figures[0], [
		'svg f',
		t('learn.figures.fingers.label', named),
		t('learn.figures.fingers.caption', named)
	]);
	const [caption, heads, rows] = world.tables[0];
	assert.equal(caption, t('learn.figures.fingers.table', named));
	assert.deepEqual(
		heads,
		['finger', 'rest', 'others'].map((name) => `learn.figures.fingers.${name}`)
	);
	assert.deepEqual(rows[0], ['The lp', 'R', 'A B']);
	assert.deepEqual(rows[1], ['The lr', 'A', '']);
	assert.deepEqual(
		rows.map(([name]) => name),
		['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'].map((name) => `The ${name}`)
	);
});

test('a few letters are marked where they are, each needing its key', async () => {
	const world = await load(['K1', 'K2', 'K3'], { l: { K1: 'E', K2: 'T', K3: 'Z' } });
	assert.equal(world.draw('::figure{name="letter-keys" layout="l" letters="te"}'), '[figure]');
	assert.deepEqual(world.drawn[0].keys, {
		K1: { style: 'tint40' },
		K2: { style: 'tint40' },
		K3: { style: 'tint0' }
	});
	const named = { layout: 'learn.figures.layouts.l', letters: 'T, E' };
	assert.deepEqual(world.figures[0], [
		'svg f',
		t('learn.figures.letter_keys.label', named),
		t('learn.figures.letter_keys.caption', named)
	]);
	assert.throws(
		() => world.draw('::figure{name="letter-keys" layout="l" letters="ta"}'),
		new Error('learn: l has no key for each of ta')
	);
});

test('the finger of each letter and what QWERTY’s keys type, layout by layout', async () => {
	const engine = {
		traceText: (layout, text) => ({
			keys: [{ finger: layout.id === 'x' && text === 'e' ? 'lp' : 'ri' }]
		})
	};
	const caps = { x: { KeyE: 'é', KeyT: 't' }, y: { KeyE: 'e' } };
	const world = await load([], caps, engine);
	world.draw('::figure{name="letter-fingers" layouts="x,y" letters="et"}');
	assert.deepEqual(world.languages, ['en']);
	assert.deepEqual(world.tables[0], [
		t('learn.figures.letter_fingers.table', { letters: 'ET' }),
		['learn.figures.layout', 'E', 'T'],
		[
			['learn.figures.names.x', 'the lp', 'the ri'],
			['learn.figures.names.y', 'the ri', 'the ri']
		]
	]);
	world.draw('::figure{name="same-keys" layouts="x,y" letters="et"}');
	assert.deepEqual(world.tables[1], [
		t('learn.figures.same_keys.table', { letters: 'ET' }),
		['learn.figures.layout', 'learn.figures.same_keys.typed'],
		[
			['learn.figures.names.x', 'é t'],
			['learn.figures.names.y', 'e ']
		]
	]);
});

test('the alphabet takes the letter keys in order, the others keep what they print', async () => {
	const caps = { l: { K1: 'Q', K2: ';', K3: 'W' } };
	const world = await load(['K1', 'K2', 'K3', 'K4'], caps);
	assert.equal(world.draw('::figure{name="alphabet" layout="l"}'), '[figure]');
	const [{ keys, legend }] = world.drawn;
	assert.deepEqual(
		Object.entries(keys).map(([code, { style }]) => [code, style]),
		[
			['K1', 'tint40'],
			['K2', 'tint0'],
			['K3', 'tint40'],
			['K4', 'tint0']
		]
	);
	assert.deepEqual(['K1', 'K2', 'K3', 'K4'].map(legend), ['A', ';', 'B', undefined]);
	assert.deepEqual(world.figures[0], [
		'svg f',
		'learn.figures.alphabet.label',
		t('learn.figures.alphabet.caption', { layout: 'learn.figures.layouts.l' })
	]);
});

test('a keyboard’s shape marks the keys that tell it from the others', async () => {
	const told = {
		iso: ['Enter', 'ShiftLeft', 'IntlBackslash'],
		ansi: ['Enter', 'ShiftLeft', 'Backslash'],
		jis: ['Enter', 'IntlYen', 'IntlRo', 'NonConvert', 'Convert']
	};
	const captions = { IntlYen: '¥', IntlRo: 'ろ' };
	for (const [geometry, codes] of Object.entries(told)) {
		const world = await load(['K1'], {});
		world.draw(`::figure{name="board" geometry="${geometry}"}`);
		const [drawing] = world.drawn;
		assert.equal(drawing.layout, 'qwerty');
		assert.equal(drawing.geometry, geometry);
		assert.deepEqual(drawing.keys, {
			K1: { style: 'tint0' },
			...Object.fromEntries(
				codes.map((code) => [
					code,
					{ style: 'tint40', classes: ['keyviz-told'], caption: captions[code] }
				])
			)
		});
		assert.deepEqual(world.figures[0], [
			'svg f',
			`learn.figures.board.${geometry}.label`,
			`learn.figures.board.${geometry}.caption`
		]);
	}
});
