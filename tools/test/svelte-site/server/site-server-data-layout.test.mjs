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

const state = (id, deadKey = null) => ({ id, state: { id, deadKey } });
const LAYERS = [
	state('all_at_once'),
	state('base'),
	state('dead_2', 's2_Grave'),
	state('command'),
	state('shift_alt_gr'),
	state('dead_1', 's1_circumflex')
];

test('the layers: the keys, the modifiers, the dead keys in their order, then all', async () => {
	const model = layout();
	const { module, seen } = await loadData({ layers: LAYERS, model });
	const layers = module.boardLayers();
	assert.deepEqual(
		layers.map(({ id, dead }) => [id, dead]),
		[
			['base', null],
			['shift-alt-gr', null],
			['dead-circumflex', 'circumflex'],
			['dead-grave', 'grave'],
			['all-at-once', null]
		]
	);
	assert.equal(layers[0].state, LAYERS[1].state);
	const [chosenModel, labels, options, word] = seen.at(-1).args;
	assert.deepEqual([chosenModel, labels, options, word('^')], [model, 'labels', {}, '^']);
});

test('only a state the file numbers names a dead key', async () => {
	const named = async (deadKey) => {
		const { module } = await loadData({ layers: [state('all'), state('dead', deadKey)] });
		return module.boardLayers()[0].id;
	};
	assert.equal(await named('s12_Tilde'), 'dead-tilde');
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
	assert.equal(module.layerBoard('dead-grave'), 'board svg');
	assert.deepEqual(drawn().options, { options: 'dead_2' });
	assert.equal(drawn().id, 'board-dead-grave');
	module.layerBoard('base', 'chosen');
	assert.equal(drawn().id, 'chosen');
	assert.equal(module.layerBoard('command'), undefined);
	const keys = { KeyA: {} };
	module.markedBoard('m', keys);
	assert.deepEqual(drawn().options, { options: 'base', keys });
	assert.equal(drawn().id, 'board-m');
	module.markedBoard('m', keys, 'shift-alt-gr');
	assert.deepEqual(drawn().options, { options: 'shift_alt_gr', keys });
});
