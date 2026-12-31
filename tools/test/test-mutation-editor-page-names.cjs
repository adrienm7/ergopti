// tools/test/test-mutation-editor-page-names.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — Names With a Dollar Sequence
 * DESCRIPTION:
 * A section name, a trigger or a draft holding « $& » is shown as written in
 * every sentence that quotes it. Passed to String.replace as a plain string it
 * was read as a pattern, and the sentence showed « %s » in its place.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload, strings } = require('./lib/mutation-editor-page.cjs');

const NAME = "a $& b $' c";
const said = (key, value = NAME, slot = '%s') =>
	strings['editor.hotstrings.' + key].replace(slot, () => value);

const p = openPage().open(
	payload([
		{ name: 'one', description: NAME, entries: [entry(NAME, 'x')], _exp: true },
		{ name: 'two', entries: [] }
	])
);
p.win.editorStore({
	ok: true,
	content: JSON.stringify({
		version: 1,
		drafts: [{ at: '2026-01-01T00:00:00Z', section: 'one', entry: { output: NAME } }],
		versions: {}
	})
});
const text = (id) => p.byId(id).textContent;
const close = (id) => p.run(`closeModal('${id}')`);
const question = () => {
	const asked = text('confirm-text');
	close('confirm-modal');
	return asked;
};

assert.equal(
	p.byId('dh-0').getAttribute('aria-label'),
	said('move_section', NAME, '{name}'),
	'the move handle'
);
p.click(p.$('.btn-add'), 0);
assert.equal(text('entry-modal-title'), said('add_entry_title'), 'the new form');
close('entry-modal');
p.click(p.$('.trig-lbl'), 0);
assert.equal(text('entry-modal-title'), said('edit_entry_title'), 'the edit form');
close('entry-modal');
p.choose(p.$('.sec-more'), 'delete');
assert.equal(question(), said('confirm_del_section'), 'deleting a section');
p.choose(p.$('.e-more'), 'delete');
assert.equal(question(), said('confirm_del_entry'), 'deleting a hotstring');
p.click(p.$('.draft-del'), 0);
assert.equal(question(), said('confirm_del_entry'), 'deleting a draft');
p.press('dh-0', 'ArrowDown');
assert.equal(
	text('move-status'),
	said('section_moved', NAME, '{name}').replace('{n}', '2').replace('{total}', '2'),
	'where the moved section stands'
);

console.log('hotstring editor quotes names as written');
