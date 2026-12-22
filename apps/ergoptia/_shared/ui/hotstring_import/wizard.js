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
 * ==============================================================================
 */

/* global HOTSTRING_IMPORT, REMAP_IMPORT, REMAP_IMPORT_CATALOG, HotstringEditorPort */
// eslint-disable-next-line no-unused-vars
var HotstringImportWizard = (function () {
	'use strict';

	const MODAL_ID = 'import-modal';
	const OUTPUT_PREVIEW_CHARS = 80;
	const DATA_KEY = 'importRow';
	// Each id has its import.col.*, import.resolution.* or import.remap.col.* key.
	const ROW_COLUMNS = ['status', 'trigger', 'output', 'category', 'resolution'];
	const RESOLUTIONS = ['keep', 'replace', 'rename'];
	const REMAP_COLUMNS = ['key', 'kind', 'result'];
	// A path reads left to right inside a right-to-left sentence (Unicode isolates).
	const isolated = (path) => `\u2066${path}\u2069`;
	const CHOOSE_FILES_ID = 'import-choose-files';

	let sources = [];
	// The sources of the last drop or pick that could not be read, by name.
	let unread = [];
	// The user's answers to the advice, kept across redraws: a trigger to use
	// instead of the source's, and the rows left out of the import, each by its
	// source, place and original trigger.
	const renamed = new Map();
	const excluded = new Set();
	const rowKey = (source, item) => `${source}\u0000${item.where}\u0000${item.trigger}`;
	let planned = null;
	let lastImport = null;
	let built = false;

	const t = (key, values) => {
		let text = HotstringEditorPort.t(key);
		// Every key exists in all 21 locales (test-i18n gates); a missing one is a bug.
		if (typeof text !== 'string') throw new Error(`hotstring import: missing locale key ${key}`);
		for (const [name, value] of Object.entries(values || {}))
			text = text.split(`{${name}}`).join(String(value));
		return text;
	};

	/**
	 * Builds an element.
	 * @param {string} tag - The tag.
	 * @param {Object} [attributes] - Attributes; `text` sets the text, `on` the listeners.
	 * @param {Array<Node|string>} [children] - The children.
	 * @returns {HTMLElement} The element.
	 */
	function el(tag, attributes, children) {
		const node = document.createElement(tag);
		for (const [name, value] of Object.entries(attributes || {})) {
			if (value === null || value === undefined || value === false) continue;
			if (name === 'text') node.textContent = value;
			else if (name === 'on')
				for (const [type, fn] of Object.entries(value)) node.addEventListener(type, fn);
			else if (name === 'className') node.className = value;
			else node.setAttribute(name, value === true ? '' : value);
		}
		for (const child of children || []) if (child !== null) node.append(child);
		return node;
	}

	function announce(message) {
		document.getElementById('import-status').textContent = message;
	}

	/**
	 * Copies a text and says whether it worked. A page without a secure address
	 * (the macOS window) has no clipboard API: a selected field copies there.
	 * @param {string} text - What to copy.
	 * @param {string} done - The message once it is copied.
	 */
	async function copy(text, done) {
		try {
			await navigator.clipboard.writeText(text);
			announce(done);
		} catch (_) {
			const opener = document.activeElement;
			const field = el('textarea', { className: 'theme-sr-only', 'aria-hidden': 'true' });
			field.value = text;
			// Inside the dialog: the rest of the page is inert and takes no selection.
			document.getElementById(MODAL_ID).append(field);
			field.select();
			const copied = document.execCommand('copy');
			field.remove();
			if (opener) opener.focus();
			announce(copied ? done : t('import.copy_failed'));
		}
	}

	// ====================================
	// ====================================
	// ======= 1/ Dialog ==================
	// ====================================
	// ====================================

	function build() {
		if (built) return;
		built = true;
		const fileInput = el('input', {
			type: 'file',
			id: 'import-files',
			multiple: true,
			hidden: true,
			'aria-label': t('import.choose_files'),
			on: { change: onPicked }
		});
		const folderInput = el('input', {
			type: 'file',
			id: 'import-folder',
			multiple: true,
			webkitdirectory: true,
			hidden: true,
			'aria-label': t('import.choose_folder'),
			on: { change: onPicked }
		});
		const drop = el(
			'div',
			{
				id: 'import-drop',
				className: 'import-drop',
				on: { dragover: onDragOver, dragleave: onDragLeave, drop: onDrop }
			},
			[
				el('p', { text: t('import.drop') }),
				el('div', { className: 'import-actions' }, [
					el('button', {
						type: 'button',
						id: CHOOSE_FILES_ID,
						className: 'btn btn-s',
						text: t('import.choose_files'),
						on: { click: () => fileInput.click() }
					}),
					el('button', {
						type: 'button',
						className: 'btn btn-s',
						text: t('import.choose_folder'),
						on: { click: () => folderInput.click() }
					})
				]),
				fileInput,
				folderInput
			]
		);
		const paste = el('details', { className: 'import-paste' }, [
			el('summary', { text: t('import.paste_label') }),
			el('label', {
				for: 'import-paste-text',
				className: 'theme-sr-only',
				text: t('import.paste_label')
			}),
			el('textarea', { id: 'import-paste-text', rows: '6', spellcheck: 'false' }),
			el('button', {
				type: 'button',
				className: 'btn btn-s',
				text: t('import.paste_read'),
				on: { click: onPasted }
			})
		]);
		const category = el('div', { className: 'fg' }, [
			el('label', { for: 'import-category', text: t('import.default_category_label') }),
			el('input', {
				id: 'import-category',
				type: 'text',
				value: t('import.default_category'),
				on: { change: refresh }
			})
		]);
		const modal = el('div', { className: 'overlay', id: MODAL_ID, on: { keydown: onKeydown } }, [
			el(
				'section',
				{
					className: 'modal import-modal',
					role: 'dialog',
					'aria-modal': 'true',
					'aria-labelledby': 'import-title'
				},
				[
					el('h2', { id: 'import-title', text: t('import.title') }),
					el('p', { className: 'import-intro', text: t('import.intro') }),
					el('section', {
						id: 'import-detected',
						className: 'import-detected',
						'aria-labelledby': 'import-detected-title'
					}),
					drop,
					paste,
					whereToFind(),
					category,
					el('div', { id: 'import-groups' }),
					el('p', { id: 'import-status', className: 'import-status', role: 'status' }),
					el('footer', { className: 'modal-foot' }, [
						el('button', {
							type: 'button',
							id: 'import-undo',
							className: 'btn btn-s',
							hidden: true,
							text: t('import.undo'),
							on: { click: onUndo }
						}),
						el('button', {
							type: 'button',
							className: 'btn btn-s',
							text: HotstringEditorPort.t('common.close'),
							on: { click: close }
						}),
						el('button', {
							type: 'button',
							id: 'import-confirm',
							className: 'btn btn-p',
							disabled: true,
							text: t('import.nothing'),
							on: { click: onConfirm }
						})
					])
				]
			)
		]);
		document.body.append(modal);
	}

	/** The tools the driver found here, each with the folder or file to choose. */
	function drawDetected() {
		const found = HotstringEditorPort.importDetected()
			.map((entry) => ({ path: entry.path, tool: HOTSTRING_IMPORT.catalogueEntry(entry.id) }))
			.filter((entry) => entry.tool);
		const section = document.getElementById('import-detected');
		section.hidden = !found.length;
		if (!found.length) return section.replaceChildren();
		section.replaceChildren(
			el('h3', { id: 'import-detected-title', text: t('import.detected.title') }),
			el('p', { text: t('import.detected.hint') }),
			el(
				'ul',
				{},
				found.map(({ tool, path }) =>
					el('li', {}, [
						el('strong', { text: tool.name }),
						' ',
						el('code', { dir: 'ltr', text: path }),
						' ',
						el('button', {
							type: 'button',
							className: 'btn btn-sm btn-s',
							text: t('import.detected.copy_path'),
							'aria-label': `${t('import.detected.copy_path')} ${tool.name}`,
							on: { click: () => copy(path, t('import.detected.path_copied')) }
						})
					])
				)
			)
		);
	}

	/** The default data folders of the tools on this OS, from the catalogue. */
	function whereToFind() {
		const platform = HotstringEditorPort.platform();
		const items = HOTSTRING_IMPORT.formats.map((format) => {
			const row = HOTSTRING_IMPORT.catalogueEntry(format.id);
			const locations = (row.locations || {})[platform] || [];
			const shown = locations.map((location) =>
				[location.base === 'HOME' ? '~' : `%${location.base}%`.replace(/^%(XDG_\w+)%$/, '$$$1')]
					.concat(location.segments)
					.join('/')
			);
			return el('li', {
				text: shown.length
					? t('import.where_folder', { tool: row.name, path: shown.map(isolated).join(', ') })
					: t('import.where_export', { tool: row.name })
			});
		});
		return el('details', { className: 'import-where' }, [
			el('summary', { text: t('import.where_title') }),
			el('ul', {}, items)
		]);
	}

	function open() {
		build();
		drawDetected();
		HotstringEditorPort.openModal(MODAL_ID);
		announce('');
	}

	function close() {
		HotstringEditorPort.closeModal(MODAL_ID);
	}

	/** Escape closes the dialog, unless it cancels a character being composed. */
	function onKeydown(event) {
		if (event.key === 'Escape' && !event.isComposing && event.keyCode !== 229) close();
	}

	// ====================================
	// ====================================
	// ======= 2/ Reading sources =========
	// ====================================
	// ====================================

	function onDragOver(event) {
		event.preventDefault();
		event.dataTransfer.dropEffect = 'copy';
		event.currentTarget.classList.add('over');
	}

	function onDragLeave(event) {
		event.currentTarget.classList.remove('over');
	}

	/** Reads every dropped file and folder (each folder is one source). */
	async function onDrop(event) {
		event.preventDefault();
		event.currentTarget.classList.remove('over');
		const items = [...(event.dataTransfer.items || [])].map((item) =>
			item.webkitGetAsEntry ? item.webkitGetAsEntry() : null
		);
		if (items.length && items.every(Boolean)) {
			for (const entry of items) await addSource(entry.name, () => readEntry(entry, ''));
		} else {
			for (const file of event.dataTransfer.files)
				await addSource(file.name, async () => [await readFile(file, file.name)]);
		}
		sourcesRead();
	}

	/** A file input change: a folder pick is one source, picked files one each. */
	async function onPicked(event) {
		const files = [...event.target.files];
		if (event.target.id === 'import-folder' && files.length) {
			await addSource(files[0].webkitRelativePath.split('/')[0], () =>
				Promise.all(
					files.map((file) => readFile(file, file.webkitRelativePath.split('/').slice(1).join('/')))
				)
			);
		} else
			for (const file of files)
				await addSource(file.name, async () => [await readFile(file, file.name)]);
		event.target.value = '';
		sourcesRead();
	}

	async function onPasted() {
		const area = document.getElementById('import-paste-text');
		if (!area.value.trim()) return;
		await addSource(t('import.pasted_name'), async () => [
			{ path: 'pasted.txt', bytes: new TextEncoder().encode(area.value) }
		]);
		area.value = '';
		sourcesRead();
	}

	async function readFile(file, relative) {
		return { path: relative, bytes: new Uint8Array(await file.arrayBuffer()) };
	}

	/**
	 * Reads a dropped entry into source entries, paths relative to the
	 * dropped folder (a dropped file is its own name).
	 * @param {FileSystemEntry} entry - The entry.
	 * @param {string} relative - Its path below the dropped folder ('' for the root).
	 * @returns {Promise<Array<{path: string, bytes: Uint8Array}>>} Its files.
	 */
	async function readEntry(entry, relative) {
		if (entry.isFile) {
			const file = await new Promise((resolve, reject) => entry.file(resolve, reject));
			return [await readFile(file, relative || entry.name)];
		}
		const reader = entry.createReader();
		const children = [];
		for (;;) {
			const batch = await new Promise((resolve, reject) => reader.readEntries(resolve, reject));
			if (!batch.length) break;
			children.push(...batch);
		}
		const result = [];
		for (const child of children.sort((a, b) => (a.name < b.name ? -1 : 1)))
			result.push(...(await readEntry(child, relative ? `${relative}/${child.name}` : child.name)));
		return result;
	}

	/**
	 * Reads one source and files its reports: one, or both when the source
	 * holds hotstrings and remaps.
	 * @param {string} name - The source's name.
	 * @param {function(): Promise<Array<{path: string, bytes: Uint8Array}>>} read - Reads its files.
	 */
	async function addSource(name, read) {
		try {
			const source = HOTSTRING_IMPORT.makeSource(name, await read());
			const reports = REMAP_IMPORT.reports(
				source,
				HOTSTRING_IMPORT.detect(source),
				HOTSTRING_IMPORT.catalogueEntry
			);
			if (reports.hotstrings || !reports.remaps)
				sources.push({ source, format: reports.hotstrings, remap: null });
			if (reports.remaps) sources.push({ source, format: null, remap: reports.remaps });
		} catch (_) {
			unread.push(name);
		}
	}

	/** Shows the preview of what was just read, and says so. */
	function sourcesRead() {
		refresh();
		const read = new Set(sources.map((entry) => entry.source)).size;
		announce(
			unread.length
				? unread.map((name) => t('import.read_error', { name })).join(' ')
				: t('import.read_done', { count: read })
		);
		unread = [];
	}

	// ====================================
	// ====================================
	// ======= 3/ Preview =================
	// ====================================
	// ====================================

	/** Reparses every source with its format and redraws the preview. */
	function refresh() {
		const results = sources
			.filter((entry) => !entry.remap)
			.map(({ source, format }) =>
				format ? HOTSTRING_IMPORT.parse(source, format) : HOTSTRING_IMPORT.parse(source)
			);
		for (const result of results) {
			if (!result.format) continue;
			result.items = result.items.filter((item) => !excluded.has(rowKey(result.source, item)));
			for (const item of result.items) {
				const key = rowKey(result.source, item);
				item.key = key;
				if (renamed.has(key)) item.trigger = renamed.get(key);
			}
		}
		const previous = planned;
		planned = HOTSTRING_IMPORT.plan(results, HotstringEditorPort.data(), {
			defaultCategory: defaultCategory()
		});
		// A resolution the user chose survives a redraw of the same rows.
		if (previous)
			planned.groups.forEach((group, groupIndex) =>
				group.rows.forEach((row, rowIndex) => {
					const before = previous.groups[groupIndex] && previous.groups[groupIndex].rows[rowIndex];
					if (before && before.item.trigger === row.item.trigger && row.status === before.status)
						row.resolution = before.resolution;
				})
			);
		draw();
	}

	function defaultCategory() {
		const value = document.getElementById('import-category').value.trim();
		return value || t('import.default_category');
	}

	/**
	 * Redraws the preview without losing the reader's place: the focus goes back
	 * to the control it was on, or to the nearest one of its kind left when the
	 * redraw removed it, and an opened disclosure stays open.
	 * @param {HTMLElement} container - The preview.
	 * @param {Array<Node>} children - Its new content.
	 */
	function redraw(container, children) {
		const focused = container.contains(document.activeElement) ? document.activeElement.id : null;
		const opened = [...container.querySelectorAll('details[open]')].map((details) => details.id);
		container.replaceChildren(...children);
		for (const id of opened) {
			const details = document.getElementById(id);
			if (details) details.open = true;
		}
		if (focused === null) return;
		const [, kind, index] = /^(.*?)(?:-(\d+))?$/.exec(focused);
		let target = document.getElementById(focused);
		for (let before = Number(index) - 1; !target && before >= 0; before--)
			target = document.getElementById(`${kind}-${before}`);
		(target || document.getElementById(CHOOSE_FILES_ID)).focus();
	}

	function draw() {
		const container = document.getElementById('import-groups');
		const hotstringSources = sources.filter((entry) => !entry.remap);
		redraw(container, [
			...[drawAdvice()].filter(Boolean),
			...planned.groups.map((group, index) =>
				drawGroup(group, sources.indexOf(hotstringSources[index]))
			),
			...sources.filter((entry) => entry.remap).map((entry) => drawRemapGroup(entry))
		]);
		const count = planned.groups.reduce(
			(total, group) =>
				total +
				group.rows.filter((row) => row.status === 'new' || row.resolution !== 'keep').length,
			0
		);
		const confirm = document.getElementById('import-confirm');
		confirm.disabled = count === 0;
		confirm.textContent = count ? t('import.confirm', { count }) : t('import.nothing');
	}

	function drawGroup(group, index) {
		const sourceIndex = index;
		const formatSelect = el(
			'select',
			{
				id: `import-format-${index}`,
				on: {
					change: (event) => {
						sources[sourceIndex].format = event.target.value || null;
						refresh();
					}
				}
			},
			[el('option', { value: '', text: t('import.format_unknown') })].concat(
				HOTSTRING_IMPORT.formats.map((format) =>
					el('option', {
						value: format.id,
						selected: format.id === group.format,
						text: HOTSTRING_IMPORT.catalogueEntry(format.id).name
					})
				)
			)
		);
		const titleId = `import-title-${index}`;
		const counts = { new: 0, duplicate: 0, conflict: 0 };
		group.rows.forEach((row) => counts[row.status]++);
		const header = el('header', { className: 'import-group-head' }, [
			el('h3', { id: titleId, text: group.source }),
			el('label', { for: `import-format-${index}`, text: t('import.format_label') }),
			formatSelect,
			el('button', {
				type: 'button',
				id: `import-remove-${index}`,
				className: 'btn btn-sm btn-s',
				text: t('import.remove_source'),
				'aria-label': `${t('import.remove_source')} ${group.source}`,
				on: {
					click: () => {
						sources.splice(sourceIndex, 1);
						refresh();
					}
				}
			})
		]);
		const parts = [header];
		if (!group.format) {
			const report = JSON.stringify(group.diagnostic, null, 2);
			parts.push(
				el('p', { text: t('import.diagnostic_hint') }),
				el(
					'pre',
					{ className: 'import-report', tabindex: '0', 'aria-label': t('import.diagnostic_title') },
					[report]
				),
				el('button', {
					type: 'button',
					className: 'btn btn-sm btn-s',
					text: t('import.copy_report'),
					on: { click: () => copy(report, t('import.copied')) }
				})
			);
			return el('section', { className: 'import-group', 'aria-labelledby': titleId }, parts);
		}
		parts.push(
			el('p', {
				text: t('import.group_counts', {
					new: counts.new,
					duplicate: counts.duplicate,
					conflict: counts.conflict,
					skipped: group.skipped.length
				})
			})
		);
		if (group.rows.length) parts.push(rowsTable(group, index));
		if (group.skipped.length)
			parts.push(
				el('details', { id: `import-skipped-${index}` }, [
					el('summary', { text: `${t('import.skipped_title')} (${group.skipped.length})` }),
					el(
						'ul',
						{},
						group.skipped.map((skipped) =>
							el('li', {
								text: `${skipped.label || skipped.where} — ${t('import.skip.' + skipped.code)}${skipped.detail ? ' (' + skipped.detail + ')' : ''}`
							})
						)
					)
				])
			);
		if (group.warnings.length)
			parts.push(
				el('details', { id: `import-warnings-${index}` }, [
					el('summary', { text: `${t('import.warnings_title')} (${group.warnings.length})` }),
					el(
						'ul',
						{},
						group.warnings.map((warning) =>
							el('li', { text: `${warning.where} — ${t('import.warn.' + warning.code)}` })
						)
					)
				])
			);
		return el('section', { className: 'import-group', 'aria-labelledby': titleId }, parts);
	}

	/** The imported rows of a plan that carry a trigger. */
	function rowsWith(trigger) {
		return planned.groups.flatMap((group) =>
			group.rows.filter((row) => row.item.trigger === trigger)
		);
	}

	/**
	 * The advice on the plan, each with the action that follows it: use the
	 * suggested trigger, or import only one of several triggers of one text.
	 * @returns {?HTMLElement} The panel, or null without advice.
	 */
	function drawAdvice() {
		const advice = HOTSTRING_IMPORT.advise(planned, HotstringEditorPort.data());
		if (!advice.length) return null;
		const items = advice.map((entry, index) => {
			const id = `import-advice-${index}`;
			const values = {
				trigger: entry.triggers[0],
				triggers: entry.triggers.join(' », « '),
				word: entry.word || '',
				suggestion: entry.suggestion || ''
			};
			let action = null;
			if (entry.suggestion)
				action = el('button', {
					type: 'button',
					id,
					className: 'btn btn-sm btn-s',
					text: t('import.advice.use_suggestion', values),
					on: {
						click: () => {
							for (const row of rowsWith(entry.triggers[0]))
								renamed.set(row.item.key, entry.suggestion);
							refresh();
							announce(t('import.advice.applied'));
						}
					}
				});
			else {
				// Keep the trigger the user already has, else the first one imported.
				const imported = new Set(entry.triggers.filter((trigger) => rowsWith(trigger).length));
				const keep = entry.triggers.find((trigger) => !imported.has(trigger)) || entry.triggers[0];
				action = el('button', {
					type: 'button',
					id,
					className: 'btn btn-sm btn-s',
					text: t('import.advice.keep_one', { trigger: keep }),
					on: {
						click: () => {
							for (const trigger of entry.triggers)
								if (trigger !== keep)
									for (const row of rowsWith(trigger)) excluded.add(row.item.key);
							refresh();
							announce(t('import.advice.applied'));
						}
					}
				});
			}
			return el('li', {}, [
				el('span', { text: t('import.advice.' + entry.code, values) + ' ' }),
				action
			]);
		});
		return el(
			'section',
			{ className: 'import-group import-advice', 'aria-labelledby': 'import-advice-title' },
			[
				el('h3', { id: 'import-advice-title', text: t('import.advice.title') }),
				el('p', { text: t('import.advice.hint') }),
				el('ul', {}, items)
			]
		);
	}

	/** A remap file: what Ergoptia's tap-hold can reproduce, and why not the rest. */
	function drawRemapGroup(entry) {
		const report = REMAP_IMPORT.parse(
			entry.source,
			REMAP_IMPORT.catalogue(REMAP_IMPORT_CATALOG),
			entry.remap
		);
		const titleId = `import-title-${sources.indexOf(entry)}`;
		const fragment = REMAP_IMPORT.fragment(report.items);
		const head = el(
			'tr',
			{},
			REMAP_COLUMNS.map((column) =>
				el('th', { scope: 'col', text: t('import.remap.col.' + column) })
			)
		);
		const rows = report.items.map((item) =>
			el('tr', { className: `import-row ${item.maps ? 'new' : 'duplicate'}` }, [
				el('th', { scope: 'row' }, [el('code', { text: item.key || item.where })]),
				el('td', { text: t('import.remap_kind.' + item.kind) }),
				el('td', {
					text: item.maps
						? t('import.remap.maps', {
								setting: Object.entries(item.setting)
									.map(([field, value]) => `${field} = "${value}"`)
									.join(', ')
							})
						: t('import.remap_reason.' + item.reason)
				})
			])
		);
		const parts = [
			el('header', { className: 'import-group-head' }, [
				el('h3', { id: titleId, text: `${entry.source.name} — ${t('import.remap.title')}` }),
				el('button', {
					type: 'button',
					id: `import-remove-${sources.indexOf(entry)}`,
					className: 'btn btn-sm btn-s',
					text: t('import.remove_source'),
					'aria-label': `${t('import.remove_source')} ${entry.source.name}`,
					on: {
						click: () => {
							sources.splice(sources.indexOf(entry), 1);
							refresh();
						}
					}
				})
			]),
			el('p', { text: fragment ? t('import.remap.intro') : t('import.remap.none') }),
			el(
				'div',
				{
					className: 'import-table-wrap',
					tabindex: '0',
					role: 'group',
					'aria-label': entry.source.name
				},
				[
					el('table', { className: 'import-table' }, [
						el('thead', {}, [head]),
						el('tbody', {}, rows)
					])
				]
			)
		];
		if (fragment)
			parts.push(
				el('pre', { className: 'import-report', tabindex: '0', 'aria-label': 'tap_hold.toml' }, [
					fragment
				]),
				el('button', {
					type: 'button',
					className: 'btn btn-sm btn-s',
					text: t('import.remap.copy_fragment'),
					on: { click: () => copy(fragment, t('import.remap.copied')) }
				})
			);
		return el('section', { className: 'import-group', 'aria-labelledby': titleId }, parts);
	}

	function rowsTable(group, groupIndex) {
		const head = el(
			'tr',
			{},
			ROW_COLUMNS.map((column) => el('th', { scope: 'col', text: t('import.col.' + column) }))
		);
		const body = group.rows.map((row, rowIndex) => {
			// A plain output shows its braces as typed, not as their {{} escapes.
			const shown = row.item.template
				? row.item.output
				: row.item.output.replace(/\{([{}])\}/g, '$1');
			const output =
				shown.length > OUTPUT_PREVIEW_CHARS ? shown.slice(0, OUTPUT_PREVIEW_CHARS) + '…' : shown;
			const checks = row.item.lookalikes.map((code) =>
				el('li', { text: t('import.lookalike.' + code) })
			);
			const category = row.category.existing
				? (
						HotstringEditorPort.data().sections.find(
							(section) => section.name === row.category.existing
						) || {}
					).description || row.category.existing
				: t('import.category_new', { name: row.category.name });
			let resolution = el('span', { text: '—' });
			if (row.status !== 'new') {
				const id = `import-resolution-${groupIndex}-${rowIndex}`;
				// The visible label repeats the column's name: at a high zoom the
				// header row is off screen. The trigger tells the lists apart.
				resolution = el('label', { for: id, className: 'import-resolution' }, [
					`${t('import.col.resolution')} `,
					el('span', { className: 'theme-sr-only', text: row.item.trigger }),
					el(
						'select',
						{
							id,
							on: {
								change: (event) => {
									row.resolution = event.target.value;
									draw();
								}
							}
						},
						RESOLUTIONS.map((value) =>
							el('option', {
								value,
								selected: row.resolution === value,
								text: t('import.resolution.' + value)
							})
						)
					)
				]);
			}
			const status =
				t('import.status.' + row.status) +
				(row.against === 'import' ? ` (${t('import.against_import')})` : '');
			return el(
				'tr',
				{
					className: `import-row ${row.status}`,
					['data-' + DATA_KEY]: `${groupIndex}:${rowIndex}`
				},
				[
					el('td', { text: status }),
					el('th', { scope: 'row' }, [el('code', { text: row.item.trigger })]),
					el('td', {}, [
						el('code', { text: output }),
						checks.length ? el('ul', { className: 'import-checks' }, checks) : null
					]),
					el('td', { text: category }),
					el('td', {}, [resolution])
				]
			);
		});
		return el(
			'div',
			{ className: 'import-table-wrap', tabindex: '0', role: 'group', 'aria-label': group.source },
			[el('table', { className: 'import-table' }, [el('thead', {}, [head]), el('tbody', {}, body)])]
		);
	}

	// ====================================
	// ====================================
	// ======= 4/ Import and undo =========
	// ====================================
	// ====================================

	function onConfirm() {
		if (!planned) return;
		const applied = HOTSTRING_IMPORT.apply(planned, HotstringEditorPort.data());
		HotstringEditorPort.replace(applied.data);
		lastImport = applied;
		const { summary } = applied;
		sources = [];
		planned = null;
		renamed.clear();
		excluded.clear();
		document.getElementById('import-groups').replaceChildren();
		document.getElementById('import-undo').hidden = false;
		const confirm = document.getElementById('import-confirm');
		confirm.disabled = true;
		confirm.textContent = t('import.nothing');
		announce(t('import.done', summary));
	}

	function onUndo() {
		if (!lastImport) return;
		const reverted = HOTSTRING_IMPORT.revert(HotstringEditorPort.data(), lastImport.changes);
		HotstringEditorPort.replace(reverted.data);
		lastImport = null;
		document.getElementById('import-undo').hidden = true;
		announce(
			reverted.edited ? t('import.undone_edited', { count: reverted.edited }) : t('import.undone')
		);
	}

	return Object.freeze({ open, close });
})();
