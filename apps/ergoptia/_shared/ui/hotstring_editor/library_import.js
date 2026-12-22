// _shared/ui/hotstring_editor/library_import.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Library Import
 * DESCRIPTION:
 * The editor's import dialog: the user chooses or drops one or several files
 * (or pastes a text), each is read by _shared/ui/hotstring_import.js, and a
 * preview lists every entry with its outcome before anything is written: new,
 * already taken, shadowed by an entry that fires first, or holding a variable
 * that has no equivalent. Unreadable lines, skipped scripts and unknown files
 * are listed per source. The ticked entries are added through the editor's own
 * save (persist), so the driver writes them as it writes any edit.
 *
 * FEATURES & RATIONALE:
 * 1. Safe defaults: only new, fully translated entries start ticked; a taken
 *    or shadowed trigger, or an untranslated variable, waits for the user.
 *    Each ticked entry is judged against the library and the entries ticked
 *    above it, so two imported duplicates do not both arrive.
 * 2. Folders become sections: a folder whose name matches an existing section
 *    joins it; « Keep the folders » off puts everything in one section.
 * 3. Files are read in the page (FileReader, DecompressionStream for the
 *    .alfredsnippets archive): no host call, so the dialog is the same on the
 *    three drivers.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var LIBRARY_IMPORT = (function () {
	'use strict';

	// The section that receives entries without a folder.
	const DEFAULT_SECTION = 'imported';
	const ARCHIVE = /\.alfredsnippets$/i;
	const STATUS_KEYS = Object.freeze({
		new: 'editor.hotstrings.import_status_new',
		taken: 'editor.hotstrings.import_status_taken',
		shadowed: 'editor.hotstrings.import_status_shadowed',
		untranslated: 'editor.hotstrings.import_status_untranslated'
	});
	const REASON_KEYS = Object.freeze({
		unreadable: 'editor.hotstrings.import_reason_unreadable',
		no_trigger: 'editor.hotstrings.import_reason_no_trigger',
		no_output: 'editor.hotstrings.import_reason_no_output',
		script: 'editor.hotstrings.import_reason_script',
		rich: 'editor.hotstrings.import_reason_rich',
		bad_file: 'editor.hotstrings.import_reason_bad_file',
		unknown_format: 'editor.hotstrings.import_reason_unknown_format',
		untranslated: 'editor.hotstrings.import_reason_untranslated'
	});
	let sources = [];

	// ============================
	// ======= 1/ Reading =========
	// ============================

	/**
	 * Reads the chosen or dropped files into sources, archives unpacked.
	 * @param {FileList|File[]} files - The files.
	 * @returns {Promise<Object[]>} One source result per readable file.
	 */
	async function readFiles(files) {
		const out = [];
		for (const file of Array.from(files)) {
			if (ARCHIVE.test(file.name)) {
				const collection = file.name.replace(ARCHIVE, '');
				const merged = HOTSTRING_IMPORT.parse(file.name, '{}');
				merged.format = HOTSTRING_IMPORT.FORMAT.alfred;
				merged.warnings = [];
				try {
					const inner = await HOTSTRING_IMPORT.unzip(await file.arrayBuffer());
					inner
						.filter((f) => /\.json$/i.test(f.name))
						.forEach((f) => {
							const one = HOTSTRING_IMPORT.parse(f.name, f.text, collection);
							merged.entries.push(...one.entries);
							merged.warnings.push(...one.warnings);
							merged.skipped.push(...one.skipped);
						});
				} catch (_) {
					merged.warnings.push({ line: null, reason: HOTSTRING_IMPORT.REASON.badFile });
				}
				out.push(merged);
			} else {
				out.push(HOTSTRING_IMPORT.parse(file.name, await file.text()));
			}
		}
		return out;
	}

	// ============================
	// ======= 2/ Judging =========
	// ============================

	/** @returns {Object[]} Every entry of the library. */
	function libraryEntries() {
		const out = [];
		D.sections.forEach((s) => (s.entries || []).forEach((e) => out.push(e)));
		// A turned-off entry takes no trigger.
		return out.filter((e) => e.enabled !== false);
	}

	/**
	 * Gives each imported entry its status against the library and the ticked
	 * entries above it; the first pass also sets the default ticks.
	 * @param {boolean} initial - True sets the ticks from the statuses.
	 */
	function judge(initial) {
		const accepted = libraryEntries();
		const options = { terminators: Array.from(DEFAULT_TERMINATOR_CHARS) };
		sources.forEach((src) =>
			src.entries.forEach((entry) => {
				const verdict = HOTSTRING_TRIGGER_CONFLICTS.analyse(entry, accepted, options);
				entry.status = entry.note
					? 'untranslated'
					: verdict.verdict === 'free'
						? 'new'
						: verdict.verdict;
				entry.other = verdict.taken[0] || verdict.shadowedBy[0] || null;
				if (initial) entry.picked = entry.status === 'new';
				// A ticked conflict arrives turned off, so it takes no trigger either.
				if (entry.picked && entry.status === 'new') accepted.push(entry);
			})
		);
	}

	// ============================
	// ======= 3/ Preview =========
	// ============================

	/** Says a reason in words. */
	function reasonText(item) {
		const text = _t(REASON_KEYS[item.reason]);
		const where = item.line ? _t('editor.hotstrings.import_line').replace('{line}', item.line) : '';
		const what = item.trigger ? ' « ' + item.trigger + ' »' : '';
		return (where ? where + ' — ' : '') + text + what;
	}

	/** Builds one source's preview. */
	function sourceHtml(src, si) {
		const format = HOTSTRING_IMPORT.FORMAT_LABEL[src.format] || '';
		let html = '<section class="imp-src" aria-labelledby="imp-src-' + si + '">';
		html +=
			'<h3 id="imp-src-' +
			si +
			'">' +
			escapeHtml(src.name) +
			(format ? ' <small>' + escapeHtml(format) + '</small>' : '') +
			'</h3>';
		if (src.entries.length) {
			html += '<ul class="imp-rows">';
			src.entries.forEach((e, ei) => {
				const status = _t(STATUS_KEYS[e.status]);
				const other = e.other ? ' « ' + toShown(e.other.trigger) + ' »' : '';
				html +=
					'<li class="imp-row" data-status="' +
					e.status +
					'"><label><input type="checkbox" class="imp-pick" data-si="' +
					si +
					'" data-ei="' +
					ei +
					'"' +
					(e.picked ? ' checked' : '') +
					' /> <strong class="imp-trig">' +
					escapeHtml(toShown(e.trigger)) +
					'</strong> <span class="imp-arrow" aria-hidden="true">→</span> <samp class="imp-out">' +
					escapeHtml(toShown(e.output)) +
					'</samp></label> <small class="imp-status"' +
					(e.other ? ' title="' + escapeHtml(toShown(e.other.output || '')) + '"' : '') +
					'>' +
					escapeHtml(status + other) +
					(e.section ? ' · ' + escapeHtml(e.section) : '') +
					'</small></li>';
			});
			html += '</ul>';
		}
		const list = (items, key) =>
			items.length
				? '<details class="imp-notes"><summary>' +
					escapeHtml(_t(key).replace('{count}', items.length)) +
					'</summary><ul>' +
					items.map((w) => '<li>' + escapeHtml(reasonText(w)) + '</li>').join('') +
					'</ul></details>'
				: '';
		html += list(src.warnings, 'editor.hotstrings.import_warnings');
		html += list(src.skipped, 'editor.hotstrings.import_skipped');
		return html + '</section>';
	}

	/** Draws the preview and the import button's count. */
	function draw() {
		const preview = document.getElementById('import-preview');
		preview.innerHTML = sources.map(sourceHtml).join('');
		const picked = sources.reduce((n, s) => n + s.entries.filter((e) => e.picked).length, 0);
		const button = document.getElementById('import-go');
		button.disabled = picked === 0;
		button.textContent = _t('editor.hotstrings.import_go').replace('{count}', picked);
		document.getElementById('import-status').textContent = sources.length
			? _t('editor.hotstrings.import_summary').replace('{count}', picked)
			: '';
	}

	/** Adds sources, judges them and draws them. */
	function show(results) {
		sources = sources.concat(results);
		judge(true);
		draw();
	}

	// ============================
	// ======= 4/ Writing =========
	// ============================

	/**
	 * Finds or creates the section an imported folder lands in.
	 * @param {string|null} folder - The folder name.
	 * @returns {Object} The section.
	 */
	function sectionFor(folder) {
		const keep = document.getElementById('import-folders').checked;
		const label = keep && folder ? folder : _t('editor.hotstrings.import_section');
		const wanted = label.toLowerCase();
		let section = D.sections.find(
			(s) => (s.description || s.name).toLowerCase() === wanted || s.name === wanted
		);
		if (section) return section;
		const base =
			(keep && folder
				? folder
						.normalize('NFD')
						.replace(/\p{M}/gu, '')
						.toLowerCase()
						.replace(/[^a-z0-9_]+/g, '_')
						.replace(/^_+|_+$/g, '')
				: '') || DEFAULT_SECTION;
		let name = base;
		for (let n = 2; D.sections.some((s) => s.name === name); n++) name = base + '_' + n;
		section = { name, description: label, entries: [], _exp: true };
		D.sections.push(section);
		return section;
	}

	/** Adds the ticked entries to the library and saves it. */
	function commit() {
		let added = 0;
		const touched = new Set();
		sources.forEach((src) =>
			src.entries.forEach((e) => {
				if (!e.picked) return;
				const section = sectionFor(e.section);
				const entry = {
					trigger: e.trigger,
					output: e.output,
					is_word: e.is_word,
					auto_expand: e.auto_expand,
					is_case_sensitive: e.is_case_sensitive,
					final_result: false,
					is_case_sensitive_strict: e.is_case_sensitive_strict
				};
				if (e.template) entry.template = true;
				// A taken, shadowed or half-translated entry arrives turned off.
				if (e.status !== 'new') entry.enabled = false;
				if (rowIdentityMode) entry.origin_id = 'new:' + ++nextNewRowId;
				section.entries.push(entry);
				touched.add(section);
				added++;
			})
		);
		touched.forEach((section) => {
			section.entries.sort(compareTriggers);
			section._exp = true;
		});
		sources = [];
		closeModal('import-modal');
		if (added) persist();
	}

	// ============================
	// ======= 5/ Wiring ==========
	// ============================

	/** Opens the dialog empty. */
	function open() {
		sources = [];
		document.getElementById('import-files').value = '';
		document.getElementById('import-paste').value = '';
		draw();
		openModal('import-modal');
	}

	/** Wires the dialog once the page is ready. */
	function wire() {
		const modal = document.getElementById('import-modal');
		document.getElementById('import-open').addEventListener('click', open);
		document.getElementById('import-files').addEventListener('change', async (event) => {
			show(await readFiles(event.target.files));
		});
		document.getElementById('import-paste-read').addEventListener('click', () => {
			const text = document.getElementById('import-paste').value;
			if (text.trim()) show([HOTSTRING_IMPORT.parse(_t('editor.hotstrings.import_pasted'), text)]);
		});
		document.getElementById('import-preview').addEventListener('change', (event) => {
			const box = event.target;
			if (!box.classList.contains('imp-pick')) return;
			sources[Number(box.dataset.si)].entries[Number(box.dataset.ei)].picked = box.checked;
			judge(false);
			draw();
		});
		document.getElementById('import-folders').addEventListener('change', draw);
		document.getElementById('import-go').addEventListener('click', commit);
		document
			.getElementById('import-cancel')
			.addEventListener('click', () => closeModal('import-modal'));
		modal.addEventListener('dragover', (event) => {
			event.preventDefault();
			modal.classList.add('dropping');
		});
		modal.addEventListener('dragleave', () => modal.classList.remove('dropping'));
		modal.addEventListener('drop', async (event) => {
			event.preventDefault();
			modal.classList.remove('dropping');
			if (event.dataTransfer && event.dataTransfer.files.length)
				show(await readFiles(event.dataTransfer.files));
		});
		modal.addEventListener('keydown', (event) => {
			if (event.key === 'Escape') closeModal('import-modal');
		});
	}

	return Object.freeze({ wire, open, readFiles });
})();
