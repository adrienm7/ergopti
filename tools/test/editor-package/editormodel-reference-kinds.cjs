// tools/test/editor-package/editormodel-reference-kinds.cjs

/**
 * ==============================================================================
 * MODULE: Layout Editor Reference Kinds Tests
 * DESCRIPTION:
 * Checks that every place of the source format that can name a dead key or a
 * modifier is a reference, so a removal is refused with the use to change.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { IO, M, letter, layer, source, refused } = require('../lib/editor-mutation-editormodel.cjs');
const { createSuite } = require('../lib/editor-mutation-workspace-suite.cjs');

const { test, run } = createSuite('layout editor reference kinds tests');

const dead = (id, rules = []) => ({ id, terminator: '', rules });
const hold = (tap) => ({ key: 'Space', tap, hold_modifier: 'shift', threshold_ms: 200 });
const NAV = [{ id: 'nav', mode: 'held', keys: ['KeyN'] }];
const nls = (modifiers) => ({ key: 'KeyA', modifiers, function: 'kana_lock' });

/** The one use of an id is found and its removal refused there. */
function usedAt(doc, kind, id, path) {
	assert.deepEqual(IO.check(doc), { ok: true });
	assert.deepEqual(M.references(doc, kind, id), [path]);
	const remove = kind === 'modifier' ? M.removeModifier : M.removeDeadKey;
	refused(() => remove(doc, id), `${kind}_in_use`, path);
}

test('a dead key is used by a tap and by a rule on a dead key (references-dead-key)', () => {
	usedAt(
		source({ dead_keys: [dead('circ')], tap_holds: [hold({ dead_key: 'circ' })] }),
		'dead_key',
		'circ',
		'tap_holds[0]'
	);
	const rules = [{ input_dead_key: 'circ', text: '^' }];
	usedAt(
		source({ dead_keys: [dead('circ'), dead('b', rules)] }),
		'dead_key',
		'circ',
		'dead_keys[1]'
	);
	// Its own rule on itself goes with it.
	const alone = source({ dead_keys: [dead('circ', rules)] });
	assert.deepEqual(M.removeDeadKey(alone, 'circ'), source());
});

test('a modifier is used by a tap, an NLS chord and an alternative (references-modifier)', () => {
	usedAt(
		source({ modifiers: NAV, tap_holds: [hold({ key: 'KeyB', modifiers: ['nav'] })] }),
		'modifier',
		'nav',
		'tap_holds[0]'
	);
	usedAt(
		source({ modifiers: NAV, windows: { nls: [nls([]), nls(['shift', 'nav'])] } }),
		'modifier',
		'nav',
		'windows.nls[1]'
	);
	for (const field of ['required', 'optional']) {
		const alternatives = [
			{ required: ['alt'], optional: [] },
			{ required: ['meta'], optional: [], [field]: ['nav'] }
		];
		usedAt(
			source({
				modifiers: NAV,
				layers: [layer('base', []), layer('up', ['shift'], {}, { alternatives })]
			}),
			'modifier',
			'nav',
			'layers[1]'
		);
	}
});

test('a use of another kind of the same name is no reference', () => {
	const doc = source({
		modifiers: NAV,
		dead_keys: [dead('nav')],
		tap_holds: [hold(letter('nav'))],
		windows: { flags: ['nav'] }
	});
	assert.deepEqual(M.references(doc, 'modifier', 'nav'), []);
	assert.deepEqual(M.references(doc, 'dead_key', 'nav'), []);
	assert.deepEqual(M.references(doc, 'layer', 'nav'), []);
});

run();
