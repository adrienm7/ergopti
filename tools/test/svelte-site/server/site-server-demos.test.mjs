// tools/test/svelte-site/server/site-server-demos.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Demos Behaviour
 * DESCRIPTION:
 * Runs lib/server/learn-demos.server.js: which drawing a page takes and the
 * drawings of a word, a layout, its resting keys, a layer and a dead key.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { CODES, loadDemos } from '../support/site-demos-world.mjs';

const t = (key, vars) => (vars ? `${key}${JSON.stringify(vars)}` : key);
const HOME = CODES.slice(0, 8);
const home = { l: Object.fromEntries(HOME.map((code, i) => [code, 'asdfjkl;'[i]])) };
const tinted = (share) => ({ style: `tint${share}` });
const pale = () => Object.fromEntries(CODES.map((code) => [code, tinted(0)]));

test('a page takes its own drawing, else the default, in its language', async () => {
	const world = await loadDemos({
		drawings: {
			d: {
				default: {
					kind: 'steps',
					a: 'an y',
					b: 'base',
					fr: { b: 'French word', list: [1, 'deux mots'] }
				},
				own: { kind: 'steps', a: 'own' }
			},
			bad: { default: { kind: 'toString' } }
		}
	});
	assert.equal(world.demo('none'), '');
	assert.deepEqual(world.demo('d').options, {
		a: 'an y',
		b: 'base',
		fr: { b: 'French word', list: [1, 'deux mots'] }
	});
	assert.deepEqual(world.demo('d', 'own').options, { a: 'own' });
	const french = world.demo('d', 'slug', 'fr');
	assert.deepEqual(french.options, {
		a: 'an_y',
		b: 'French_word',
		list: [1, 'deux_mots'],
		fr: { b: 'French_word', list: [1, 'deux_mots'] }
	});
	assert.equal(french.page.language, 'fr');
	assert.throws(() => world.demo('bad'), new Error('learn: no drawing toString for bad'));
});

const APP = {
	en: {
		'layout_analysis.finger.li': 'Left Index',
		'layout_analysis.finger.lm': 'Left Middle',
		'layout_analysis.metric.sfb': 'Same finger bigram (SFB)',
		'layout_analysis.metric.roll': 'IN Roll',
		'layout_analysis.metric.lsb': 'A (B) stretch'
	}
};
const trace = {
	traceText: (layout, text) => {
		assert.deepEqual([layout.id, text], ['l', 'eded']);
		return {
			keys: [
				{ code: 'KeyD', finger: 'li' },
				{ code: 'KeyS', finger: 'lm' },
				{ code: 'KeyD', finger: 'li' }
			],
			pairs: [
				{ keys: [0, 1], events: ['sfb', 'other'] },
				{ keys: [1, 2], events: ['other'] }
			],
			triples: [{ keys: [0, 1, 2], events: ['roll', 'lsb'] }]
		};
	}
};
const worded = (events) =>
	loadDemos({
		drawings: { w: { default: { kind: 'word', layout: 'l', text: 'eded', events } } },
		caps: { l: { KeyD: 'E', KeyS: 'D' } },
		engine: trace,
		app: APP
	});

test('a word numbers its keys in order and names the movements of the page', async () => {
	const world = await worded(['sfb', 'roll', 'lsb']);
	assert.equal(world.demo('w'), '[figure]');
	const [{ keys, id, layout }] = world.drawn;
	assert.equal(id, 'd');
	assert.equal(layout, 'l');
	assert.deepEqual(keys, {
		...pale(),
		KeyD: { style: 'tint40', badge: '13' },
		KeyS: { style: 'tint40', badge: '2' }
	});
	const said = {
		text: 'eded',
		layout: 'Name l',
		fingers: [
			t('learn.demos.press', { key: 'E', finger: 'left index' }),
			t('learn.demos.press', { key: 'D', finger: 'left middle' }),
			t('learn.demos.press', { key: 'E', finger: 'left index' })
		].join(', '),
		moves: [
			t('learn.demos.move', { keys: 'E > D', name: 'same finger bigram' }),
			t('learn.demos.move', { keys: 'E > D > E', name: 'IN Roll, A (B) stretch' })
		].join(' | ')
	};
	assert.deepEqual(world.figures[0], [
		'svg d',
		t('learn.demos.word.label', said),
		t('learn.demos.word.caption', said)
	]);
});

