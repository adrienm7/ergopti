// _shared/ui/hotstring_editor/places.js

/**
 * ==============================================================================
 * MODULE: Personal Hotstring Editor — Categories, Back and Forward
 * DESCRIPTION:
 * Moving through a large library: one chip per category under the search field
 * narrows the list to it, « #name » in the search does the same from the
 * keyboard, and Back and Forward return to the hotstrings opened before, with
 * the search and the categories that showed them.
 *
 * FEATURES & RATIONALE:
 * 1. Back and Forward put the focus on the hotstring's row, never on a form: a
 *    text being written is not at risk, and Enter opens the row.
 * 2. Buttons in the header, Alt+Left and Alt+Right (Windows, Linux), Cmd+[ and
 *    Cmd+] (macOS), as in a browser; a text field keeps its own keys.
 * 3. A hotstring deleted since is passed over; one renamed is a new place.
 * 4. The chips show only from two categories on.
 * ==============================================================================
 */

// A classic script's top-level var is a global of the page (and of a vm context).
// eslint-disable-next-line no-unused-vars
var PLACES = (function () {
	'use strict';

	const PLACES_MAX = 50;

	// ============================
	// ======= 1/ Categories ======
	// ============================

	// The names of the sections whose chip is on; none shows every section.
	let chosen = new Set();
	// The folded « #name » words of the search.
	let typed = [];

	/** Folds a name for a comparison: case and accents. */
	function fold(text) {
		return String(text).normalize('NFD').replace(/\p{M}/gu, '').toLowerCase();
	}

	/**
	 * Takes the « #name » words out of a search.
	 * @param {string} query - What the user typed.
	 * @returns {string} The search without them.
	 */
	function takeCategories(query) {
		typed = [];
		return query
			.replace(/(^|\s)#(\S+)/g, (_, before, name) => {
				typed.push(fold(name));
				return before;
			})
			.trim();
	}

	/** @returns {boolean} Whether a category narrows the list. */
	function narrowed() {
		return chosen.size > 0 || typed.length > 0;
	}

	/**
	 * Tells render() whether a section is shown.
	 * @param {Object} section - A library section.
	 * @returns {boolean} True when no category is chosen or it is one of them.
	 */
	function admits(section) {
		if (!narrowed()) return true;
		if (chosen.has(section.name)) return true;
		// A space cannot be typed in « #name »: the words of a name are joined.
		const name = fold(section.description || section.name).replace(/\s+/g, '');
		return typed.some((word) => name.includes(word) || fold(section.name).includes(word));
	}

	/** Draws the chips; render() calls it. */
	function drawChips() {
		const list = document.getElementById('category-chips');
		const sections = (D && D.sections) || [];
		chosen = new Set([...chosen].filter((name) => sections.some((s) => s.name === name)));
		list.hidden = sections.length < 2;
		list.setAttribute('aria-label', _t('editor.hotstrings.categories_label'));
		list.replaceChildren(
			...sections.map((section) => {
				const item = document.createElement('li');
				const chip = document.createElement('button');
				chip.type = 'button';
				chip.className = 'btn btn-sm btn-s chip';
				chip.dataset.section = section.name;
				chip.textContent = '#' + (section.description || section.name);
				chip.setAttribute('aria-pressed', String(chosen.has(section.name)));
				chip.addEventListener('click', () => {
					if (!chosen.delete(section.name)) chosen.add(section.name);
					render();
					// The redraw replaced the chips: the focus stays on this one.
					list.querySelector(`[data-section="${CSS.escape(section.name)}"]`).focus();
				});
				item.append(chip);
				return item;
			})
		);
	}

	// ============================
	// ======= 2/ Places ==========
	// ============================

	// The hotstrings opened, oldest first, and where the user stands in them.
	let places = [];
	let at = -1;

	/** Finds a place's hotstring in the library. */
	function find(place) {
		const si = D.sections.findIndex((section) => section.name === place.section);
		const ei =
			si < 0 ? -1 : D.sections[si].entries.findIndex((entry) => entry.trigger === place.trigger);
		return ei < 0 ? null : { si, ei };
	}

	/** The next place that still exists in a direction, or -1. */
	function next(step) {
		for (let i = at + step; i >= 0 && i < places.length; i += step) if (find(places[i])) return i;
		return -1;
	}

	/** Enables Back and Forward while they lead somewhere. */
	function refresh() {
		const back = document.getElementById('nav-back');
		const forward = document.getElementById('nav-forward');
		// An arrow is no name for a screen reader.
		back.setAttribute('aria-label', _t('editor.hotstrings.nav_back'));
		forward.setAttribute('aria-label', _t('editor.hotstrings.nav_forward'));
		back.disabled = next(-1) < 0;
		forward.disabled = next(1) < 0;
	}

	/**
	 * Remembers a hotstring the user has just opened.
	 * @param {number} si - Section index.
	 * @param {number} ei - Entry index.
	 */
	function visit(si, ei) {
		const section = D.sections[si];
		const place = {
			section: section.name,
			trigger: section.entries[ei].trigger,
			search: document.getElementById('search-input').value,
			chosen: [...chosen]
		};
		const here = places[at];
		if (here && here.section === place.section && here.trigger === place.trigger) return;
		places = places
			.slice(0, at + 1)
			.concat(place)
			.slice(-PLACES_MAX);
		at = places.length - 1;
		refresh();
	}

	/**
	 * Returns to the place before or after this one.
	 * @param {number} step - -1 for Back, 1 for Forward.
	 * @returns {boolean} Whether there was one.
	 */
	function go(step) {
		const target = next(step);
		if (target < 0) return false;
		at = target;
		const place = places[at];
		const { si, ei } = find(place);
		chosen = new Set(place.chosen);
		D.sections[si]._exp = true;
		const search = document.getElementById('search-input');
		search.value = place.search;
		onSearch(place.search);
		// A search draws the first screenful only; the row sought may be further down.
		render();
		const row = () => document.querySelector(`.entry-cb[data-si="${si}"][data-ei="${ei}"]`);
		if (!row()) {
			// The hotstring no longer matches what showed it: show it anyway.
			chosen = new Set();
			clearSearch();
			render();
		}
		row().closest('.entry-row').querySelector('.trig-lbl').focus();
		refresh();
		return true;
	}

	const STEPS = Object.freeze({
		'altKey ArrowLeft': -1,
		'metaKey [': -1,
		'altKey ArrowRight': 1,
		'metaKey ]': 1
	});

	/** Handles the browser's own Back and Forward chords. */
	function onKey(event) {
		if (document.querySelector('.overlay.on') || event.target.closest('input, textarea, select'))
			return;
		// The modifiers held, and no other, then the key.
		const held = ['ctrlKey', 'altKey', 'metaKey', 'shiftKey'].filter((name) => event[name]);
		const step = STEPS[[...held, event.key].join(' ')];
		if (!step) return;
		event.preventDefault();
		go(step);
	}

	/** Wires the page once it is ready. */
	function wire() {
		document.getElementById('nav-back').addEventListener('click', () => go(-1));
		document.getElementById('nav-forward').addEventListener('click', () => go(1));
		document.addEventListener('keydown', onKey);
	}

	return Object.freeze({ wire, takeCategories, narrowed, admits, drawChips, visit, go, refresh });
})();
