// tools/test/svelte-site/server/site-server-data.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Data Behaviour
 * DESCRIPTION:
 * Runs lib/server/data.server.js over small data and a small layout, and holds
 * every answer and every refusal to its exact value.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { mkdtempSync, rmSync, writeFileSync } from 'node:fs';
import { tmpdir } from 'node:os';
import { join } from 'node:path';
import { test } from 'node:test';
import { loadServerModule } from '../support/mutation-site-server-loader.mjs';
import { up } from '../support/site-specifiers.mjs';

const folder = mkdtempSync(join(tmpdir(), 'site-data-'));
process.on('exit', () => rmSync(folder, { recursive: true, force: true }));
for (const id of ['azerty', 'holes', 'dead'])
	writeFileSync(join(folder, `${id}.keylayout`), `text of ${id}`);

const HOME = ['KeyA', 'KeyS', 'KeyD', 'KeyF', 'KeyJ', 'KeyK', 'KeyL', 'Semicolon'];
const typed = (text) => ({ kind: 'text', text });

const content = {
	layouts: [
		{ id: 'other', version: '0.1' },
		{ id: 'ergopti', version: '2.3' }
	]
};
const dataKeys = {
	keys: {
		'a.number': { value: 12 },
		'a.zero': { value: 0 },
		'a.share': { value: 4, unit: '%' },
		'a.length': { value: 4, unit: 'mm' },
		'analysis.weights.one': { value: 1 },
		'analysis.weights.two': { value: -2 },
		'analysis.weights.off': { value: 0 },
		'other.analysis.weights.x': { value: 5 }
	}
};

const result = (layout, mark, speed, load, extra = {}) => ({
	layout,
	mark,
	metrics: { speed, load, flat: 7 },
	finger_shares: Object.fromEntries(
		['lp', 'lr', 'lm', 'li', 'ri', 'rm', 'rr', 'rp'].map((finger, i) => [finger, mark + i])
	),
	...extra
});
const metrics = {
	layouts: [
		{ id: 'ergopti', name: 'Ours' },
		{ id: 'bepo', name: 'Bépo' },
		{ id: 'azerty', name: 'Azerty' },
		{ id: 'partial', name: 'Partial' }
	],
	metrics: [
		{ id: 'speed', name: 'Speed', unit: 'wpm', better: 'higher', digits: 0 },
		{ id: 'load', name: 'Load', unit: '%', better: 'lower', digits: 2 },
		{ id: 'flat', name: 'Flat', unit: 'x', better: 'none', digits: 3 }
	],
	corpora: [
		{
			id: 'fr',
			licence: 'CC',
			language: 'French',
			results: [
				result('azerty', 20, 50, 9),
				result('ergopti', 80, 70, 4),
				result('bepo', 40, 90, 6),
				result('partial', 99, 999, 1, { incomplete: true })
			]
		}
	]
};

const model = {
	keys: {
		...Object.fromEntries(
			HOME.map((code, i) => [code, { base: typed('asdfjkl;'[i]), shift: typed('ASDFJKL:'[i]) }])
		),
		KeyQ: { base: { kind: 'dead' } },
		KeyW: {}
	}
};
const references = {
	'text of azerty': { keys: Object.fromEntries(HOME.map((c, i) => [c, { base: typed(`${i}`) }])) },
	'text of holes': { keys: Object.fromEntries(HOME.map((c) => [c, {}])) },
	'text of dead': {
		keys: Object.fromEntries(HOME.map((c) => [c, { base: { kind: 'dead', text: '^' } }]))
	}
};

