// tools/test/editor-package/composer-library.cjs

/**
 * ==============================================================================
 * MODULE: Layout Composer Library Shape Tests
 * DESCRIPTION:
 * Holds libraryLayout of composer_model.js: a source (cells, actions,
 * compositions, terminators)
 * turned into what the layout library, the file readers and the phones read.
 *
 * WHAT IS CHECKED:
 * 1. Rows of the kept codes, and command letters that differ from the base.
 * 2. Dead cells named by the state they enter; a dead action without one.
 * 3. Dead-key tables: outputs, next states, terminators, sorted states.
 * 4. Dead keys pressed in a dead state (« dead:<state> » rules).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Composer, refuses } = require('../lib/editor-mutation-composer.cjs');

// ===========================
// ======= 1/ Helpers ========
// ===========================

const text = (value) => ({ text: value });
const dead = (action) => ({ dead: { action } });

/** A source with these parts, the others empty. */
const source = ({ cells = {}, actions = {}, compositions = {}, terminators = {} }) => ({
	id: 'src',
	name: 'Source',
	cells,
	actions,
	compositions,
	terminators
});

const convert = (parts, codes) =>
	Composer.libraryLayout(source(parts), codes || Object.keys(parts.cells || {}));

// ==============================
// ======= 2/ Rows ==============
// ==============================

// Each kept code with a cell gives a row of the four levels.
{
	const layout = convert(
		{
			cells: {
				KeyA: { base: text('a'), shift: text('A'), altgr: text('æ'), shift_altgr: text('Æ') },
				KeyB: { base: text('b') },
				KeyC: {},
				KeyD: { base: text('d') }
			}
		},
		['KeyA', 'KeyB', 'KeyC', 'KeyE']
	);
	assert.equal(layout.id, 'src');
	assert.equal(layout.name, 'Source');
	assert.deepStrictEqual(layout.rows, {
		KeyA: ['a', 'A', 'æ', 'Æ'],
		KeyB: ['b', null, null, null]
	});
}

// A command letter is kept only where it differs from the base.
{
	const layout = convert({
		cells: {
			KeyA: { base: text('a'), command: text('q') },
			KeyB: { base: text('b'), command: text('b') },
			KeyC: { base: text('c'), command: {} },
			KeyD: { base: text('d') },
			KeyE: { command: text('e') }
		}
	});
	assert.deepStrictEqual(layout.command, { KeyA: 'q', KeyE: 'e' });
	// A command letter alone gives no row.
	assert.equal(Object.hasOwn(layout.rows, 'KeyE'), false);
}

// ===================================
// ======= 3/ Dead keys ==============
// ===================================

// A dead cell names the state its action enters from none.
{
	const layout = convert({
		cells: { KeyA: { base: dead('d1') } },
		actions: { d1: { none: { next: 's1' } } }
	});
	assert.deepStrictEqual(layout.rows.KeyA, [{ dead: 's1' }, null, null, null]);
}

// A dead action without a state is refused.
{
	for (const actions of [{}, { d1: {} }, { d1: { none: {} } }, { d1: { none: { next: '' } } }])
		refuses(
			() => convert({ cells: { KeyA: { base: dead('d1') } }, actions }),
			'dead_without_state',
			'dead_without_state: src d1'
		);
}

// The dead tables give outputs, next states and terminators, states sorted.
{
	const layout = convert({
		cells: {},
		compositions: {
			zz: { a: { output: 'ä' } },
			aa: { a: { output: 'â' }, b: { next: 'zz' }, c: {} },
			mm: {}
		},
		terminators: { aa: '^', zz: '' }
	});
	assert.deepStrictEqual(Object.keys(layout.dead), ['aa', 'mm', 'zz']);
	assert.deepStrictEqual(layout.dead, {
		aa: { a: 'â', b: { dead: 'zz' }, ' ': '^' },
		mm: {},
		zz: { a: 'ä' }
	});
}

// What the layout gives to the space wins over the terminator, and a dead key
// that composes nothing keeps its terminator; no other state gets one.
{
	const layout = convert({
		cells: {},
		compositions: { pound: { ' ': { output: '£' } }, ring: { ' ': { next: 'pound' } } },
		terminators: { pound: '¤', ring: '°', single: '.', none: '!' }
	});
	assert.deepStrictEqual(layout.dead, {
		pound: { ' ': '£' },
		ring: { ' ': { dead: 'pound' } },
		single: { ' ': '.' }
	});
}

// ==============================================
// ======= 4/ Dead keys in a dead state =========
// ==============================================

// A dead key pressed in a dead state gives that state a dead: rule.
{
	const layout = convert({
		cells: {
			KeyA: { base: text('a') },
			KeyB: {
				base: dead('one'),
				shift: text('B'),
				altgr: dead('two')
			}
		},
		actions: {
			one: {
				none: { next: 's1' },
				s1: { output: '¨' },
				s2: { next: 's3' },
				s4: {}
			},
			two: { none: { next: 's2' }, s5: { output: '~' } }
		},
		compositions: { s1: { e: { output: 'ë' } } }
	});
	assert.deepStrictEqual(layout.dead, {
		s1: { e: 'ë', 'dead:s1': '¨' },
		s2: { 'dead:s1': { dead: 's3' } },
		s5: { 'dead:s2': '~' }
	});
}

// Codes without cells are skipped for the chained rules too.
{
	const layout = convert(
		{ cells: { KeyA: { base: dead('d') } }, actions: { d: { none: { next: 's' } } } },
		['KeyZ', 'KeyA']
	);
	assert.deepStrictEqual(layout.dead, {});
}
