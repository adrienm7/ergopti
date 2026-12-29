// tools/test/test-mutation-editor-page-templates.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Templates
 * DESCRIPTION:
 * Runs the whole editor page: the Template box changing commands into tags and
 * back, the preview and refusal under the field, the panel of variables and date
 * tokens, the variable suggestions, and a system that cannot run templates yet.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

const said = (key) => strings['hotstring_template.' + key];
const PANEL_KEY = 'ergopti.hotstring_editor.template_panel_open';

function newForm(options, data) {
	const p = openPage(options).open(payload([{ name: 'a', entries: [], _exp: true }], data));
	p.click(p.$('.btn-add'));
	p.tick(80);
	p.byId('e-trig').textContent = 'x';
	return p;
}
const tickBox = (p) => {
	p.click('cb-template', 0);
};
const field = (p) => p.byId('e-out');
const write = (p, text) => {
	field(p).replaceChildren(p.doc.createTextNode(text));
	p.fire('e-out', 'input', {});
};
const save = (p) => p.click(p.$('#entry-modal button[onclick="saveEntry(false)"]'));
const saved = (p) => p.sent('save').at(-1).sections.a.entries[0];
const preview = (p) =>
	p.byId('tpl-preview').hidden ? null : p.byId('tpl-preview-text').textContent;
const item = (p, id) => p.$(`#tpl-groups [data-item="${id}"]`);
const selected = (p) => p.doc.selection.getRangeAt(0).toString();

// Ticking the box turns commands into tags, clearing it turns them back.
{
	const p = newForm();
	p.type('e-out', 'a{left}b{{}c');
	p.press('e-out', 'Enter');
	assert.equal(p.byId('cmd-help').hidden, false);
	tickBox(p);
	assert.equal(p.byId('cmd-help').hidden, true);
	assert.equal(field(p).textContent, 'a{key:left}b{{c');
	assert.equal(field(p).querySelectorAll('kbd').length, 0);
	assert.equal(field(p).querySelectorAll('br[data-enter]').length, 1);
	assert.equal(p.byId('desc-template').textContent, strings['editor.hotstrings.desc_template_on']);
	tickBox(p);
	assert.equal(p.byId('cmd-help').hidden, false);
	assert.equal(field(p).querySelectorAll('kbd').length, 2);
	save(p);
	assert.equal(saved(p).output, 'a{Left}b{{}c{Enter}');
	assert.ok(!('template' in saved(p)));
}

// The preview follows the text; a refused template says why, and is not saved.
{
	const p = newForm();
	write(p, 'plain');
	assert.equal(preview(p), null, 'no preview without the box');
	tickBox(p);
	assert.equal(preview(p), 'plain');
	write(p, '{upper:ab}');
	assert.equal(preview(p), null);
	assert.equal(p.byId('out-err').classList.contains('on'), true);
	assert.ok(p.byId('out-err').textContent.length > 0);
	save(p);
	assert.equal(p.sent('save').length, 0);
	assert.equal(p.byId('entry-modal').classList.contains('on'), true);
	assert.equal(p.byId('e-out').classList.contains('field-error'), true);
	write(p, '{date}');
	assert.match(preview(p), /\d/);
	assert.equal(p.byId('out-err').textContent, '');
	write(p, '');
	assert.equal(preview(p), null, 'nothing to preview');
	write(p, 'ok{enter}');
	save(p);
	assert.deepEqual([saved(p).template, saved(p).output], [true, 'ok{enter}']);
}