const calls = { parse: [], view: [], render: [], paths: [], choices: [] };
let svg = '';
let choices = [];
const LABELS = { merged: true };
const keyviz = {
	parseKeylayout: (text, options) => {
		assert.equal(typeof text, 'string');
		calls.parse.push([text, options]);
		return text === 'the layout' ? model : references[text];
	},
	getGeometry: (id) => ({ geometry: id }),
	buildViewModel: (...args) => {
		calls.view.push(args);
		return { view: calls.view.length };
	},
	renderSvg: (view, options) => {
		calls.render.push([view, options]);
		return svg;
	},
	mergeLabels: (...args) => (args.length === 0 ? LABELS : null),
	layerStateChoices: (...args) => {
		calls.choices.push(args);
		return choices;
	},
	layerStateOptions: (state) => ({ from: state })
};

let families = [];
const appText = (name, lang) => `${name}@${lang}`;
const repoPaths = {
	abs: (...args) => {
		calls.paths.push(args);
		return join(folder, args.at(-1));
	}
};

const data = await loadServerModule('data.server.js', {
	'@ergopti/keyviz': keyviz,
	'#layouts-registry/ergopti/ergopti.keylayout?raw': { default: 'the layout' },
	[`${up(2)}content/data/_generated/site_content.json`]: { default: content },
	[`${up(2)}content/data/_generated/data_keys.json`]: { default: dataKeys },
	[`${up(2)}content/data/_generated/layout_metrics.json`]: { default: metrics },
	'../keyboard/referenceLayouts.js': {
		REFERENCE_CONVENTION: 'ref-convention',
		referenceFile: (id) => `${id}.keylayout`
	},
	'../keyboard/siteGeometry.js': { SITE_GEOMETRY: 'site-geometry' },
	'./driver-files.server.js': { appText, repoPaths },
	'./hotstring-catalogue.server.js': { hotstringFamilies: () => families }
});

test('reads the layout once, with the ISO convention, and passes the content on', () => {
	assert.deepEqual(calls.parse, [['the layout', { convention: 'iso' }]]);
	assert.equal(data.layoutVersion, '2.3');
	assert.equal(data.content, content);
});

test('data keys', () => {
	assert.equal(data.dataValue('a.number'), 12);
	assert.equal(data.dataValue('a.zero'), 0);
	assert.equal(data.dataValue('a.none'), undefined);
	assert.equal(data.isPercentage('a.share'), true);
	assert.equal(data.isPercentage('a.length'), false);
	assert.equal(data.isPercentage('a.number'), false);
	assert.equal(data.isPercentage('a.none'), false);
	assert.equal(data.requiredValue('a.zero'), 0);
	assert.equal(data.requiredValue('a.number'), 12);
	assert.throws(() => data.requiredValue('a.none'), { message: 'site data: no data key a.none' });
});

test('ranking', () => {
	assert.deepEqual(data.ranking('fr', ['azerty', 'ergopti', 'bepo']), [
		{ id: 'ergopti', name: 'Ours', score: 80, ours: true, share: 100 },
		{ id: 'bepo', name: 'Bépo', score: 40, ours: false, share: 50 },
		{ id: 'azerty', name: 'Azerty', score: 20, ours: false, share: 25 }
	]);
	assert.throws(() => data.ranking('fr', ['qwerty']), {
		message: 'site data: qwerty is not measured on fr'
	});
	assert.throws(() => data.ranking('de', ['ergopti']), { message: 'site data: no entry de' });
});

test('betterOn and best', () => {
	const all = ['azerty', 'ergopti', 'bepo'];
	assert.deepEqual(data.betterOn('fr', 'speed', all), {
		other: 'Bépo',
		theirs: 90,
		ours: 70,
		metrics: 2
	});
	assert.deepEqual(all, ['azerty', 'ergopti', 'bepo']);
	assert.equal(data.betterOn('fr', 'load', all), null);
	assert.deepEqual(data.betterOn('fr', 'load', ['azerty', 'bepo']), {
		other: 'Bépo',
		theirs: 6,
		ours: 4,
		metrics: 2
	});
	assert.equal(data.betterOn('fr', 'speed', ['azerty', 'ergopti']), null);
	assert.deepEqual(data.best('fr', 'speed', all), {
		other: 'Bépo',
		ours: 70,
		theirs: 90,
		unit: 'wpm',
		digits: 0
	});
	assert.throws(() => data.best('fr', 'load', all), {
		message: 'site data: no layout beats ours on load any more'
	});
	assert.throws(() => data.betterOn('fr', 'nothing', all), {
		message: 'site data: no entry nothing'
	});
});

