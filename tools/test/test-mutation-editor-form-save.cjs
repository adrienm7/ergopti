// tools/test/test-mutation-editor-form-save.cjs

/**
 * ==============================================================================
 * MODULE: Hotstring Entry Form Saving
 * DESCRIPTION:
 * Saving a hotstring (hotstring_editor/entry_form.js): an empty field or a wrong
 * template is refused with the focus on it, a taken trigger asks first, and what
 * is saved takes its place in the sorted section.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const { openForm, plain } = require('./lib/mutation-editor-form-page.cjs');

const library = () => ({
	sections: [
		{
			name: 'one',
			description: 'First <one> $&',
			entries: [
				{ trigger: 'bb', output: 'B' },
				{ trigger: 'dd', output: 'D' }
			]
		},
		{ name: 'two', entries: [{ trigger: 'cc', output: 'C' }] },
		{ name: 'bare' }
	]
});

/** The form over a library, at section `si` and entry `ei` (null: a new one). */
function editing(si, ei, typed = {}, seed = {}) {
	const page = openForm(seed);
	const { sandbox, log, world } = page;
	const note =
		(name) =>
		(...args) =>
			log.push([name, ...args.map(plain)]);
	Object.assign(sandbox, {
		D: library(),
		edEntry: { si, ei },
		rowIdentityMode: false,
		nextNewRowId: 0,
		openMode: 'window',
		autoClose: false,
		EDIT_FOCUS_DELAY_MS: 42,
		persist: note('persist'),
		EDITOR_STORE: { renamed: note('renamed'), formSaved: note('formSaved') },
		setFieldError: note('fieldError'),
		closeModal: note('closeModal'),
		toLua: note('toLua'),
		resetEntryForm: note('resetEntryForm'),
		focusUnlessMoved: (focus, delay) => {
			log.push(['focusLater', delay]);
			focus();
		},
		hostOs: () => 'linux',
		templatePendingReason: () => world.pending ?? null,
		templateModel: () => ({
			validate: (output, os) => {
				log.push(['validate', output, os]);
				return world.check ?? { ok: true };
			},
			describeRefusal: (check, t) => 'refused:' + check.reason + ' ' + t('k')
		}),
		resultRefusal: (output) => {
			log.push(['resultRefusal', output]);
			return world.refusal ?? null;
		},
		showConfirm: (text, ok, options) => (page.confirm = { text, ok, options }),
		toShown: (text) => text.replace('~', 'NBSP'),
		ThemeTokens: { color: (name) => 'color(' + name + ')' }
	});
	page.el('e-trig').value = typed.trigger ?? 'aa';
	page.el('e-out').value = typed.output ?? 'A';
	page.el('cb-enabled').checked = typed.enabled !== false;
	page.triggers = (i) => Array.from(sandbox.D.sections[i].entries, (e) => e.trigger);
	page.refused = () => page.calls('fieldError');
	page.saved = () => page.calls('persist').length;
	return page;
}

/** Saves, expecting a refusal on `field`, with the focus moved there afterwards. */
function refusal(page, field, errorId, message) {
	page.sandbox.saveEntry(false);
	assert.deepEqual(page.refused(), [[field, errorId, message]]);
	assert.equal(page.saved(), 0);
	assert.deepEqual(page.calls('closeModal'), [], 'the form stays open');
	assert.notEqual(page.found.focused?.id, field, 'the focus waits for the click to end');
	assert.deepEqual(page.timers.delays(), [0]);
	page.timers.run();
	assert.equal(page.found.focused.id, field);
}

// Empty fields.
refusal(
	editing(0, null, { trigger: '' }),
	'e-trig',
	'trig-err',
	'T:editor.hotstrings.err_trigger_empty'
);
refusal(
	editing(0, null, { trigger: '' }, { translated: false }),
	'e-trig',
	'trig-err',
	'The trigger is required.'
);
refusal(
	editing(0, null, { output: ' \n ' }),
	'e-out',
	'out-err',
	'T:editor.hotstrings.err_output_empty'
);
refusal(
	editing(0, null, { output: '' }, { translated: false }),
	'e-out',
	'out-err',
	'The replacement is required.'
);
{
	const page = editing(0, null, { output: '' });
	page.el('e-action').value = 'a:lock';
	page.sandbox.saveEntry(false);
	assert.equal(page.saved(), 1, 'an entry that runs an action may type nothing');
	assert.equal(page.calls('clearEntryErrors').length, 1);
}

