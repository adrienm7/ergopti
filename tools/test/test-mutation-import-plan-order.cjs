// tools/test/test-mutation-import-plan-order.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Order Check
 * DESCRIPTION:
 * The order an import leaves the user's hotstrings in, the category and the
 * earlier row it keeps to, what undo leaves beside a category it takes away,
 * and the triggers that are no common word for having punctuation.
 *
 * FEATURES & RATIONALE:
 * 1. Each page sorts with its own engine. The default order is checked with
 *    the engine of Node and with one that reads « greater than zero », as a
 *    WebView may.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Import, plain, same, page, item, planOf } = require('./support/mutation-import-plan.cjs');

const { RESOLUTION } = Import;

/** A stable insertion sort that moves an element only past a greater one. */
const GREATER_THAN_SORT = `
	Array.prototype.sort = function (compare) {
		for (let index = 1; index < this.length; index++) {
			const value = this[index];
			let at = index;
			for (; at > 0 && compare(this[at - 1], value) > 0; at--) this[at] = this[at - 1];
			this[at] = value;
		}
		return this;
	};
`;

/** The [trigger, output] pairs of a section. */
const pairs = (section) => section.entries.map((entry) => [entry.trigger, entry.output]);

// ====================================
// ======= 1/ Order ===================
// ====================================

{
	// A trigger the user filed twice keeps the order of the file.
	const model = {
		sections: [
			{
				name: 'personal',
				description: 'Personal',
				entries: [
					{ trigger: 'm', output: 'first' },
					{ trigger: 'b', output: 'b' },
					{ trigger: 'm', output: 'second' }
				]
			}
		]
	};
	const expected = [
		['a', 'a'],
		['b', 'b'],
		['m', 'first'],
		['m', 'second'],
		['z', 'z']
	];
	const items = ['z', 'a'].map((name) => item(name, name, { category: ['Personal'] }));
	same(pairs(Import.apply(planOf(model, ...items), model).data.sections[0]), expected);

	const other = page();
	other.run(GREATER_THAN_SORT);
	const library = other.run('HOTSTRING_IMPORT');
	const applied = library.apply(planOf(model, ...items), other.run(`(${JSON.stringify(model)})`));
	same(pairs(applied.data.sections[0]), expected, 'the same order with another engine');
}

// ====================================
// ======= 2/ Rows of one import ======
// ====================================

{
	// A row that replaces one this import added goes to its own category.
	const planned = planOf(
		{ sections: [] },
		item('d', 'one', { category: ['First'] }),
		item('d', 'two', { category: ['Second'] })
	);
	planned.groups[0].rows[1].resolution = RESOLUTION.REPLACE;
	const { data } = Import.apply(planned, { sections: [] });
	same(
		data.sections.map((section) => [section.description, pairs(section)]),
		[
			['First', []],
			['Second', [['d', 'two']]]
		]
	);
}
{
	// Every later row of a trigger is compared with the first one.
	const rows = planOf({}, item('f', 'x'), item('f', 'y'), item('f', 'x')).groups[0].rows;
	same(
		plain(rows.map((row) => row.status)),
		['new', 'conflict', 'duplicate'],
		'the third row is a copy of the first'
	);
}
{
	// An item without a priority is written without the field, not with an empty one.
	const { data } = Import.apply(planOf({}, item('p', 'x')), {});
	assert.ok(!Object.keys(data.sections[0].entries[0]).includes('priority'));
}
{
	// Undo takes the created category away and leaves the one the user added after it.
	const applied = Import.apply(planOf({ sections: [] }, item('a', 'A')), { sections: [] });
	applied.data.sections.push({ name: 'later', entries: [] });
	const back = Import.revert(applied.data, applied.changes);
	same(
		back.data.sections.map((section) => section.name),
		['later']
	);
}

// ====================================
// ======= 3/ Common words ============
// ====================================

{
	// A trigger with punctuation is no word of the list, nor the start of one.
	const parts = page().run('HOTSTRING_IMPORT_PARTS');
	const settings = { prefix_min_letters: 2, short_instant_trigger_letters: 3, magic_key: '★' };
	const risks = (words, trigger) =>
		plain(
			parts.adviseTriggers(
				planOf({}, item(trigger, 'x', { flags: { auto_expand: true } })),
				new Set(words),
				settings
			)
		).map((found) => found.code);
	same(risks(['zor-glub'], 'zor-glub'), []);
	same(risks(['zor-glub'], 'zor-'), []);
	same(risks(['mutated'], 'mutated'), ['common_word'], 'every letter trigger is compared');
}

console.log('hotstring import order: OK');