test('metricTable', () => {
	const cell = (value, best, digits) => ({ value, best, digits });
	assert.deepEqual(data.metricTable('fr', 'fr', ['speed', 'load', 'flat']), {
		id: 'fr',
		licence: 'CC',
		language: 'French',
		metrics: [
			{ id: 'speed', name: 'Speed@fr', unit: 'wpm' },
			{ id: 'load', name: 'Load@fr', unit: '%' },
			{ id: 'flat', name: 'Flat@fr', unit: 'x' }
		],
		rows: [
			{
				id: 'ergopti',
				name: 'Ours',
				ours: true,
				values: [cell(80, true, 1), cell(70, false, 0), cell(4, true, 2), cell(7, false, 3)]
			},
			{
				id: 'bepo',
				name: 'Bépo',
				ours: false,
				values: [cell(40, false, 1), cell(90, true, 0), cell(6, false, 2), cell(7, false, 3)]
			},
			{
				id: 'azerty',
				name: 'Azerty',
				ours: false,
				values: [cell(20, false, 1), cell(50, false, 0), cell(9, false, 2), cell(7, false, 3)]
			}
		]
	});
});

test('versus and fingerShares', () => {
	assert.deepEqual(data.versus('fr', 'load', 'azerty'), {
		ours: 4,
		theirs: 9,
		unit: '%',
		digits: 2
	});
	const finger = (name, first) => ({ finger: name, shares: [first, first - 60] });
	assert.deepEqual(data.fingerShares('fr', ['ergopti', 'azerty']), {
		most: 87,
		hands: [
			{
				hand: 'left',
				fingers: [
					finger('pinky', 80),
					finger('ring', 81),
					finger('middle', 82),
					finger('index', 83)
				]
			},
			{
				hand: 'right',
				fingers: [
					finger('pinky', 87),
					finger('ring', 86),
					finger('middle', 85),
					finger('index', 84)
				]
			}
		]
	});
});

test('hotstring', () => {
	families = [
		{ sections: [{ entries: [['ab', 'first']] }] },
		{ sections: [{ entries: [] }, { entries: [['c★', 'second']] }] }
	];
	assert.deepEqual(data.hotstring('c★'), { keys: ['c', '★'], output: 'second' });
	assert.deepEqual(data.hotstring('ab'), { keys: ['a', 'b'], output: 'first' });
	assert.throws(() => data.hotstring('zz'), { message: 'site data: no shipped hotstring zz' });
});

test('home rows', () => {
	assert.deepEqual(data.homeRow(), [...'asdfjkl;']);
	assert.deepEqual(data.referenceHomeRow('azerty'), [...'01234567']);
	assert.deepEqual(calls.paths.at(-1), ['layouts.reference', 'azerty.keylayout']);
	assert.deepEqual(calls.parse.at(-1), ['text of azerty', { convention: 'ref-convention' }]);
	for (const id of ['holes', 'dead'])
		assert.throws(() => data.referenceHomeRow(id), {
			message: `site data: ${id} types nothing on KeyA`
		});
});

test('keysTyping and keyTexts', () => {
	assert.deepEqual(data.keysTyping('shift', 'DA:'), ['D', 'A', ':']);
	assert.deepEqual(data.keysTyping('base', 'a;'), ['a', ';']);
	assert.throws(() => data.keysTyping('base', 'aZ'), {
		message: 'site data: the base layer does not type Z'
	});
	const texts = data.keyTexts();
	assert.deepEqual(texts.KeyA, { base: 'a', shift: 'A' });
	assert.deepEqual(texts.KeyQ, { base: undefined, shift: undefined });
	assert.deepEqual(texts.KeyW, { base: undefined, shift: undefined });
	assert.deepEqual(Object.keys(texts), Object.keys(model.keys));
});

