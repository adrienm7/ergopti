// _shared/ui/hotstring_import/wizard.js

/**
 * ==============================================================================
 * MODULE: Hotstring Import Wizard
 * DESCRIPTION:
 * The « Importer depuis une autre application… » dialog of the personal
 * hotstrings editor, the same page on Windows, macOS and Linux. The user drops
 * or picks several exports at once (files or whole folders) or pastes one; the
 * shared library (core.js and adapters/) recognizes each, the dialog previews
 * every source as one group before anything is written, and the import goes
 * through the editor's own save, so the three drivers write it the same way.
 *
 * FEATURES & RATIONALE:
 * 1. Preview per source: each row says new, already there, or in conflict
 *    (with the hotstring the user has, or with another row of this import),
 *    with keep, replace and rename for a conflict, the category it goes to
 *    (an existing one of the same name is reused), the look-alike
 *    translations to check, the snippets not imported and why, and the lines
 *    that could not be read.
 * 2. A format is detected and can be changed: a TextExpander CSV is a plain
 *    CSV until the user says where it comes from.
 * 3. An unrecognized file gets a structure report (keys, element names,
 *    counts, never a value) the user can copy and send.
 * 4. Undo: the whole import is taken back in one step, while the window is
 *    open, without touching a row the user edited since.
 * 5. Keyboard and screen readers: a labelled dialog that keeps the focus
 *    (the editor's openModal), native buttons, inputs and tables with
 *    headers, and every change announced in a status line. A redraw of the
 *    preview keeps the focus and the opened disclosures where they were.
 * 6. The tools the driver found on this computer come first, each with the
 *    folder to choose: the driver only tested that it exists, and nothing in
 *    it is read before the user chooses it.
 * 7. A file two readers share (an AutoHotkey script with hotstrings and
 *    remaps) gets both reports.
 *
 * The editor exposes HotstringEditorPort (data, replace, openModal,
 * closeModal, t, platform, importDetected); nothing here reaches into its
 * internals.
 *
 * The dialog is several classic scripts (wizard/), each registering its
 * functions on HOTSTRING_IMPORT_WIZARD_PARTS; this last one publishes it.
 * ==============================================================================
 */

/* global HotstringEditorPort, HOTSTRING_IMPORT_WIZARD_PARTS */
// eslint-disable-next-line no-unused-vars
var HotstringImportWizard = (function (parts) {
	'use strict';

	function open() {
		parts.build();
		parts.drawDetected();
		HotstringEditorPort.openModal(parts.MODAL_ID);
		parts.announce('');
	}

	function close() {
		HotstringEditorPort.closeModal(parts.MODAL_ID);
	}

	parts.close = close;
	return Object.freeze({ open, close });
})(HOTSTRING_IMPORT_WIZARD_PARTS);
