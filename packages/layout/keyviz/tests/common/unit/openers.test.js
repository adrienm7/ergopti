// packages/layout/keyviz/tests/common/unit/openers.test.js

/**
 * ==============================================================================
 * MODULE: Dead Key Openers Tests
 * DESCRIPTION:
 * A dead key shown is closed by the keys that start it. A key that starts it on
 * a layer not shown was marked as well, its own letter in place of what the dead
 * key gives there.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { test } from 'node:test';
import { buildViewModel } from '../../../src/common/index.js';
import { A, AB, B, dead, layout, legends, shown, text } from './mutation_view_model_helpers.js';

test('only the keys that start the dead key on a layer shown open it', () => {
	const model = layout(
		{
			[A]: { base: text('a'), option: dead('grave', '`') },
			[B]: { base: dead('grave', '`') }
		},
		{ deadKeys: { grave: { terminator: '`', keys: { [A]: { base: text('à') } } } } }
	);
	const view = buildViewModel(model, AB, { deadKey: 'grave', single: 'base' });
	assert.deepEqual(
		legends(shown(view, A)),
		[['single', 'à']],
		'it types here, and starts it there'
	);
	assert.ok(!shown(view, A).classes.includes('keyviz-dead-open'));
	assert.ok(shown(view, B).classes.includes('keyviz-dead-open'));
	const every = buildViewModel(model, AB, { deadKey: 'grave' });
	assert.ok(shown(every, A).classes.includes('keyviz-dead-open'));
});

test('a dead key no layer shown starts is closed by the keys that start it elsewhere', () => {
	const model = layout(
		{
			[A]: { base: text('a'), shift: text('A') },
			[B]: { base: text('b'), option: dead('grave', '`') }
		},
		{
			deadKeys: {
				grave: { terminator: '`', keys: { [A]: { shift: text('À') }, [B]: { shift: text('B̀') } } }
			}
		}
	);
	const opener = shown(buildViewModel(model, AB, { deadKey: 'grave', single: 'shift' }), B);
	assert.deepEqual(
		legends(opener),
		[['single', '`']],
		'the dead key alone, not what B gives after it'
	);
	assert.equal(opener.deadState, 'grave');
	assert.ok(opener.classes.includes('keyviz-dead-open'));
});
