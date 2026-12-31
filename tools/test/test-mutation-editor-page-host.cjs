// tools/test/test-mutation-editor-page-host.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Editor — What the Host Sends
 * DESCRIPTION:
 * Runs the whole editor page: what opened the window (shortcut, palette,
 * selected text, import), a preference changed or the library saved elsewhere
 * while it is open, and the import dialog's way to the library.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openPage, entry, payload } = require('./lib/mutation-editor-page.cjs');

const library = () => [
	{ name: 'a', description: 'Alpha', entries: [entry('one', '1')] },
	{ name: 'b', description: 'Beta', entries: [entry('two', '2')] }
];
const page = (extra, sections = library()) => openPage().open(payload(sections, extra));
const isOpen = (p, id) => p.byId(id).classList.contains('on');
const heading = (p) => p.byId('entry-modal-title').textContent;
const fields = (p) => [p.byId('e-trig').textContent, p.byId('e-out').textContent];

// The shortcut adds to the default section once the page is drawn.
{
	const p = page({ open_mode: 'shortcut', default_section: 'b' });
	p.tick(299);
	assert.equal(isOpen(p, 'entry-modal'), false);
	p.tick(1);
	assert.equal(isOpen(p, 'entry-modal'), true);
	assert.ok(heading(p).includes('Beta'));
}
for (const extra of [
	{ open_mode: 'shortcut' },
	{ open_mode: 'shortcut', default_section: 'gone' },
	{ open_mode: 'menu', default_section: 'b' },
	{ default_section: 'b' }
]) {
	const p = page(extra);
	p.tick(1000);
	assert.equal(isOpen(p, 'entry-modal'), false, JSON.stringify(extra));
	assert.equal(p.wizard.opened, 0);
}
// The tray's import entry opens the wizard.
assert.equal(page({ open_mode: 'import' }).wizard.opened, 1);

// The palette's new hotstring comes with its trigger and text.
{
	const p = page({
		default_section: 'b',
		trigger_char: 'ù',
		intent: { kind: 'create', trigger: 'x★', output: 'a{Left}b★' }
	});
	p.tick(299);
	assert.equal(isOpen(p, 'entry-modal'), false);
	p.tick(1);
	assert.ok(heading(p).includes('Beta'));
	assert.deepEqual(fields(p), ['x★ (ù)', 'aLeftbù']);
	assert.equal(p.byId('e-out-ph').style.display, 'none');
	assert.equal(p.byId('magic-btn').textContent, '★ (ù)');
}
// Without a default section it goes to the first; in shortcut mode it wins.
for (const extra of [
	{},
	{ default_section: 'gone' },
	{ open_mode: 'shortcut', default_section: 'b' }
]) {
	const p = page({ ...extra, intent: { kind: 'create', trigger: 'x', output: 'y' } });
	p.tick(300);
	assert.ok(heading(p).includes(extra.open_mode ? 'Beta' : 'Alpha'), JSON.stringify(extra));
	assert.deepEqual(fields(p), ['x', 'y']);
	p.run("closeModal('entry-modal')");
	p.tick(1000);
	assert.equal(isOpen(p, 'entry-modal'), false, 'one form only');
}
// An existing one opens by its trigger, in whichever section holds it.
for (const [trigger, section] of [
	['one', 'Alpha'],
	['two', 'Beta']
]) {
	const p = page({ intent: { kind: 'edit', trigger } });
	p.tick(299);
	assert.equal(isOpen(p, 'entry-modal'), false);
	p.tick(1);
	assert.ok(heading(p).includes(section), trigger);
	assert.equal(fields(p)[0], trigger);
}
// An intent that says nothing usable leaves the usual opening.
for (const intent of [
	{ kind: 'edit', trigger: 'gone' },
	{ kind: 'create', trigger: 'x' },
	{ kind: 'create', output: 'y' },
	{ kind: 'other', trigger: 'x', output: 'y' },
	{ kind: 'create', trigger: 3, output: 'y' }
]) {
	const p = page({ intent });
	p.tick(1000);
	assert.equal(isOpen(p, 'entry-modal'), false, JSON.stringify(intent));
	const q = page({ intent, open_mode: 'shortcut', default_section: 'b' });
	q.tick(300);
	assert.equal(isOpen(q, 'entry-modal'), true, 'the shortcut still adds: ' + intent.kind);
	assert.deepEqual(fields(q), ['', '']);
}
{
	const p = page({ intent: { kind: 'create', trigger: 'x', output: 'y' } }, []);
	p.tick(1000);
	assert.equal(isOpen(p, 'entry-modal'), false, 'nowhere to put it');
}
// A selection is taken as the replacement; the caret goes to the trigger.
{
	const p = page({
		open_mode: 'shortcut',
		default_section: 'b',
		intent: { source: 'selection', output: 'picked' }
	});
	p.tick(300);
	assert.ok(heading(p).includes('Beta'));
	assert.deepEqual(fields(p), ['', 'picked']);
}

