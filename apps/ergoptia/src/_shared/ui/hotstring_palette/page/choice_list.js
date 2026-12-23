// _shared/ui/hotstring_palette/page/choice_list.js

/**
 * ==============================================================================
 * MODULE: Hotstring Choice List
 * DESCRIPTION:
 * The palette page as a short list: the results one trigger holds (its entry says
 * `pick = "choose"`), shown at the caret. There is no search, no category and no
 * action: the rows, in the order the user wrote them, and one choice.
 *
 * FEATURES & RATIONALE:
 * 1. Keyboard first: the arrows move, Enter or Tab types the active row, a digit
 *    from 1 to 9 types its row at once (nothing is searched here, so a digit has
 *    no other meaning), Escape leaves the trigger as it was typed.
 * 2. A digit is read from its physical key, so it works on a layout whose digit
 *    row needs Shift; the keycap shows the character of that key.
 * 3. The rows are one-line previews the host built: a secret or a value that is
 *    only drawn when typed shows its name.
 * 4. One answer: a second key while the host closes the window does nothing.
 * ==============================================================================
 */

'use strict';

var HotstringChoice;
{
	const DIGIT_COUNT = 9;
	const DIGIT_CODE = /^(?:Digit|Numpad)([1-9])$/;
	// The parts of the page that belong to the search.
	const SEARCH_PARTS = ['search', 'search-label', 'pills', 'btn-new'];
	const el = (id) => document.getElementById(id);

	/** The row one key names, or -1. A held modifier leaves the key to the system. */
	const rowOfDigit = function (event) {
		if (event.ctrlKey || event.metaKey || event.altKey) return -1;
		const match = DIGIT_CODE.exec(event.code || '');
		return match ? Number(match[1]) - 1 : -1;
	};

	/** Where an arrow, Home or End moves from a row, or null for another key. */
	const moved = function (key, active, count) {
		if (key === 'ArrowDown') return (active + 1) % count;
		if (key === 'ArrowUp') return (active + count - 1) % count;
		if (key === 'Home' || key === 'PageUp') return 0;
		if (key === 'End' || key === 'PageDown') return count - 1;
		return null;
	};

	/** Draws one row: its preview, and the keycap of the first nine. */
	const drawRow = function (entry, index, isActive, digits) {
		const row = document.createElement('li');
		row.id = 'result-' + index;
		row.setAttribute('role', 'option');
		row.setAttribute('aria-selected', String(isActive));
		row.className = isActive ? 'active' : '';
		const output = document.createElement('span');
		output.className = 'output';
		output.dir = 'auto';
		output.textContent = entry.output;
		// The row shows one line; the pointer shows the rest.
		output.title = entry.output;
		row.appendChild(output);
		if (index < DIGIT_COUNT) {
			const keycap = document.createElement('kbd');
			keycap.className = 'keycap';
			keycap.setAttribute('aria-hidden', 'true');
			keycap.textContent = digits[index];
			row.setAttribute('aria-keyshortcuts', digits[index]);
			row.appendChild(keycap);
		}
		return row;
	};

	/** Names a text element, and keeps the name through a language change. */
	const label = function (id, key, text) {
		el(id).setAttribute('data-i18n', key);
		el(id).textContent = text(key);
	};

	/**
	 * Turns the page into the choice list.
	 * @param {object} state - { session, entries: [{ id, output }] } from the host.
	 * @param {object} page - { post(message), text(key), digits() }: the page's bridge,
	 *   its translations and the nine labels of the digit row.
	 * @returns {{ render: function(): void }} Draws the list again (new labels).
	 */
	const open = function (state, page) {
		const list = el('results');
		let active = 0;
		let answered = false;

		const render = function () {
			label('title', 'hotstring_palette.choice.title', page.text);
			label('hint', 'hotstring_palette.choice.hint', page.text);
			list.textContent = '';
			state.entries.forEach(function (entry, index) {
				list.appendChild(drawRow(entry, index, index === active, page.digits()));
			});
			list.setAttribute('aria-activedescendant', 'result-' + active);
			const row = el('result-' + active);
			if (row && typeof row.scrollIntoView === 'function') row.scrollIntoView({ block: 'nearest' });
		};
		const answer = function (message) {
			if (answered) return;
			answered = true;
			page.post(Object.assign({ session: state.session }, message));
		};
		const choose = function (index) {
			const entry = state.entries[index];
			if (entry) answer({ action: 'insert', id: entry.id });
		};
		const cancel = () => answer({ action: 'cancel' });

		document.addEventListener('keydown', function (event) {
			if (event.isComposing || event.keyCode === 229) return;
			const next = moved(event.key, active, state.entries.length);
			const digit = rowOfDigit(event);
			if (next !== null) active = next;
			else if (event.key === 'Enter' || event.key === 'Tab') choose(active);
			else if (event.key === 'Escape') cancel();
			else if (digit >= 0) choose(digit);
			else return;
			event.preventDefault();
			if (next !== null) render();
		});
		list.addEventListener('click', function (event) {
			const row = event.target.closest('li[role="option"]');
			if (row) choose(Number(row.id.replace('result-', '')));
		});
		// Leaving the window is a refusal, as in the search.
		window.addEventListener('blur', cancel);

		SEARCH_PARTS.forEach(function (id) {
			el(id).hidden = true;
		});
		document.body.classList.add('choosing');
		list.tabIndex = 0;
		render();
		list.focus();
		return { render: render };
	};

	HotstringChoice = Object.freeze({ open: open });
}
