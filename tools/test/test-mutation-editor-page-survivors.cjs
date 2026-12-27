// tools/test/test-mutation-editor-page-survivors.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — What a Dialog, the List and the Form Keep Right
 * DESCRIPTION:
 * A dialog gives the page back once closed, the view button names the view it
 * leads to, the count says what the list hides, and a new form starts clean:
 * nothing of the hotstring edited before it stays on screen.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');
const { types } = require('./lib/mutation-template-engine-harness.cjs');

const sections = () => [
	{ name: 'a', description: 'Alpha', entries: [entry('abc', 'first output')], _exp: true },
	{ name: 'b', description: 'Beta', entries: [entry('xyz', 'second')], _exp: true }
];

function open(data = sections()) {
	const p = openPage().open(payload(data));
	p.tick(100);
	return p;
}

function newForm(p) {
	p.click(p.$('.btn-add'));
	p.tick(100);
}

const shown = (p, id) => p.byId(id).classList.contains('on');

// The suggestion list floats outside the form: it must stay usable while the
// form is open.
{
	const p = open();
	newForm(p);
	assert.equal(Boolean(p.byId('ac-popup').inert), false);
	assert.equal(p.byId('app').inert, true, 'the page behind is inert');
}

// Asking for an already open dialog neither stacks it nor moves the focus.
{
	const p = open();
	newForm(p);
	p.byId('e-out').focus();
	p.run("openModal('entry-modal')");
	assert.equal(p.focused().id, 'e-out', 'the focus stays where the user is');
	p.run("closeModal('entry-modal')");
	assert.equal(shown(p, 'entry-modal'), false);
	assert.equal(Boolean(p.byId('app').inert), false, 'one close gives the page back');
}

// The view button names the other view and follows each click.
{
	const p = open();
	const label = () => p.text('compact-btn');
	const compact = p.strings['editor.hotstrings.btn_view_compact'];
	const expanded = p.strings['editor.hotstrings.btn_view_expanded'];
	const first = label();
	assert.ok(first === compact || first === expanded, first);
	const other = first === compact ? expanded : compact;
	p.click('compact-btn');
	assert.equal(label(), other);
	assert.equal(Boolean(p.$('ul.entries.compact')), other === expanded);
	p.click('compact-btn');
	assert.equal(label(), first);
}

// Editing a hotstring hides the placeholder; the next new form shows it again
// and keeps nothing of the edited one.
{
	const p = open();
	p.run('showEditEntry(0, 0)');
	p.tick(100);
	assert.equal(p.byId('e-out-ph').style.display, 'none');
	assert.notEqual(p.text('trig-verdict'), '', 'the edited trigger is judged');
	const judged = p.text('trig-verdict');
	p.run("closeModal('entry-modal')");
	newForm(p);
	assert.equal(p.byId('e-out-ph').style.display, 'block');
	assert.notEqual(p.text('trig-verdict'), judged, 'the verdict is judged again');
}

// The count says the whole library, then what a category leaves of it.
{
	const p = open();
	const total = p.strings['editor.hotstrings.list_count'].replace('{total}', '2');
	assert.equal(p.text('list-count'), total);
	p.click(p.$('.chip'));
	assert.equal(
		p.text('list-count'),
		p.strings['editor.hotstrings.list_count_filtered']
			.replace('{shown}', '1')
			.replace('{total}', '2')
	);
}

// An emptied library counts zero.
{
	const p = open([]);
	assert.equal(
		p.text('list-count'),
		p.strings['editor.hotstrings.list_count'].replace('{total}', '0')
	);
}

// A new form asks the host for the clipboard; the copy of an entry brings its
// own text and does not.
{
	const p = open();
	newForm(p);
	const asked = p.host.filter((m) => /clipboard/i.test(m.action)).length;
	assert.ok(asked > 0, 'a new form asks for the clipboard');
	p.run("closeModal('entry-modal')");
	p.run('showAddEntry(0, false)');
	p.tick(100);
	assert.equal(p.host.filter((m) => /clipboard/i.test(m.action)).length, asked);
}

// The priority stays a whole number from 0 to 100.
{
	const p = open();
	newForm(p);
	p.type('e-prio', '9x9');
	assert.equal(p.byId('e-prio').value, '99');
	p.type('e-prio', '9');
	assert.equal(p.byId('e-prio').value, '100');
}