/** The display on the screen, and whether the form is chosen beside the list. */
const shown = (p) => [p.doc.body.dataset.view, p.byId('side-form').checked];

// A preference changed by the host redraws without touching the open form.
{
	const p = page({ trigger_char: '!' });
	p.click(p.$('.caret'));
	p.click(p.$('.btn-add'));
	p.byId('e-trig').textContent = 'typed';
	p.win.updatePreferences();
	p.win.updatePreferences(null);
	p.win.updatePreferences({
		view: 'text',
		side_form: false,
		auto_close: true,
		default_section: 'b'
	});
	assert.equal(p.byId('magic-btn').textContent, '★ (!)', 'the magic key is kept');
	assert.deepEqual(shown(p), ['text', false]);
	assert.equal(p.byId('e-trig').textContent, 'typed');
	assert.equal(isOpen(p, 'entry-modal'), true);
	assert.deepEqual(p.read('[autoClose, defaultSec]'), [true, 'b']);
	p.win.updatePreferences({ trigger_char: '?' });
	assert.equal(p.byId('magic-btn').textContent, '★ (?)');
	// The open form says which key now expands at once, before any box is touched.
	assert.ok(p.byId('desc-auto').textContent.includes('★ (?)'), p.byId('desc-auto').textContent);
	p.win.updateData(p.read(`(${JSON.stringify(payload(library(), { trigger_char: 'ç' }))})`));
	assert.ok(p.byId('desc-auto').textContent.includes('★ (ç)'), p.byId('desc-auto').textContent);
	assert.equal(p.byId('e-trig').textContent, 'typed');
	assert.deepEqual(shown(p), ['list', true]);
	assert.deepEqual(p.read('[autoClose, defaultSec]'), [false, null]);
}
// What the first payload sets, or its defaults.
{
	const set = page({ view: 1, auto_close: 1, default_section: 'b', open_mode: 'x' });
	const read = (p) => [...shown(p), ...p.read('[autoClose, defaultSec, openMode]')];
	assert.deepEqual(read(set), ['list', true, true, 'b', 'x']);
	assert.deepEqual(read(page()), ['list', true, false, null, 'menu']);
	const bare = openPage().open({ sections: [], platform: 'linux' });
	assert.deepEqual(bare.read('[TRIGGER_CHAR, STAR]'), ['★', '★']);
}

/** The library as the host sends it after another window saved it. */
const update = (p, sections, extra = {}) =>
	p.win.updateData(p.read(`(${JSON.stringify(payload(sections, extra))})`));

