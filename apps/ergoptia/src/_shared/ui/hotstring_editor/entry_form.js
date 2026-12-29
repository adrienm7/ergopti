// _shared/ui/hotstring_editor/entry_form.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Entry Form
 * DESCRIPTION:
 * The form of one hotstring as data: filled from an entry, read back into one,
 * checked and saved into its section. script.js owns the model (D), the section
 * and entry being edited (edEntry) and the dialogs.
 *
 * FEATURES & RATIONALE:
 * 1. One reader and one writer of the form, which the drafts and the earlier
 *    versions (editor_store.js) share.
 * 2. A refused form keeps what was typed and gives the focus to the field to
 *    correct.
 * ==============================================================================
 */

// ====================================
// ====================================
// ======= 1/ Form ====================
// ====================================
// ====================================

// Longer than the pause between two keys, shorter than one a reader notices.
const FORM_SPEECH_DELAY_MS = 300;
let formSpeech = null;

/**
 * Says a change of the open form to a screen reader. The region is empty while
 * the form opens and the text comes a moment later: a region shown together with
 * its text is not announced (NVDA, Orca). A later text replaces one not yet said,
 * so fast typing says the last one only.
 * @param {string} text - The text, or an empty one to say nothing.
 */
function sayInForm(text) {
	clearTimeout(formSpeech);
	document.getElementById('form-status').textContent = '';
	if (text)
		formSpeech = setTimeout(() => {
			document.getElementById('form-status').textContent = text;
		}, FORM_SPEECH_DELAY_MS);
}

/**
 * Puts an entry in the form.
 * @param {Object} e - The entry, a draft or an earlier version.
 * @param {{trigger: boolean}} options - False keeps the trigger the form has.
 */
function fillEntryForm(e, options) {
	if (options.trigger) setTrigContent(document.getElementById('e-trig'), e.trigger || '');
	document.getElementById('cb-template').checked = e.template === true;
	setEditorContent(document.getElementById('e-out'), e.output || '', e.template === true);

	document.getElementById('cb-word').checked = !!e.is_word;
	document.getElementById('cb-auto').checked = !!e.auto_expand;
	document.getElementById('cb-case').checked = !!e.is_case_sensitive;
	document.getElementById('cb-final').checked = !!e.final_result;
	document.getElementById('cb-enabled').checked = e.enabled !== false;
	document.getElementById('e-prio').value = typeof e.priority === 'number' ? e.priority : '';
	selectActionValue(actionValueOf(e));
	document.getElementById('cb-erase').checked = e.erase_trigger !== false;
	resultsForm().fill(e);
	updateActionFields();

	clearEntryErrors();
	updateHints();
	updateCbDescs();
	checkPh();
	refreshTemplateState();
	TRIGGER_INSIGHT.showVerdict();
	TEST_ZONE.reset();
}

/**
 * Gives the focus to one field of the form, the caret after its text.
 * @param {string=} field - The part of the row clicked (`data-f`): out, prio or
 *   an option's box; the trigger for anything else.
 */
function focusEntryField(field) {
	const known = field === 'out' || field === 'prio';
	const id = known ? 'e-' + field : field && field.startsWith('cb-') ? field : 'e-trig';
	const target = document.getElementById(id);
	target.focus();
	if (!target.isContentEditable) return;
	const range = document.createRange();
	range.selectNodeContents(target);
	range.collapse(false);
	const selection = window.getSelection();
	selection.removeAllRanges();
	selection.addRange(range);
}

/**
 * Reads the entry the form describes.
 * @returns {Object} The entry, without a row identity.
 */