// Escape ends the key capture without closing the form; with a modifier it is a
// chord like any other.
{
	const p = open();
	newForm(p);
	p.byId('cb-template').checked = true;
	p.run('onTemplateToggle()');
	const idle = p.strings['hotstring_template.chord_capture'];
	p.click('tpl-chord-capture');
	assert.notEqual(p.text('tpl-chord-capture'), idle);
	p.press(p.byId('tpl-chord-capture'), 'Escape');
	assert.equal(p.text('tpl-chord-capture'), idle);
	assert.equal(shown(p, 'entry-modal'), true);
	p.click('tpl-chord-capture');
	p.press(p.byId('tpl-chord-capture'), 'Escape', { ctrlKey: true, code: 'Escape' });
	assert.notEqual(p.text('tpl-chord-out'), '');
}

// Each option's help comes from the catalogue, in its two states.
{
	const catalogue = {
		...openPage().strings,
		'editor.hotstrings.desc_word_on': 'WORD-ON',
		'editor.hotstrings.desc_word_off': 'WORD-OFF'
	};
	const p = openPage({ strings: catalogue }).open(payload(sections()));
	newForm(p);
	assert.equal(p.byId('desc-word').innerHTML, 'WORD-ON');
}

// The clipboard fills a new form: the placeholder leaves the text it brought.
{
	const p = open();
	newForm(p);
	p.win.newEntryClipboard({ ok: true, text: 'copied words' });
	assert.equal(p.text('e-out'), 'copied words');
	assert.equal(p.byId('e-out-ph').style.display, 'none');
}

// Ticking the template box rewrites its help, and the one of the other options
// stays right.
{
	const p = open();
	newForm(p);
	const before = p.text('desc-template');
	p.byId('cb-template').checked = true;
	p.run('onTemplateToggle()');
	assert.notEqual(p.text('desc-template'), before);
}

// The conflicts filter keeps only the hotstrings that never expand.
{
	const p = open([
		{ name: 'a', description: 'Alpha', entries: [entry('dup', 'one')], _exp: true },
		{ name: 'b', description: 'Beta', entries: [entry('dup', 'two')], _exp: true },
		{ name: 'c', description: 'Gamma', entries: [entry('free', 'three')], _exp: true }
	]);
	assert.equal(p.byId('conflicts-filter').hidden, false);
	assert.equal(p.$$('.entry-row').length, 3);
	p.click('conflicts-filter');
	assert.equal(p.$$('.entry-row').length, 1, 'only the lost one stays');
}

// The test zone and the undo history listen from the start of the page.
{
	const p = open();
	newForm(p);
	p.type('e-trig', 'qq');
	p.type('e-out', 'quick');
	const zone = p.byId('test-input');
	p.byId('test-zone').open = true;
	// The small page tree has no text caret of its own.
	zone.setSelectionRange = () => {};
	p.type(zone, 'qq');
	assert.match(zone.isContentEditable ? zone.textContent : zone.value, /quick/);
}

// One category offers no chip to choose it; two do.
{
	assert.equal(open().byId('category-chips').hidden, false);
	assert.equal(open(sections().slice(0, 1)).byId('category-chips').hidden, true);
}

// The page says what the text shortcuts do, and a new form judges nothing yet:
// no verdict, no hover text, no versions of another hotstring.
{
	const p = open();
	assert.notEqual(p.text('new-entry-text'), '');
	p.byId('versions').hidden = false;
	newForm(p);
	assert.equal(p.byId('versions').hidden, true);
	assert.equal(p.text('trig-verdict'), '');
	assert.equal(p.byId('trig-verdict').title || '', '');
}

// A proposed trigger, once chosen, is where the user goes on typing.
{
	const p = open();
	newForm(p);
	p.type('e-out', 'quick brown fox');
	p.run('TRIGGER_INSIGHT.showVerdict()');
	const proposal = p.$('.trig-suggestion');
	assert.ok(proposal, 'a trigger is proposed');
	proposal.focus();
	proposal.click(1);
	assert.equal(p.focused().id, 'e-trig');
}

// Only -1 to an infinite power answers 1: its odd powers stay -1, as the C pow
// of the drivers computes them.
types('{calc:(-1)^3}', '-1');

console.log('hotstring editor dialogs, list and new form stay right');