// The library saved elsewhere replaces the list; open sections stay open.
{
	const p = page({ default_priority: 5 });
	p.click(p.$('.caret'));
	update(
		p,
		[
			{ name: 'a', description: 'Alpha', entries: [entry('new', 'n')] },
			{ name: 'c', description: 'Gamma', entries: [entry('z', 'z')] }
		],
		{ view: 'text', side_form: false, auto_close: true, default_section: 'c', default_priority: 8 }
	);
	assert.deepEqual(
		p.$$('.trig-lbl').map((b) => b.textContent),
		['new']
	);
	assert.deepEqual([...shown(p), ...p.read('[autoClose, defaultSec]')], ['text', false, true, 'c']);
	assert.equal(p.byId('e-prio').placeholder, '8');
	assert.equal(p.sent('save').length, 0);
	update(p, library(), { trigger_char: '§' });
	assert.equal(p.byId('magic-btn').textContent, '★ (§)');
	assert.equal(p.byId('e-prio').placeholder, '');
	assert.deepEqual(
		[...shown(p), ...p.read('[autoClose, defaultSec]')],
		['list', true, false, null]
	);
	update(p, library());
	assert.equal(p.byId('magic-btn').textContent, '★', 'the host states it again');
}
{
	const p = page();
	p.win.updateData(p.read('({ platform: "linux" })'));
	assert.equal(p.byId('empty').style.display, 'block');
	update(p, library());
	assert.equal(p.$$('.sec-card').length, 2);
}

// The import dialog reads and replaces the library through its port.
{
	const p = page({ row_identity: true, import_detected: [{ id: 'x', path: 'p' }] });
	const port = p.win.HotstringEditorPort;
	assert.equal(Object.isFrozen(port), true);
	assert.ok(port.data() === p.run('D'));
	assert.equal(port.platform(), 'linux');
	assert.deepEqual(p.read('HotstringEditorPort.importDetected()'), [{ id: 'x', path: 'p' }]);
	assert.equal(port.t('common.delete'), p.strings['common.delete']);
	assert.equal(port.t('no.such.key'), null);
	assert.ok(port.compare({ trigger: 'a' }, { trigger: 'b' }) < 0);
	port.openModal('msg-modal');
	assert.equal(isOpen(p, 'msg-modal'), true);
	port.closeModal('msg-modal');
	assert.equal(isOpen(p, 'msg-modal'), false);
	p.click(p.$('.caret'));
	p.win.next = p.read(
		JSON.stringify({
			sections: [
				{ name: 'a', entries: [{ trigger: 'i', output: 'i', origin_id: 'old' }] },
				{ name: 'n', entries: [{ trigger: 'j', output: 'j' }] },
				{ name: 'e' }
			]
		})
	);
	p.run('HotstringEditorPort.replace(next)');
	const sent = p.sent('save').at(-1);
	assert.deepEqual(sent.sections_order, ['a', 'n', 'e']);
	assert.equal(sent.sections.a.entries[0].origin_id, 'old');
	assert.equal(sent.sections.n.entries[0].origin_id, 'new:1');
	assert.deepEqual(
		p.$$('.trig-lbl').map((b) => b.textContent),
		['i'],
		'the open section stays open'
	);
	assert.equal(port.pickFiles(), false);
	assert.equal(port.hostPicksFiles(), false);
	assert.equal(p.sent('import_pick').length, 0);
}
// Without row identities none is given; a host that picks files is asked.
{
	const p = page({ file_picker: true, import_detected: 'x' });
	const port = p.win.HotstringEditorPort;
	assert.deepEqual(p.read('HotstringEditorPort.importDetected()'), []);
	assert.equal(port.hostPicksFiles(), true);
	assert.equal(port.pickFiles(), true);
	assert.deepEqual(p.sent('import_pick'), [{}]);
	p.win.next = p.read('({ sections: [{ name: "n", entries: [{ trigger: "j" }] }] })');
	p.run('HotstringEditorPort.replace(next)');
	assert.ok(!('origin_id' in p.sent('save').at(-1).sections.n.entries[0]));
}
// A page whose host did not state its system cannot offer variables.
{
	const p = openPage();
	assert.throws(() => p.run('hostOs()'), /did not state its platform/);
}

console.log('hotstring editor follows its host');
