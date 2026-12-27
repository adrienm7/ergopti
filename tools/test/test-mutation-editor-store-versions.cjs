// tools/test/test-mutation-editor-store-versions.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor Earlier Versions
 * DESCRIPTION:
 * The real editor page records what each save replaced, keeps the latest
 * versions of the hotstrings changed last, moves them with a renamed trigger,
 * lists them in the form and puts one back without saving.
 * ==============================================================================
 */

'use strict';

// The listed dates are local; a fixed zone keeps them comparable.
process.env.TZ = 'UTC';

const assert = require('node:assert/strict');
const {
	openEditor,
	library,
	entry,
	edit,
	STRINGS
} = require('./lib/mutation-editor-store-page.cjs');

const versionsOf = (page, trigger) => (page.written().versions[trigger] || []).map((v) => v.entry);
const outputs = (page, trigger) => versionsOf(page, trigger).map((e) => e.output);
const at = (day) => `2026-01-${String(day).padStart(2, '0')}T10:00:00.000Z`;
const version = (day, output, trigger) => ({ at: at(day), entry: entry(trigger || 'x', output) });
const content = (versions) => JSON.stringify({ version: 1, drafts: [], versions });
const writes = (page) => page.sent('store_write').length;

/** Gives the hotstring of a row another trigger and saves. */
function rename(page, si, ei, trigger) {
	page.run(`showEditEntry(${si}, ${ei})`);
	page.type('e-trig', trigger);
	page.save();
}

/** Deletes a hotstring the way the list does, confirmation included. */
function remove(page, si, ei) {
	page.run(`delEntry(${si}, ${ei})`);
	page.byId('confirm-ok').click();
}

// ====================================
// ====================================
// ======= 1/ What is recorded ========
// ====================================
// ====================================

{
	const data = library();
	data.row_identity = true;
	data.sections[0]._exp = true;
	Object.assign(data.sections[0].entries[0], { origin_id: 'one', _exp: true });
	const page = openEditor(data);
	page.now(at(5));
	edit(page, 0, 0, 'First');
	assert.deepEqual(page.written().versions, {
		'adr★': [{ at: at(5), entry: entry('adr★', 'street') }]
	});
	assert.deepEqual(
		Object.keys(versionsOf(page, 'adr★')[0]),
		Object.keys(entry('adr★', 'street')).sort(),
		'the page keeps its own fields out, the others in a steady order'
	);
	const count = writes(page);
	page.run('persist()');
	assert.equal(writes(page), count, 'a save that changes nothing records nothing');

	page.run('showAddEntry(1)');
	page.type('e-trig', 'brand');
	page.type('e-out', 'new');
	page.save();
	assert.equal(writes(page), count, 'a new hotstring has no former state');

	page.now(at(6));
	remove(page, 0, 1);
	assert.deepEqual(outputs(page, 'sig★'), ['me'], 'a deleted one keeps what it was');
	assert.equal(page.written().versions['sig★'][0].at, at(6));
	assert.deepEqual(Object.keys(page.written().versions).sort(), ['adr★', 'sig★']);
}

// A hotstring saved from the form without an action keeps no empty action in its versions.
{
	const page = openEditor(library());
	page.now(at(6));
	edit(page, 0, 0, 'First');
	page.now(at(7));
	edit(page, 0, 0, 'Second');
	const saved = versionsOf(page, 'adr★').find((e) => e.output === 'First');
	assert.ok(saved, JSON.stringify(versionsOf(page, 'adr★')));
	assert.ok(!('action' in saved), JSON.stringify(saved));
}
{
	// Of two equal triggers the first one fires: it alone has a history.
	const data = library();
	data.sections[1].entries.push(entry('adr★', 'second'));
	data.sections.push({ name: 'c', description: 'Ccc' });
	const page = openEditor(data);
	page.run('D.sections[1].entries[1].output = "changed"; persist()');
	assert.equal(writes(page), 0);
	page.run('D.sections[0].entries[0].output = "changed"; persist()');
	assert.deepEqual(outputs(page, 'adr★'), ['street']);
}
{
	// A state already listed first is not listed twice.
	const kept = { 'adr★': [{ at: at(1), entry: versionShape('adr★', 'street') }] };
	const page = openEditor(library(), content(kept));
	edit(page, 0, 0, 'First');
	assert.equal(writes(page), 0, 'it is already there');
	edit(page, 0, 0, 'Second');
	assert.deepEqual(outputs(page, 'adr★'), ['First', 'street']);
}
{
	// Names an object has of its own are triggers like any other.
	const data = { sections: [{ name: 'a', entries: [entry('constructor', 'c')] }] };
	const page = openEditor(data);
	page.run('showEditEntry(0, 0)');
	assert.equal(page.byId('versions').hidden, true);
	edit(page, 0, 0, 'd');
	assert.deepEqual(outputs(page, 'constructor'), ['c']);
}
{
	// Before the file is known nothing is kept, and the next save compares with the last one.
	const page = openEditor(library(), null);
	edit(page, 0, 0, 'First');
	assert.equal(writes(page), 0);
	page.store('');
	edit(page, 0, 0, 'Second');
	assert.deepEqual(outputs(page, 'adr★'), ['First']);
}

