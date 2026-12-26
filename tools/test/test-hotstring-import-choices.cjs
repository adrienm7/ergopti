// tools/test/test-hotstring-import-choices.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Import Choices Test
 * DESCRIPTION:
 * What the user decides about each imported row, and what follows from it: a new
 * row comes on, turned off or not at all, the lost triggers are judged over what
 * would really be on, the editor's order of entries is kept, and the editor's own
 * export comes back as the same entries.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const Loader = require('../lib/hotstrings/hotstring-import.cjs');
const { loadCjsModule } = require('../lib/host/load-cjs-module.cjs');
const { plain, same, fakeResult } = require('./lib/hotstring-import-check.cjs');
const TOML = loadCjsModule(shared('ui', 'vendor', 'smol-toml.js'));

const { Import } = Loader.loadAll();
const model = {
	sections: [
		{
			name: 'personal',
			description: 'Personnel',
			entries: [{ trigger: 'btw', output: 'by the way', is_word: true }]
		},
		{
			name: 'cafe',
			description: 'Café',
			entries: [{ trigger: 'cf', output: 'coffee', is_word: true }]
		}
	]
};

/** A new row is imported on, turned off or left out, as the user chose; a snippet its source had off arrives off, and only then says so. */
function checkChoices() {
	const result = fakeResult([
		['on1', 'a'],
		['off1', 'b'],
		['out1', 'c'],
		['src1', 'd'],
		['cf', 'e']
	]);
	result.items[3].enabled = false;
	result.items[4].enabled = false;
	const states = Import.plan([result], model, { defaultCategory: 'Imported' });
	const rows = states.groups[0].rows;
	same(
		rows.map((row) => row.resolution),
		['add', 'add', 'add', 'off', 'keep']
	);
	rows[1].resolution = Import.RESOLUTION.OFF;
	rows[2].resolution = Import.RESOLUTION.LEAVE;
	rows[4].resolution = Import.RESOLUTION.REPLACE;
	const applied = Import.apply(states, model);
	same(applied.summary, { added: 3, replaced: 1, renamed: 0, kept: 1, categories: 1 });
	const enabled = Object.fromEntries(
		applied.data.sections.flatMap((section) =>
			section.entries.map((entry) => [entry.trigger, 'enabled' in entry ? entry.enabled : 'absent'])
		)
	);
	same(enabled, { btw: 'absent', cf: false, on1: 'absent', off1: false, src1: false });
	const line = Import.renderEntry(applied.data.sections[2].entries[0]);
	assert.equal(TOML.parse(line).off1.enabled, false, 'the command line writes the state');
	assert.ok(
		!Import.renderEntry(applied.data.sections[2].entries[1]).includes('enabled'),
		'an entry that is on never says so'
	);
	same(Import.revert(applied.data, applied.changes).edited, 0);
}

/** An import sorts the categories it adds to, by the order it is given, and leaves the user's order in the others. */
function checkOrder() {
	const ordered = {
		sections: [
			{ name: 'one', description: 'One', entries: [{ trigger: 'z' }, { trigger: 'a' }] },
			{ name: 'two', description: 'Two', entries: [{ trigger: 'b' }] }
		]
	};
	const backwards = (a, b) => (a.trigger < b.trigger ? 1 : -1);
	const added = Import.plan([fakeResult([['c', 'x', 'Two']])], ordered, { defaultCategory: 'I' });
	same(
		Import.apply(added, ordered, backwards).data.sections.map((section) =>
			section.entries.map((entry) => entry.trigger).join('')
		),
		['za', 'cb']
	);
}

/** Lost triggers: judged over what would be on after the import, with the imported one of the two to turn off. */
function checkLosses() {
	const instant = (result) => {
		result.items.forEach((item) => {
			item.flags = { ...item.flags, auto_expand: true };
		});
		return result;
	};
	const library = {
		sections: [
			{
				name: 'personal',
				entries: [
					{ trigger: ',date', output: 'today', auto_expand: true },
					{ trigger: ';x', output: 'x', auto_expand: true },
					{ trigger: 'Adr', output: 'address', auto_expand: true },
					{ trigger: '/w', output: 'w', auto_expand: true, enabled: false }
				]
			}
		]
	};
	const lost = (change) => {
		const states = Import.plan(
			[
				instant(
					fakeResult([
						[',d', 'the date'],
						[';xyz', 'xyz'],
						['adr', 'home'],
						['ADR', 'office'],
						['/www', 'web']
					])
				)
			],
			library,
			{ defaultCategory: 'Imported' }
		);
		if (change) change(states.groups[0].rows);
		return plain(Import.advise(states, library).filter((entry) => entry.code === 'same_trigger'));
	};
	same(lost(), [
		{ code: 'same_trigger', triggers: ['adr', 'Adr'], off: 'adr' },
		{ code: 'same_trigger', triggers: ['ADR', 'Adr'], off: 'ADR' }
	]);
	same(
		lost((rows) => {
			rows[2].resolution = Import.RESOLUTION.OFF;
			rows[3].resolution = Import.RESOLUTION.LEAVE;
		}),
		[],
		'a row turned off or left out hides nothing and loses nothing'
	);
}

/** The editor's own export reads back as the same entries. */
function checkOwnExport() {
	const context = vm.createContext({});
	vm.runInContext(
		fs.readFileSync(shared('ui', 'hotstring_editor', 'library_export.js'), 'utf8'),
		context
	);
	const Export = vm.runInContext('LIBRARY_EXPORT', context);
	const entries = [
		{ trigger: 'a★', output: 'x{Enter}{{}y{}}', is_word: true, priority: 7, origin_id: 'row:1' },
		{ trigger: 'b', output: '{date:DD}', template: true, auto_expand: true, enabled: false },
		{ trigger: 'c', output: '', action: 'media_next' }
	];
	const file = Export.build([
		{ section: { name: 'work', description: 'Work', _exp: true }, entries },
		{ section: { name: 'none', description: 'None' }, entries: [entries[2]] }
	]);
	assert.equal(file.count, 2);
	assert.equal(file.leftOut, 2, 'the entries that run an action are counted');
	assert.ok(!/"origin_id"|"_exp"|None/.test(file.content), 'the page keeps its own fields');
	const source = Import.makeSource('work.json', [
		{ path: 'work.json', bytes: new TextEncoder().encode(file.content) }
	]);
	const back = Import.apply(
		Import.plan([Import.parse(source)], { sections: [] }, { defaultCategory: 'Imported' }),
		{ sections: [] }
	).data;
	same(
		back.sections.map((section) => [section.description, section.entries]),
		[
			[
				'Work',
				[
					{
						trigger: 'a★',
						output: 'x{Enter}{{}y{}}',
						is_word: true,
						auto_expand: false,
						is_case_sensitive: false,
						final_result: false,
						is_case_sensitive_strict: false,
						priority: 7
					},
					{
						trigger: 'b',
						output: '{date:DD}',
						is_word: false,
						auto_expand: true,
						is_case_sensitive: false,
						final_result: false,
						is_case_sensitive_strict: false,
						template: true,
						enabled: false
					}
				]
			]
		]
	);
	assert.equal(TOML.parse(Import.renderEntry(back.sections[0].entries[0]))['a★'].priority, 7);
}

checkChoices();
checkOrder();
checkLosses();
checkOwnExport();
console.log('ok - hotstring import choices: 4 checks');
