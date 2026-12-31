// common/ui/hotstring_editor/look/side_form.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — The Form Beside the List
 * DESCRIPTION:
 * In a wide window the form of a hotstring stands beside the list instead of over
 * it. It is the same form: this file says where it stands, and guards what a form
 * over the list never met, a list that stays in reach while the form is filled.
 *
 * FEATURES & RATIONALE:
 * 1. Opening another hotstring asks first when the form has changes.
 * 2. A change of the list (a deletion, an undo, another window's save) moves the
 *    hotstring the form is about: the form follows it, or becomes a new one when
 *    it is gone, so a save never writes over its neighbor.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var SIDE_FORM = (function () {
	'use strict';

	const ID = 'entry-modal';
	// What the form was opened on, and its content at that moment.
	let subject = null;
	let filled = '';

	const form = () => document.getElementById(ID);
	const isOpen = () => form().classList.contains('on');
	const content = () => JSON.stringify(readEntryForm());

	/** Whether a dialog opens beside the list, not over it. */
	const holds = (id) => id === ID && VIEWS.isBeside();

	/** Whether the form beside the list holds what no save has taken. */
	const isChanged = () => VIEWS.isBeside() && isOpen() && content() !== filled;

	/** Remembers what the form shows, once it is filled. */
	function opened() {
		const { si, ei } = edEntry;
		const section = D.sections[si];
		subject = {
			section: section.name,
			trigger: ei === null ? null : section.entries[ei].trigger
		};
		filled = content();
		form().querySelector('.modal').setAttribute('aria-modal', String(!VIEWS.isBeside()));
		mark();
	}

	/** Writes in the form what the user did not type: it is no change to ask about. */
	function fill(write) {
		const was = isChanged();
		write();
		if (!was) filled = content();
	}

	/** Runs what replaces the form, after a question when it has changes. */
	function leave(then) {
		if (!isChanged()) return then();
		showConfirm(escapeHtml(_t('editor.hotstrings.discard_confirm')), then, {
			okLabel: _t('editor.hotstrings.discard')
		});
	}

	/**
	 * Starts a new hotstring.
	 * @param {number} [si] - Its section; absent from the bar, where a library with no
	 *   section needs one first.
	 */
	function add(si) {
		if (!D || !D.sections.length) return showAddSec();
		leave(() => showAddEntry(si === undefined ? newEntrySection() : si));
	}

	/** Shows in the list which hotstring the form is about. */
	function mark() {
		document.querySelectorAll('.entry-row.is-open').forEach((row) => {
			row.classList.remove('is-open');
		});
		if (!VIEWS.isBeside() || !isOpen() || edEntry.ei === null) return;
		const box = document.querySelector(
			`.entry-cb[data-si="${edEntry.si}"][data-ei="${edEntry.ei}"]`
		);
		if (box) box.closest('.entry-row').classList.add('is-open');
	}

	/** Finds again what the form is about; render() calls it. */
	function follow() {
		if (!VIEWS.isBeside() || !isOpen()) return;
		const si = D.sections.findIndex((section) => section.name === subject.section);
		const ei =
			si < 0 || subject.trigger === null
				? -1
				: D.sections[si].entries.findIndex((entry) => entry.trigger === subject.trigger);
		if (ei < 0 && subject.trigger !== null && content() === filled) return closeModal(ID);
		if (si < 0 && !D.sections.length) return closeModal(ID);
		edEntry.si = Math.max(si, 0);
		edEntry.ei = ei < 0 ? null : ei;
		mark();
	}

	/** Moves an open form beside or over the list when the choice or the room changes. */
	function move() {
		const was = isOpen();
		if (was) setDialogOpen(ID, false);
		VIEWS.show();
		if (was) {
			setDialogOpen(ID, true);
			form().querySelector('.modal').setAttribute('aria-modal', String(!VIEWS.isBeside()));
		}
		mark();
	}

	/** Gives the focus back to the row once the form beside the list closes. */
	function closed() {
		const row = document.querySelector('.entry-row.is-open .trig-lbl');
		mark();
		if (row && VIEWS.isBeside() && document.activeElement !== row) row.focus();
	}

	return Object.freeze({
		ID,
		holds,
		isOpen,
		isChanged,
		add,
		opened,
		fill,
		closed,
		leave,
		follow,
		move,
		mark
	});
})();
