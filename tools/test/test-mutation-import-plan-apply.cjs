// tools/test/test-mutation-import-plan-apply.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Plan and Apply Check
 * DESCRIPTION:
 * What an import does to the user's hotstrings: which rows are new, duplicate
 * or in conflict, where each is filed, what each resolution writes and what
 * the undo takes back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { Import, plain, same, item, planOf } = require('./support/mutation-import-plan.cjs');

const { RESOLUTION } = Import;

/** The sections as [name, [trigger, output]...] rows. */
const rows = (data) =>
	data.sections.map((section) => [
		section.name,
		...(section.entries || []).map((entry) => [entry.trigger, entry.output])
	]);

// ====================================
// ======= 1/ Planning ================
// ====================================

{
	// A trigger filed twice is compared with the first; a category is found by
	// its name or its description; an item without a folder gets the default.
	const model = {
		sections: [
			{ name: 'one', description: 'Courriel', entries: [{ trigger: 'a', output: 'first' }] },
			{ name: 'two_bis', entries: [{ trigger: 'a', output: 'second' }] },
			{ name: 'bare' }
		]
	};
	const planned = planOf(
		model,
		item('a', 'first'),
		item('b', 'x', { category: ['COURRIEL'] }),
		item('c', 'x', { category: ['One'] }),
		item('d', 'x', { category: ['two bis'] }),
		item('e', 'x', { category: ['New', 'Sub'] }),
		item('f', 'x'),
		item('f', 'x'),
		item('f', 'y')
	);
	const [group] = planned.groups;
	assert.equal(group.rows[0].status, 'duplicate', 'the first hotstring of a trigger counts');
	same(
		group.rows.slice(1, 6).map((row) => [row.category.name, row.category.existing]),
		[
			['COURRIEL', 'one'],
			['One', 'one'],
			['two bis', 'two_bis'],
			['New / Sub', null],
			['Imported', null]
		]
	);
	same(
		group.rows.slice(6).map((row) => [row.status, row.against]),
		[
			['duplicate', 'import'],
			['conflict', 'import']
		]
	);
}
{
	// A file nothing recognizes stays in the plan with its report, empty.
	const unknown = { format: null, source: 'x.bin', diagnostic: { files: [] } };
	same(Import.plan([unknown], { sections: [] }, { defaultCategory: 'Imported' }).groups, [
		{ ...unknown, rows: [], skipped: [], warnings: [] }
	]);
	for (const options of [undefined, {}, { defaultCategory: '' }, { defaultCategory: 3 }])
		assert.throws(
			() => Import.plan([], { sections: [] }, options),
			/default category/,
			String(options && options.defaultCategory)
		);
}

// ====================================
// ======= 2/ Applying ================
// ====================================

