// tools/test/test-mutation-editor-form-export.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Library Export
 * DESCRIPTION:
 * Exporting a section or the ticked hotstrings (hotstring_editor/
 * library_export.js): the file holds only the options an entry has, actions are
 * left out and counted, the host's answer is said in words, and the import
 * dialog's reader reads the file back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { shared } = require('../lib/paths.cjs');
const { load } = require('../lib/hotstrings/hotstring-import.cjs');
const { miniPage } = require('./lib/mini-page.cjs');

const read = (file) => fs.readFileSync(shared('ui/hotstring_editor', file), 'utf8');
const plain = (value) => JSON.parse(JSON.stringify(value));

const full = {
	trigger: 'all★',
	output: 'Hi {{you}}',
	is_word: true,
	auto_expand: true,
	is_case_sensitive: true,
	final_result: true,
	template: true,
	alternatives: ['Hey{enter}', 'Yo'],
	pick: 'random',
	priority: 0,
	enabled: false
};
const truthy = {
	trigger: 'bare',
	output: 'B',
	is_word: 'yes',
	auto_expand: 1,
	is_case_sensitive: false,
	final_result: 0,
	template: {},
	alternatives: [],
	pick: 'random',
	priority: '5',
	enabled: true,
	origin_id: 'row:1',
	is_case_sensitive_strict: true
};
const action = { trigger: 'act', output: '', action: 'lock' };

/** The page over a library; `ticked` lists the boxes checked, as [si, ei]. */
function open(sections, ticked = []) {
	const { found, sandbox } = miniPage(read('index.html'));
	const note = found['export-note'];
	note.hidden = undefined;
	const sent = [];
	const queries = [];
	sandbox.document.querySelectorAll = (selector) => {
		queries.push(selector);
		return ticked.map(([si, ei]) => ({ dataset: { si: String(si), ei: String(ei) } }));
	};
	Object.assign(sandbox, {
		D: { sections },
		_t: (key) =>
			({
				'editor.hotstrings.export_left_out': '({count} left out)',
				'editor.hotstrings.export_done': 'Saved to {path}.',
				'editor.hotstrings.export_nothing': 'Nothing.',
				'editor.hotstrings.export_failed': 'Failed.'
			})[key],
		toShown: (text) => text.replace('~', '_'),
		toLua: (name, payload) => sent.push([name, plain(payload)])
	});
	vm.createContext(sandbox);
	vm.runInContext(read('library_export.js'), sandbox);
	const api = vm.runInContext('LIBRARY_EXPORT', sandbox);
	return { api, sandbox, found, note, sent, queries };
}

// The file: only what an entry has, actions left out, readable with tabs.
{
	const { api } = open([]);
	assert.equal(api.FORMAT, 'personal-hotstrings/1');
	assert.equal(Object.isFrozen(api), true);
	const source = { name: 'one', description: 'One' };
	const built = api.build([
		{ section: source, entries: [full, action, truthy] },
		{ section: { name: 'acts' }, entries: [action, action] },
		{ section: { name: 'two' }, entries: [{ trigger: 't', output: 'o', alternatives: ['p'] }] }
	]);
	assert.equal(built.count, 3);
	assert.equal(built.leftOut, 3);
	const expected = {
		format: 'personal-hotstrings/1',
		sections: [
			{
				name: 'one',
				description: 'One',
				entries: [
					{
						trigger: 'all★',
						output: 'Hi {{you}}',
						is_word: true,
						auto_expand: true,
						is_case_sensitive: true,
						final_result: true,
						template: true,
						alternatives: ['Hey{enter}', 'Yo'],
						pick: 'random',
						priority: 0,
						enabled: false
					},
					{ trigger: 'bare', output: 'B' }
				]
			},
			{
				name: 'two',
				description: 'two',
				entries: [{ trigger: 't', output: 'o', alternatives: ['p'] }]
			}
		]
	};
	assert.equal(built.content, JSON.stringify(expected, null, '\t') + '\n');
	assert.notEqual(api.build([]).content, '');
}

// Before any export nothing is counted as left out.
{
	const it = open([]);
	it.api.wire();
	it.sandbox.window.exportResult({ ok: true, path: 'p' });
	assert.equal(it.note.textContent, 'Saved to p.');
}

