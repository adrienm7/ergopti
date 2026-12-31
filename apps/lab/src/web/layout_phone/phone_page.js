// apps/lab/src/web/layout_phone/phone_page.js

/**
 * ==============================================================================
 * MODULE: The Lab's Phone Page
 * DESCRIPTION:
 * Brings a layout into the keyboard of a phone from any format of the Lab, and
 * changes one: its keys, its dead keys, its long presses. The application opens
 * the page and keeps what it gives (the frame:
 * app_pages.md of the touch keyboard).
 *
 * FEATURES & RATIONALE:
 * 1. The words and the gestures are the Studio's: who knows one knows the other.
 * 2. Nothing is added before its preview, with what could not be kept said in full.
 * 3. A draft is given to the application at each change, so a call or an
 *    application opened meanwhile loses nothing.
 *
 * MESSAGES (beside those of the frame):
 *   open    view (« import » or « edit »), language, languages [[id, name]],
 *           names {name: id} of the user's own layouts, least (the fewest keys),
 *           and what to open: file {name, base64}, text, or layout with held and id,
 *           and export to begin with the formats of a file to save
 *   add     layout, held, id (the own layout it replaces, or null), use
 *   refused why: the application did not keep it
 *   try     layout, held; answered by trying {ours}; tried when the try ends
 * ==============================================================================
 */