// The panel lists what the registry holds, grouped by family, and counts it.
{
	const p = newForm();
	const groups = p.$$('#tpl-groups .tpl-group');
	assert.ok(groups.length > 4);
	const items = p.$$('#tpl-groups .tpl-item');
	assert.equal(
		p.byId('tpl-count').textContent,
		said('results').replace('%1', String(items.length))
	);
	for (const group of groups) {
		const title = group.querySelector('.tpl-family');
		const id = title.id.replace('tpl-fam-', '');
		assert.equal(title.tagName, 'P');
		assert.equal(title.textContent, said('family.' + id));
		assert.equal(group.querySelector('ul').className, 'tpl-list');
	}
	const clipboard = item(p, 'variable:clipboard');
	assert.equal(clipboard.type, 'button');
	assert.equal(clipboard.className, 'tpl-item');
	assert.equal(clipboard.hasAttribute('aria-disabled'), false);
	assert.equal(clipboard.querySelector('.tpl-syntax').textContent, '{clipboard}');
	assert.equal(clipboard.querySelector('.tpl-help').tagName, 'SMALL');
	assert.ok(clipboard.querySelector('.tpl-help').textContent.length > 0);
	const sample = clipboard.querySelector('.tpl-sample').textContent;
	assert.ok(sample.startsWith(said('example_label') + ' {clipboard} → '), sample);
	assert.equal(clipboard.querySelector('.tpl-avail'), null);
	// Not offered on this system: listed, disabled and said.
	const ask = item(p, 'variable:ask');
	assert.equal(ask.className, 'tpl-item tpl-off');
	assert.equal(ask.getAttribute('aria-disabled'), 'true');
	assert.ok(ask.querySelector('.tpl-avail').textContent.startsWith(said('availability.no')));
	const url = item(p, 'variable:url').querySelector('.tpl-avail').textContent;
	assert.ok(url.startsWith(said('availability.partial') + ' — '), url);
	const example = items
		.find((button) => button.dataset.item.startsWith('example:'))
		.querySelector('.tpl-sample');
	assert.ok(example.textContent.startsWith(said('preview_label') + ' '), example.textContent);
	const filter = item(p, 'filter:upper').querySelector('.tpl-sample');
	assert.equal(filter.dataset.transform, 'upper');
	assert.equal(filter.dataset.example, filter.textContent);
	assert.equal(p.fire(clipboard, 'mousedown', {}).defaultPrevented, true);

	// The search narrows it, and says when nothing matches.
	const box = p.byId('tpl-search');
	const find = (value) => {
		box.value = value;
		p.fire(box, 'input', {});
	};
	find('clipboard');
	assert.ok(p.$$('#tpl-groups .tpl-item').length < items.length);
	assert.ok(item(p, 'variable:clipboard'));
	find('qqqqqq');
	assert.equal(p.$$('#tpl-groups .tpl-item').length, 0);
	assert.equal(p.byId('tpl-count').textContent, said('no_results'));
	find('');
	assert.equal(p.$$('#tpl-groups .tpl-item').length, items.length);
}

// A click inserts the item's snippet at the caret and ticks the box.
{
	const p = newForm();
	p.click(item(p, 'variable:clipboard'), 0);
	assert.equal(p.byId('cb-template').checked, true);
	assert.equal(field(p).textContent, '{clipboard}');
	assert.equal(p.byId('tpl-count').textContent, said('inserted').replace('%1', '{clipboard}'));
	assert.ok(p.focused() === field(p));
	assert.equal(selected(p), '');
	assert.equal(p.byId('e-out-ph').style.display, 'none');
	assert.match(preview(p), /./);
	// Replaces the selection, elsewhere goes at the end.
	const node = field(p).childNodes.find((n) => n.data === '{clipboard}');
	p.caret(node, 0).setEnd(node, 11);
	p.click(item(p, 'variable:user'), 0);
	assert.equal(field(p).textContent, '{user}');
	p.caret(p.byId('e-trig'), 0);
	p.click(item(p, 'variable:host'), 0);
	assert.equal(field(p).textContent, '{user}{host}');
	p.doc.selection.removeAllRanges();
	p.click(item(p, 'variable:os'), 0);
	assert.equal(field(p).textContent, '{user}{host}{os}');
	// An item with a part to fill selects it.
	const chosen = p.read(
		'HOTSTRING_TEMPLATE_REGISTRY.variables.find((v) => v.select && v.os.linux === "yes")'
	);
	p.click(item(p, 'variable:' + chosen.id), 0);
	assert.equal(selected(p), chosen.select);
	// An item this system lacks does nothing.
	const before = field(p).textContent;
	p.click(item(p, 'variable:ask'), 0);
	assert.equal(field(p).textContent, before);
}

// The date tokens, each with the time it prints.
{
	const p = newForm();
	const tokens = p.$$('#tpl-tokens .tpl-token');
	assert.ok(tokens.length > 10);
	const [token, sample] = tokens[0].textContent.split(' → ');
	assert.ok(token && sample);
	assert.equal(tokens[0].type, 'button');
	assert.equal(p.fire(tokens[0], 'mousedown', {}).defaultPrevented, true);
	p.click(tokens[0], 0);
	assert.equal(field(p).textContent, token);
	assert.equal(p.byId('cb-template').checked, true);
	// Built once per opening, not added to.
	p.run("closeModal('entry-modal')");
	p.click(p.$('.btn-add'));
	assert.equal(p.$$('#tpl-tokens .tpl-token').length, tokens.length);
}

