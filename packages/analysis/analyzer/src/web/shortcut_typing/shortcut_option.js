// packages/analysis/analyzer/src/web/shortcut_typing/shortcut_option.js

/**
 * ==============================================================================
 * MODULE: Typed With The Ergopti+ Shortcuts Option
 * DESCRIPTION:
 * The « Typed with the Ergopti+ shortcuts » option the Comparer, the editor's
 * analysis panel and the Optimiser share: which hotstrings to type with (the
 * host's loadHotstrings, or the sections the visitor ticks), the corpus typed
 * with them (shortcut_typing.js, off the page's thread), the tables each
 * layout types (the magic key on that layout's character), the presses each
 * layout saves, and the option's markup and report.
 * packages/analysis/analyzer/docs/layout-analysis.md, « Typed with the Ergopti+ shortcuts ».
 *
 * FEATURES & RATIONALE:
 * 1. One logic for three pages: the refusals, the hotstrings read and the
 *    transform are the same wherever the option is offered.
 * 2. Off the page's thread: the transform runs in shortcut_typing_worker.js,
 *    or on the page where no worker can start (a page a host inlines).
 * 3. Per layout: each layout types the magic key with the character its
 *    drivers give it (magic_key.json), and its saving is counted in its own
 *    presses (Shift, AltGr and dead keys included), the text typed as
 *    written against the text typed with the shortcuts.
 * 4. One markup: every page inserts markup(prefix, classes) and binds it with
 *    view(), so the controls and their identifiers follow one definition.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page.
// eslint-disable-next-line no-unused-vars
var LAYOUT_SHORTCUT_OPTION = (function () {
	'use strict';

	// ====================================
	// ====================================
	// ======= 1/ Constants ===============
	// ====================================
	// ====================================

	const TYPING = window.LAYOUT_SHORTCUT_TYPING;
	const HOTSTRINGS = window.LAYOUT_HOTSTRING_CATALOGUE;
	// Why a corpus cannot be typed with the shortcuts, in words.
	const REFUSALS = Object.freeze({
		corpus_has_no_text: 'layout_analysis.plus_typing.error.corpus_has_no_text',
		corpus_text_unavailable: 'layout_analysis.plus_typing.error.corpus_text_unavailable',
		corpus_already_typed: 'layout_analysis.plus_typing.error.corpus_already_typed',
		hotstrings_unreadable: 'layout_analysis.plus_typing.error.hotstrings_unreadable'
	});
	// How many of the most used triggers the report lists.
	const TOP = 10;
	const WORKER_PATH = 'shortcut_typing/shortcut_typing_worker.js';

	/** A refusal with one of the REFUSALS codes. */
	function refusal(code) {
		if (!REFUSALS[code]) throw new Error(`shortcut_option: unknown refusal ${code}`);
		return Object.assign(new Error(code), { code });
	}

	/** Whether an error is a refusal the option words. */
	function isRefusal(error) {
		return Boolean(error && REFUSALS[error.code]);
	}

	/** The catalogue's sections among saved ids, in the catalogue's order. */
	function knownSections(ids) {
		const kept = new Set(Array.isArray(ids) ? ids : []);
		return HOTSTRINGS.sections.map((section) => section.id).filter((id) => kept.has(id));
	}

	// ====================================
	// ====================================
	// ======= 2/ Hotstrings and text =====
	// ====================================
	// ====================================

	/**
	 * The hotstrings to type with: the user's enabled sections and personal
	 * hotstrings, read from their host (the app); where no host reads them
	 * (the site), the sections the visitor ticked.
	 * @param {object} host - LAYOUT_ANALYSIS_HOST or the page's host.
	 * @param {string[]} ticked - The sections ticked where no host reads them.
	 * @returns {Promise<{sections: string[], personal: object[], terminators: object[],
	 *   cascadeMaxArrows: number, fromHost: boolean}>}
	 * @throws {Error} hotstrings_unreadable when the host fails or answers malformed.
	 */
	async function activeHotstrings(host, ticked) {
		if (!host || typeof host.loadHotstrings !== 'function')
			return {
				sections: knownSections(ticked),
				personal: [],
				terminators: HOTSTRINGS.terminators,
				cascadeMaxArrows: HOTSTRINGS.cascade_max_arrows,
				fromHost: false
			};
		let read;
		try {
			read = await host.loadHotstrings();
		} catch {
			throw refusal('hotstrings_unreadable');
		}
		if (!read || !Array.isArray(read.sections) || !Array.isArray(read.personal))
			throw refusal('hotstrings_unreadable');
		return {
			sections: read.sections,
			personal: read.personal,
			terminators: read.terminators === undefined ? HOTSTRINGS.terminators : read.terminators,
			cascadeMaxArrows:
				read.cascade_max_arrows === undefined
					? HOTSTRINGS.cascade_max_arrows
					: read.cascade_max_arrows,
			fromHost: true
		};
	}

	/**
	 * The text of a corpus the option can type.
	 * @param {{host?: boolean, builtin?: object, text?: string}} corpus - « My
	 *   typing » (host), a built-in corpus, or the pasted or imported text.
	 * @returns {Promise<string>}
	 * @throws {Error} A refusal: « My typing » already holds the keys typed, a
	 *   built-in corpus without a text here, or no text.
	 */
	async function corpusText(corpus) {
		if (corpus.host) throw refusal('corpus_already_typed');
		if (corpus.builtin) return window.LAYOUT_ANALYSIS_FILES.builtinText(corpus.builtin);
		const text = typeof corpus.text === 'string' ? corpus.text.trim() : '';
		if (text === '') throw refusal('corpus_text_unavailable');
		return text;
	}

	/**
	 * Types a job (LAYOUT_SHORTCUT_TYPING.run) in a Web Worker, so a corpus of
	 * millions of characters leaves the page responsive; on the page where no
	 * worker can start.
	 * @param {object} job - run's job.
	 * @returns {Promise<{ngrams: object, plain: object, report: object}>}
	 * @throws {Error} The transform's refusal (its code), or a worker that failed.
	 */
	function typeOffThread(job) {
		const url = window.LAYOUT_ANALYSIS_FILES.siblingUrl(WORKER_PATH);
		let worker = null;
		try {
			if (url === null || typeof Worker !== 'function') throw new Error('no worker');
			worker = new Worker(url);
		} catch {
			return Promise.resolve(TYPING.run(job, window.LAYOUT_ANALYSIS.ngramsFromText));
		}
		return new Promise((resolve, reject) => {
			worker.onmessage = (event) => {
				worker.terminate();
				const { result, error } = event.data;
				if (error) reject(Object.assign(new Error(error.message), { code: error.code }));
				else resolve(result);
			};
			worker.onerror = (event) => {
				event.preventDefault();
				worker.terminate();
				reject(new Error(event.message || 'shortcut typing worker failed'));
			};
			worker.postMessage({ id: 1, job });
		});
	}

	/**
	 * A typer that keeps its last transform, so a weight or a layout change
	 * does not run it again.
	 * @returns {{type: function({id: string, corpus: object, host: object,
	 *   ticked: string[]}): Promise<{active: object, typed: object|null}>}}
	 *   type gives the hotstrings read and the corpus typed with them ({ngrams,
	 *   plain, report}: the counts of the keys typed and of the text typed as
	 *   written, by the same rule), null when no hotstring is enabled.
	 */
	function createTyper() {
		let cache = null;
		return {
			async type({ id, corpus, host, ticked }) {
				const text = await corpusText(corpus);
				const active = await activeHotstrings(host, ticked);
				if (active.sections.length === 0 && active.personal.length === 0)
					return { active, typed: null };
				const key = JSON.stringify([
					id,
					window.LAYOUT_ANALYSIS.hashText(text),
					active.sections,
					active.personal,
					active.terminators,
					active.cascadeMaxArrows
				]);
				if (!cache || cache.key !== key) {
					const value = await typeOffThread({
						text,
						wordList: Boolean(corpus.builtin && corpus.builtin.format === 'word_frequencies'),
						mappings: TYPING.catalogueMappings(HOTSTRINGS, active.sections).concat(
							TYPING.personalMappings(active.personal, HOTSTRINGS.priority_tiers)
						),
						options: { terminators: active.terminators, cascadeMaxArrows: active.cascadeMaxArrows }
					});
					cache = { key, value: Object.assign({ byChar: new Map(), plainPrepared: null }, value) };
				}
				return { active, typed: cache.value };
			}
		};
	}

	// ====================================
	// ====================================
	// ======= 3/ Per layout ==============
	// ====================================
	// ====================================

	/** The character a layout types the magic key with (magic_key.json). */
	function magicCharOf(layout) {
		return TYPING.layoutMagicChar((code) => {
			const cells = layout.rows && layout.rows[code];
			return cells && typeof cells[0] === 'string' ? cells[0] : null;
		}, HOTSTRINGS.magic_key);
	}

	/**
	 * The counts a layout types: the keys typed with the magic key on that
	 * layout's character.
	 * @param {object} typed - createTyper's typed.
	 * @param {object} layout - Library shape.
	 * @returns {object} Counts (not prepared).
	 */
	function countsFor(typed, layout) {
		return TYPING.withMagicChar(typed.ngrams, magicCharOf(layout));
	}

	/** The prepared tables a layout types, prepared once per magic key character. */
	function tablesFor(typed, layout) {
		const char = magicCharOf(layout);
		if (!typed.byChar.has(char))
			typed.byChar.set(char, window.LAYOUT_ANALYSIS.prepareNgrams(countsFor(typed, layout)));
		return typed.byChar.get(char);
	}

	/** The prepared tables of the text typed as written (the savings' reference). */
	function plainTables(typed) {
		if (!typed.plainPrepared)
			typed.plainPrepared = window.LAYOUT_ANALYSIS.prepareNgrams(typed.plain);
		return typed.plainPrepared;
	}

	/**
	 * The magic key presses a layout leaves out (it cannot type the character
	 * its drivers give the key), or null: `trigger_not_typeable`, never counted
	 * silently.
	 * @param {object} layout - Library shape.
	 * @param {object} result - analyse() of that layout on tablesFor's tables.
	 * @returns {{name: string, char: string, count: number}|null}
	 */
	function untypeable(layout, result) {
		const char = magicCharOf(layout);
		const count = (result.coverage.unsupportedChars || {})[char] || 0;
		return count > 0 ? { name: layout.name, char, count } : null;
	}

	/**
	 * The presses a layout saves with the shortcuts: its presses of the text
	 * typed as written, less its presses of the keys typed and one Backspace
	 * per undone expansion. Null for a layout that cannot type the magic key,
	 * whose left-out presses would count as saved.
	 * @param {object} layout - Library shape.
	 * @param {object} typedResult - analyse() on tablesFor's tables.
	 * @param {object} plainResult - analyse() on plainTables's tables, same options.
	 * @param {object} report - The transform's report.
	 * @returns {{name: string, saved: number, share: number}|null}
	 */
	function layoutSaving(layout, typedResult, plainResult, report) {
		if (untypeable(layout, typedResult)) return null;
		const before = plainResult.coverage.presses;
		const saved = before - typedResult.coverage.presses - report.undos;
		return { name: layout.name, saved, share: before > 0 ? (100 * saved) / before : 0 };
	}

	// ====================================
	// ====================================
	// ======= 4/ Markup and report =======
	// ====================================
	// ====================================

	/**
	 * The option's markup (a constant of this script and identifiers the page
	 * gives, no user data): the box, its help, where the hotstrings come from,
	 * the sections to tick, the report, the most used triggers and the savings
	 * by layout. Its strings are data-i18n keys; view().label() fills them.
	 * @param {string} prefix - The id of the box; every other id starts with it.
	 * @param {{muted: string, check: string, list: string, srOnly: string}} classes - The
	 *   page's classes; srOnly hides the sections' legend, which repeats their summary.
	 * @returns {string}
	 */
	function markup(prefix, classes) {
		return `<p class="${classes.check}">
			<input id="${prefix}" type="checkbox" aria-describedby="${prefix}-help" />
			<label for="${prefix}" data-i18n="layout_analysis.plus_typing.label"></label>
		</p>
		<p id="${prefix}-help" class="${classes.muted}" data-i18n="layout_analysis.plus_typing.help"></p>
		<p id="${prefix}-source" class="${classes.muted}" hidden></p>
		<details id="${prefix}-sections" hidden>
			<summary id="${prefix}-sections-name" data-i18n="layout_analysis.plus_typing.sections"></summary>
			<fieldset id="${prefix}-list" class="${classes.list}"><legend class="${classes.srOnly}" data-i18n="layout_analysis.plus_typing.sections"></legend></fieldset>
		</details>
		<p id="${prefix}-report" class="${classes.muted}" role="status" hidden></p>
		<details id="${prefix}-top" hidden>
			<summary data-i18n="layout_analysis.plus_typing.top"></summary>
			<ul id="${prefix}-top-list"></ul>
		</details>
		<details id="${prefix}-savings" hidden>
			<summary data-i18n="layout_analysis.plus_typing.savings"></summary>
			<p class="${classes.muted}" data-i18n="layout_analysis.plus_typing.savings_help"></p>
			<ul id="${prefix}-savings-list"></ul>
		</details>`;
	}

	/**
	 * Binds a markup() inside root.
	 * @param {HTMLElement} root - Holds the markup.
	 * @param {{prefix: string, check: string, host: object, ticked: function(): string[],
	 *   onTicked: function(string[]): void, onToggle: function(boolean): void}} options
	 *   - check: the class of a section's label; host: whether it reads the
	 *   user's hotstrings (loadHotstrings); ticked and onTicked: the visitor's
	 *   sections where it does not; onToggle: the box changed.
	 * @returns {{label: function(): void, show: function(object): void}}
	 */
	function view(root, options) {
		const INFO = window.LAYOUT_ANALYSIS_INFO;
		const t = INFO.t;
		const format = INFO.format;
		const p = options.prefix;
		const $ = (suffix) => root.querySelector(`#${p}${suffix}`);
		const fromHost = Boolean(options.host && typeof options.host.loadHotstrings === 'function');
		const el = (tag, text) => {
			const node = document.createElement(tag);
			if (text !== undefined) node.textContent = text;
			return node;
		};
		$('').addEventListener('change', (event) => options.onToggle(event.target.checked));

		/** The section boxes the visitor ticks where no host reads the user's hotstrings. */
		function fillSections() {
			const list = $('-list');
			const lang = INFO.locale();
			const labelOf = (section) => {
				if (section.label_key) return t(section.label_key);
				if (typeof section.label === 'string') return section.label;
				return section.label[lang] || section.label.en || section.label.fr || section.id;
			};
			const ticked = new Set(options.ticked());
			list.replaceChildren(
				// The group's legend stays first (WCAG H71); the boxes follow it.
				list.querySelector(':scope > legend'),
				// A rule the drivers apply in code has no entries to type with.
				...HOTSTRINGS.sections
					.filter((section) => !section.driver_rule)
					.map((section) => {
						const label = el('label');
						label.className = options.check;
						const box = el('input');
						box.type = 'checkbox';
						box.value = section.id;
						box.checked = ticked.has(section.id);
						box.addEventListener('change', () =>
							options.onTicked(
								knownSections(
									Array.from(list.querySelectorAll('input:checked'), (input) => input.value)
								)
							)
						);
						label.append(box, labelOf(section));
						return label;
					})
			);
		}

		/** Fills the strings of the markup and the section list (the page's language). */
		function label() {
			for (const node of root.querySelectorAll('[data-i18n]'))
				if (node.dataset.i18n.startsWith('layout_analysis.plus_typing.'))
					node.textContent = t(node.dataset.i18n);
			fillSections();
		}

		/**
		 * Shows the option's state.
		 * @param {{on: boolean, active: object|null, refusal: string|null,
		 *   typed: object|null, missing: object[], savings: object[]}} s - The
		 *   hotstrings last read, a REFUSALS code, the corpus typed, the layouts
		 *   that cannot type the magic key (untypeable) and each layout's saving
		 *   (layoutSaving, the null ones left out).
		 */
		function show(s) {
			$('').checked = s.on;
			const source = $('-source');
			source.textContent = fromHost
				? s.active && s.active.fromHost
					? t('layout_analysis.plus_typing.source_host', {
							sections: s.active.sections.length,
							personal: s.active.personal.length
						})
					: ''
				: t('layout_analysis.plus_typing.source_choice');
			source.hidden = !s.on || source.textContent === '';
			$('-sections').hidden = !s.on || fromHost;
			const report = $('-report');
			report.hidden = !s.on;
			$('-top').hidden = true;
			$('-savings').hidden = true;
			if (!s.on) return;
			if (s.refusal) {
				report.textContent = t(REFUSALS[s.refusal]);
				return;
			}
			if (!s.typed) {
				report.textContent = t('layout_analysis.plus_typing.none');
				return;
			}
			const r = s.typed.report;
			let text = t('layout_analysis.plus_typing.report', {
				replaced: format(r.replaced, 0),
				saved: format(r.saved, 0),
				share: format(r.characters ? (100 * r.saved) / r.characters : 0, 1),
				undos: format(r.undos, 0)
			});
			if (s.missing.length)
				text += ` ${t('layout_analysis.plus_typing.trigger_not_typeable', {
					layouts: s.missing.map((m) => `${m.name} (${m.char} ×${format(m.count, 0)})`).join(', ')
				})}`;
			report.textContent = text;
			$('-top-list').replaceChildren(
				...r.triggers
					.slice(0, TOP)
					.map((use) => el('li', `${use.trigger} → ${use.output} ×${format(use.count, 0)}`))
			);
			$('-top').hidden = r.triggers.length === 0;
			const savings = s.savings.slice().sort((a, b) => b.share - a.share);
			$('-savings-list').replaceChildren(
				...savings.map((saving) =>
					el(
						'li',
						t('layout_analysis.plus_typing.saving', {
							layout: saving.name,
							saved: format(saving.saved, 0),
							share: format(saving.share, 1)
						})
					)
				)
			);
			$('-savings').hidden = savings.length === 0;
		}

		label();
		return { label, show };
	}

	return Object.freeze({
		REFUSALS,
		refusal,
		isRefusal,
		knownSections,
		activeHotstrings,
		corpusText,
		createTyper,
		magicCharOf,
		countsFor,
		tablesFor,
		plainTables,
		untypeable,
		layoutSaving,
		markup,
		view
	});
})();
