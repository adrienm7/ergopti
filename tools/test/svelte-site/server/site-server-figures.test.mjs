// tools/test/svelte-site/server/site-server-figures.test.mjs

/**
 * ==============================================================================
 * MODULE: Learn Figures Behaviour
 * DESCRIPTION:
 * Runs the figures of amounts of lib/server/learn-figures.server.js: keys by
 * use, moved letters, same-finger pairs and where letters rest.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';
import { keyboards, words } from '../support/site-figures-world.mjs';

const CODES = ['K1', 'K2', 'K3', 'K4', 'K5', 'K6', 'K7', 'K8', 'K9', 'K10', 'Space'];
const t = words.t;

const load = async ({ caps = {}, values = {} } = {}) => {
	const world = keyboards({ caps, engine: {} });
	const module = await loadServerModule('learn-figures.server.js', {
		'@ergopti/keyviz': { LAYOUT_CODES: CODES },
		'./data.server.js': {
			dataValue: (key) => values[key],
			requiredValue: (key) => {
				if (values[key] === undefined) throw new Error(`no ${key}`);
				return values[key];
			}
		},
		'./driver-files.server.js': { readLocale: () => ({}) },
		'./learn-keyboards.server.js': world.module
	});
	return { ...world, draw: (line, id = 'f') => module.learnFigure(line, id, words) };
};

test('a line names its figure, which must exist', async () => {
	const { draw } = await load();
	for (const name of ['nope', 'toString'])
		assert.throws(() => draw(`::figure{name="${name}"}`), new Error(`learn: no figure ${name}`));
});

test('the keys by use: tinted up to the busiest letter, the first ten listed', async () => {
	const values = { 'key_use.l.c.top': 77, 'key_use.l.c.Space': 30, 'key_use.l.c.Shift': 25 };
	const uses = { K2: 20, K1: 10, K3: 9, K4: 8, K5: 7, K6: 6, K7: 5, K8: 4 };
	for (const [code, share] of Object.entries(uses)) values[`key_use.l.c.${code}`] = share;
	const caps = { l: Object.fromEntries(CODES.map((code) => [code, `cap ${code}`])) };
	const world = await load({ caps, values });
	assert.equal(world.draw('::figure{name="key-use" layout="l" corpus="c"}'), '[figure][table]');
	const [drawing] = world.drawn;
	assert.equal(drawing.id, 'f');
	assert.equal(drawing.layout, 'l');
	assert.deepEqual(Object.keys(drawing.keys), [
		'Space',
		'K2',
		'K1',
		'K3',
		'K4',
		'K5',
		'K6',
		'K7',
		'K8',
		'K9',
		'K10'
	]);
	assert.deepEqual(drawing.keys.Space, { style: 'tint40' });
	assert.deepEqual(drawing.keys.K2, { style: 'tint32' });
	assert.deepEqual(drawing.keys.K1, { style: 'tint16' });
	assert.deepEqual(drawing.keys.K8, { style: 'tint6' });
	assert.deepEqual(drawing.keys.K9, { style: 'tint0' });
	const percent = (share) =>
		`${share / 100}{"style":"percent","minimumFractionDigits":1,"maximumFractionDigits":1}`;
	const named = { layout: 'learn.figures.layouts.l' };
	assert.deepEqual(world.figures, [
		[
			'svg f',
			t('learn.figures.key_use.label', named),
			t('learn.figures.key_use.caption', {
				...named,
				text: 'learn.figures.corpora.c',
				count: 10,
				share: percent(77)
			})
		]
	]);
	const [caption, heads, rows] = world.tables[0];
	assert.equal(caption, t('learn.figures.key_use.table', named));
	assert.deepEqual(heads, ['learn.figures.key', 'learn.figures.presses']);
	assert.deepEqual(rows, [
		['learn.figures.space', percent(30)],
		['learn.figures.shift', percent(25)],
		['cap K2', percent(20)],
		['cap K1', percent(10)],
		['cap K3', percent(9)],
		['cap K4', percent(8)],
		['cap K5', percent(7)],
		['cap K6', percent(6)],
		['cap K7', percent(5)],
		['cap K8', percent(4)]
	]);
});

test('the changed letters carry their new one', async () => {
	const printed = { K1: 'A', K2: 'C', K3: '1', K5: 'D', K6: 'AB', K7: 'xA', K8: 'Ax', K9: 'É' };
	const active = { K1: 'B', K2: 'C', K3: '2', K4: 'Z', K6: 'q', K7: 'q', K8: 'q', K9: 'E' };
	const world = await load({ caps: { p: printed, a: active } });
	assert.equal(world.draw('::figure{name="changes" printed="p" active="a"}'), '[figure]');
	const [{ keys, layout }] = world.drawn;
	assert.equal(layout, 'p');
	const moved = { K1: { style: 'tint40', badge: 'B' }, K9: { style: 'tint40', badge: 'E' } };
	assert.deepEqual(
		keys,
		Object.fromEntries(CODES.map((code) => [code, moved[code] ?? { style: 'tint0' }]))
	);
	const named = {
		printed: 'learn.figures.layouts.p',
		active: 'learn.figures.layouts.a',
		keys: 'A > B | É > E'
	};
	assert.deepEqual(world.figures[0], [
		'svg f',
		t('learn.figures.changes.label', named),
		t('learn.figures.changes.caption', named)
	]);
	const same = await load({ caps: { p: printed, a: printed } });
	assert.throws(
		() => same.draw('::figure{name="changes" printed="p" active="a"}'),
		new Error('learn: p and a type the same letters')
	);
});

test('the same-finger pairs are marked and listed, to the last one counted', async () => {
	const values = {
		'same_finger.l.c.pair_1': 'ed',
		'same_finger.l.c.share_1': 2,
		'same_finger.l.c.pair_2': 'de',
		'same_finger.l.c.share_2': 1,
		'same_finger.l.c.pair_4': 'zz'
	};
	const world = await load({ caps: { l: { K1: 'E', K2: 'D', K3: 'z' } }, values });
	const line = '::figure{name="same-finger" layout="l" corpus="c"}';
	assert.equal(world.draw(line), '[figure][table]');
	const { keys } = world.drawn[0];
	assert.deepEqual(
		[keys.K1, keys.K2, keys.K3, keys.K4],
		[{ style: 'tint40' }, { style: 'tint40' }, { style: 'tint0' }, { style: 'tint0' }]
	);
	const named = { layout: 'learn.figures.layouts.l', pairs: 'ED, DE' };
	assert.deepEqual(world.figures[0], [
		'svg f',
		t('learn.figures.same_finger.label', named),
		t('learn.figures.same_finger.caption', named)
	]);
	const share = (value) => `${value / 100}{"style":"percent","minimumFractionDigits":2}`;
	assert.deepEqual(world.tables[0], [
		t('learn.figures.same_finger.table', named),
		['learn.figures.pair', 'learn.figures.pair_share'],
		[
			['ED', share(2)],
			['DE', share(1)]
		]
	]);
	const none = await load();
	assert.throws(() => none.draw(line), new Error('learn: no same-finger pair of l on c'));
});

test('the letters most often under a resting finger, the first fourteen', async () => {
	const letters = [...'abcdefghijklmnopqrstuvwxyz'];
	const values = { 'letters.fr.count': 3 };
	letters.forEach((letter, i) => (values[`letters.fr.${letter}.resting`] = i + 1));
	const world = await load({ values });
	assert.equal(world.draw('::figure{name="letters" layouts="fr"}'), '[table]');
	const [caption, heads, rows] = world.tables[0];
	assert.equal(
		caption,
		t('learn.figures.letters.table', {
			layouts: t('learn.figures.letters.sets.fr', { count: '3' })
		})
	);
	assert.deepEqual(heads, ['learn.figures.letters.letter', 'learn.figures.letters.resting']);
	assert.equal(rows.length, 14);
	assert.deepEqual(rows[0], ['Z', { text: '0.26{"style":"percent"}', bars: true }]);
	assert.equal(rows.at(-1)[0], 'M');
});
