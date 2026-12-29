// tools/test/test-mutation-editor-store-s4-survivors.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Store, Ties and Partial Files
 * DESCRIPTION:
 * The real editor page over store files its own gestures rarely build: a
 * trigger with an empty list of versions, versions recorded at the same instant,
 * several drafts, and a draft with a trigger or without a replacement.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openEditor, library, entry, edit } = require('./lib/mutation-editor-store-page.cjs');

const AT = '2026-01-01T10:00:00.000Z';
const version = (output) => ({ at: AT, entry: entry('x', output) });
const content = (drafts, versions) => JSON.stringify({ version: 1, drafts, versions });
const draft = (output, more) => ({ at: AT, section: 'a', entry: entry('', output, more) });
const numbered = (count) =>
	Object.fromEntries(
		Array.from({ length: count }, (_, i) => [`t${String(i).padStart(3, '0')}`, [version('v')]])
	);
const shown = (page) => page.all('.draft-open').map((button) => button.textContent);
const kept = (page) => page.written().drafts.map((item) => item.entry.output);

// Nothing is sorted while the 500 triggers fit: an empty list is left alone.
{
	const versions = { ...numbered(498), empty: [] };
	const page = openEditor(library(), content([], versions));
	edit(page, 0, 0, 'new');
	const written = page.written().versions;
	assert.equal(Object.keys(written).length, 500);
	assert.deepEqual(written.empty, []);
}

// Among triggers changed at the same instant, the one stored first goes first.
{
	const page = openEditor(library(), content([], numbered(500)));
	edit(page, 0, 0, 'new');
	const triggers = Object.keys(page.written().versions);
	assert.equal(triggers.length, 500);
	assert.deepEqual(
		Object.keys(numbered(500)).filter((trigger) => !triggers.includes(trigger)),
		['t000']
	);
}

// A rename onto a trigger with versions of the same instant keeps those first.
{
	const versions = { 'adr★': [version('of the old name')], 'new★': [version('of the new name')] };
	const page = openEditor(library(), content([], versions));
	page.now('2026-01-05T10:00:00.000Z');
	page.run('showEditEntry(0, 0)');
	page.type('e-trig', 'new★');
	page.save();
	assert.deepEqual(
		page.written().versions['new★'].map((item) => item.entry.output),
		['street', 'of the new name', 'of the old name']
	);
}

// Saving a reopened draft again replaces that draft alone.
{
	const page = openEditor(library(), content([draft('one'), draft('two'), draft('three')], {}));
	page.all('.draft-open')[0].click();
	page.type('e-out', 'one again');
	page.byId('save-draft').click();
	assert.deepEqual(kept(page), ['one again', 'two', 'three']);
}

// Removing a draft removes that one alone.
{
	const page = openEditor(library(), content([draft('one'), draft('two'), draft('three')], {}));
	page.all('.draft-del')[0].click();
	page.byId('confirm-ok').click();
	assert.deepEqual(kept(page), ['two', 'three']);
	assert.deepEqual(shown(page), ['two', 'three']);
}

// A reopened draft brings its trigger with it.
{
	const page = openEditor(library(), content([draft('later', { trigger: 'ltr' })], {}));
	page.all('.draft-open')[0].click();
	assert.equal(page.run("serializeTrigEditor(document.getElementById('e-trig'))"), 'ltr');
}

// A draft without a replacement is listed as an empty one.
{
	const bare = { at: AT, section: 'a', entry: { trigger: '' } };
	const page = openEditor(library(), content([bare], {}));
	assert.deepEqual(shown(page), ['']);
}

console.log('hotstring editor store: ties and partial files OK');
