// _shared/ui/clipboard_history/page/keys.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Keys And Pointer
 * DESCRIPTION:
 * The keys that move among the copies and paste one, the same from the field
 * and from the list; the modifier with a digit; Escape, which steps back one
 * level at a time; and leaving the window, which closes it.
 * ==============================================================================
 */

/* global CLIPBOARD_HISTORY_PAGE */
(function (page) {
	'use strict';

	var el = page.el;
	// How many copies Page Up and Page Down pass.
	var PAGE_STEP = 10;

	/** Makes the copy at a place the active one. */
	function moveTo(index, field) {
		var found = page.copies();
		if (found.length === 0) return;
		page.active = found[Math.max(0, Math.min(index, found.length - 1))].id;
		if (field) page.fieldPoints = true;
		page.render();
	}

	function place() {
		var found = page.copies();
		return found.indexOf(page.activeOf(found));
	}

	// What each key does in the field or the list: whether it took the key.
	var KEYS = {
		ArrowUp: function (field) {
			moveTo(place() - 1, field);
			return true;
		},
		ArrowDown: function (field) {
			moveTo(place() + 1, field);
			return true;
		},
		PageUp: function (field) {
			moveTo(place() - PAGE_STEP, field);
			return true;
		},
		PageDown: function (field) {
			moveTo(place() + PAGE_STEP, field);
			return true;
		},
		// Home and End stay the caret's in the field.
		Home: function (field) {
			if (!field) moveTo(0, field);
			return !field;
		},
		End: function (field) {
			if (!field) moveTo(page.copies().length - 1, field);
			return !field;
		},
		Enter: function (field, event) {
			if (event.shiftKey) page.toggleChosen(page.activeOf(page.copies()));
			else page.paste();
			return true;
		},
		' ': function (field) {
			if (!field) page.toggleChosen(page.activeOf(page.copies()));
			return !field;
		}
	};

	function typing(event) {
		return event.isComposing || event.keyCode === 229;
	}

	function navigate(event) {
		if (typing(event) || !page.state) return;
		if (!Object.prototype.hasOwnProperty.call(KEYS, event.key)) return;
		if (KEYS[event.key](event.currentTarget === el('search'), event)) event.preventDefault();
	}

	/** The place a digit key names, from its physical key or its character. */
	function digitOf(event) {
		var code = /^(?:Digit|Numpad)([1-9])$/.exec(event.code || '');
		if (code) return Number(code[1]) - 1;
		return /^[1-9]$/.test(event.key) ? Number(event.key) - 1 : -1;
	}

	function held(event) {
		if (!page.state) return false;
		return page.state.keys.modifier === 'meta' ? event.metaKey : event.ctrlKey;
	}

	/** Steps back one level. */
	function stepBack() {
		if (page.leaveQuestion()) return;
		if (page.chosen.length > 0) page.chooseNone();
		else if (page.query !== '') {
			page.query = '';
			el('search').value = '';
			page.render();
			el('search').focus();
		} else page.cancel();
	}

	el('search').addEventListener('keydown', navigate);
	el('copies').addEventListener('keydown', navigate);
	el('search').addEventListener('input', function () {
		page.query = el('search').value;
		page.active = null;
		page.fieldPoints = true;
		el('copies').scrollTop = 0;
		page.render();
	});
	el('search').addEventListener('focus', function () {
		page.fieldPoints = false;
		el('search').removeAttribute('aria-activedescendant');
	});
	// The keys that do the same are on the field and the list (navigate).
	document.addEventListener('click', function (event) {
		var row = event.target.closest('li[role="option"]');
		if (!row) return;
		var again = String(page.active) === row.dataset.id;
		page.active = Number(row.dataset.id);
		var clip = page.activeOf(page.copies());
		if (event.ctrlKey || event.metaKey) page.toggleChosen(clip);
		// The first click shows a copy whole; a second one on it pastes it.
		else if (again) page.give('paste', clip);
		else page.render();
	});
	el('copies').addEventListener('scroll', function () {
		var list = el('copies');
		if (list.scrollTop + list.clientHeight * 2 < list.scrollHeight) return;
		if (page.drawn >= page.copies().length) return;
		page.drawn += page.DRAWN_STEP;
		page.render();
	});
	document.addEventListener('keydown', function (event) {
		if (typing(event)) return;
		var index = held(event) ? digitOf(event) : -1;
		if (index < 0 && event.key !== 'Escape') return;
		event.preventDefault();
		if (index >= 0) page.give('paste', page.copies()[index]);
		else stepBack();
	});
	window.addEventListener('blur', function () {
		if (page.state) page.cancel();
	});
	document.addEventListener('i18n:applied', function () {
		page.forgetWords();
		page.render();
	});
})(CLIPBOARD_HISTORY_PAGE);
