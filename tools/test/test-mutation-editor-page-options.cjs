// tools/test/test-mutation-editor-page-options.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — The Options of a Hotstring
 * DESCRIPTION:
 * Runs the whole editor page: what a new form proposes, each option saved and
 * shown again on edit, the sentence under each box, the priority, the action
 * picker and what the host receives for every entry of the library.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const { shared } = require('../lib/paths.cjs');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

const BOXES = ['cb-enabled', 'cb-word', 'cb-auto', 'cb-case', 'cb-final', 'cb-template'];
const HOST = {
	actions: [{ value: 'screenshot', label: 'Screenshot' }],
	workflows: [{ value: 'morning', label: 'Morning' }]
};

function page(entries = [], extra = {}) {
	return openPage().open(
		payload([{ name: 'a', description: 'Alpha', entries, _exp: true }], extra)
	);
}
const add = (p) => p.click(p.$('.btn-add'));
const edit = (p, i = 0) => p.click(p.$$('.trig-lbl')[i]);
const save = (p) => p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
const saved = (p) => p.sent('save').at(-1).sections.a.entries;
const boxes = (p) => BOXES.map((id) => p.byId(id).checked);
const tick = (p, id) => p.click(id, 0);
const options = (p) =>
	p
		.byId('e-action')
		.querySelectorAll('option')
		.map((o) => [o.value, o.textContent]);
const said = (p, key) => strings['editor.hotstrings.' + key];
/** The text a markup shows, its entities read. */
const shown = (p, markup) => {
	const node = p.doc.createElement('div');
	node.innerHTML = markup;
	return node.textContent;
};

// A new form: a standalone word that expands at once, on, nothing else.
{
	const p = page();
	add(p);
	assert.deepEqual(boxes(p), [true, true, true, false, false, false]);
	assert.equal(p.byId('e-prio').value, '');
	assert.equal(p.byId('cb-erase').checked, true);
	// Changed, canceled, reopened: the defaults again, and no leftovers.
	BOXES.slice(0, 5).forEach((id) => tick(p, id));
	p.type('e-trig', 'x');
	p.type('e-out', 'y');
	p.byId('e-prio').value = '7';
	tick(p, 'cb-erase');
	p.click(p.$('#entry-modal button[onclick="closeModal(\'entry-modal\')"]'));
	add(p);
	assert.deepEqual(boxes(p), [true, true, true, false, false, false]);
	assert.equal(p.byId('e-trig').textContent, '');
	assert.equal(p.byId('e-out').textContent, '');
	assert.equal(p.byId('e-prio').value, '');
	assert.equal(p.byId('cb-erase').checked, true);
	assert.equal(p.byId('e-out-ph').style.display, 'block');
}

// Each option is written in the entry it was ticked for, and shown again.
for (const [box, key] of [
	['cb-word', 'is_word'],
	['cb-auto', 'auto_expand'],
	['cb-case', 'is_case_sensitive'],
	['cb-final', 'final_result']
]) {
	for (const on of [true, false]) {
		const p = page();
		add(p);
		p.type('e-trig', 'x');
		p.type('e-out', 'y');
		if (p.byId(box).checked !== on) tick(p, box);
		save(p);
		const written = saved(p)[0];
		assert.equal(written[key], on, `${box} ${on}`);
		assert.equal(written.is_case_sensitive_strict, written.is_case_sensitive, 'strict with case');
		assert.ok(!('enabled' in written) && !('priority' in written) && !('template' in written));
		edit(p);
		assert.equal(p.byId(box).checked, on, 'shown again: ' + box);
		assert.equal(p.byId('cb-enabled').checked, true);
	}
}

