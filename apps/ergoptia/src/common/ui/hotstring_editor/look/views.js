// common/ui/hotstring_editor/look/views.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Displays
 * DESCRIPTION:
 * How the list is drawn (abbreviations first, texts first, compact, whole texts)
 * and whether the form stands beside it. One markup for every display: this file
 * only says which one is on, style.css draws it.
 *
 * FEATURES & RATIONALE:
 * 1. The choices are kept by the host with the editor's other preferences, so
 *    they are the same at the next opening.
 * 2. A display this version does not know is drawn as the first one: the choice
 *    comes from a file another version may have written.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var VIEWS = (function () {
	'use strict';

	// Every display, the first one by default, with its label.
	const DISPLAYS = Object.freeze({
		list: 'editor.hotstrings.view_list',
		text: 'editor.hotstrings.view_text',
		compact: 'editor.hotstrings.view_compact',
		full: 'editor.hotstrings.view_full'
	});
	const [FIRST] = Object.keys(DISPLAYS);
	// What a row shows of a long text, whose form has the rest: enough to tell which
	// it is. The text itself is cut, not its box, which would hide the end of a line
	// written larger (WCAG 1.4.10). The display of whole texts has no limit.
	const TWO_LINES = Object.freeze({ characters: 140, breaks: 1 });
	const LIMITS = Object.freeze({
		list: TWO_LINES,
		text: TWO_LINES,
		compact: Object.freeze({ characters: 60, breaks: 0 })
	});
	// The room of the page, in the size of its text (rem): under `narrow` a row takes
	// two lines, under `short` the bar scrolls away, from `side` on the form has its
	// place beside the list, as wide as style.css's --side-width.
	const ROOM = Object.freeze({ narrow: 40, short: 25, side: 60, form: 28 });
	// The width style.css gives to .room-unit.
	const UNIT_REM = 10;

	let display = FIRST;
	let beside = true;
	let room = { width: 0, height: 0 };

	/**
	 * Measures the window with a length of the page itself: a text made larger in the
	 * reading settings leaves less room, which a media query does not see.
	 */
	function measure() {
		const rem = document.getElementById('room-unit').getBoundingClientRect().width / UNIT_REM;
		const { width, height } = document.body.getBoundingClientRect();
		room = rem ? { width: width / rem, height: height / rem } : { width: 0, height: 0 };
	}

	const hasSideRoom = () => room.width >= ROOM.side;

	/** Whether the form stands beside the list now: chosen, and with the room for it. */
	const isBeside = () => beside && hasSideRoom();

	/**
	 * Shortens a replacement to what the display shows of it.
	 * @param {string} text - The replacement, with its commands in braces.
	 * @returns {string} The text, ended by « … » when some of it is left out.
	 */
	function shorten(text) {
		const limit = LIMITS[display];
		if (!limit) return text;
		let characters = 0;
		let breaks = 0;
		// A command counts as one character, and is never cut in two.
		for (const { 0: part, index } of text.matchAll(/\{[^}]+\}|[^]/gu)) {
			if (part === '\n' || normToken(part.slice(1, -1)) === 'Enter') breaks++;
			if (++characters > limit.characters || breaks > limit.breaks)
				return text.slice(0, index).trimEnd() + ' …';
		}
		return text;
	}

	/** Tells style.css what is on, and the menu what is chosen. */
	function show() {
		document.body.dataset.view = display;
		const { classList } = document.body;
		const list = room.width - (isBeside() ? ROOM.form : 0);
		classList.toggle('is-narrow', list <= ROOM.narrow);
		classList.toggle('is-small', room.width <= ROOM.narrow);
		classList.toggle('is-short', room.height <= ROOM.short);
		classList.toggle('has-side-room', hasSideRoom());
		classList.toggle('side-form', isBeside());
		document.querySelectorAll('input[name="view"]').forEach((choice) => {
			choice.checked = choice.value === display;
		});
		document.getElementById('side-form').checked = beside;
	}

	/**
	 * Takes the choices the host kept.
	 * @param {{view?: string, side_form?: boolean}} kept - The editor's preferences.
	 */
	function take(kept) {
		display = Object.keys(DISPLAYS).includes(kept.view) ? kept.view : FIRST;
		beside = kept.side_form !== false;
		show();
	}

	/** Draws the choices of the menu, once. */
	function build() {
		document.getElementById('view-choices').replaceChildren(
			...Object.entries(DISPLAYS).map(([value, key]) => {
				const label = document.createElement('label');
				const choice = document.createElement('input');
				choice.type = 'radio';
				choice.name = 'view';
				choice.value = value;
				label.append(choice, _t(key));
				choice.addEventListener('change', () => {
					display = value;
					toLua('save_pref', { key: 'view', value });
					show();
					render();
				});
				return label;
			})
		);
	}

	/** Wires the page once it is ready. */
	function wire() {
		document.getElementById('side-form').addEventListener('change', (event) => {
			beside = event.target.checked;
			toLua('save_pref', { key: 'side_form', value: beside });
			SIDE_FORM.move();
		});
		measure();
		new ResizeObserver(() => {
			const was = isBeside();
			measure();
			if (isBeside() === was) show();
			else SIDE_FORM.move();
		}).observe(document.body);
	}

	return Object.freeze({
		wire,
		build,
		take,
		show,
		isBeside,
		shorten
	});
})();