/** A version's entry as the page records it: its fields in name order. */
function versionShape(trigger, output) {
	const whole = entry(trigger, output);
	return Object.fromEntries(
		Object.keys(whole)
			.sort()
			.map((key) => [key, whole[key]])
	);
}

// ====================================
// ====================================
// ======= 2/ Bounds ==================
// ====================================
// ====================================

{
	const page = openEditor();
	assert.equal(page.window.EDITOR_STORE.VERSIONS_PER_ENTRY, 20);
	for (let i = 1; i <= 23; i++) {
		page.run(`D.sections[0].entries[0].output = 'v${i}'; persist()`);
	}
	const list = outputs(page, 'adr★');
	assert.equal(list.length, 20);
	assert.equal(list[0], 'v22', 'the latest first');
	assert.equal(list[19], 'v3', 'the oldest ones go');
}
{
	// 500 triggers keep versions: the ones changed longest ago give way.
	const versions = {};
	const DAY_MS = 86400000;
	const stamp = (i) => new Date(Date.UTC(2000, 0, 1) + i * DAY_MS).toISOString();
	// Written out of date order, so that only the dates can decide.
	for (let i = 0; i < 499; i++) {
		const n = (i * 7 + 3) % 499;
		versions['t' + n] = [{ at: stamp(n), entry: {} }];
	}
	const page = openEditor(library(), content(versions));
	edit(page, 0, 0, 'First');
	assert.equal(Object.keys(page.written().versions).length, 500, 'all 500 fit');
	assert.ok('t0' in page.written().versions);
	edit(page, 0, 1, 'First');
	const left = Object.keys(page.written().versions);
	assert.equal(left.length, 500);
	assert.ok(!left.includes('t0'), 'the oldest trigger goes');
	assert.ok(left.includes('t1') && left.includes('adr★') && left.includes('sig★'));
}

// ====================================
// ====================================
// ======= 3/ Renaming ================
// ====================================
// ====================================