function readEntryForm() {
	const entry = {
		trigger: serializeTrigEditor(document.getElementById('e-trig')),
		output: serializeEditor(document.getElementById('e-out'), isTemplateMode()),
		is_word: document.getElementById('cb-word').checked,
		auto_expand: document.getElementById('cb-auto').checked,
		is_case_sensitive: document.getElementById('cb-case').checked,
		final_result: document.getElementById('cb-final').checked,
		// The box is the user's "case-sensitive": an exact match, not only a
		// replacement kept as written. Field report of 2026-10-30: a checked
		// personal "sru" -> "SRU" still fired on a typed "SRU".
		is_case_sensitive_strict: document.getElementById('cb-case').checked
	};
	if (isTemplateMode()) {
		entry.template = true;
		resultsForm().read(entry);
	}
	if (!document.getElementById('cb-enabled').checked) entry.enabled = false;
	// Optional collision-priority override; omitted when the field is blank
	// so the entry inherits the personal source default.
	const prio = parsePrio(document.getElementById('e-prio').value);
	if (prio !== null) entry.priority = prio;
	applyActionFields(entry);
	return entry;
}

// ====================================
// ====================================
// ======= 2/ Order ===================
// ====================================
// ====================================

// Sorting uses the same normalized key for single edits and bulk moves. The
// original trigger is never changed, and ASCII punctuation keeps its old order.
// The comparison is French collation, as the TOML formatter sorts the shipped
// catalogue: « été » sorts with « e », not after « z » as raw code units put it,
// and « cœur » with « coeur ». Two keys equal at that level keep a fixed order
// through their code units, so « e » stays before « é ».
const TRIGGER_COLLATOR = new Intl.Collator('fr', { sensitivity: 'base' });

function compareTriggers(a, b) {
	const key = (entry) =>
		(entry.trigger || '')
			.toLowerCase()
			.normalize('NFC')
			.replace(/[^\p{L}\p{M}\p{N}_]/gu, '');
	const left = key(a);
	const right = key(b);
	const collated = TRIGGER_COLLATOR.compare(left, right);
	if (collated !== 0) return collated;
	return left < right ? -1 : left > right ? 1 : 0;
}

// ====================================
// ====================================
// ======= 3/ Saving ==================
// ====================================
// ====================================

/**
 * Refuses the form on one field, which gets the focus.
 * @param {string} fieldId - The field.
 * @param {string} errorId - The line that says why.
 * @param {string} message - The reason, in words.
 * @returns {boolean} Always false.
 */
function refuseEntry(fieldId, errorId, message) {
	setFieldError(fieldId, errorId, message);
	setTimeout(() => document.getElementById(fieldId).focus(), 0);
	return false;
}

/**
 * Checks the form.
 * @param {Object} entry - What the form describes.
 * @returns {boolean} Whether it can be saved.
 */
function entryIsValid(entry) {
	if (!entry.trigger)
		return refuseEntry(
			'e-trig',
			'trig-err',
			_t('editor.hotstrings.err_trigger_empty') || 'The trigger is required.'
		);
	// An entry that runs an action may type nothing.
	if (!entry.output.trim() && document.getElementById('e-action').value === '')
		return refuseEntry(
			'e-out',
			'out-err',
			_t('editor.hotstrings.err_output_empty') || 'The replacement is required.'
		);
	// A template that does not parse is refused here with its reason, as the
	// loader refuses it: an entry saved invalid would never fire.
	if (isTemplateMode() && templatePendingReason() === null) {
		const check = templateModel().validate(entry.output, hostOs());
		if (!check.ok)
			return refuseEntry('e-out', 'out-err', templateModel().describeRefusal(check, _t));
		const refused = resultsForm().count() > 0 ? resultRefusal(entry.output) : null;
		if (refused !== null) return refuseEntry('e-out', 'out-err', refused);
		if (!resultsForm().check()) return false;
	}
	return true;
}

/**
 * Finds another entry that already has a trigger.
 * @param {string} trigger - The trigger.
 * @returns {?{section: Object, entry: Object}} The first one, or null.
 */
function entryWithTrigger(trigger) {
	for (const [si, section] of D.sections.entries())
		for (const [ei, entry] of (section.entries || []).entries())
			if (entry.trigger === trigger && !(edEntry.si === si && edEntry.ei === ei))
				return { section, entry };
	return null;
}