{
	// Entries of a category that receives a row are sorted by trigger; the others
	// keep the order of the user's file.
	const model = {
		sections: [
			{
				name: 'personal',
				description: 'Personal',
				entries: [
					{ trigger: 'm', output: 'm' },
					{ trigger: 'b', output: 'b' }
				]
			},
			{
				name: 'other',
				entries: [
					{ trigger: 'z', output: 'z' },
					{ trigger: 'y', output: 'y' }
				]
			}
		]
	};
	const planned = planOf(
		model,
		item('q', 'q', { category: ['Personal'] }),
		item('c', 'c', { category: ['Personal'] }),
		item('a', 'a', { category: ['Personal'] })
	);
	const applied = Import.apply(planned, model);
	same(
		applied.data.sections[0].entries.map((entry) => entry.trigger),
		['a', 'b', 'c', 'm', 'q']
	);
	same(
		applied.data.sections[1].entries.map((entry) => entry.trigger),
		['z', 'y']
	);
	// The order the editor gives wins over the default one.
	const reversed = Import.apply(planned, model, (a, b) => (a.trigger < b.trigger ? 1 : -1));
	same(
		reversed.data.sections[0].entries.map((entry) => entry.trigger),
		['q', 'm', 'c', 'b', 'a']
	);
}
{
	// Each category of new rows is created once, as a section id unique among the
	// taken ones, and each change is recorded in order.
	const model = { sections: [{ name: 'mail', description: 'Other', entries: [] }] };
	const planned = planOf(
		model,
		item('a', 'A', { category: ['Mail!'] }),
		item('b', 'B', { category: ['mail'] }),
		item('c', 'C', { category: ['Été'] }),
		item('d', 'D', { category: ['...'] })
	);
	// « mail » folds like the user's section, so only the other two are new.
	const applied = Import.apply(planned, model);
	assert.equal(applied.summary.categories, 2);
	same(
		applied.data.sections.map((section) => [section.name, section.description]),
		[
			['mail', 'Other'],
			['ete', 'Été'],
			['imported', '...']
		]
	);
	same(
		applied.changes.map((change) => [change.op, change.section || change.name]),
		[
			['add', 'mail'],
			['add', 'mail'],
			['section', 'ete'],
			['add', 'ete'],
			['section', 'imported'],
			['add', 'imported']
		]
	);
	const taken = Import.apply(planOf({ sections: [] }, item('a', 'A', { category: ['A'] })), {
		sections: [
			{ name: 'a', entries: [] },
			{ name: 'a_2', entries: [] }
		]
	});
	assert.equal(taken.data.sections.at(-1).name, 'a_3');
}
{
	// The entry an item becomes: its priority, its alternatives and whether it is off.
	const model = { sections: [] };
	const planned = planOf(
		model,
		item('p', 'x', { priority: 0 }),
		item('n', 'x', { enabled: false }),
		item('s', 'x', {
			alternatives: ['y'],
			pick: 'random',
			flags: { is_case_sensitive: true }
		}),
		item('t', '{cursor}', { template: true })
	);
	planned.groups[0].rows[3].resolution = RESOLUTION.LEAVE;
	const applied = Import.apply(planned, model);
	const byTrigger = Object.fromEntries(
		applied.data.sections[0].entries.map((entry) => [entry.trigger, plain(entry)])
	);
	assert.equal(byTrigger.p.priority, 0);
	assert.ok(!('priority' in byTrigger.n));
	assert.equal(byTrigger.n.enabled, false, 'a snippet off in its source arrives off');
	assert.ok(!('enabled' in byTrigger.p) && !('alternatives' in byTrigger.p));
	assert.equal(byTrigger.s.is_case_sensitive_strict, true);
	assert.equal(byTrigger.p.is_case_sensitive_strict, false);
	same([byTrigger.s.alternatives, byTrigger.s.pick], [['y'], 'random']);
	assert.ok(!byTrigger.t, 'a row left out is not written');
}
{
	// Replacing puts the new text in the section of the old one, in every
	// section that had the trigger, and records what was removed.
	const model = {
		sections: [
			{ name: 'first', entries: [{ trigger: 'a', output: 'old' }] },
			{
				name: 'second',
				entries: [
					{ trigger: 'a', output: 'old too' },
					{ trigger: 'k', output: 'kept' }
				]
			},
			{ name: 'third' }
		]
	};
	const planned = planOf(model, item('a', 'new', { category: ['Elsewhere'] }));
	planned.groups[0].rows[0].resolution = RESOLUTION.REPLACE;
	const applied = Import.apply(planned, model);
	same(rows(applied.data), [['first', ['a', 'new']], ['second', ['k', 'kept']], ['third']]);
	same(applied.summary, { added: 0, replaced: 1, renamed: 0, kept: 0, categories: 0 });
	same(
		applied.changes.map((change) => [change.op, change.section, change.entry.output]),
		[
			['remove', 'first', 'old'],
			['remove', 'second', 'old too'],
			['add', 'first', 'new']
		]
	);
}
{
	// Replacing a row this very import added leaves no trace of the first text.
	const model = { sections: [] };
	const planned = planOf(model, item('d', 'one'), item('e', 'E'), item('d', 'two'));
	planned.groups[0].rows[2].resolution = RESOLUTION.REPLACE;
	const applied = Import.apply(planned, model);
	same(rows(applied.data), [['imported', ['d', 'two'], ['e', 'E']]]);
	same(
		applied.changes.map((change) => [change.op, change.entry && change.entry.output]),
		[
			['section', null],
			['add', 'E'],
			['add', 'two']
		]
	);
}
{
	// The same, into a category the user already has: the first addition goes.
	const model = { sections: [{ name: 'personal', description: 'Personal', entries: [] }] };
	const personal = { category: ['Personal'] };
	const planned = planOf(model, item('d', 'one', personal), item('d', 'two', personal));
	planned.groups[0].rows[1].resolution = RESOLUTION.REPLACE;
	const applied = Import.apply(planned, model);
	same(rows(applied.data), [['personal', ['d', 'two']]]);
	same(
		applied.changes.map((change) => [change.op, change.entry.output]),
		[['add', 'two']]
	);
}
{
	// A trigger taken by an earlier row: kept as it is unless renamed, and a
	// rename takes the first free number.
	const model = { sections: [{ name: 's', entries: [{ trigger: 'd2', output: 'mine' }] }] };
	const planned = planOf(model, item('d', 'one'), item('d', 'two'), item('d', 'three'));
	const [, second, third] = planned.groups[0].rows;
	second.resolution = RESOLUTION.RENAME;
	third.resolution = RESOLUTION.KEEP;
	const applied = Import.apply(planned, model);
	assert.equal(second.renamedTo, 'd3');
	same(applied.summary, { added: 1, replaced: 0, renamed: 1, kept: 1, categories: 1 });
	// A second rename of the same trigger does not reuse the number just given.
	third.resolution = RESOLUTION.RENAME;
	Import.apply(planned, model);
	assert.equal(third.renamedTo, 'd4');
	// A row declared new whose trigger an earlier row took is never added twice.
	second.status = 'new';
	second.resolution = RESOLUTION.ADD;
	assert.equal(Import.apply(planned, model).summary.kept, 1);
}
{
	// A model without sections receives the import in new ones.
	const applied = Import.apply(planOf({}, item('a', 'A')), {});
	same(rows(applied.data), [['imported', ['a', 'A']]]);
}