{
	const page = openEditor(library(), content({ 'adr★': [version(1, 'oldest', 'adr★')] }));
	page.now(at(9));
	rename(page, 0, 0, 'home');
	assert.deepEqual(outputs(page, 'home'), ['street', 'oldest']);
	assert.ok(!('adr★' in page.written().versions));
}
{
	// The versions a deleted trigger left are merged, the latest first, and capped.
	const former = [];
	for (let day = 25; day >= 7; day--) former.push(version(day, 'gone' + day, 'home'));
	const own = [version(16, 'mine', 'adr★')];
	const page = openEditor(library(), content({ home: former, 'adr★': own }));
	page.now(at(6));
	rename(page, 0, 0, 'home');
	const list = outputs(page, 'home');
	assert.equal(list.length, 20);
	assert.equal(list[0], 'gone25');
	assert.equal(list.at(-1), 'gone7');
	assert.ok(!list.includes('street'), 'the oldest of the two histories gives way');
	assert.ok(list.indexOf('mine') > list.indexOf('gone17'), 'sorted by date');
	assert.ok(list.indexOf('mine') < list.indexOf('gone15'), 'sorted by date');
}
{
	const older = content({ early: [version(1, 'one')], later: [version(3, 'three')] });
	const page = openEditor(library(), older);
	page.run("EDITOR_STORE.renamed('later', 'early')");
	assert.deepEqual(outputs(page, 'early'), ['three', 'one']);
	page.run("EDITOR_STORE.renamed('early', 'fresh')");
	assert.deepEqual(outputs(page, 'fresh'), ['three', 'one']);
	const count = writes(page);
	page.run("EDITOR_STORE.renamed('fresh', 'fresh')");
	page.run("EDITOR_STORE.renamed('never', 'fresh')");
	page.run("EDITOR_STORE.renamed('constructor', 'fresh')");
	assert.equal(writes(page), count, 'nothing to move, nothing written');
	page.run("EDITOR_STORE.renamed('fresh', 'constructor')");
	assert.deepEqual(outputs(page, 'constructor'), ['three', 'one']);
}
{
	// The trigger still in use keeps its versions.
	const data = library();
	data.sections[1].entries.push(entry('adr★', 'twin'));
	const page = openEditor(data, content({ 'adr★': [version(1, 'one', 'adr★')] }));
	rename(page, 0, 0, 'home');
	assert.deepEqual(outputs(page, 'adr★'), ['street', 'one']);
	assert.ok(!('home' in page.written().versions));
}
{
	const page = openEditor(library(), null);
	page.run("EDITOR_STORE.renamed('adr★', 'home')");
	assert.equal(writes(page), 0);
}

// ====================================
// ====================================
// ======= 4/ In the form =============
// ====================================
// ====================================

{
	const former = entry('old★', '★ first', { is_word: false, priority: 7 });
	const action = { trigger: 'adr★', action: 'run' };
	const kept = {
		'adr★': [
			{ at: '2026-01-02T15:04:00.000Z', entry: former },
			{ at: '2025-12-31T08:30:00.000Z', entry: action }
		]
	};
	const page = openEditor({ trigger_char: 'ù', ...library() }, content(kept));
	const box = page.byId('versions');
	page.run('showEditEntry(0, 0)');
	assert.equal(box.hidden, false);
	assert.equal(box.open, false, 'the list starts folded');
	assert.equal(page.byId('versions-title').textContent, 'Earlier versions (2)');
	const items = page.all('#versions-list li');
	assert.equal(items.length, 2);
	assert.deepEqual(
		items[0].children.map((child) => child.localName),
		['time', 'samp', 'button']
	);
	const [time, sample, button] = items[0].children;
	assert.equal(time.getAttribute('datetime') || time.dateTime, '2026-01-02T15:04:00.000Z');
	assert.equal(time.textContent, '2 janv. 2026, 15:04', 'in the page’s language');
	assert.equal(sample.textContent, 'old★ (ù) → ★ (ù) first');
	assert.equal(items[1].children[1].textContent, 'adr★ (ù) → ');
	assert.equal(button.type, 'button');
	assert.equal(button.className, 'btn btn-sm btn-s');
	assert.equal(button.textContent, STRINGS['editor.hotstrings.versions_restore']);
	assert.equal(button.getAttribute('aria-label'), 'Put back in the form — 2 janv. 2026, 15:04');

	const saves = page.sent('save').length;
	button.click();
	assert.equal(page.byId('e-out').textContent, 'ù first', 'as the field types the key');
	assert.equal(page.byId('cb-word').checked, false);
	assert.equal(page.byId('e-prio').value, '7');
	assert.equal(page.byId('e-trig').textContent, 'adr★ (ù)', 'the trigger stays the edited one');
	assert.equal(page.document.activeElement.id, 'e-out');
	assert.equal(page.sent('save').length, saves, 'nothing is written before the user saves');

	box.open = true;
	page.run('showEditEntry(0, 0)');
	assert.equal(box.open, false);
	page.run('showEditEntry(0, 1)');
	assert.equal(box.hidden, true, 'another hotstring has none');
	assert.equal(page.all('#versions-list li').length, 0);
	page.run('showEditEntry(0, 0)');
	page.run('showAddEntry(0)');
	assert.equal(box.hidden, true, 'a new one has none');
}
{
	const page = openEditor(library(), '{ broken');
	page.run('showEditEntry(0, 0)');
	assert.equal(page.byId('versions').hidden, true);
}

console.log('[OK] hotstring editor: earlier versions are kept, moved, listed and put back');