// The panel remembers whether it was open, and works without storage.
for (const [stored, open] of [
	['1', true],
	['0', false],
	[undefined, false]
]) {
	const p = newForm({ storage: stored === undefined ? {} : { [PANEL_KEY]: stored } });
	const panel = p.byId('tpl-panel');
	assert.equal(panel.open, open, String(stored));
	panel.open = !open;
	p.fire(panel, 'toggle', {});
	assert.equal(p.win.localStorage.getItem(PANEL_KEY), open ? '0' : '1');
}
{
	const p = openPage().open(payload([{ name: 'a', entries: [], _exp: true }]));
	const refuse = () => {
		throw new Error('refused');
	};
	p.win.localStorage.getItem = p.win.localStorage.setItem = refuse;
	p.click(p.$('.btn-add'));
	p.fire('tpl-panel', 'toggle', {});
	assert.ok(p.$$('#tpl-groups .tpl-item').length > 0);
}

// Variable names are suggested after a brace of a template.
{
	const p = newForm();
	tickBox(p);
	const offered = () => p.byId('ac-popup').children.map((o) => o.textContent);
	p.type('e-out', '{');
	assert.equal(offered().length, 8);
	p.type('e-out', 'clip');
	assert.deepEqual(offered(), ['clipboard'], 'the history is not offered on Linux');
	p.press('e-out', 'Tab');
	assert.equal(field(p).textContent, '{clipboard}');
	assert.equal(p.byId('ac-popup').classList.contains('on'), false);
	write(p, '');
	p.type('e-out', '{ask');
	assert.equal(p.byId('ac-popup').classList.contains('on'), false, 'not offered on this system');
}
// A suggestion applied once the braces are gone inserts nothing.
{
	const p = newForm();
	tickBox(p);
	p.type('e-out', '{clip');
	const option = p.byId('ac-popup').children[0];
	write(p, 'z');
	p.caret(field(p).firstChild, 1);
	p.fire(option, 'mousedown', {});
	assert.equal(field(p).textContent, 'z');
	assert.deepEqual(p.read('templateAcMatches("zzz")'), []);
	p.run('applyTemplateAc("nope")');
	assert.equal(field(p).textContent, 'z');
}

// A system without an executor shows the box and panel disabled, with why.
{
	const p = openPage().open(
		payload([{ name: 'a', entries: [entry('t', '{date}', { template: true })], _exp: true }])
	);
	p.run("HOTSTRING_TEMPLATE_REGISTRY.pending_executors.linux = 'executor'");
	const reason = strings['hotstring_template.reason.executor'] || null;
	p.click(p.$('.trig-lbl'), 0);
	assert.equal(p.byId('cb-template').disabled, true);
	assert.equal(p.byId('cb-template').checked, true);
	assert.equal(p.byId('tpl-pending').hidden, false);
	assert.equal(p.byId('tpl-pending').textContent, reason || '');
	assert.equal(p.byId('tpl-panel').inert, true);
	assert.equal(p.byId('tpl-panel').open, false);
	assert.equal(p.byId('tpl-panel').classList.contains('tpl-disabled'), true);
	assert.equal(p.byId('tpl-search').disabled, true);
	assert.equal(p.byId('tpl-chord-capture').disabled, true);
	assert.equal(p.byId('results-box').hidden, true);
	assert.equal(preview(p), null);
	assert.deepEqual(p.read('templateAcMatches("")'), []);
	write(p, '{upper:x}');
	save(p);
	assert.equal(saved(p).output, '{upper:x}', 'kept as written');
	assert.equal(saved(p).template, true);
	// Back on a system that runs them.
	p.run('delete HOTSTRING_TEMPLATE_REGISTRY.pending_executors.linux');
	p.click(p.$('.trig-lbl'), 0);
	assert.equal(p.byId('cb-template').disabled, false);
	assert.equal(p.byId('tpl-pending').hidden, true);
	assert.equal(p.byId('tpl-pending').textContent, '');
	assert.equal(p.byId('tpl-panel').inert, false);
	assert.equal(p.byId('tpl-panel').classList.contains('tpl-disabled'), false);
	assert.equal(p.byId('tpl-search').disabled, false);
	assert.equal(p.byId('results-box').hidden, false);
}

console.log('hotstring editor writes templates');