// Off is written only when off, and the row says so.
{
	const p = page([entry('x', 'y')]);
	edit(p);
	tick(p, 'cb-enabled');
	save(p);
	assert.equal(saved(p)[0].enabled, false);
	assert.equal(p.$('.entry-row').className, 'entry-row off');
	edit(p);
	assert.equal(p.byId('cb-enabled').checked, false);
	tick(p, 'cb-enabled');
	save(p);
	assert.ok(!('enabled' in saved(p)[0]));
	assert.equal(p.$('.entry-row').className, 'entry-row');
}

// The priority: blank inherits, a number is kept within 0 to 100.
{
	for (const [typed, written] of [
		['', undefined],
		['  ', undefined],
		['0', 0],
		['42', 42],
		[' 7 ', 7],
		['100', 100],
		['250', 100],
		['-3', 0],
		['abc', undefined],
		['12.9', 12]
	]) {
		const p = page([entry('x', 'y')]);
		edit(p);
		p.byId('e-prio').value = typed;
		save(p);
		assert.equal(saved(p)[0].priority, written, JSON.stringify(typed));
		assert.equal('priority' in saved(p)[0], written !== undefined);
	}
	const p = page([entry('x', 'y', { priority: 0 })], { default_priority: 33 });
	assert.equal(p.byId('e-prio').placeholder, '33');
	edit(p);
	assert.equal(p.byId('e-prio').value, '0');
	assert.equal(page([], {}).byId('e-prio').placeholder, '');
	assert.equal(page([], { default_priority: '33' }).byId('e-prio').placeholder, '');
	assert.equal(page([], { default_priority: 0 }).byId('e-prio').placeholder, '0');
	// Typed: digits only, capped at 100.
	const field = p.byId('e-prio');
	for (const [before, after] of [
		['', ''],
		['5', '5'],
		['007', '7'],
		['1a2', '12'],
		['-4', '4'],
		['101', '100'],
		['abc', '']
	]) {
		field.value = before;
		p.fire(field, 'input', {});
		assert.equal(field.value, after, before);
	}
}

// The sentence under each box says what the box does as it stands.
{
	const p = page([], { trigger_char: 'ù' });
	add(p);
	const desc = (id) => p.byId('desc-' + id).innerHTML;
	const is = (id, key, replaced) => {
		const wanted = said(p, key);
		const want = replaced ? wanted.replace('%s', replaced) : wanted;
		assert.equal(p.byId('desc-' + id).textContent, shown(p, want), id + ' ' + key);
	};
	is('word', 'desc_word_on');
	is('auto', 'desc_auto_on', '★ (ù)');
	is('case', 'desc_case_off');
	is('final', 'desc_final_off');
	is('template', 'desc_template_off');
	for (const id of ['cb-word', 'cb-auto', 'cb-case', 'cb-final', 'cb-template']) tick(p, id);
	is('word', 'desc_word_off');
	is('auto', 'desc_auto_off');
	is('case', 'desc_case_on');
	is('final', 'desc_final_on');
	is('template', 'desc_template_on');
	assert.ok(desc('word').length > 0);
}
// A magic key that is markup is shown as text.
{
	const p = page([], { trigger_char: '<' });
	add(p);
	assert.ok(p.byId('desc-auto').textContent.includes('★ (<)'));
}
// Without its translations the form still says each thing in English.
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(
			([key]) => !/^editor\.hotstrings\.desc_(word|auto|case|final)_/.test(key)
		)
	);
	const p = openPage({ strings: bare }).open(payload([{ name: 'a', entries: [] }]));
	p.run('togSec(0)');
	add(p);
	const desc = (id) => p.byId('desc-' + id).textContent;
	const on = ['word', 'auto', 'case', 'final'].map(desc);
	assert.deepEqual(on, [
		'Only triggers when it matches a standalone word.Ex: tel→telephone but not hotel',
		'Expands immediately (ideal for triggers ending with ★).',
		'The engine generates lowercase, Titlecase and UPPERCASE variants.',
		'The result can trigger other hotstrings in a chain.'
	]);
	for (const id of ['cb-word', 'cb-auto', 'cb-case', 'cb-final']) tick(p, id);
	assert.deepEqual(['word', 'auto', 'case', 'final'].map(desc), [
		'Triggers anywhere, even inside a word.Ex: will trigger inside hotel',
		'Requires Space or Enter to expand (recommended for autocorrect).',
		'Strictly distinguishes uppercase/lowercase.Ex: Btw ≠ btw',
		'The result will not be re-parsed as a trigger.'
	]);
}