test('board removes what a figure must not carry and paints the keys', () => {
	svg = [
		'<svg viewBox="0 0 1 1" role="img" aria-label="Keys" aria-labelledby="t" tabindex="0">',
		'<desc id="d">a long\ndescription</desc><rect class="keyviz-cap" data-code="KeyA"/>',
		'<desc>x</desc><rect class="keyviz-shadow" data-key-id="k1" data-other="kept"/>',
		'<rect class="keyviz-top" aria-x=""/><rect class="keyviz-dead-hatch" id="h"/>',
		'<svg x="1"/></svg>'
	].join('');
	const layers = { layer: 'base' };
	const drawn = data.board(layers);
	assert.equal(
		drawn,
		'<svg aria-hidden="true" focusable="false" viewBox="0 0 1 1">' +
			'<rect class="keyviz-cap" fill="white" stroke="black"/>' +
			'<rect class="keyviz-shadow" fill="none" data-other="kept"/>' +
			'<rect class="keyviz-top" fill="none"/><rect class="keyviz-dead-hatch" fill="none" id="h"/>' +
			'<svg x="1"/></svg>'
	);
	const [usedModel, geometry, usedLayers] = calls.view.at(-1);
	assert.equal(usedModel, model);
	assert.deepEqual(geometry, { geometry: 'site-geometry' });
	assert.equal(usedLayers, layers);
	assert.deepEqual(calls.render.at(-1), [
		{ view: calls.view.length },
		{ keyRole: 'img', id: 'board' }
	]);
	data.board(layers, 'mine');
	assert.deepEqual(calls.render.at(-1)[1], { keyRole: 'img', id: 'mine' });
});

const choice = (id, deadKey = null) => ({ id, state: { deadKey, of: id } });

test('boardLayers orders the key, the modifiers, the dead keys, then all', () => {
	choices = [
		choice('all'),
		choice('dead_two', 's12_Grave'),
		choice('base'),
		choice('command'),
		choice('dead_one', 's1_Circumflex'),
		choice('alt_gr_shift')
	];
	const layers = data.boardLayers();
	assert.deepEqual(
		layers.map(({ id, dead }) => [id, dead]),
		[
			['base', null],
			['alt-gr-shift', null],
			['dead-circumflex', 'circumflex'],
			['dead-grave', 'grave'],
			['all', null]
		]
	);
	assert.equal(layers[0].state, choices[2].state);
	const [usedModel, labels, overrides, terminator] = calls.choices.at(-1);
	assert.equal(usedModel, model);
	assert.equal(labels, LABELS);
	assert.deepEqual(overrides, {});
	assert.equal(terminator('^'), '^');
});

test('a dead key state of another shape stops the build', () => {
	for (const state of ['xs1_grave', 's1_grave-two', 's_grave']) {
		choices = [choice('all'), choice('dead', state)];
		assert.throws(() => data.boardLayers(), TypeError, state);
	}
});

test('layerBoard and markedBoard', () => {
	choices = [choice('all'), choice('base'), choice('shift')];
	svg = '<svg >drawn';
	assert.equal(data.layerBoard('shift'), '<svg aria-hidden="true" focusable="false" >drawn');
	assert.deepEqual(calls.view.at(-1)[2], { from: choices[2].state });
	assert.equal(calls.render.at(-1)[1].id, 'board-shift');
	const before = calls.render.length;
	assert.equal(data.layerBoard('none'), undefined);
	assert.equal(calls.render.length, before);
	const keys = { KeyA: { style: {} } };
	data.markedBoard('mine', keys);
	assert.deepEqual(calls.view.at(-1)[2], { from: choices[1].state, keys });
	assert.equal(calls.render.at(-1)[1].id, 'board-mine');
});