/* global APP_PAGE, ERGOPTI_EDIT_HISTORY, LAYOUT_FORMATS, LAYOUT_PHONE, LAYOUT_PHONE_BOARD, LAYOUT_PHONE_PARTS, LAYOUT_PHONE_SHEETS */
(function () {
	'use strict';

	const { t, el, button, actions, labelled, select, sheet, closeSheet } = LAYOUT_PHONE_PARTS;
	const Desk = LAYOUT_PHONE;
	const TOML = 'application/toml';

	/** What the application said when it opened the page. */
	let given = null;
	/** What the back gesture does on the view shown. */
	let back = () => APP_PAGE.close();

	const at = (id) => document.getElementById(id);

	/** Says something: a screen reader hears it at once, and it stays above the view. */
	function say(text, failed = false) {
		at('lp-status').textContent = text;
		at('lp-status').classList.toggle('lp-failed', failed);
	}

	/** Shows a view under its title, which takes the focus so that it is read. */
	function show(title, ...content) {
		say('');
		at('lp-title').textContent = title;
		at('lp-view').replaceChildren(...content);
		window.scrollTo(0, 0);
		at('lp-title').focus({ preventScroll: true });
	}

	const worded = ({ key, values }) => t(key, values);
	const bytesOf = (base64) => Uint8Array.from(window.atob(base64), (sign) => sign.charCodeAt(0));

	// ==========================
	// ======= 1/ Import ========
	// ==========================

	/** Reads what the user gave, then shows it, or says why not on the view they are on. */
	async function take(source) {
		say(t('common.loading'));
		let layouts;
		try {
			layouts = await Desk.read(source);
		} catch (error) {
			say(worded(LAYOUT_FORMATS.refusalMessage(error)), true);
			return;
		}
		if (layouts.length === 1) preview(layouts[0]);
		else choose(layouts);
	}

	function importing() {
		back = () => APP_PAGE.close();
		const text = el('textarea', {
			className: 'lp-input lp-paste',
			rows: 5,
			spellcheck: false,
			attributes: { autocapitalize: 'none', autocorrect: 'off', dir: 'auto' }
		});
		show(
			t('layout_phone.title'),
			el('p', { textContent: t('layout_phone.import_note') }),
			actions(button(t('layout_editor.start.file'), () => APP_PAGE.send('pick'), { main: true })),
			labelled(t('layout_phone.paste'), text),
			actions(
				button(t('layout_phone.read'), () => {
					if (text.value.trim() === '') text.focus();
					else take({ text: text.value });
				})
			)
		);
	}

	/** A link may hold several layouts. */
	function choose(layouts) {
		back = importing;
		show(
			t('layout_analysis.layouts.label'),
			el(
				'ul',
				{ className: 'lp-choices' },
				...layouts.map((layout) =>
					el(
						'li',
						{},
						button(layout.name, () => preview(layout))
					)
				)
			)
		);
	}

	/** The layout as it was read, before anything is kept. */
	function preview({ format, name, losses, state: read }) {
		back = given.view === 'import' ? importing : () => APP_PAGE.close();
		let state = Desk.speak(read, given.language).state;
		const known = LAYOUT_FORMATS.FORMAT_NAMES.includes(format);
		const board = LAYOUT_PHONE_BOARD.board({ pick: () => edit(state, null), swap: () => {} });
		const level = levels((chosen) => board.draw(state, chosen));
		const written = Desk.count(state);
		const enough = written >= given.least;
		const id = given.names[name];
		show(
			name,
			...(known
				? [
						el('p', {
							className: 'lp-note',
							textContent: t('layout_analysis.formats.detected', {
								format: t(LAYOUT_FORMATS.formatNameKey(format))
							})
						})
					]
				: []),
			level,
			board.node,
			losses.length
				? el(
						'section',
						{ attributes: { 'aria-labelledby': 'lp-lost' } },
						el('h2', {
							id: 'lp-lost',
							textContent: t('layout_phone.lost', { count: losses.length })
						}),
						el(
							'ul',
							{ className: 'lp-losses' },
							...losses.map((loss) =>
								el('li', { textContent: worded(LAYOUT_FORMATS.lossMessage(loss)) })
							)
						)
					)
				: el('p', { textContent: t('layout_phone.whole') }),
			spoken(state, (next) => (state = next.state)),
			...(id ? [el('p', { textContent: t('layout_phone.replaces', { name }) })] : []),
			...(enough ? [] : [tooFew(written)]),
			actions(
				...(enough
					? [
							button(t('layout_editor.btn.add'), () => add(state, id || null, false), {
								main: true
							}),
							button(t('layout_manager.btn_select'), () => add(state, id || null, true))
						]
					: []),
				button(t('layout_editor.btn.edit'), () => edit(state, null))
			)
		);
		board.draw(state, 0);
	}

	const tooFew = (count) =>
		el('p', {
			className: 'lp-failed',
			textContent: t('layout_phone.too_few', { count, least: given.least })
		});

	/** The language of a layout: its words are suggested, and its accents come first. */
	const spoken = (state, change) =>
		labelled(
			t('layout_analysis.filter.language'),
			select(given.languages, state.language, (language) => change(Desk.speak(state, language)))
		);

	const add = (state, id, use) =>
		APP_PAGE.send('add', { layout: Desk.phone(state), held: state.held, id, use });

	/** The level the board shows. */
	function levels(choose) {
		const name = 'lp-level';
		return el(
			'fieldset',
			{ className: 'lp-levels' },
			el('legend', { textContent: t('layout_phone.level') }),
			...Desk.LEVELS.map((level, index) =>
				el(
					'label',
					{},
					el('input', {
						type: 'radio',
						name,
						checked: index === 0,
						onchange: () => choose(index)
					}),
					el('span', { textContent: t(`layout_editor.fill.level.${level}`) })
				)
			)
		);
	}

	// ==========================
	// ======= 2/ Editor ========
	// ==========================

	/**
	 * The layout being changed, with its board, as the sheets of a key and of the dead keys use it.
	 * @param {object} history - The steps of the editor.
	 * @param {function(): void} draw - Shows the layout again once it changed.
	 * @returns {object} The desk.
	 */
	function editing(history, draw) {
		let swapping = null;
		const desk = {
			get state() {
				return history.current();
			},
			get order() {
				const { left, right, below } = Desk.board(desk.state);
				const rows = left.map((row, index) => [...row, ...(right[index] || [])]);
				return [...rows.flat().map(({ code }) => code), ...below];
			},
			/** What an open sheet does once the layout changed. */
			redraw: null,
			/** An edit the layout's model refuses is said, and the sheet shows again what the layout holds. */
			edit(change) {
				try {
					history.push(change.state, change.label);
					draw();
				} catch (error) {
					if (!error.code) throw error;
					say(t('layout_editor.error.generic', { code: error.code }), true);
					if (desk.redraw) desk.redraw();
				}
			},
			swapFrom(code) {
				swapping = code;
				say(t('layout_phone.swap_with', { key: Desk.named(desk.state, code) }));
				desk.focus(code);
			},
			/** Gives the swap begun up, and says whether there was one. */
			forget() {
				const begun = swapping;
				if (begun !== null) say('');
				swapping = null;
				return begun;
			},
			focus: (code) => desk.board.focus(code)
		};
		const swap = (from, to) => desk.edit(Desk.swap(desk.state, from, to));
		desk.board = LAYOUT_PHONE_BOARD.board({
			pick(code) {
				const from = desk.forget();
				if (from === null) LAYOUT_PHONE_SHEETS.key(desk, code);
				else if (from !== code) swap(from, code);
			},
			swap
		});
		return desk;
	}

	/** The name and the language of the layout being changed. */
	function identity(desk) {
		const named = el('input', {
			type: 'text',
			className: 'lp-input',
			autocomplete: 'off',
			maxLength: 80,
			onchange: () => {
				const name = named.value.trim();
				if (name === '') named.value = desk.state.doc.layout.name;
				else desk.edit(Desk.rename(desk.state, name));
			}
		});
		const language = select(given.languages, desk.state.language, (chosen) =>
			desk.edit(Desk.speak(desk.state, chosen))
		);
		return {
			nodes: [
				labelled(t('layout_editor.meta.name'), named),
				labelled(t('layout_analysis.filter.language'), language)
			],
			draw(state) {
				named.value = state.doc.layout.name;
				language.value = state.language;
			}
		};
	}

	/** The layout as a table, written once it is opened. */
	function listing(desk) {
		const table = el('div', { className: 'lp-wide' });
		const draw = () =>
			table.replaceChildren(...(node.open ? [LAYOUT_PHONE_BOARD.table(desk.state)] : []));
		const node = el(
			'details',
			{ ontoggle: draw },
			el('summary', { textContent: t('layout_editor.board.table') }),
			table
		);
		return { node, draw };
	}

	/** Keeps the layout; one of the user's that has the same name is not replaced without a word. */
	function keep(state, id, now) {
		const { name } = state.doc.layout;
		const other = given.names[name];
		if (!other || other === id) add(state, id, now);
		else ask(t('layout_phone.replaces', { name }), t('common.save'), () => add(state, other, now));
	}

	/**
	 * Changes a layout.
	 * @param {object} first - The layout to start from.
	 * @param {string|null} id - The own layout it is, or null for a new one.
	 * @param {boolean} [kept] - Whether `first` already holds changes nobody kept.
	 */
	function edit(first, id, kept = false) {
		const history = ERGOPTI_EDIT_HISTORY.create(first);
		const changed = () => kept || history.canUndo();
		let level = 0;
		const desk = editing(history, () => draw());
		const fields = identity(desk);
		const listed = listing(desk);
		const moves = ERGOPTI_EDIT_HISTORY.controls(
			{
				...history,
				undo: () => (history.undo(), draw()),
				redo: () => (history.redo(), draw())
			},
			t,
			'lp'
		);
		const few = el('div');
		const use = button(t('layout_manager.btn_select'), () => keep(desk.state, id, true), {
			main: true
		});
		const save = button(t('common.save'), () => keep(desk.state, id, false));

		function draw() {
			const { state } = desk;
			desk.board.draw(state, level);
			fields.draw(state);
			moves.refresh();
			listed.draw();
			const written = Desk.count(state);
			few.replaceChildren(...(written < given.least ? [tooFew(written)] : []));
			use.disabled = save.disabled = written < given.least;
			if (desk.redraw) desk.redraw();
			APP_PAGE.keep({ layout: Desk.phone(state), held: state.held, id, changed: changed() });
		}

		back = () => {
			if (desk.forget() !== null) return;
			if (changed())
				ask(t('layout_editor.discard_confirm'), t('layout_phone.leave'), () => APP_PAGE.close());
			else APP_PAGE.close();
		};
		// On the view, which goes with this layout: the shortcuts of an editor left behind answer no more.
		const view = el('div', { className: 'lp-editor' });
		ERGOPTI_EDIT_HISTORY.bindKeys(view, moves.run);
		view.append(
			...fields.nodes,
			moves.node,
			levels((chosen) => {
				level = chosen;
				draw();
			}),
			desk.board.node,
			el('p', { className: 'lp-note', textContent: t('layout_phone.board_note') }),
			few,
			actions(
				button(t('layout_editor.dead.title'), () => LAYOUT_PHONE_SHEETS.dead(desk)),
				button(t('layout_editor.preview.title'), () => trying(desk.state)),
				button(t('layout_editor.export.title'), () => exporting(desk.state))
			),
			listed.node,
			actions(use, save)
		);
		show(t('layout_editor.heading'), view);
		draw();
	}

	/** A question with two answers; the safe one is first in the order of the keys. */
	function ask(question, yes, then) {
		const opened = sheet(question, [
			actions(
				button(t('common.cancel'), () => opened.close(), { main: true }),
				button(yes, () => {
					opened.close();
					then();
				})
			)
		]);
	}

	// ==============================
	// ======= 3/ Try, export =======
	// ==============================

	/** What to do once the application gave the layout to the keyboard, for this page alone. */
	let tryIt = null;

	function trying(state) {
		tryIt = ({ ours }) => {
			tryIt = null;
			const field = el('textarea', {
				className: 'lp-input lp-paste',
				rows: 4,
				attributes: { dir: 'auto' }
			});
			const opened = sheet(
				t('layout_editor.preview.title'),
				[
					el('p', {
						textContent: t(ours === false ? 'layout_phone.try_other' : 'layout_phone.try_note')
					}),
					// iOS tells no application which keyboard is shown.
					...(ours === null ? [el('p', { textContent: t('layout_phone.try_globe') })] : []),
					labelled(t('layout_try.text_label'), field),
					actions(button(t('common.close'), () => opened.close(), { main: true }))
				],
				() => APP_PAGE.send('tried')
			);
			field.focus();
		};
		APP_PAGE.send('try', { layout: Desk.phone(state), held: state.held });
	}

	function exporting(state) {
		const { name } = state.doc.layout;
		const save = (format, ending) => () => {
			const { text, losses } = Desk.file(state, format);
			opened.close();
			APP_PAGE.send('save', { name: `${name}.${ending}`, mime: TOML, text });
			if (losses.length)
				say(
					t('layout_editor.status.saved_partial', {
						name,
						count: losses.length,
						list: losses.map((loss) => worded(LAYOUT_FORMATS.lossMessage(loss))).join(', ')
					})
				);
		};
		const opened = sheet(t('layout_editor.export.title'), [
			actions(
				button(t('layout_editor.export.option.toml'), save('toml', 'toml')),
				button(t('layout_editor.export.option.kalamine'), save('kalamine', 'kalamine.toml')),
				button(t('common.close'), () => opened.close(), { main: true })
			)
		]);
	}

	// ==================================
	// ======= 4/ The application =======
	// ==================================

	APP_PAGE.on('open', (message) => {
		given = message;
		const { view, kept, file, text, layout, held, id = null } = message;
		if (kept && kept.layout) edit(Desk.open(kept.layout, kept.held), kept.id, kept.changed);
		else if (view === 'edit') {
			edit(Desk.open(layout, held), id);
			if (message.export) exporting(Desk.open(layout, held));
		} else {
			importing();
			if (file) take({ name: file.name, bytes: bytesOf(file.base64) });
			else if (text) take({ text });
		}
	});
	APP_PAGE.on('picked', ({ name, base64 }) => take({ name, bytes: bytesOf(base64) }));
	APP_PAGE.on('saved', () => {
		if (at('lp-status').textContent === '') say(t('common.saved'));
	});
	APP_PAGE.on('refused', ({ why }) => say(why, true));
	APP_PAGE.on('trying', (message) => tryIt && tryIt(message));
	APP_PAGE.on('back', () => {
		if (!closeSheet()) back();
	});
	// Every text is there from the first drawing.
	document.addEventListener('i18n:applied', () => APP_PAGE.ready(), { once: true });
})();
