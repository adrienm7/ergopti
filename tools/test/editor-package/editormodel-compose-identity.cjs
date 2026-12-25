// tools/test/editor-package/editormodel-compose-identity.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Simulated Composition Tests
 * DESCRIPTION:
 * Checks that the simulated typing answers the dead keys as the source format
 * says and as the emulation engines do: a text by its compose identity, a dead
 * key by the rules on a dead key.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { IO, M, letter, layer, source } = require('../lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor simulated composition tests');

const DOC = source({
	dead_keys: [
		{
			id: 'circ',
			terminator: '^',
			rules: [
				{ input: 'a', text: 'â' },
				{ input: 'j', text: 'ĵ' },
				{ input_dead_key: 'circ', text: '^^' },
				{ input_dead_key: 'grave', next: 'tilde' },
				{ input_dead_key: 'tilde', text: '+', next: 'grave' }
			]
		},
		{ id: 'grave', terminator: '`', rules: [{ input: 'a', text: 'à' }] },
		{ id: 'tilde', terminator: '~', rules: [{ input: 'a', text: 'ã' }] }
	],
	layers: [
		layer('base', [], {
			KeyA: letter('a'),
			KeyC: { dead_key: 'circ' },
			KeyG: { dead_key: 'grave' },
			KeyT: { dead_key: 'tilde' },
			KeyJ: { text: '★', compose_as: 'j' },
			KeyK: { text: 'a', compose_as: 'k' },
			KeyO: { text: 'a', compose: false },
			KeyP: { text: 'a', compose: true }
		})
	]
});

const type = (keys) => {
	const presses = [...keys].map((key) => ({ code: `Key${key}`, held: [] }));
	return M.simulate(DOC, presses, null);
};
const is = (keys, text, pending = null) => assert.deepEqual(type(keys), { text, pending }, keys);

test('a text answers a dead key by its compose identity (simulate-compose-identity)', () => {
	assert.deepEqual(IO.check(DOC), { ok: true });
	is('CJ', 'ĵ');
	is('J', '★');
	is('CK', '^a', null);
	is('CO', '^a', null);
	is('CP', 'â');
	is('GJ', '`★');
});

test('a dead key answers the rules on a dead key (simulate-input-dead-key)', () => {
	is('CC', '^^');
	is('CG', '', 'tilde');
	is('CGA', 'ã');
	is('CT', '+', 'grave');
	is('CTA', '+à');
	is('GC', '`', 'circ');
	is('GCA', '`â');
});

test('the simulation types what the emulation engine types', () => {
	// The same keys on an emulated layer, performed by the shared engine.
	const emulated = structuredClone(DOC);
	emulated.modifiers = [{ id: 'nav', mode: 'locked', keys: ['Insert'] }];
	emulated.layers.push({ ...emulated.layers[0], id: 'nav', required: ['nav'] });
	for (const keys of ['CJA', 'CKA', 'COA', 'CPA', 'CCA', 'CGA', 'CTA', 'GCA', 'GJA', 'TTA']) {
		const typist = M.previewTypist(emulated, 'linux');
		typist.down('Insert', [], 0);
		const out = [...keys].flatMap((key, at) => {
			const code = `Key${key}`;
			return [...typist.down(code, [], at + 1), ...typist.up(code, at + 1)];
		});
		assert.equal(type(keys).text, out.map((entry) => entry.text).join(''), keys);
	}
});

run();