// A form opened before its translations arrived says each thing in the language once they come.
{
	const bare = Object.fromEntries(
		Object.entries(strings).filter(([key]) => !key.startsWith('editor.hotstrings.desc_'))
	);
	const p = openPage({ strings: bare }).open(payload([{ name: 'a', entries: [] }]));
	p.run('togSec(0)');
	add(p);
	const english = p.byId('desc-word').textContent;
	const french = JSON.parse(
		fs.readFileSync(shared('core', 'i18n', 'data', 'locales', 'fr.json'), 'utf8')
	);
	p.win._i18n_strings = french;
	p.doc.dispatch(p.doc, { type: 'i18n:applied' });
	const text = (key) => french[`editor.hotstrings.${key}`].replace(/<[^>]+>/g, '');
	assert.equal(p.byId('desc-word').textContent, text('desc_word_on'), english);
	assert.equal(p.byId('desc-case').textContent, text('desc_case_off'));
	assert.equal(p.byId('desc-final').textContent, text('desc_final_off'));
	assert.equal(p.byId('desc-auto').textContent, text('desc_auto_on').replace('%s', '★'));
}
// Translations that come before any data change nothing and throw nothing.
openPage().doc.dispatch(openPage().doc, { type: 'i18n:applied' });

// The action picker: nothing, then the workflows, then the actions.
{
	const p = page([], HOST);
	add(p);
	assert.equal(p.byId('action-box').hidden, false);
	assert.deepEqual(options(p), [
		['', said(p, 'action_none')],
		['w:morning', 'Morning'],
		['a:screenshot', 'Screenshot']
	]);
	assert.deepEqual(
		p
			.byId('e-action')
			.querySelectorAll('optgroup')
			.map((g) => g.getAttribute('label') || g.label),
		[said(p, 'action_group_workflows'), said(p, 'action_group_actions')]
	);
	const erase = () => [p.byId('erase-row').hidden, p.byId('erase-desc').hidden];
	assert.deepEqual(erase(), [true, true], 'nothing to erase for without an action');
	p.byId('e-action').value = 'a:screenshot';
	p.fire('e-action', 'change', {});
	assert.deepEqual(erase(), [false, false]);
	p.byId('e-action').value = '';
	p.fire('e-action', 'change', {});
	assert.deepEqual(erase(), [true, true]);
	// The host sends its lists again: nothing is listed twice.
	p.open(payload([{ name: 'a', entries: [], _exp: true }], HOST));
	assert.equal(options(p).length, 3);
}
{
	const hidden = (extra) => page([], extra).byId('action-box').hidden;
	assert.equal(hidden({}), true, 'no list, no picker');
	assert.equal(hidden({ actions: [], workflows: [] }), true);
	assert.equal(hidden({ actions: HOST.actions }), false);
	assert.equal(hidden({ workflows: HOST.workflows }), false);
	assert.equal(hidden({ actions: 'x', workflows: {} }), true);
	const only = page([], { workflows: HOST.workflows });
	assert.equal(only.byId('e-action').querySelectorAll('optgroup').length, 1);
}