// A wrong template is named; nothing is checked while the parser is not ready.
{
	const page = editing(0, null, {}, { template: true, check: { ok: false, reason: 'x' } });
	refusal(page, 'e-out', 'out-err', 'refused:x T:k');
	assert.deepEqual(page.calls('validate'), [['A', 'linux']]);
	assert.deepEqual(page.calls('resultRefusal'), []);
}
refusal(
	editing(0, null, {}, { template: true, resultCount: 1, refusal: 'no draw' }),
	'e-out',
	'out-err',
	'no draw'
);
{
	const page = editing(0, null, {}, { template: true, resultCount: 0, refusal: 'no draw' });
	page.sandbox.saveEntry(false);
	assert.deepEqual(page.calls('resultRefusal'), [], 'one result has no draw rule');
	assert.equal(page.saved(), 1);
}
{
	const page = editing(0, null, {}, { template: true, resultCount: 2 });
	page.sandbox.saveEntry(false);
	assert.deepEqual(page.calls('resultRefusal'), [['A']]);
	assert.equal(page.saved(), 1);
}
{
	const page = editing(0, null, {}, { template: true, resultsOk: false });
	page.sandbox.saveEntry(false);
	assert.equal(page.saved(), 0, 'a wrong other result stops the save');
	assert.deepEqual(page.refused(), [], 'the box names it itself');
}
for (const seed of [{ template: false }, { template: true, pending: 'loading' }]) {
	const page = editing(0, null, {}, { ...seed, check: { ok: false }, resultsOk: false });
	page.sandbox.saveEntry(false);
	assert.deepEqual(page.calls('validate'), []);
	assert.equal(page.saved(), 1);
}

// A new entry is added, sorted, its section opened; nothing is renamed.
{
	const page = editing(0, null);
	page.sandbox.saveEntry(false);
	assert.deepEqual(page.triggers(0), ['aa', 'bb', 'dd']);
	assert.equal(page.sandbox.D.sections[0]._exp, true);
	assert.equal('origin_id' in page.sandbox.D.sections[0].entries[0], false);
	assert.equal(page.saved(), 1);
	assert.deepEqual(page.calls('renamed'), []);
	assert.equal(page.calls('formSaved').length, 1);
	assert.deepEqual(page.calls('closeModal'), [['entry-modal']]);
	assert.deepEqual(page.calls('toLua'), []);
}
// An edited entry replaces its own row, moves to its place and keeps its versions.
{
	const page = editing(0, 0, { trigger: 'zz' });
	page.sandbox.saveEntry(false);
	assert.deepEqual(page.triggers(0), ['dd', 'zz']);
	assert.equal(page.sandbox.D.sections[0]._exp, undefined);
	assert.deepEqual(page.calls('renamed'), [['bb', 'zz']]);
}

// A host that names rows: the old row keeps its name, a new one gets its own.
{
	const page = editing(0, 0);
	page.sandbox.rowIdentityMode = true;
	page.sandbox.D.sections[0].entries[0].origin_id = 'row:7';
	page.sandbox.saveEntry(false);
	assert.equal(page.sandbox.D.sections[0].entries[0].origin_id, 'row:7');
	for (const [trigger, id] of [
		['e1', 'new:1'],
		['e2', 'new:2']
	]) {
		page.sandbox.edEntry = { si: 1, ei: null };
		page.el('e-trig').value = trigger;
		page.sandbox.saveEntry(false);
		assert.equal(
			page.sandbox.D.sections[1].entries.find((e) => e.trigger === trigger).origin_id,
			id
		);
	}
}

// Only the editor opened by the shortcut closes itself.
for (const [openMode, autoClose, closes] of [
	['shortcut', true, true],
	['shortcut', false, false],
	['window', true, false]
]) {
	const page = editing(0, null);
	Object.assign(page.sandbox, { openMode, autoClose });
	page.sandbox.saveEntry(false);
	assert.deepEqual(page.calls('toLua'), closes ? [['close', {}]] : []);
}

