// _shared/ui/hotstring_editor/library_history.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Undo and Redo
 * DESCRIPTION:
 * Every change the editor saves (an entry added, edited, deleted, turned off,
 * moved or imported, a section added or deleted) is one step that Undo takes
 * back and Redo replays, through the Studio's shared history
 * (_shared/ui/edit_history.js): Undo and Redo buttons named after the step,
 * Ctrl+Z, Ctrl+Y and Ctrl+Shift+Z (Cmd on macOS) outside the text fields, and
 * a polite line saying what was undone.
 *
 * FEATURES & RATIONALE:
 * 1. A step is the library as the save sent it: taking it back saves the
 *    library as it was, so the driver writes it as it writes any edit.
 * 2. Kept for the window's life; a library the host sends again (another
 *    window saved it) starts a new history, never mixing the two.
 * 3. A step is named from what changed: the trigger added, edited or deleted,
 *    or how many entries changed.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var LIBRARY_HISTORY = (function () {
	'use strict';

	// Fields the page keeps on an entry or a section for itself, never saved.
	const VIEW_FIELDS = new Set(['_exp', 'status', 'other', 'picked', 'note', 'line', 'section']);

	let history = null;
	let ui = null;

	/** The page's translator with {name} values, as edit_history.js expects it. */
	function t(key, values) {
		let text = _t(key) || key;
		Object.keys(values || {}).forEach((name) => {
			text = text.split('{' + name + '}').join(String(values[name]));
		});
		return text;
	}

	/** Copies an object without the page's own view fields. */
	function saved(object) {
		const out = {};
		Object.keys(object).forEach((key) => {
			if (!VIEW_FIELDS.has(key)) out[key] = object[key];
		});
		return out;
	}

	/** @returns {Object[]} The library as a save sends it. */
	function capture() {
		return D.sections.map((s) =>
			Object.assign(saved(s), { entries: (s.entries || []).map(saved) })
		);
	}

	/** Puts a captured library back, keeping which sections are open, and saves it. */
	function apply(state) {
		const open = new Set(D.sections.filter((s) => s._exp).map((s) => s.name));
		D.sections = state.map((s) => Object.assign({}, s, open.has(s.name) ? { _exp: true } : {}));
		persist();
	}

	/** Lists a library's entries by section and trigger. */
	function keyed(state) {
		const out = new Map();
		state.forEach((s) =>
			s.entries.forEach((e) => out.set(s.name + '\u0000' + e.trigger, JSON.stringify(e)))
		);
		return out;
	}

	/** Names a step from what changed between two captured libraries. */
	function describe(before, after) {
		const was = keyed(before);
		const now = keyed(after);
		const added = [...now.keys()].filter((k) => !was.has(k));
		const removed = [...was.keys()].filter((k) => !now.has(k));
		const edited = [...now.keys()].filter((k) => was.has(k) && was.get(k) !== now.get(k));
		const trigger = (k) => toShown(k.split('\u0000')[1]);
		const total = added.length + removed.length + edited.length;
		if (total === 1 && added.length)
			return { key: 'editor.hotstrings.history_add', values: { trigger: trigger(added[0]) } };
		if (total === 1 && removed.length)
			return { key: 'editor.hotstrings.history_delete', values: { trigger: trigger(removed[0]) } };
		if (total === 1)
			return { key: 'editor.hotstrings.history_edit', values: { trigger: trigger(edited[0]) } };
		if (added.length === 1 && removed.length === 1)
			return { key: 'editor.hotstrings.history_edit', values: { trigger: trigger(added[0]) } };
		return { key: 'editor.hotstrings.history_change', values: { count: Math.max(total, 1) } };
	}

	/** Starts a new history from the library the host sent. */
	function start() {
		history = ERGOPTI_EDIT_HISTORY.track({
			capture,
			apply,
			describe,
			onChange: () => ui && ui.refresh()
		});
		// The buttons sit in the header, before the view toggle.
		if (ui) ui.node.remove();
		ui = ERGOPTI_EDIT_HISTORY.controls(history, t, 'hs');
		document.getElementById('hdr').insertBefore(ui.node, document.getElementById('compact-btn'));
		ui.node.querySelectorAll('button').forEach((b) => b.classList.add('btn', 'btn-sm', 'btn-s'));
		history.start();
	}

	/** Records the save that just happened; persist() calls it. */
	function record() {
		if (history) history.record();
	}

	/** Wires the shortcuts once the page is ready. */
	function wire() {
		ERGOPTI_EDIT_HISTORY.bindKeys(
			document,
			(which) => ui && ui.run(which),
			() => !document.querySelector('.overlay.on')
		);
	}

	return Object.freeze({ start, record, wire });
})();