// The chosen action is written, with the erase box only when unchecked.
for (const [value, written] of [
	['', {}],
	['a:screenshot', { action: 'screenshot' }],
	['w:morning', { action: 'run_workflow', workflow: 'morning' }]
]) {
	for (const erase of [true, false]) {
		const p = page([entry('x', 'y')], HOST);
		edit(p);
		p.byId('e-action').value = value;
		p.fire('e-action', 'change', {});
		if (!erase) tick(p, 'cb-erase');
		save(p);
		const { action, workflow, erase_trigger } = saved(p)[0];
		assert.deepEqual(
			JSON.parse(JSON.stringify({ action, workflow, erase_trigger })),
			{ ...written, ...(value && !erase ? { erase_trigger: false } : {}) },
			value + ' ' + erase
		);
		edit(p);
		assert.equal(p.byId('e-action').value, value, 'shown again');
		assert.equal(p.byId('cb-erase').checked, value ? erase : true);
		assert.equal(p.byId('erase-row').hidden, !value);
	}
}
// An action this system does not offer is kept, and its box shown.
{
	const stored = [
		entry('x', '', { action: 'beam', erase_trigger: false }),
		entry('z', '', { action: 'run_workflow', workflow: 'gone' })
	];
	const p = page(stored);
	edit(p, 0);
	assert.equal(p.byId('action-box').hidden, false);
	assert.equal(p.byId('e-action').value, 'a:beam');
	assert.equal(options(p).at(-1)[1], 'beam');
	save(p);
	assert.deepEqual([saved(p)[0].action, saved(p)[0].erase_trigger], ['beam', false]);
	edit(p, 0);
	save(p);
	assert.equal(options(p).filter(([v]) => v === 'a:beam').length, 1, 'listed once');
	edit(p, 1);
	assert.equal(p.byId('e-action').value, 'w:gone');
	save(p);
	assert.deepEqual([saved(p)[1].action, saved(p)[1].workflow], ['run_workflow', 'gone']);
	// A workflow action without its name is still offered, empty.
	const q = page([entry('x', 'y', { action: 'run_workflow' })]);
	edit(q);
	assert.equal(q.byId('e-action').value, 'w:');
}

// The whole library is sent at every save, each key as the file holds it.
{
	const full = entry('full', 'o', {
		template: true,
		enabled: false,
		alternatives: ['two'],
		pick: 'random',
		priority: 3,
		action: 'run_workflow',
		workflow: 'morning',
		erase_trigger: false,
		origin_id: 'r1'
	});
	const bare = { trigger: 'bare', output: 'o' };
	const sections = [
		{ name: 'z', description: 'Zed', entries: [full, bare] },
		{ name: 'empty', description: 'Empty' }
	];
	const resave = (extra) => {
		const p = openPage().open(payload(sections, extra));
		p.run('persist()');
		return p.sent('save').at(-1);
	};
	const flags = {
		is_word: false,
		auto_expand: false,
		is_case_sensitive: false,
		final_result: false,
		is_case_sensitive_strict: false
	};
	const sent = resave({});
	assert.deepEqual(sent.sections_order, ['z', 'empty']);
	assert.deepEqual(sent.sections.empty, { description: 'Empty', entries: [] });
	assert.equal(sent.sections.z.description, 'Zed');
	assert.deepEqual(sent.sections.z.entries[1], { trigger: 'bare', output: 'o', ...flags });
	const { origin_id, ...kept } = full;
	assert.deepEqual(sent.sections.z.entries[0], kept, 'a row identity is sent only where tracked');
	assert.equal(resave({ row_identity: true }).sections.z.entries[0].origin_id, origin_id);
	const odd = openPage().open(
		payload(
			[
				{
					name: 'z',
					entries: [
						{
							trigger: 't',
							output: 'o',
							template: 'yes',
							alternatives: [],
							priority: '3',
							erase_trigger: false,
							workflow: 'w',
							origin_id: 4,
							enabled: true
						}
					]
				}
			],
			{ row_identity: true }
		)
	);
	odd.run('persist()');
	assert.deepEqual(odd.sent('save').at(-1).sections.z.entries[0], {
		trigger: 't',
		output: 'o',
		...flags
	});
}

console.log('hotstring editor saves and shows every option');