test('a word without the one movement its page is about is refused', async () => {
	const world = await worded(['scissors']);
	assert.throws(() => world.demo('w'), new Error('learn: eded on l has no scissors'));
	const found = await worded(['sfb']);
	assert.equal(found.demo('w'), '[figure]');
	const several = await worded(['scissors', 'sfb']);
	assert.equal(several.demo('w'), '[figure]');
});

test('a layout on a board, with its resting keys', async () => {
	const world = await loadDemos({
		drawings: {
			plain: { default: { kind: 'layout', layout: 'l' } },
			boarded: {
				default: { kind: 'layout', layout: 'l', geometry: 'ansi', fingers: 'own' }
			}
		},
		caps: home
	});
	world.demo('plain');
	const usual = { layout: 'Name l', keys: 'a s d f j k l ;' };
	assert.deepEqual(world.drawn[0], { id: 'd', layout: 'l', geometry: undefined });
	assert.deepEqual(world.figures[0], [
		'svg d',
		t('learn.demos.layout.label', usual),
		t('learn.demos.layout.caption_usual', usual)
	]);
	world.demo('boarded');
	const said = {
		layout: t('learn.demos.boards.ansi', { layout: 'Name l' }),
		keys: usual.keys
	};
	assert.equal(world.drawn[1].geometry, 'ansi');
	assert.deepEqual(world.figures[1], [
		'svg d',
		t('learn.demos.layout.label', said),
		t('learn.demos.layout.caption_own', said)
	]);
});

test('the eight keys the fingers rest on are marked', async () => {
	const world = await loadDemos({
		drawings: { h: { default: { kind: 'home', layout: 'l' } } },
		caps: home
	});
	world.demo('h');
	const keys = pale();
	for (const code of HOME) keys[code] = tinted(40);
	assert.deepEqual(world.drawn[0], { id: 'd', layout: 'l', keys });
	const said = { layout: 'Name l', keys: 'a s d f j k l ;' };
	assert.deepEqual(world.figures[0], [
		'svg d',
		t('learn.demos.home.label', said),
		t('learn.demos.home.caption', said)
	]);
});

test('a layer shows the texts typed with its modifier held', async () => {
	const layouts = {
		l: {
			name: 'Lay',
			rows: { KeyA: ['a', 'A', '@'], KeyS: ['s', 'S', { dead: 'x' }] }
		}
	};
	const world = await loadDemos({
		drawings: { a: { default: { kind: 'layer', layout: 'l', layer: 'altgr' } } },
		layouts
	});
	world.demo('a');
	const [{ legend, keys }] = world.drawn;
	assert.deepEqual(keys, pale());
	assert.deepEqual(['KeyA', 'KeyS', 'KeyD'].map(legend), ['@', undefined, undefined]);
	const said = { layout: 'Lay', layer: 'learn.demos.layers.altgr' };
	assert.deepEqual(world.figures[0], [
		'svg d',
		t('learn.demos.layer.label', said),
		t('learn.demos.layer.caption', said)
	]);
});

test('after a dead key, each key shows what it then types', async () => {
	const layouts = {
		l: {
			name: 'Lay',
			rows: {
				KeyQ: [null],
				KeyA: ['a'],
				KeyS: ['E'],
				KeyD: [{ dead: 'other' }],
				KeyF: [{ dead: 'circ' }],
				Space: [' ']
			},
			dead: { circ: { a: 'â', E: 'Ê', ' ': '^', ab: 'x', 1: '¹', o: 'ô' } }
		}
	};
	const world = await loadDemos({
		drawings: { k: { default: { kind: 'dead', layout: 'l', dead: 'circ' } } },
		caps: { l: { KeyF: '^' } },
		layouts
	});
	world.demo('k');
	const [{ keys, legend }] = world.drawn;
	assert.deepEqual(keys, { ...pale(), KeyF: tinted(40) });
	assert.deepEqual(['KeyA', 'KeyS', 'KeyF', 'Space', 'KeyJ'].map(legend), [
		'â',
		'Ê',
		'^',
		undefined,
		undefined
	]);
	const said = { layout: 'Lay', key: '^', letters: 'â, ô' };
	assert.deepEqual(world.figures[0], [
		'svg d',
		t('learn.demos.dead.label', said),
		t('learn.demos.dead.caption', said)
	]);
});