/**
 * Puts the form's entry in its section and saves the library.
 * @param {{off: boolean, other: Object}} how - How a conflict was resolved: `off`
 *   saves this entry turned off, `other` is the entry to turn off instead.
 */
function storeEntry(how) {
	const { si, ei } = edEntry;
	const section = D.sections[si];
	const former = ei === null ? null : section.entries[ei];
	const entry = readEntryForm();
	if (how.off) entry.enabled = false;
	if (how.other) how.other.enabled = false;
	if (rowIdentityMode) entry.origin_id = former ? former.origin_id : 'new:' + ++nextNewRowId;

	if (former) section.entries[ei] = entry;
	else {
		section.entries.push(entry);
		// Sections start collapsed; open this one so the new row is visible
		// (the shortcut mode adds to a section the user never opened).
		section._exp = true;
	}
	section.entries.sort(compareTriggers);

	persist();
	if (former) EDITOR_STORE.renamed(former.trigger, entry.trigger);
	EDITOR_STORE.formSaved();
}

/** Empties the form for the next hotstring of the same section. */
function nextEntry() {
	const section = D.sections[edEntry.si];
	edEntry = { si: edEntry.si, ei: null };
	document.getElementById('entry-modal-title').textContent = (
		_t('editor.hotstrings.add_entry_title') || 'Create a hotstring — Section « %s »'
	).replace('%s', () => section.description || section.name);
	resetEntryForm();
	focusUnlessMoved(() => document.getElementById('e-trig').focus(), EDIT_FOCUS_DELAY_MS);
}

/**
 * Asks what to do with a trigger another entry already has.
 * @param {string} trigger - The trigger.
 * @param {{section: Object, entry: Object}} taken - The other entry.
 * @param {function(Object=): void} save - Saves the form (storeEntry's `how`).
 */
function askAboutTaken(trigger, taken, save) {
	const question =
		_t('editor.hotstrings.err_trigger_dup_msg') ||
		'The trigger <strong>%s</strong> already exists in <em>%s</em>.<br><br>Do you really want to redefine it?';
	const names = [toShown(trigger), taken.section.description || taken.section.name];
	showConfirm(
		question.replace(/%s/g, () => escapeHtml(names.shift())),
		save,
		{
			okLabel: _t('editor.hotstrings.btn_redefine') || 'Redefine',
			okColor: ThemeTokens.color('hue-5c3800'),
			alternatives: [
				{ label: _t('editor.hotstrings.btn_save_off'), run: () => save({ off: true }) },
				{
					label: _t('editor.hotstrings.btn_turn_other_off'),
					run: () => save({ other: taken.entry })
				}
			],
			isWarning: true
		}
	);
}

/**
 * Checks the form, asks about a conflict and saves the entry.
 * @param {boolean} andNew - Whether the form stays open for another one.
 */
function saveEntry(andNew) {
	clearEntryErrors();
	const entry = readEntryForm();
	if (!entryIsValid(entry)) return;

	const save = (how = {}) => {
		storeEntry(how);
		if (andNew) return nextEntry();
		closeModal('entry-modal');
		if (openMode === 'shortcut' && autoClose) toLua('close', {});
	};
	const taken = entryWithTrigger(entry.trigger);
	// A turned-off entry cannot hide or lose to another: no question to ask.
	const bothOn = entry.enabled !== false && taken && taken.entry.enabled !== false;
	if (bothOn) askAboutTaken(entry.trigger, taken, save);
	else save();
}

/** Says how the entry expands, naming the magic key when it expands at once. */
function updateAutoDesc() {
	document.getElementById('desc-auto').innerHTML = document.getElementById('cb-auto').checked
		? (
				_t('editor.hotstrings.desc_auto_on') ||
				'Expands immediately (ideal for triggers ending with %s).'
			).replace('%s', escapeHtml(magicKeyDisplay(TRIGGER_CHAR)))
		: _t('editor.hotstrings.desc_auto_off') ||
			'Requires Space or Enter to expand (recommended for autocorrect).';
}