// « Save and new » keeps the form for the same section.
for (const [si, translated, title] of [
	[0, true, 'T:editor.hotstrings.add_entry_title'],
	[0, false, 'Create a hotstring — Section « First <one> $& »'],
	[1, false, 'Create a hotstring — Section « two »']
]) {
	const page = editing(si, null, {}, { translated });
	Object.assign(page.sandbox, { openMode: 'shortcut', autoClose: true });
	page.sandbox.saveEntry(true);
	assert.deepEqual(plain(page.sandbox.edEntry), { si, ei: null });
	const shown = page.el('entry-modal-title').textContent;
	assert.equal(shown, title, 'the section keeps its name, « $& » included');
	assert.equal(page.calls('resetEntryForm').length, 1);
	assert.deepEqual(page.calls('closeModal'), []);
	assert.deepEqual(page.calls('toLua'), []);
	assert.deepEqual(page.calls('focusLater'), [[42]]);
	assert.equal(page.found.focused.id, 'e-trig');
}

// A taken trigger asks before replacing; the question names both, escaped.
{
	const page = editing(1, null, { trigger: 'bb' }, { translated: false });
	page.sandbox.saveEntry(false);
	assert.equal(page.saved(), 0, 'nothing is saved before the answer');
	assert.equal(
		page.confirm.text,
		'The trigger <strong>bb</strong> already exists in <em>First &lt;one&gt; $&amp;</em>.<br><br>Do you really want to redefine it?'
	);
	const { options } = page.confirm;
	assert.equal(options.okLabel, 'Redefine');
	assert.equal(options.okColor, 'color(hue-5c3800)');
	assert.equal(options.isWarning, true);
	assert.deepEqual(
		Array.from(options.alternatives, (a) => a.label),
		['', '']
	);
	page.confirm.ok();
	assert.deepEqual(page.triggers(1), ['bb', 'cc']);
	assert.equal(page.sandbox.D.sections[1].entries[0].enabled, undefined);
	assert.equal(page.sandbox.D.sections[0].entries[0].enabled, undefined);
}
{
	const page = editing(0, null, { trigger: 'cc' });
	page.sandbox.saveEntry(false);
	assert.equal(page.confirm.text, 'T:editor.hotstrings.err_trigger_dup_msg');
	assert.equal(page.confirm.options.okLabel, 'T:editor.hotstrings.btn_redefine');
	assert.deepEqual(
		Array.from(page.confirm.options.alternatives, (a) => a.label),
		['T:editor.hotstrings.btn_save_off', 'T:editor.hotstrings.btn_turn_other_off']
	);
}
// Both placeholders are filled, the trigger as it is shown.
{
	const page = editing(0, null, { trigger: '<~$&' });
	page.sandbox.D.sections[1].entries[0].trigger = '<~$&';
	page.sandbox._t = () => '%s|%s';
	page.sandbox.saveEntry(false);
	assert.equal(page.confirm.text, '&lt;NBSP$&amp;|two');
}
// Save turned off, or turn the other one off.
{
	const page = editing(0, null, { trigger: 'cc' });
	page.sandbox.saveEntry(false);
	page.confirm.options.alternatives[0].run();
	assert.equal(page.sandbox.D.sections[0].entries[1].enabled, false);
	assert.equal(page.sandbox.D.sections[1].entries[0].enabled, undefined);
	assert.deepEqual(page.calls('closeModal'), [['entry-modal']]);
}
{
	const page = editing(0, null, { trigger: 'cc' });
	page.sandbox.saveEntry(false);
	page.confirm.options.alternatives[1].run();
	assert.equal(page.sandbox.D.sections[0].entries[1].enabled, undefined);
	assert.equal(page.sandbox.D.sections[1].entries[0].enabled, false);
}

// No question: the entry's own row, or one of the two turned off.
for (const [si, ei, typed, off] of [
	[0, 0, { trigger: 'bb' }, false],
	[0, null, { trigger: 'cc', enabled: false }, false],
	[0, null, { trigger: 'cc' }, true]
]) {
	const page = editing(si, ei, typed);
	if (off) page.sandbox.D.sections[1].entries[0].enabled = false;
	page.sandbox.saveEntry(false);
	assert.equal(page.confirm, undefined);
	assert.equal(page.saved(), 1);
}
// The same position in another section, or another row of the same one, is taken.
for (const [si, ei, trigger] of [
	[0, 0, 'cc'],
	[0, 0, 'dd'],
	[0, 1, 'bb']
]) {
	const page = editing(si, ei, { trigger });
	page.sandbox.saveEntry(false);
	assert.ok(page.confirm, `${trigger} from row ${ei}`);
}

console.log('editor entry form: refusals, conflicts and saving hold');