// One section, named by its description; the host asks where to save.
{
	const it = open([
		{ name: 'sig', description: 'Signatures', entries: [full] },
		{ name: 'plain', entries: [truthy, action] },
		{ name: 'empty' }
	]);
	assert.equal(it.api.section(0), true);
	assert.equal(it.sent[0][0], 'export_file');
	assert.equal(it.sent[0][1].name, 'Signatures.json');
	assert.deepEqual(JSON.parse(it.sent[0][1].content).sections[0].entries[0].trigger, 'all★');
	assert.equal(it.note.textContent, '');
	assert.equal(it.note.hidden, true, 'nothing to say until the host answers');

	it.sandbox.window.exportResult = undefined;
	it.api.wire();
	const answer = it.sandbox.window.exportResult;
	answer({ ok: true, path: '/tmp/$&.json' });
	assert.equal(it.note.textContent, 'Saved to /tmp/$&.json.');
	assert.equal(it.note.hidden, false);
	answer(null);
	answer(undefined);
	assert.equal(it.note.textContent, 'Saved to /tmp/$&.json.', 'no answer changes nothing');
	answer({ ok: false, reason: 'cancelled' });
	assert.equal(it.note.textContent, '');
	assert.equal(it.note.hidden, true);
	answer({ ok: false, reason: 'save_failed' });
	assert.equal(it.note.textContent, 'Failed.');
	answer({ ok: 'true', path: 'x' });
	assert.equal(it.note.textContent, 'Failed.');

	assert.equal(it.api.section(1), true);
	assert.equal(it.sent[1][1].name, 'plain.json');
	answer({ ok: true, path: 7 });
	assert.equal(it.note.textContent, 'Saved to 7. (1 left out)');

	assert.equal(it.api.section(2), false, 'an empty section writes no file');
	assert.equal(it.note.textContent, 'Nothing.');
	assert.equal(it.sent.length, 2);
}
{
	const it = open([{ name: 'acts', entries: [action] }]);
	assert.equal(it.api.section(0), false);
	assert.equal(it.note.textContent, 'Nothing. (1 left out)');
	assert.equal(it.note.hidden, false);
	assert.deepEqual(it.sent, []);
}

// The ticked entries, grouped by section; one alone names its file.
{
	const sections = [
		{
			name: 'a',
			entries: [
				{ trigger: 'x~', output: 'X' },
				{ trigger: 'y', output: 'Y' }
			]
		},
		{ name: 'b', entries: [{ trigger: 'z', output: 'Z' }] }
	];
	const names = (ticked) => {
		const it = open(sections, ticked);
		it.api.wire();
		it.found['bulk-export'].listeners.click();
		assert.deepEqual(it.queries, ['.entry-cb:checked']);
		const file = it.sent[0][1];
		return [
			file.name,
			JSON.parse(file.content).sections.map((s) => [s.name, s.entries.map((e) => e.trigger)])
		];
	};
	assert.deepEqual(names([[0, 0]]), ['x_.json', [['a', ['x~']]]]);
	assert.deepEqual(
		names([
			[0, 0],
			[0, 1]
		]),
		['personal-hotstrings.json', [['a', ['x~', 'y']]]]
	);
	assert.deepEqual(
		names([
			[0, 1],
			[1, 0]
		]),
		[
			'personal-hotstrings.json',
			[
				['a', ['y']],
				['b', ['z']]
			]
		]
	);
	const none = open(sections);
	assert.equal(none.api.selection(), false);
	assert.equal(none.note.textContent, 'Nothing.');
}

// The import dialog reads the file back as it was written.
{
	const { api } = open([]);
	const entries = [
		full,
		{ trigger: 'plain', output: 'P{Tab}é"\\', priority: 80 },
		{ trigger: 'two', output: 'T', template: true, alternatives: ['U'], pick: 'choose' }
	];
	const { content } = api.build([{ section: { name: 'mine', description: 'Mine' }, entries }]);
	const Import = load();
	const source = Import.makeSource('mine.json', [
		{ path: 'mine.json', bytes: new TextEncoder().encode(content) }
	]);
	assert.equal(Import.detect(source)[0].id, 'own_export');
	const parsed = Import.parse(source);
	const applied = Import.apply(
		Import.plan([parsed], { sections: [] }, { defaultCategory: 'Imported' }),
		{ sections: [] }
	);
	const back = plain(applied.data.sections[0].entries);
	const wanted = plain(entries);
	assert.equal(back.length, wanted.length);
	for (const want of wanted) {
		const got = back.find((entry) => entry.trigger === want.trigger);
		for (const [key, value] of Object.entries(want))
			assert.deepEqual(got[key], value, `${want.trigger}.${key}`);
	}
}

console.log('editor export: the file, its name, the answer and the reading back hold');
