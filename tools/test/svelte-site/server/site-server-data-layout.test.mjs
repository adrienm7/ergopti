// tools/test/svelte-site/server/site-server-data-layout.test.mjs

/**
 * ==============================================================================
 * MODULE: Site Data, The Layout's Own File
 * DESCRIPTION:
 * What lib/server/data.server.js reads of the layout and draws of it, and the
 * shipped hotstrings it answers.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { layout, loadData } from '../support/site-data-world.mjs';

const fail = (message) => new Error(`site data: ${message}`);

test('the layout is read once as an ISO one, with its version', async () => {
	const { module, seen } = await loadData();
	assert.deepEqual(seen, [{ kind: 'parsed', text: 'the layout', options: { convention: 'iso' } }]);
	assert.equal(module.layoutVersion, '9.1');
	assert.deepEqual(module.homeRow(), ['a', 's']);
});

test('the resting letters of a usual layout, each a character', async () => {
	const reference = {
		azerty: {
			KeyA: { base: { kind: 'text', text: 'q' } },
			KeyS: { base: { kind: 'text', text: 's' } }
		},
		dead: { KeyA: { base: { kind: 'dead' } } },
		empty: { KeyA: {} }
	};
	const { module } = await loadData({ reference });
	assert.deepEqual(module.referenceHomeRow('azerty'), ['q', 's']);
	for (const id of ['dead', 'empty'])
		assert.throws(() => module.referenceHomeRow(id), fail(`${id} types nothing on KeyA`));
});

test('characters as keys of one layer, which must type them all', async () => {
	const { module } = await loadData();
	assert.deepEqual(module.keysTyping('base', 'sa'), ['s', 'a']);
	assert.deepEqual(module.keysTyping('option', '$à'), ['$', 'à']);
	assert.throws(() => module.keysTyping('base', 'az'), fail('the base layer does not type z'));
	assert.throws(() => module.keysTyping('option', 's'), fail('the option layer does not type s'));
	assert.deepEqual(module.keyTexts(), {
		KeyA: { base: 'a', shift: 'A', option: 'à' },
		KeyS: { base: 's', shift: 'S', option: undefined },
		KeyD: { base: undefined, shift: 'D', option: '$' }
	});
	const bare = layout();
	bare.keys.KeyF = { base: { kind: 'text', text: 'f' } };
	const alone = await loadData({ model: bare });
	assert.deepEqual(alone.module.keyTexts().KeyF, {
		base: 'f',
		shift: undefined,
		option: undefined
	});
});

test('a shipped hotstring is the keys of its trigger and what it writes', async () => {
	const { module } = await loadData();
	assert.deepEqual(module.hotstring('c★'), { keys: ['c', '★'], output: 'second' });
	assert.deepEqual(module.hotstring('ab'), { keys: ['a', 'b'], output: 'first' });
	assert.throws(() => module.hotstring('zz'), fail('no shipped hotstring zz'));
});

const state = (layer, deadKey = null) => ({ state: { layer, deadKey } });
const LAYERS = [
	state('all'),
	state('base'),
	state('all', 's2_Grave'),
	state('command'),
	state('shift_option'),
	state('all', 's1_circumflex')
];

test('the layers: the keys, the modifiers, the dead keys in their order, then all', async () => {
	const model = layout();
	const { module, seen } = await loadData({ layers: LAYERS, model });
	const layers = module.boardLayers();
	assert.deepEqual(
		layers.map(({ id, dead }) => [id, dead]),
		[
			['base', null],
			['command', null],
			['shift_option', null],
			['dead circumflex all', 'circumflex'],
			['dead grave all', 'grave'],
			['all', null]
		]
	);
	assert.equal(layers[0].state, LAYERS[1].state);
	const [chosenModel, labels, options, word] = seen.at(-1).args;
	assert.deepEqual([chosenModel, labels, options, word('^')], [model, 'labels', {}, '^']);
});

test('only a state the file numbers names a dead key', async () => {
	const named = async (deadKey) => {
		const { module } = await loadData({ layers: [state('all'), state('all', deadKey)] });
		return module.boardLayers()[0].dead;
	};
	assert.equal(await named('s12_Tilde'), 'tilde');
	for (const deadKey of ['xs1_tilde', 's1_tilde-x', 'tilde'])
		await assert.rejects(named(deadKey), TypeError, deadKey);
});

test('each drawing of the layout has a name of its own', async () => {
	const model = layout();
	const { module, seen } = await loadData({ layers: LAYERS, model });
	const drawn = () => seen.filter(({ kind }) => kind === 'board').at(-1);
	assert.equal(module.board({ x: 1 }), 'board svg');
	assert.deepEqual(drawn(), { kind: 'board', drawn: model, options: { x: 1 }, id: 'board' });
	module.board({ x: 2 }, 'mine');
	assert.equal(drawn().id, 'mine');
	const keys = { KeyA: {} };
	module.markedBoard('m', keys);
	assert.deepEqual(drawn().options, { options: 'base', keys });
	assert.equal(drawn().id, 'board-m');
	module.markedBoard('m', keys, 'shift_option');
	assert.deepEqual(drawn().options, { options: 'shift_option', keys });
});

test('the drawings are the layers of the list and the states their keys lead to, once each', async () => {
	const model = { ...layout(), deadKeys: { s1_circumflex: {}, s2_Grave: {} } };
	const after = { layer: 'base', deadKey: 's2_Grave' };
	const reached = [{ layer: 'base', deadKey: null }, after];
	const { module, seen } = await loadData({ layers: LAYERS, model, reached });
	assert.deepEqual(module.drawnLayers(), [
		...module.boardLayers().map(({ id }) => id),
		'dead grave base'
	]);
	assert.equal(seen.filter(({ kind }) => kind === 'reached').length, 1, 'read once');
	const drawn = () => seen.filter(({ kind }) => kind === 'state').at(-1);
	assert.equal(module.layerBoard('dead grave base'), 'state svg');
	assert.deepEqual([drawn().state, drawn().id], [after, 'board-dead grave base']);
	assert.equal(drawn().drawn.model, model);
	assert.equal(drawn().drawn.deadName('s2_Grave'), 'grave');
	module.layerBoard('base', 'chosen');
	assert.equal(drawn().id, 'chosen');
	assert.equal(module.layerBoard('no such layer'), undefined);
	assert.deepEqual(module.deadKeyNames(), { s1_circumflex: 'circumflex', s2_Grave: 'grave' });
	assert.equal(module.layoutModel(), model);
});
