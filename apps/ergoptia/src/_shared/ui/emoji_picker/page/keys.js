// _shared/ui/emoji_picker/page/keys.js

/**
 * ==============================================================================
 * MODULE: Emoji Picker — Keys And Clicks
 * DESCRIPTION:
 * The search field and the emojis share the keyboard: ↓ enters the emojis, ↑
 * from their first row comes back, and a letter typed on an emoji goes on in
 * the search. Every action of the mouse has its key.
 *
 * FEATURES & RATIONALE:
 * 1. Each emoji is a real button and one of them takes the Tab key, so Enter,
 *    Space and a screen reader need nothing more.
 * 2. The rows are measured, never counted: their length follows the width of
 *    the window and the size of the text.
 * 3. Escape steps back: the skin tones, the search, then the window. Leaving
 *    the window closes it, as a palette does.
 * ==============================================================================
 */

/* global EMOJI_PICKER_PAGE */
(function (page) {
	'use strict';

	var el = page.el;

	/** The steps of the arrows along a row, as one reads left to right. */
	var ALONG = { ArrowRight: 1, ArrowLeft: -1 };
	var ACROSS = { ArrowDown: 1, ArrowUp: -1 };
	var EDGE = { Home: 0, End: -1 };

	/** The keys « left » and « right » go where they point, in a page read from the right too. */
	function along(key) {
		var step = ALONG[key] || 0;
		return document.documentElement.dir === 'rtl' ? -step : step;
	}

	/** The buttons of a list. */
	function buttonsOf(list) {
		return Array.from(list.querySelectorAll('button'));
	}

	/** Gives an emoji the focus and the Tab key. */
	page.focusEmoji = function (button) {
		if (!button) return;
		buttonsOf(button.closest('ul')).forEach(function (other) {
			other.tabIndex = other === button ? 0 : -1;
		});
		button.focus();
	};

	/** How many emojis the first row holds. */
	function columnsOf(buttons) {
		var top = buttons[0].offsetTop;
		var next = buttons.findIndex(function (button) {
			return button.offsetTop !== top;
		});
		return next < 0 ? buttons.length : next;
	}

	/**
	 * Where a key leads from an emoji.
	 * @returns {number} The place in the list, -1 for the search field above, or the same place.
	 */
	function destination(event, at, buttons) {
		var last = buttons.length - 1;
		if (along(event.key)) return Math.min(last, Math.max(0, at + along(event.key)));
		var columns = columnsOf(buttons);
		if (event.key in EDGE) {
			if (event.ctrlKey || event.metaKey) return event.key === 'Home' ? 0 : last;
			var start = at - (at % columns);
			return event.key === 'Home' ? start : Math.min(last, start + columns - 1);
		}
		var to = at + ACROSS[event.key] * columns;
		if (to < 0) return -1;
		if (to <= last) return to;
		// A shorter row below holds nothing under this emoji: its last one is the nearest.
		var rowBelow = at - (at % columns) + columns;
		return rowBelow <= last ? last : at;
	}

	/** Moves among the emojis of a list. */
	function move(event) {
		var button = event.target.closest('button');
		if (!button || !(event.key in ALONG || event.key in ACROSS || event.key in EDGE)) return false;
		event.preventDefault();
		var buttons = buttonsOf(event.currentTarget);
		var to = destination(event, buttons.indexOf(button), buttons);
		if (to >= 0) page.focusEmoji(buttons[to]);
		else if (!page.toned) el('search').focus();
		return true;
	}

	/** Whether a key writes a character, or erases one, in the search. */
	function writes(event) {
		if (event.ctrlKey || event.metaKey || event.altKey) return false;
		return (event.key.length === 1 && event.key !== ' ') || event.key === 'Backspace';
	}

	el('emojis').addEventListener('keydown', function (event) {
		if (event.isComposing || move(event)) return;
		if (event.key === 'Enter' && event.shiftKey) {
			event.preventDefault();
			page.openTones(event.target.dataset.emoji);
		} else if (writes(event)) {
			// The field has the focus before the key acts, so the key acts there.
			el('search').focus();
		}
	});
	el('tone-list').addEventListener('keydown', move);

	el('search').addEventListener('input', function () {
		page.query = el('search').value;
		if (page.state) page.state.notice = null;
		page.leaveTones();
		page.render();
	});
	el('search').addEventListener('keydown', function (event) {
		if (event.isComposing || event.keyCode === 229) return;
		var first = el('emojis').querySelector('button');
		if (event.key === 'ArrowDown') {
			event.preventDefault();
			page.focusEmoji(page.toned ? el('tone-list').querySelector('button') : first);
		} else if (event.key === 'Enter' && page.searching() && first) {
			event.preventDefault();
			page.pick(first.dataset.emoji);
		}
	});

	/** Shows a group and leaves the search. */
	function choose(tab) {
		if (!tab) return;
		page.query = el('search').value = '';
		page.state.notice = null;
		page.group = tab.dataset.group;
		page.leaveTones();
		page.render();
	}
	el('groups').addEventListener('click', function (event) {
		choose(event.target.closest('.group'));
	});
	el('groups').addEventListener('keydown', function (event) {
		var tabs = buttonsOf(el('groups'));
		var at = tabs.indexOf(event.target);
		var to = event.key in EDGE ? EDGE[event.key] : along(event.key) ? at + along(event.key) : null;
		if (to === null) return;
		event.preventDefault();
		var tab = tabs[(to + tabs.length) % tabs.length];
		choose(tab);
		tab.focus();
	});

	[el('emojis'), el('tone-list')].forEach(function (list) {
		list.addEventListener('click', function (event) {
			var button = event.target.closest('button');
			if (button) page.pick(button.dataset.emoji);
		});
		// The pointer has to move: « mouseover » also fires when a new list is drawn under a
		// still one, and would replace what the page just said.
		['focusin', 'mousemove'].forEach(function (name) {
			list.addEventListener(name, function (event) {
				var button = event.target.closest('button');
				if (button) page.describe(button.dataset.emoji);
			});
		});
	});
	el('emojis').addEventListener('contextmenu', function (event) {
		// The system's own menu never opens over the emojis: it offers nothing here.
		event.preventDefault();
		var button = event.target.closest('button');
		if (button) page.openTones(button.dataset.emoji);
	});

	document.addEventListener('keydown', function (event) {
		if (event.key !== 'Escape' || event.isComposing) return;
		event.preventDefault();
		if (page.toned) page.closeTones();
		else if (page.query !== '') {
			page.query = el('search').value = '';
			page.render();
			el('search').focus();
		} else page.close();
	});
	window.addEventListener('blur', function () {
		if (page.state) page.close();
	});
})(EMOJI_PICKER_PAGE);
