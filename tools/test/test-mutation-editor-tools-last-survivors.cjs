// tools/test/test-mutation-editor-tools-last-survivors.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Suggestions, Verdicts, Prefill and Drafts
 * DESCRIPTION:
 * Free triggers come before busy ones without repeating any, a verdict about a
 * hotstring that types nothing adds no text, a form emptied again takes a new
 * text with the focus on the trigger, and a draft left aside survives the
 * saving of another hotstring.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const vm = require('node:vm');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');
const store = require('./lib/mutation-editor-store-page.cjs');
const { shared } = require('../lib/paths.cjs');
// The page script, run as the page runs it: a classic script in one global.
const context = vm.createContext({});
vm.runInContext(fs.readFileSync(shared('ui', 'hotstring_trigger_conflicts.js'), 'utf8'), context);
const CONFLICTS = vm.runInContext('HOTSTRING_TRIGGER_CONFLICTS', context);

const sections = (entries) => [{ name: 'a', description: 'Alpha', entries, _exp: true }];

function open(entries) {
	const p = openPage().open(payload(sections(entries)));
	p.tick(100);
	return p;
}

function newForm(p) {
	p.click(p.$('.btn-add'));
	p.tick(100);
}

// Suggestions: the free ones first, then the busy ones, each once.
{
	const flags = { is_word: true, auto_expand: true, is_case_sensitive: false };
	const options = { terminators: [' '], suffix: '★' };
	const triggers = (others, output = 'be right back') =>
		Array.from(CONFLICTS.suggest(output, flags, others, options), (r) => r.trigger);
	const all = triggers([]);
	assert.ok(all.length > 1, all.join());
	const taken = [{ ...flags, trigger: all[0], output: 'other' }];
	const after = Array.from(CONFLICTS.suggest('be right back', flags, taken, options));
	assert.equal(new Set(after.map((r) => r.trigger)).size, after.length, 'none repeated');
	const free = after.filter((r) => r.verdict === CONFLICTS.VERDICT.free);
	assert.deepEqual(after.slice(0, free.length), free, 'the free ones lead');
	const only = triggers([], 'ab');
	assert.equal(only.length, 1);
	assert.deepEqual(
		triggers([{ ...flags, trigger: only[0], output: 'other' }], 'ab'),
		only,
		'a busy one is still proposed when no other exists'
	);
}

// An action types nothing: neither its row badge nor the verdict shows a text.
{
	const silent = entry('ab', '', { action: 'open_menu' });
	const p = open([silent, entry('ab', 'lost')]);
	const badge = p.$('.tag-conflict');
	assert.ok(badge, 'the second of two equal triggers is lost');
	assert.ok(badge.getAttribute('title').endsWith('\n→ '), badge.getAttribute('title'));
	newForm(p);
	p.type('e-trig', 'ab');
	p.tick(500);
	assert.ok(!p.byId('trig-verdict').title, p.byId('trig-verdict').title);
}

// A hotstring nothing overrides has no badge and no stray text in its row.
{
	const p = open([entry('abc', 'first')]);
	assert.equal(p.$('.tag-conflict'), null);
	const stray = (node) =>
		Array.from(node.childNodes).some((child) =>
			child.nodeType === 3 ? child.textContent.includes('mutated') : stray(child)
		);
	assert.equal(stray(p.$('.entry-row')), false, p.$('.entry-row').textContent);
}

// The list of suggestions holds the proposals and nothing else.
{
	const p = open([entry('abc', 'first')]);
	newForm(p);
	p.type('e-out', 'be right back');
	p.tick(500);
	const list = p.byId('trig-suggestions');
	assert.ok(list.childNodes.length > 0);
	assert.ok(
		Array.from(list.childNodes).every((node) => node.nodeType === 1),
		list.textContent
	);
	p.type('e-trig', 'q');
	p.tick(500);
	assert.equal(list.textContent, '');
}

// The clipboard text is shown with its line breaks as keys, then, the field
// emptied by hand, another text may fill it and the trigger is next.
{
	const p = open([entry('abc', 'first')]);
	newForm(p);
	p.run("newEntryClipboard({ ok: true, text: 'one\\ntwo' })");
	const out = p.byId('e-out');
	assert.ok(!out.textContent.includes('{'), out.textContent);
	out.textContent = '';
	out.focus();
	assert.equal(p.run('CLIPBOARD_PREFILL.untouched()'), true);
	p.run("openIntent({ source: 'selection', output: 'picked' })");
	p.tick(100);
	assert.equal(out.textContent, 'picked');
	assert.equal(p.focused().id, 'e-trig');
}

// A draft opened then left aside is not the hotstring saved next.
{
	const content = JSON.stringify({
		version: 1,
		drafts: [{ at: '2026-01-01T00:00:00.000Z', section: 'a', entry: store.entry('', 'kept') }],
		versions: {}
	});
	const page = store.openEditor(store.library(), content);
	page.all('.draft-open')[0].click();
	page.run("closeModal('entry-modal')");
	store.edit(page, 0, 0, 'changed');
	assert.equal(page.all('.draft-open').length, 1);
}

console.log('[OK] Suggestions, verdicts, prefill and drafts of the hotstring editor.');
