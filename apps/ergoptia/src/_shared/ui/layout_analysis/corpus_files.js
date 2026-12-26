// packages/analysis/analyzer/src/web/corpus_files.js

/**
 * ==============================================================================
 * MODULE: Layout Analysis Corpus Files
 * DESCRIPTION:
 * Turns a file the user picks into plain text, in the page: text formats as
 * they are, HTML without its markup, Word (.docx) and OpenDocument (.odt)
 * through their XML part. Nothing is uploaded. Also loads the n-gram tables
 * of a built-in corpus, for every page that analyses (the Comparer, the
 * editor's analysis panel).
 *
 * FEATURES & RATIONALE:
 * 1. No library: .docx and .odt are ZIP archives, read with a central
 *    directory walk and the browser's DecompressionStream for deflate.
 * 2. Fail fast: a format the page cannot read rejects with a stable code the
 *    page turns into a localized message. A PDF's text is read by
 *    pdf_text.js; a locked or scanned PDF is refused with its own code.
 * 3. A built-in corpus's script path is relative to this folder; it resolves
 *    against this script's own URL, so a page in another folder loads it too.
 *    A host that inlines its pages (the macOS and Linux app windows have no
 *    base URL to load from) defines LAYOUT_ANALYSIS_HOST.loadCorpus(id): a
 *    promise resolved once window.LAYOUT_ANALYSIS_CORPORA[id] is set. Tables
 *    already loaded are used as they are.
 * 4. The Studio's shared state: the keyboard format its editor and Comparer
 *    share (stored once for both), the layout the site's editor hands to the
 *    Comparer framed beside it (this tab's storage, taken once), and the
 *    layouts open in « Éditer », which the Comparer lists and follows; the
 *    layout the optimizer hands to « Éditer » the same way; the text modes
 *    of « My typing » (the keys typed or the final text) both pages follow.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_ANALYSIS_FILES = (function () {
	'use strict';

	const TEXT_EXTENSIONS = ['txt', 'md', 'csv', 'tsv', 'json', 'tex'];
	const HTML_EXTENSIONS = ['html', 'htm'];
	// The XML part holding the text of each office format, and its paragraph tags.
	const OFFICE = {
		docx: { part: 'word/document.xml', paragraphs: ['p'] },
		odt: { part: 'content.xml', paragraphs: ['p', 'h'] }
	};
	// Every extension readText reads: the pages' file pickers accept these and
	// name them in their hint.
	const FILE_EXTENSIONS = Object.freeze([
		...TEXT_EXTENSIONS,
		...HTML_EXTENSIONS,
		...Object.keys(OFFICE),
		'pdf'
	]);
	const EOCD_SIGNATURE = 0x06054b50;
	const CENTRAL_SIGNATURE = 0x02014b50;
	const LOCAL_SIGNATURE = 0x04034b50;
	const STORED = 0;
	const DEFLATED = 8;
	// This folder's URL, read while the script runs. A Node context has no
	// document, and neither has a script the macOS and Linux hosts inline (its
	// src is empty): there the host loads the corpora (LAYOUT_ANALYSIS_HOST.loadCorpus).
	// `globalThis.document` rather than a `typeof` guard: a context without one
	// simply reads undefined.
	const page = globalThis.document;
	const BASE =
		page && page.currentScript && page.currentScript.src
			? new URL('.', page.currentScript.src).href
			: null;
	const loadedScripts = new Map();
	// The Comparer's saved settings (weights, ideal finger load…), which the
	// editor's analysis panel reads so both score alike.
	const SETTINGS_KEY = 'ergopti.layout_analysis.v1';
	// How long a pasted or typed corpus text rests before the Comparer and the
	// Optimiser read it, so each keystroke does not restart the analysis.
	const TEXT_DEBOUNCE_MS = 400;
	// Which text each layout types (maintainer, 2026-11-17), stored as the
	// Comparer's textMode: the keys typed (the raw text, hotstring abbreviations
	// included), the final text (after hotstring expansions and AI completions),
	// or the final text except the layouts ticked « + » (Ergopti+ hotstrings),
	// which type the keys typed. The editor panel follows the same choice.
	const TEXT_MODES = Object.freeze({ typed: 'typed', final: 'final', mixed: 'mixed' });

	/**
	 * The tables the layouts not ticked « + » type: a corpus of two texts (« My
	 * typing » since schema 2: the keys typed at the top level, the final text
	 * under `final`) gives its final text in the final and mixed modes, its keys
	 * typed in the typed mode; a corpus of one text gives it in every mode.
	 * @param {object} tables - A corpus's n-gram tables.
	 * @param {string} mode - A TEXT_MODES value.
	 * @returns {object} The tables to analyse.
	 * @throws {Error} On an unknown mode.
	 */
	function plainTables(tables, mode) {
		if (!Object.values(TEXT_MODES).includes(mode))
			throw new Error(`layout_analysis: unknown text mode ${mode}`);
		return tables.final && mode !== TEXT_MODES.typed ? tables.final : tables;
	}

	// The kinds of built-in corpora in the picker's order (corpora.json kind),
	// and the language of a code corpus, which has no natural language.
	const CORPUS_KINDS = ['literature', 'encyclopedia', 'news', 'sentences', 'words', 'code'];
	const CODE_LANGUAGE = 'code';

	/**
	 * Fills a corpus picker, the one control the Comparer, the editor's panel
	 * and the Optimiser choose a corpus with (maintainer, 2026-11-18): a
	 * native select, whose keyboard and screen-reader behaviour every webview
	 * of the three drivers and every browser give, with the user's own texts
	 * first under their heading, then one group per language (the language
	 * with the most texts first, code last), each entry saying its kind. A
	 * separate language or kind filter would only repeat these groups.
	 * @param {HTMLSelectElement} select - The picker.
	 * @param {{mine: Array<{id: string, label: string, disabled?: boolean, title?: string}>,
	 *   builtins: object[], value: string, t: function(string, object=): string,
	 *   locale: string}} options - mine: the user's own entries in order;
	 *   builtins: corpora.json entries; value: the corpus to select; t: the
	 *   page's translator; locale: the page's language, which names the groups.
	 * @returns {void}
	 * @throws {Error} On a corpus of an unknown kind.
	 */
	function fillCorpusPicker(select, options) {
		const { mine, builtins, value, t, locale } = options;
		const names = new Intl.DisplayNames([locale], { type: 'language' });
		const languageName = (code) => {
			const name = names.of(code);
			return name.charAt(0).toUpperCase() + name.slice(1);
		};
		const counts = new Map();
		for (const corpus of builtins) {
			if (!CORPUS_KINDS.includes(corpus.kind))
				throw new Error(`layout_analysis: corpus ${corpus.id} has the unknown kind ${corpus.kind}`);
			if (corpus.language !== CODE_LANGUAGE)
				counts.set(corpus.language, (counts.get(corpus.language) || 0) + 1);
		}
		const languages = Array.from(counts.keys())
			.sort(
				(a, b) => counts.get(b) - counts.get(a) || languageName(a).localeCompare(languageName(b))
			)
			.concat([CODE_LANGUAGE]);
		const option = (id, label) => {
			const node = document.createElement('option');
			node.value = id;
			node.textContent = label;
			return node;
		};
		const groups = [];
		if (mine.length > 0) {
			const group = document.createElement('optgroup');
			group.label = t('layout_analysis.corpus.group_mine');
			for (const entry of mine) {
				const node = option(entry.id, entry.label);
				node.disabled = entry.disabled === true;
				if (entry.title) node.title = entry.title;
				group.append(node);
			}
			groups.push(group);
		}
		for (const language of languages) {
			const members = builtins
				.filter((corpus) => corpus.language === language)
				.sort((a, b) => CORPUS_KINDS.indexOf(a.kind) - CORPUS_KINDS.indexOf(b.kind));
			if (members.length === 0) continue;
			const group = document.createElement('optgroup');
			group.label =
				language === CODE_LANGUAGE ? t('layout_analysis.corpus.kind.code') : languageName(language);
			for (const corpus of members) {
				// A count table's descriptive name is localized (title_key).
				const title = corpus.title_key ? t(corpus.title_key) : corpus.title;
				const node = option(
					corpus.id,
					language === CODE_LANGUAGE
						? title
						: t('layout_analysis.corpus.entry', {
								title,
								kind: t(`layout_analysis.corpus.kind.${corpus.kind}`)
							})
				);
				node.dataset.language = corpus.language;
				node.dataset.kind = corpus.kind;
				group.append(node);
			}
			groups.push(group);
		}
		select.replaceChildren(...groups);
		select.value = value;
	}

	/** A rejection the page localizes. */
	const failure = (code) => Object.assign(new Error(code), { code });

	/**
	 * The bytes of one entry of a ZIP archive.
	 * @param {ArrayBuffer} buffer - The archive.
	 * @param {string} name - The entry's path.
	 * @returns {Promise<Uint8Array>} Its uncompressed bytes.
	 */
	async function zipEntry(buffer, name) {
		const view = new DataView(buffer);
		const last = buffer.byteLength - 22;
		// The end of central directory record: the last 22 bytes, then its comment,
		// which the scan walks back over, as every ZIP reader does.
		const eocd = Array.from({ length: buffer.byteLength - 21 }, (_, index) => last - index).find(
			(at) => view.getUint32(at, true) === EOCD_SIGNATURE
		);
		if (eocd === undefined) throw failure('file_unreadable');
		// The central directory as its own view: the offset and size it records
		// bound every read, so an archive that lies cannot walk the file's other
		// bytes. Its entries (not its recorded count) are walked, entry by entry.
		const directory = new DataView(
			buffer,
			view.getUint32(eocd + 16, true),
			view.getUint32(eocd + 12, true)
		);
		const decoder = new TextDecoder();
		let offset = 0;
		while (offset < directory.byteLength) {
			if (directory.getUint32(offset, true) !== CENTRAL_SIGNATURE) throw failure('file_unreadable');
			const method = directory.getUint16(offset + 10, true);
			// The compressed size: the bytes the entry holds in the archive, which
			// bound the slice inflate reads (the uncompressed size, which the reader
			// does not need, is the next field, at +24).
			const size = directory.getUint32(offset + 20, true);
			const nameLength = directory.getUint16(offset + 28, true);
			const extraLength = directory.getUint16(offset + 30, true);
			const commentLength = directory.getUint16(offset + 32, true);
			const local = directory.getUint32(offset + 42, true);
			const entryName = decoder.decode(
				new Uint8Array(buffer, directory.byteOffset + offset + 46, nameLength)
			);
			if (entryName === name) {
				if (view.getUint32(local, true) !== LOCAL_SIGNATURE) throw failure('file_unreadable');
				const start =
					local + 30 + view.getUint16(local + 26, true) + view.getUint16(local + 28, true);
				const data = new Uint8Array(buffer, start, size);
				if (method === STORED) return data;
				if (method !== DEFLATED || typeof DecompressionStream !== 'function')
					throw failure('file_unreadable');
				const stream = new Blob([data])
					.stream()
					.pipeThrough(new DecompressionStream('deflate-raw'));
				return new Uint8Array(await new Response(stream).arrayBuffer());
			}
			offset += 46 + nameLength + extraLength + commentLength;
		}
		throw failure('file_unreadable');
	}

	/** The text of the paragraphs of an office XML part, one per line. */
	function officeText(xml, paragraphs) {
		const doc = new DOMParser().parseFromString(xml, 'application/xml');
		if (doc.getElementsByTagName('parsererror').length > 0) throw failure('file_unreadable');
		const lines = [];
		const wanted = new Set(paragraphs);
		const walk = (node) => {
			for (const child of node.children) {
				if (wanted.has(child.localName)) lines.push(child.textContent);
				else walk(child);
			}
		};
		walk(doc.documentElement);
		return lines.join('\n');
	}

	/**
	 * Reads a picked file as plain text.
	 * @param {File} file - The file.
	 * @returns {Promise<string>} Its text.
	 * @throws {Error} With code file_unsupported, file_unreadable, pdf_encrypted or pdf_no_text.
	 */
	async function readText(file) {
		const dot = file.name.lastIndexOf('.');
		if (dot < 0) throw failure('file_unsupported');
		const extension = file.name.slice(dot + 1).toLowerCase();
		if (TEXT_EXTENSIONS.includes(extension)) return file.text();
		if (HTML_EXTENSIONS.includes(extension)) {
			const doc = new DOMParser().parseFromString(await file.text(), 'text/html');
			return doc.body ? doc.body.innerText || doc.body.textContent : '';
		}
		if (extension === 'pdf') return window.LAYOUT_ANALYSIS_PDF.read(await file.arrayBuffer());
		const office = OFFICE[extension];
		if (!office) throw failure('file_unsupported');
		const bytes = await zipEntry(await file.arrayBuffer(), office.part);
		return officeText(new TextDecoder().decode(bytes), office.paragraphs);
	}

	/**
	 * The URL of a file beside this script (a worker's), or null where the
	 * script has no URL: a page a host inlines runs such work on the page.
	 * @param {string} path - Relative to this folder.
	 * @returns {string|null}
	 */
	function siblingUrl(path) {
		return BASE ? new URL(path, BASE).href : null;
	}

	/** A table that did not load, in the words of the loader, coded for the pages. */
	const tablesFailure = (message) =>
		Object.assign(new Error(message), { code: 'corpus_tables_unavailable' });

	/** Loads a script of this folder once. */
	function loadScript(path) {
		if (!BASE)
			throw new Error(
				'layout_analysis: corpus_files.js has no script URL (an inlined page needs LAYOUT_ANALYSIS_HOST.loadCorpus)'
			);
		const src = new URL(path, BASE).href;
		if (!loadedScripts.has(src))
			loadedScripts.set(
				src,
				new Promise((resolve, reject) => {
					const script = document.createElement('script');
					script.src = src;
					script.onload = resolve;
					script.onerror = () => {
						loadedScripts.delete(src);
						reject(tablesFailure(src));
					};
					document.head.append(script);
				})
			);
		return loadedScripts.get(src);
	}

	/**
	 * The n-gram tables of a built-in corpus, loaded once.
	 * @param {{id: string, script: string}} corpus - An entry of LAYOUT_ANALYSIS_DATA.corpora.
	 * @returns {Promise<object>} Its {chars, bigrams, trigrams} tables.
	 * @throws {Error} corpus_tables_unavailable when the script fails to load or
	 *   defines no tables.
	 */
	async function builtinTables(corpus) {
		const loaded = () =>
			window.LAYOUT_ANALYSIS_CORPORA && window.LAYOUT_ANALYSIS_CORPORA[corpus.id];
		if (loaded()) return loaded();
		const host = window.LAYOUT_ANALYSIS_HOST || {};
		if (typeof host.loadCorpus === 'function') await host.loadCorpus(corpus.id);
		else await loadScript(corpus.script);
		const tables = loaded();
		if (!tables) throw tablesFailure(`layout_analysis: ${corpus.script} defines no ${corpus.id}`);
		return tables;
	}

	// From this folder to the site's root, where the corpus texts are served.
	const SITE_ROOT = '../../../../';

	/**
	 * The text of a built-in corpus, read as its tables were counted
	 * (LAYOUT_SHORTCUT_TYPING.sourceText), for typing it with the user's
	 * Ergopti+ shortcuts. The site serves the texts; the app ships the tables
	 * only, so there its host downloads the text and checks it
	 * (LAYOUT_ANALYSIS_HOST.loadCorpusText), and a host without it refuses.
	 * @param {{id: string, text?: object}} corpus - An entry of LAYOUT_ANALYSIS_DATA.corpora.
	 * @returns {Promise<string>} The text.
	 * @throws {Error} corpus_has_no_text (counts only, a word list), or
	 *   corpus_text_unavailable (no URL to read it from, or a failed read).
	 */
	async function builtinText(corpus) {
		if (!corpus.text) throw failure('corpus_has_no_text');
		const host = window.LAYOUT_ANALYSIS_HOST || {};
		if (typeof host.loadCorpusText === 'function') {
			let raw;
			try {
				raw = await host.loadCorpusText(corpus);
			} catch {
				throw failure('corpus_text_unavailable');
			}
			return window.LAYOUT_SHORTCUT_TYPING.sourceText(
				raw,
				Object.assign({ id: corpus.id }, corpus.text)
			);
		}
		// A page with no URL to read the text from, or no fetch at all, refuses it:
		// the read below refuses both the same way.
		if (!BASE) throw failure('corpus_text_unavailable');
		// The URL is built before the read, so a base the page does not have is
		// the page's refusal, not a failed fetch.
		const url = new URL(SITE_ROOT + corpus.text.path, BASE).href;
		let response;
		try {
			response = await fetch(url);
		} catch {
			throw failure('corpus_text_unavailable');
		}
		if (!response.ok) throw failure('corpus_text_unavailable');
		return window.LAYOUT_SHORTCUT_TYPING.sourceText(
			await response.text(),
			Object.assign({ id: corpus.id }, corpus.text)
		);
	}

	// ===================================
	// ======= Studio shared state =======
	// ===================================

	// The keyboard format (100 %, TKL…) the Studio's editor and Comparer share: in
	// the app they are one page, on the site two framed pages of one origin, so
	// the choice is stored once for both (coordinator, 2026-11-15).
	const FORMAT_KEY = 'ergopti.studio.keyboard_format.v1';
	// The layout the site's editor hands to its Comparer: « Compare with other
	// layouts » stores it here for this tab, then the framing page opens the
	// Comparer, which takes it once.
	const HANDOFF_KEY = 'ergopti.studio.compare_handoff.v1';
	// The layouts open in « Éditer », for the Comparer's list (library shape): the
	// same page hears the event, the site's other frame the storage key.
	const EDITOR_LAYOUTS_KEY = 'ergopti.studio.editor_layouts.v1';
	const EDITOR_LAYOUTS_EVENT = 'ergopti-studio:editor-layouts';
	// The message the editor's frame posts to the site's Studio to open « Comparer ».
	const OPEN_COMPARER_MESSAGE = 'ergopti-studio:open-comparer';
	// A layout another Studio tool (the optimizer) hands to « Éditer » for this
	// tab, and the message that asks the site's Studio to open « Éditer ».
	const EDITOR_HANDOFF_KEY = 'ergopti.studio.editor_handoff.v1';
	const OPEN_EDITOR_MESSAGE = 'ergopti-studio:open-editor';
	// What « Éditer » does with that layout once open, when asked (the
	// optimizer's « get it »): {action: 'download' | 'install' | 'emulate',
	// format?}, run by its « Export » tool.
	const EDITOR_INTENT_KEY = 'ergopti.studio.editor_intent.v1';
	const EDITOR_INTENT_ACTIONS = Object.freeze(['download', 'install', 'emulate']);
	// The downloads of « Éditer », in its « Format » drop-down's order: the one
	// list its export tool offers from and the optimizer's « get it » names
	// (each one's words are layout_editor.export.option.<id>).
	const EDITOR_DOWNLOADS = Object.freeze([
		'toml',
		'macos_bundle',
		'macos_iso',
		'macos_ansi',
		'xkb',
		'klc',
		'dll',
		'kla',
		'kalamine',
		'dof',
		'genkey',
		'cmini',
		'nav'
	]);
	// The editor's « Optimize this layout »: the id the editor publishes the shown
	// tab under (publishEditorLayouts) waits for the optimizer of this tab, and
	// the message asks the site's Studio to open « Optimiser ».
	const OPTIMIZER_HANDOFF_KEY = 'ergopti.studio.optimizer_handoff.v1';
	const OPEN_OPTIMIZER_MESSAGE = 'ergopti-studio:open-optimizer';

	/**
	 * The keyboard format chosen in the Studio, if storage keeps one.
	 * @returns {string|null} A keyboard_formats id, unchecked: the caller validates it.
	 */
	function savedFormat() {
		try {
			return window.localStorage.getItem(FORMAT_KEY);
		} catch {
			// A private window or blocked storage: no shared choice, the default applies.
			return null;
		}
	}

	/** Stores the keyboard format chosen in either tab of the Studio. */
	function saveFormat(id) {
		try {
			window.localStorage.setItem(FORMAT_KEY, id);
		} catch {
			// Unavailable storage keeps the choice for this page only.
		}
	}

	/**
	 * Hands a layout (library shape) to the Comparer of this tab.
	 * @throws {Error} studio_handoff_failed when the tab's storage refuses it.
	 */
	function handOff(layout) {
		try {
			window.sessionStorage.setItem(HANDOFF_KEY, JSON.stringify(layout));
		} catch {
			throw failure('studio_handoff_failed');
		}
	}

	/**
	 * Takes the layout handed to the Comparer, once.
	 * @returns {object|null} The layout, or null when none waits.
	 */
	function takeHandoff() {
		let text;
		try {
			text = window.sessionStorage.getItem(HANDOFF_KEY);
			window.sessionStorage.removeItem(HANDOFF_KEY);
		} catch {
			return null;
		}
		// JSON.parse(null) reads the "null" literal: an empty tab reads as none.
		return JSON.parse(text);
	}

	/**
	 * Checks what « Éditer » is asked to do with a handed layout.
	 * @param {{action: string, format?: string}} intent
	 * @returns {{action: string, format?: string}} The intent.
	 * @throws {Error} On an unknown action or download format.
	 */
	function checkedIntent(intent) {
		if (!intent || !EDITOR_INTENT_ACTIONS.includes(intent.action))
			throw new Error(`layout_analysis: no editor action ${intent && intent.action}`);
		if (intent.action === 'download' && !EDITOR_DOWNLOADS.includes(intent.format))
			throw new Error(`layout_analysis: no editor download ${intent.format}`);
		return intent;
	}

	/**
	 * Hands a layout (library shape) to « Éditer » of this tab, which opens it in
	 * a new tab of its own and, given an intent, downloads, installs or
	 * emulates it from its « Export » tool.
	 * @param {object} layout - Library shape.
	 * @param {{action: string, format?: string}} [intent] - See EDITOR_INTENT_ACTIONS.
	 * @throws {Error} studio_handoff_failed when the tab's storage refuses it;
	 *   an unknown intent.
	 */
	function handOffToEditor(layout, intent) {
		const asked = intent === undefined ? null : checkedIntent(intent);
		try {
			window.sessionStorage.setItem(EDITOR_HANDOFF_KEY, JSON.stringify(layout));
			if (asked) window.sessionStorage.setItem(EDITOR_INTENT_KEY, JSON.stringify(asked));
			else window.sessionStorage.removeItem(EDITOR_INTENT_KEY);
		} catch {
			throw failure('studio_handoff_failed');
		}
	}

	/**
	 * Takes what « Éditer » is asked to do with the handed layout, once.
	 * @returns {{action: string, format?: string}|null} The intent, or null.
	 */
	function takeEditorIntent() {
		let text;
		try {
			text = window.sessionStorage.getItem(EDITOR_INTENT_KEY);
			window.sessionStorage.removeItem(EDITOR_INTENT_KEY);
		} catch {
			return null;
		}
		if (text === null) return null;
		return checkedIntent(JSON.parse(text));
	}

	/**
	 * Takes the layout handed to « Éditer », once.
	 * @returns {object|null} The layout, or null when none waits.
	 */
	function takeEditorHandoff() {
		let text;
		try {
			text = window.sessionStorage.getItem(EDITOR_HANDOFF_KEY);
			window.sessionStorage.removeItem(EDITOR_HANDOFF_KEY);
		} catch {
			return null;
		}
		// JSON.parse(null) reads the "null" literal: an empty tab reads as none.
		return JSON.parse(text);
	}

	/**
	 * Hands the id of a layout « Éditer » publishes to the optimizer of this
	 * tab, which starts from it.
	 * @param {string} id - An editor_… id of publishEditorLayouts.
	 * @throws {Error} studio_handoff_failed when the tab's storage refuses it.
	 */
	function handOffToOptimizer(id) {
		if (typeof id !== 'string' || id === '')
			throw new Error('layout_analysis: the optimizer hand-off needs a layout id');
		try {
			window.sessionStorage.setItem(OPTIMIZER_HANDOFF_KEY, id);
		} catch {
			throw failure('studio_handoff_failed');
		}
	}

	/**
	 * Takes the layout id handed to the optimizer, once.
	 * @returns {string|null} The id, or null when none waits.
	 */
	function takeOptimizerHandoff() {
		try {
			const id = window.sessionStorage.getItem(OPTIMIZER_HANDOFF_KEY);
			window.sessionStorage.removeItem(OPTIMIZER_HANDOFF_KEY);
			return id;
		} catch {
			return null;
		}
	}

	/**
	 * Tells the Comparer which layouts « Éditer » has open (library shape).
	 * @param {object[]} layouts
	 */
	function publishEditorLayouts(layouts) {
		try {
			window.localStorage.setItem(EDITOR_LAYOUTS_KEY, JSON.stringify(layouts));
		} catch (error) {
			// The same page still hears the event; another frame keeps its last list.
			console.warn(`layout studio: the editor's layouts are not stored (${error.name})`);
		}
		window.dispatchEvent(new CustomEvent(EDITOR_LAYOUTS_EVENT, { detail: layouts }));
	}

	/**
	 * Calls back with the layouts « Éditer » has open: the stored list now, then
	 * every change, from this page or another frame of the Studio.
	 * @param {function(object[]): void} listener
	 */
	function onEditorLayouts(listener) {
		const read = () => {
			try {
				const text = window.localStorage.getItem(EDITOR_LAYOUTS_KEY);
				return text === null ? [] : JSON.parse(text);
			} catch {
				return [];
			}
		};
		listener(read());
		window.addEventListener(EDITOR_LAYOUTS_EVENT, (event) => listener(event.detail));
		window.addEventListener('storage', (event) => {
			if (event.key === EDITOR_LAYOUTS_KEY) listener(read());
		});
	}

	/**
	 * The layouts the user keeps, the Comparer's own layouts (« Mine »): the
	 * host's store when it offers one (the app's data folder,
	 * LAYOUT_ANALYSIS_HOST.store), else the ones this browser's Comparer
	 * settings hold (SETTINGS_KEY `imported`). Unreadable browser storage holds
	 * none, as the Comparer reads it; a store that fails rejects.
	 * @returns {Promise<object[]>} Stored layouts, in the shape layoutFromRows reads.
	 */
	async function ownLayouts() {
		const host = window.LAYOUT_ANALYSIS_HOST || {};
		if (host.store) return host.store.list();
		let saved;
		try {
			const raw = window.localStorage.getItem(SETTINGS_KEY);
			saved = raw ? JSON.parse(raw) : {};
		} catch {
			saved = {};
		}
		return Array.isArray(saved && saved.imported) ? saved.imported : [];
	}

	/**
	 * The stored layouts the engine reads; one it cannot read is left out.
	 * @param {object[]} stored - Layouts in the shape layoutFromRows reads.
	 * @returns {Layout[]}
	 */
	function readableLayouts(stored) {
		return stored.flatMap((value) => {
			try {
				return [LAYOUT_ANALYSIS.layoutFromRows(value)];
			} catch {
				return [];
			}
		});
	}
	return {
		SETTINGS_KEY,
		ownLayouts,
		readableLayouts,
		TEXT_DEBOUNCE_MS,
		TEXT_MODES,
		plainTables,
		fillCorpusPicker,
		publishEditorLayouts,
		onEditorLayouts,
		OPEN_COMPARER_MESSAGE,
		OPEN_EDITOR_MESSAGE,
		OPEN_OPTIMIZER_MESSAGE,
		handOffToEditor,
		handOffToOptimizer,
		takeOptimizerHandoff,
		takeEditorHandoff,
		takeEditorIntent,
		checkedIntent,
		EDITOR_DOWNLOADS,
		EDITOR_INTENT_ACTIONS,
		readText,
		FILE_EXTENSIONS,
		builtinTables,
		builtinText,
		siblingUrl,
		savedFormat,
		saveFormat,
		handOff,
		takeHandoff
	};
})();
