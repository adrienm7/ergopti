// _shared/ui/hotstring_editor/editor_store.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Drafts and Earlier Versions
 * DESCRIPTION:
 * What the editor keeps beside the hotstrings, from one opening to the next:
 * drafts (a replacement without its trigger yet) and the earlier versions of
 * each hotstring, which the entry form lists and can put back.
 *
 * FEATURES & RATIONALE:
 * 1. Its own file, never the hotstrings': the host reads and writes one JSON
 *    text beside the personal file, which no engine loads. A draft can
 *    therefore never reach an engine, which refuses an empty trigger.
 * 2. A version is recorded from what each save changed, whatever changed it (the
 *    form, an import, an undo): the state a hotstring had before.
 * 3. A renamed hotstring keeps its versions, and a deleted one gets them back if
 *    its trigger comes back.
 * 4. Bounded: the latest versions of each hotstring, of the triggers changed
 *    last.
 * 5. A file that cannot be read is left untouched: the page says so once and
 *    offers neither drafts nor versions, rather than overwrite it.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var EDITOR_STORE = (function () {
	'use strict';

	const VERSION = 1;
	const VERSIONS_PER_ENTRY = 20;
	const ENTRIES_WITH_VERSIONS = 500;
	// Fields the page or the host keep on an entry for themselves.
	const OWN_FIELDS = new Set(['origin_id', '_exp']);

	// Null until the host has answered; the page then shows neither list.
	let store = null;
	let answered = false;
	// The library as the last save sent it: trigger -> { json, entry }.
	let known = new Map();
	// The draft the open form completes, or null.
	let editing = null;
	// Texts to keep as drafts, received before the host's file: { section, output, tell }.
	let early = [];
	// Drafts a sent save completes, { draft, save }, kept until that save is written.
	let pending = [];
	// Saves sent and answered: the host answers each one, in the order sent.
	let sentSaves = 0;
	let answeredSaves = 0;

	// ============================
	// ======= 1/ File ============
	// ============================

	/** @returns {Object} An empty store. */
	function blank() {
		return { version: VERSION, drafts: [], versions: {} };
	}

	/**
	 * Reads the file's text.
	 * @param {string} content - The JSON text, empty for a file that does not exist yet.
	 * @returns {Object|null} The store, or null when it is not one.
	 */
	function parse(content) {
		if (content === '') return blank();
		let read;
		try {
			read = JSON.parse(content);
		} catch (_) {
			return null;
		}
		const valid =
			!!read &&
			read.version === VERSION &&
			Array.isArray(read.drafts) &&
			!!read.versions &&
			typeof read.versions === 'object' &&
			!Array.isArray(read.versions) &&
			Object.values(read.versions).every(Array.isArray);
		return valid ? read : null;
	}

	/** Hands the store to the host. */
	function write() {
		toLua('store_write', { content: JSON.stringify(store, null, '\t') + '\n' });
	}

	/** Receives the file's text. */
	function receive(result) {
		store = result && result.ok === true ? parse(String(result.content || '')) : null;
		answered = true;
		if (!store) showAlert(_t('editor.hotstrings.store_unreadable'));
		drawDrafts();
		early.splice(0).forEach((text) => addDraft(text.section, text.output, text.tell));
	}

	// ============================
	// ======= 2/ Versions ========
	// ============================

	/** Copies an entry without the fields the page keeps for itself. */
	function plain(entry) {
		const out = {};
		Object.keys(entry)
			.sort()
			.forEach((key) => {
				if (!OWN_FIELDS.has(key)) out[key] = entry[key];
			});
		return out;
	}

	/** @returns {Map<string, {json: string, entry: Object}>} The library by trigger. */
	function library() {
		const out = new Map();
		((D && D.sections) || []).forEach((section) =>
			(section.entries || []).forEach((entry) => {
				const copy = plain(entry);
				// Of two equal triggers the first one fires.
				if (!out.has(entry.trigger))
					out.set(entry.trigger, { json: JSON.stringify(copy), entry: copy });
			})
		);
		return out;
	}

	/** Takes the library the host has just sent as the one to compare with. */
	function start() {
		known = library();
	}

	/** Keeps the versions of the triggers changed last. */
	function trim() {
		const triggers = Object.keys(store.versions);
		if (triggers.length <= ENTRIES_WITH_VERSIONS) return;
		triggers
			.sort((a, b) => (store.versions[a][0].at < store.versions[b][0].at ? 1 : -1))
			.slice(ENTRIES_WITH_VERSIONS)
			.forEach((trigger) => delete store.versions[trigger]);
	}

	/** Records what the save that just happened replaced; persist() calls it. */
	function record() {
		sentSaves += 1;
		const now = library();
		const before = known;
		known = now;
		if (!store) return;
		const at = new Date().toISOString();
		let changed = false;
		before.forEach((was, trigger) => {
			const is = now.get(trigger);
			if (is && is.json === was.json) return;
			const list = Object.prototype.hasOwnProperty.call(store.versions, trigger)
				? store.versions[trigger]
				: [];
			if (list.length && JSON.stringify(list[0].entry) === was.json) return;
			list.unshift({ at, entry: was.entry });
			store.versions[trigger] = list.slice(0, VERSIONS_PER_ENTRY);
			changed = true;
		});
		if (!changed) return;
		trim();
		write();
	}

	/**
	 * Gives a renamed hotstring the versions of its former trigger.
	 * @param {string} from - The former trigger.
	 * @param {string} to - The new one.
	 */
	function renamed(from, to) {
		if (
			!store ||
			from === to ||
			!Object.prototype.hasOwnProperty.call(store.versions, from) ||
			known.has(from)
		)
			return;
		const list = store.versions[from].concat(
			Object.prototype.hasOwnProperty.call(store.versions, to) ? store.versions[to] : []
		);
		store.versions[to] = list.sort((a, b) => (a.at < b.at ? 1 : -1)).slice(0, VERSIONS_PER_ENTRY);
		delete store.versions[from];
		write();
	}

	/**
	 * Lists the earlier versions of a hotstring in its form.
	 * @param {string|null} trigger - The edited trigger, or null for a new one.
	 */
	function showVersions(trigger) {
		const box = document.getElementById('versions');
		const list = document.getElementById('versions-list');
		const versions =
			store && trigger !== null && Object.prototype.hasOwnProperty.call(store.versions, trigger)
				? store.versions[trigger]
				: [];
		box.hidden = versions.length === 0;
		box.open = false;
		document.getElementById('versions-title').textContent = _t(
			'editor.hotstrings.versions_title'
		).replace('{count}', String(versions.length));
		list.replaceChildren(
			...versions.map((version) => {
				const item = document.createElement('li');
				const time = document.createElement('time');
				time.dateTime = version.at;
				time.textContent = new Date(version.at).toLocaleString(document.documentElement.lang, {
					dateStyle: 'medium',
					timeStyle: 'short'
				});
				const text = document.createElement('samp');
				text.textContent = toShown(version.entry.trigger + ' → ' + (version.entry.output || ''));
				const button = document.createElement('button');
				button.type = 'button';
				button.className = 'btn btn-sm btn-s';
				button.textContent = _t('editor.hotstrings.versions_restore');
				button.setAttribute('aria-label', button.textContent + ' — ' + time.textContent);
				button.addEventListener('click', () => {
					// The form only: nothing is written before the user saves.
					fillEntryForm(version.entry, { trigger: false });
					document.getElementById('e-out').focus();
				});
				item.append(time, text, button);
				return item;
			})
		);
	}

	// ============================
	// ======= 3/ Drafts ==========
	// ============================

	/** Shows « Save as draft » while the form has a text and no trigger. */
	function refreshDraftButton() {
		const isNew = !!edEntry && edEntry.ei === null;
		const empty = serializeTrigEditor(document.getElementById('e-trig')) === '';
		const text = document.getElementById('e-out').textContent.trim() !== '';
		document.getElementById('save-draft-item').hidden = !(store && isNew && empty && text);
	}

	/** Keeps the form as a draft and closes it. */
	function saveDraft() {
		const draft = {
			at: new Date().toISOString(),
			section: D.sections[edEntry.si].name,
			entry: plain(readEntryForm())
		};
		if (editing) store.drafts.splice(store.drafts.indexOf(editing), 1);
		store.drafts.unshift(draft);
		write();
		closeModal('entry-modal');
		drawDrafts();
	}

	/**
	 * Keeps a text as a draft without opening the form.
	 * @param {string} section - The section it is for, empty when there is none.
	 * @param {string} output - The replacement.
	 * @param {function(boolean): void} tell - Receives whether it is kept.
	 */
	function addDraft(section, output, tell) {
		if (!answered) {
			early.push({ section, output, tell });
			return;
		}
		if (store) {
			const entry = { trigger: '', output, is_word: true, auto_expand: true };
			store.drafts.unshift({ at: new Date().toISOString(), section, entry });
			write();
			drawDrafts();
		}
		tell(store !== null);
	}

	/** Opens a draft in the form of a new hotstring. */
	function openDraft(draft) {
		const at = D.sections.findIndex((section) => section.name === draft.section);
		if (!D.sections.length) return showAddSec();
		showAddEntry(Math.max(at, 0), false);
		fillEntryForm(draft.entry, { trigger: true });
		editing = draft;
		refreshDraftButton();
	}

	/** Removes a draft. */
	function dropDraft(draft) {
		store.drafts.splice(store.drafts.indexOf(draft), 1);
		write();
		drawDrafts();
	}

	/** Draws the drafts above the sections. */
	function drawDrafts() {
		const box = document.getElementById('drafts');
		const drafts = store ? store.drafts : [];
		box.hidden = drafts.length === 0;
		// The heading exists only with drafts: an empty one is a stop for a screen reader.
		const former = document.getElementById('drafts-title');
		if (former) former.remove();
		if (drafts.length) {
			const title = document.createElement('h2');
			title.id = 'drafts-title';
			title.textContent = _t('editor.hotstrings.drafts_title').replace(
				'{count}',
				String(drafts.length)
			);
			box.prepend(title);
		}
		document.getElementById('drafts-list').replaceChildren(
			...drafts.map((draft) => {
				const item = document.createElement('li');
				const open = document.createElement('button');
				open.type = 'button';
				open.className = 'draft-open';
				open.textContent = toShown(draft.entry.output || '');
				open.title = _t('editor.hotstrings.click_to_edit');
				open.addEventListener('click', () => openDraft(draft));
				const remove = document.createElement('button');
				remove.type = 'button';
				remove.className = 'e-del draft-del';
				remove.textContent = '✕';
				remove.setAttribute('aria-label', _t('common.delete') + ' ' + open.textContent);
				remove.addEventListener('click', () =>
					showConfirm(
						_t('editor.hotstrings.confirm_del_entry').replace('%s', escapeHtml(open.textContent)),
						() => dropDraft(draft)
					)
				);
				item.append(open, remove);
				return item;
			})
		);
	}

	/** Forgets the draft a form was opened with; every opening calls it. */
	function formOpened() {
		editing = null;
		refreshDraftButton();
	}

	/**
	 * A save of the form was sent. The draft it completes is over, at once unless
	 * the host answers its saves (`answers_saves`): then only once it is written.
	 */
	function formSaved() {
		if (editing) {
			if (D.answers_saves === true) pending.push({ draft: editing, save: sentSaves });
			else dropDraft(editing);
		}
		editing = null;
	}

	/**
	 * Receives the host's answer to the oldest unanswered save. A refused one
	 * keeps its draft: the next written save holds the hotstring, and ends it.
	 * An answer that never comes keeps the draft too.
	 * @param {{ok: boolean}} result - Whether the library was written.
	 */
	function saved(result) {
		answeredSaves += 1;
		if (!result || result.ok !== true) return;
		const written = pending.filter((item) => item.save <= answeredSaves);
		pending = pending.filter((item) => item.save > answeredSaves);
		written.forEach((item) => dropDraft(item.draft));
	}

	/** Wires the page once it is ready and asks the host for the file. */
	function wire() {
		window.editorStore = receive;
		window.hotstringsSaved = saved;
		window.editorStoreRefused = () => showAlert(_t('editor.hotstrings.save_error'));
		document.getElementById('save-draft').addEventListener('click', saveDraft);
		['e-trig', 'e-out'].forEach((id) =>
			document.getElementById(id).addEventListener('input', refreshDraftButton)
		);
	}

	/** Asks the host for the file. */
	function load() {
		toLua('store_read', {});
	}

	return Object.freeze({
		wire,
		load,
		start,
		record,
		renamed,
		showVersions,
		addDraft,
		formOpened,
		formSaved,
		parse,
		VERSIONS_PER_ENTRY
	});
})();