// ====================================
// ======= 3/ Undo ====================
// ====================================

{
	// Undo removes each added row and created category, and restores replaced
	// ones where they were, in the order of the editor.
	const model = {
		sections: [
			{
				name: 'personal',
				description: 'Personal',
				entries: [
					{ trigger: 'a', output: 'old', origin_id: 7 },
					{ trigger: 'c', output: 'C' }
				]
			}
		]
	};
	const planned = planOf(model, item('a', 'new'), item('z', 'Z', { category: ['Fresh'] }));
	planned.groups[0].rows[0].resolution = RESOLUTION.REPLACE;
	const applied = Import.apply(planned, model);
	const back = Import.revert(applied.data, applied.changes);
	assert.equal(back.edited, 0);
	same(rows(back.data), [['personal', ['a', 'old'], ['c', 'C']]]);
	assert.ok(!('origin_id' in back.data.sections[0].entries[0]));
	const reverse = Import.revert(applied.data, applied.changes, (a, b) =>
		a.trigger < b.trigger ? 1 : -1
	);
	same(
		reverse.data.sections[0].entries.map((entry) => entry.trigger),
		['c', 'a']
	);
}
{
	// A created category the user added a row to stays.
	const applied = Import.apply(planOf({ sections: [] }, item('a', 'A')), { sections: [] });
	applied.data.sections[0].entries.push({ trigger: 'u', output: 'user' });
	const back = Import.revert(applied.data, applied.changes);
	same([back.edited, rows(back.data)], [0, [['imported', ['u', 'user']]]]);
}
{
	// Rows the user deleted, rewrote or moved since are counted and left alone.
	const applied = Import.apply(planOf({ sections: [] }, item('a', 'A'), item('b', 'B')), {
		sections: []
	});
	const gone = Import.revert({ sections: [] }, applied.changes);
	same([gone.edited, gone.data.sections], [2, []]);
	same(Import.revert({}, applied.changes).edited, 2, 'a model with no sections at all');
}
{
	// A replaced row does not come back over a hotstring the user gave the same
	// trigger since, and it recreates the section the user removed.
	const changes = [
		{ op: 'remove', trigger: 'a', section: 'lost', entry: { trigger: 'a', output: 'old' } }
	];
	const taken = Import.revert(
		{
			sections: [{ name: 'empty' }, { name: 's', entries: [{ trigger: 'a', output: 'mine now' }] }]
		},
		changes
	);
	same([taken.edited, taken.data.sections.length], [1, 2]);
	const recreated = Import.revert({ sections: [{ name: 'empty' }] }, changes);
	assert.equal(recreated.edited, 0);
	same(recreated.data.sections[1], {
		name: 'lost',
		description: 'lost',
		entries: [{ trigger: 'a', output: 'old' }]
	});
}

console.log('hotstring import plan, apply and undo: OK');
