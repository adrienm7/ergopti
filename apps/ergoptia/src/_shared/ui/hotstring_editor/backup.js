// _shared/ui/hotstring_editor/backup.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Backup
 * DESCRIPTION:
 * The « Back up now » button: it sends the host action `metrics.backup_now`,
 * without data, which copies the statistics and the personal hotstrings into the
 * folder chosen in the tray menu. The host answers through
 * window.metricsBackupResult({ ok, folder, copied, reason }), described in
 * _shared/metrics/engine/transfer/backup_job.lua.
 *
 * FEATURES & RATIONALE:
 * 1. A refusal is said in words, with what to do next. A detail this page does
 *    not know is the file that could not be copied, and is named.
 * 2. The folder is chosen in the tray menu only, so the sentence quotes that
 *    row's own path.
 * 3. No confirmation: a backup only adds or refreshes copies.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var LIBRARY_BACKUP = (function () {
	'use strict';

	// The hosts answer when the copy ends, however long it is. The button comes
	// back before that, in case none does: a host already copying refuses a
	// second copy by itself.
	const RELEASE_MS = 30000;
	const COPY_FAILED = 'copy-failed:';

	// The closed refusals, spelled in full so the translation audit sees every key.
	const REASON_KEYS = Object.freeze({
		'no-backup-folder': 'editor.hotstrings.backup_no_folder',
		'vault-locked': 'editor.hotstrings.backup_locked',
		'copy-failed:ledger-not-sealed': 'dialog.metrics.vault_sealing',
		'copy-failed:already-running': 'editor.hotstrings.backup_busy',
		'copy-failed:folder': 'editor.hotstrings.backup_folder_missing',
		'copy-failed:same-folder': 'editor.hotstrings.backup_same_folder',
		'copy-failed:state': 'editor.hotstrings.backup_not_recorded',
		'copy-failed:interrupted': 'editor.hotstrings.backup_interrupted'
	});

	let release = null;

	/**
	 * Puts a host answer in words.
	 * @param {{ok: boolean, folder: ?string, copied: ?string[], reason: ?string}} result - The answer.
	 * @returns {string} The localized sentence.
	 */
	function describe(result) {
		const reason = String(result.reason || '');
		let key = 'editor.hotstrings.backup_failed';
		if (result.ok) key = 'editor.hotstrings.backup_done';
		else if (Object.prototype.hasOwnProperty.call(REASON_KEYS, reason)) key = REASON_KEYS[reason];
		const values = {
			folder: result.folder || '',
			count: result.ok ? result.copied.length : 0,
			detail: reason.startsWith(COPY_FAILED) ? reason.slice(COPY_FAILED.length) : reason,
			menu: `${_t('menu.metrics.title')} › ${_t('menu.metrics.backup_to')}`
		};
		// One pass: a folder may itself be named {menu}.
		return _t(key).replace(/\{(folder|count|detail|menu)\}/g, (_, name) => String(values[name]));
	}

	/** Shows one line under the title bar. */
	function say(text) {
		document.getElementById('backup-note').textContent = text;
	}

	/** Lets the button ask again. */
	function free() {
		clearTimeout(release);
		release = null;
		document.getElementById('backup-btn').setAttribute('aria-disabled', 'false');
	}

	/** Asks the host for a copy, unless one was just asked for. */
	function request() {
		if (release !== null) return;
		// Not `disabled`, which would drop the keyboard focus.
		document.getElementById('backup-btn').setAttribute('aria-disabled', 'true');
		release = setTimeout(free, RELEASE_MS);
		say(_t('editor.hotstrings.backup_pending'));
		toLua('metrics.backup_now', {});
	}

	/**
	 * Says how the copy ended.
	 * @param {{ok: boolean, folder: ?string, copied: ?string[], reason: ?string}} result - The host's answer.
	 */
	function receive(result) {
		if (!result || typeof result.ok !== 'boolean' || (result.ok && !Array.isArray(result.copied)))
			throw new TypeError('metricsBackupResult needs { ok, folder, copied, reason }');
		free();
		say(describe(result));
	}

	/** Wires the page once it is ready. */
	function wire() {
		document.getElementById('backup-btn').addEventListener('click', request);
		window.metricsBackupResult = receive;
	}

	return Object.freeze({ wire, describe });
})();
