// _shared/ui/hotstring_palette/script.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette Page
 * DESCRIPTION:
 * The quick search over the user's hotstrings, opened from a shortcut, the
 * menu or a « {palette:#category} » hotstring. The host owns the catalogue,
 * the insertion, the clipboard and the writes: the page reads the query
 * through the shared search (search.js) and sends the id chosen, with its
 * session token, for one action (insert, copy, edit, share), a new hotstring,
 * or a timed pause typed as « pause 15 ».
 *
 * FEATURES & RATIONALE:
 * 1. A combobox: the focus stays in the field while the arrows move the active
 *    result (aria-activedescendant), so typing and choosing never fight over
 *    the focus. Enter inserts, → opens the result's actions, the modifier
 *    with 1 to 9 inserts one of the first nine results.
 * 2. The keycaps of the first nine results light up while the modifier is
 *    held, and name the keys of the user's own layout: the host's labels when
 *    it knows the emulated layout, else the browser's layout map, else digits.
 * 3. « # » offers the categories as pills; Tab accepts the first.
 * 4. The up arrow in an empty field recalls the past searches, most recent
 *    first; the host keeps them between openings.
 * 5. A clipboard the host flags as a password manager's is never shown: the
 *    New form then says so and stays empty.
 * 6. Escape steps back: the actions, the pills, the search, then the window.
 *    Leaving the window closes it, as a palette does.
 * ==============================================================================
 */
(function () {
	'use strict';
	var Search = HotstringPaletteSearch;
	var post = makeHostBridge('hotstring_palette_bridge');
	var DIGIT_COUNT = 9;
	var DEFAULT_DIGITS = ['1', '2', '3', '4', '5', '6', '7', '8', '9'];
	var state = null;
	var busy = false;
	var query = '';
	var active = 0;
	var history = [];
	var historyAt = -1;
	var panel = null;
	var panelActive = 0;
	var digits = DEFAULT_DIGITS.slice();
	var fieldPoints = false;
	var el = function (id) {
		return document.getElementById(id);
	};

	/** The active locale's text of a key, the key itself until the strings land. */
	function t(key) {
		var value = (window._i18n_strings || {})[key];
		return typeof value === 'string' ? value : key;
	}

	/** A text with its {1}, {2} placeholders filled. */
	function fill(key) {
		var args = Array.prototype.slice.call(arguments, 1);
		return t(key).replace(/\{(\d)\}/g, function (whole, at) {
			var value = args[Number(at) - 1];
			return value === undefined ? whole : String(value);
		});
	}

	/** The command words « pause 15 » accepts: the English one and the locale's. */
	function pauseWords() {
		return ['pause', t('hotstring_palette.pause_word')];
	}

	/** The results the query keeps, in the palette's order. */
	function results() {
		return state ? Search.search(state.entries, query) : [];
	}

	/** Whether the held modifier is the one the host binds to 1 to 9. */
	function modifierHeld(event) {
		if (!state) return false;
		return state.keys.modifier === 'meta' ? event.metaKey : event.ctrlKey;
	}

	/** The result index a digit key names, from its physical key or its character. */
	function digitIndex(event) {
		var code = /^(?:Digit|Numpad)([1-9])$/.exec(event.code || '');
		if (code) return Number(code[1]) - 1;
		var key = DEFAULT_DIGITS.indexOf(event.key);
		return key >= 0 ? key : -1;
	}

	/** Draws one result row: its keycap, trigger, text and category. */
	function resultRow(entry, index) {
		var row = document.createElement('li');
		row.id = 'result-' + index;
		row.setAttribute('role', 'option');
		row.setAttribute('aria-selected', index === active ? 'true' : 'false');
		row.className = index === active ? 'active' : '';
		var trigger = document.createElement('span');
		trigger.className = 'trigger';
		trigger.dir = 'auto';
		trigger.textContent = entry.trigger;
		var output = document.createElement('span');
		output.className = 'output';
		output.dir = 'auto';
		output.textContent = entry.output;
		var category = document.createElement('span');
		category.className = 'category';
		category.textContent =
			entry.personal === true ? t('hotstring_palette.personal') : entry.category_label;
		row.appendChild(trigger);
		row.appendChild(output);
		row.appendChild(category);
		if (index < DIGIT_COUNT) {
			var keycap = document.createElement('kbd');
			keycap.className = 'keycap';
			keycap.setAttribute('aria-hidden', 'true');
			keycap.textContent = state.keys.modifier_label + digits[index];
			row.appendChild(keycap);
		}
		return row;
	}

	/** Draws the « pause N » command as the first row when the query is one. */
	function pauseRow(minutes) {
		var row = document.createElement('li');
		row.id = 'result-pause';
		row.setAttribute('role', 'option');
		row.setAttribute('aria-selected', 'true');
		row.className = 'active command';
		row.textContent = fill('hotstring_palette.pause_offer', minutes);
		return row;
	}

	/** Draws the category pills while « # » is typed. */
	function renderPills() {
		var box = el('pills');
		var label = el('pills-label');
		box.textContent = '';
		box.appendChild(label);
		var offered = state ? Search.categorySuggestions(state.categories, query) : [];
		box.hidden = offered.length === 0;
		offered.forEach(function (category, index) {
			var pill = document.createElement('button');
			pill.type = 'button';
			pill.className = 'pill' + (index === 0 ? ' first' : '');
			pill.dataset.id = category.id;
			pill.textContent = '#' + category.label;
			box.appendChild(pill);
		});
		return offered;
	}

	/** Draws the results, the pills, the active result and the status. */
	function render() {
		var shown = results();
		var minutes = Search.pauseMinutes(query, pauseWords());
		if (active >= shown.length) active = shown.length - 1;
		if (active < 0) active = 0;
		var list = el('results');
		list.textContent = '';
		if (minutes !== null) list.appendChild(pauseRow(minutes));
		else
			shown.forEach(function (entry, index) {
				list.appendChild(resultRow(entry, index));
			});
		renderPills();
		var activeId = minutes !== null ? 'result-pause' : 'result-' + active;
		var hasRow = minutes !== null || shown.length > 0;
		if (hasRow && fieldPoints) el('search').setAttribute('aria-activedescendant', activeId);
		else el('search').removeAttribute('aria-activedescendant');
		var status = '';
		if (state && minutes === null)
			status = shown.length
				? fill('hotstring_palette.count', shown.length)
				: t('hotstring_palette.no_match');
		if (state && state.notice) status = t(state.notice);
		el('status').textContent = status;
		var row = el(activeId);
		if (row && typeof row.scrollIntoView === 'function') row.scrollIntoView({ block: 'nearest' });
	}

	/** Draws the hint naming the palette's keys with the host's modifier. */
	function renderHint() {
		el('hint').textContent = state ? fill('hotstring_palette.hint', state.keys.modifier_label) : '';
	}

	/**
	 * Sends one action for a result, with the history this search joins.
	 * @param {string} action insert, copy, edit or share.
	 * @param {object} entry
	 */
	function act(action, entry) {
		if (busy || !state || !entry) return;
		busy = true;
		history = Search.remember(history, query);
		post({ action: action, session: state.session, id: entry.id, history: history });
	}

	/** Inserts the active result, or starts the pause the query names. */
	function choose() {
		if (busy || !state) return;
		var minutes = Search.pauseMinutes(query, pauseWords());
		if (minutes !== null) {
			busy = true;
			post({ action: 'pause', session: state.session, minutes: minutes, history: history });
			return;
		}
		act('insert', results()[active]);
	}

	/** Closes without inserting; the host restores a trigger the palette replaced. */
	function cancel() {
		if (busy) return;
		busy = true;
		post({ action: 'cancel', session: state ? state.session : '', history: history });
	}

	// The actions → offers for one result, in its order, with their labels.
	var ACTIONS = [
		{ action: 'insert', key: 'hotstring_palette.action.insert' },
		{ action: 'copy', key: 'hotstring_palette.action.copy' },
		{ action: 'edit', key: 'hotstring_palette.action.edit' },
		{ action: 'share', key: 'hotstring_palette.action.share' }
	];

	/** Opens the actions of the active result and moves the focus there. */
	function openActions() {
		var entry = results()[active];
		if (!entry) return;
		panel = entry;
		panelActive = 0;
		el('actions-title').textContent = fill('hotstring_palette.actions_label', entry.trigger);
		var list = el('action-list');
		list.textContent = '';
		ACTIONS.forEach(function (offer, index) {
			var item = document.createElement('li');
			item.setAttribute('role', 'menuitem');
			item.tabIndex = index === 0 ? 0 : -1;
			item.dataset.action = offer.action;
			item.textContent = t(offer.key);
			list.appendChild(item);
		});
		el('actions').hidden = false;
		list.firstChild.focus();
	}

	/** Closes the actions and gives the focus back to the field. */
	function closeActions() {
		panel = null;
		el('actions').hidden = true;
		el('search').focus();
	}

	/** Moves the focus to one action of the open panel. */
	function focusAction(index) {
		var items = el('action-list').children;
		panelActive = (index + items.length) % items.length;
		Array.prototype.forEach.call(items, function (item, at) {
			item.tabIndex = at === panelActive ? 0 : -1;
		});
		items[panelActive].focus();
	}

	/** Opens the New form, its text taken from the clipboard the host read. */
	function openCreate() {
		if (!state) return;
		var clip = state.clipboard || {};
		el('create-trigger').value = '';
		el('create-output').value = clip.concealed === true ? '' : clip.text || '';
		var note = '';
		if (clip.concealed === true) note = t('hotstring_palette.new.concealed');
		else if (clip.text) note = t('hotstring_palette.new.from_clipboard');
		el('create-note').textContent = note;
		el('create').hidden = false;
		el('results').hidden = true;
		el('create-trigger').focus();
	}

	/** Closes the New form without creating anything. */
	function closeCreate() {
		el('create').hidden = true;
		el('results').hidden = false;
		el('search').focus();
	}

	/** Sends the new hotstring; the host opens the personal editor filled with it. */
	function submitCreate(event) {
		event.preventDefault();
		if (busy || !state) return;
		var trigger = el('create-trigger').value.trim();
		var output = el('create-output').value;
		if (trigger === '' || output.trim() === '') {
			el('status').textContent = t('hotstring_palette.new.missing');
			(trigger === '' ? el('create-trigger') : el('create-output')).focus();
			return;
		}
		busy = true;
		post({
			action: 'create',
			session: state.session,
			trigger: trigger,
			output: output,
			history: history
		});
	}

	/** Reads the digit labels of the layout: the host's, else the browser's map. */
	function loadDigits() {
		if (state && Array.isArray(state.keys.digits) && state.keys.digits.length === DIGIT_COUNT) {
			digits = state.keys.digits.map(String);
			return;
		}
		var keyboard = navigator.keyboard;
		if (!keyboard || typeof keyboard.getLayoutMap !== 'function') return;
		keyboard.getLayoutMap().then(
			function (map) {
				digits = DEFAULT_DIGITS.map(function (digit) {
					var label = map.get('Digit' + digit);
					return typeof label === 'string' && label !== '' ? label.toUpperCase() : digit;
				});
				render();
			},
			function () {
				// No layout map (a policy or an older engine): the digits stay.
			}
		);
	}

	/**
	 * Accepts the host's state for this page's session: the catalogue on ready,
	 * or the answer to an action it refused.
	 * @param {object} message - { session, entries, categories, history, keys:
	 *   { modifier: "ctrl"|"meta", modifier_label, digits? }, clipboard?:
	 *   { text?, concealed? }, query?, notice? }; the history and the query are
	 *   read from the first state only.
	 */
	window.receiveHotstringPalette = function (message) {
		if (!message || typeof message.session !== 'string' || !Array.isArray(message.entries)) return;
		if (state && message.session !== state.session) return;
		var first = state === null;
		state = message;
		busy = false;
		if (first) {
			history = Array.isArray(message.history) ? message.history.slice() : [];
			if (typeof message.query === 'string') {
				query = message.query;
				el('search').value = query;
			}
			loadDigits();
		}
		renderHint();
		render();
		if (el('create').hidden && !panel) el('search').focus();
	};
	window.__hostBridgeResponse = function (bridge, base64, payload) {
		if (bridge === 'hotstring_palette_bridge')
			window.receiveHotstringPalette(decodeHostBridgeResponse(base64, payload));
	};

	el('search').addEventListener('input', function () {
		query = el('search').value;
		active = 0;
		historyAt = -1;
		fieldPoints = true;
		render();
	});
	el('search').addEventListener('focus', function () {
		fieldPoints = false;
		el('search').removeAttribute('aria-activedescendant');
	});

	/** Recalls the past search one step older (+1) or newer (-1). */
	function recall(step) {
		var next = historyAt + step;
		if (next >= history.length) return;
		historyAt = next;
		query = next < 0 ? '' : history[next];
		el('search').value = query;
		active = 0;
		render();
	}

	el('search').addEventListener('keydown', function (event) {
		if (event.isComposing || event.keyCode === 229) return;
		var count = results().length;
		var field = el('search');
		if (event.key === 'ArrowUp' && (query === '' || historyAt >= 0) && history.length) {
			event.preventDefault();
			recall(1);
		} else if (event.key === 'ArrowDown' && historyAt >= 0) {
			event.preventDefault();
			recall(-1);
		} else if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
			event.preventDefault();
			if (!count) return;
			active = (active + (event.key === 'ArrowDown' ? 1 : count - 1)) % count;
			fieldPoints = true;
			render();
		} else if (event.key === 'PageDown' || event.key === 'PageUp') {
			event.preventDefault();
			active = event.key === 'PageDown' ? count - 1 : 0;
			fieldPoints = true;
			render();
		} else if (event.key === 'ArrowRight' && field.selectionStart === field.value.length && count) {
			event.preventDefault();
			openActions();
		} else if (event.key === 'Tab' && !event.shiftKey) {
			var offered = state ? Search.categorySuggestions(state.categories, query) : [];
			if (!offered.length) return;
			event.preventDefault();
			query = Search.acceptCategory(query, offered[0]);
			field.value = query;
			active = 0;
			render();
		} else if (event.key === 'Enter') {
			event.preventDefault();
			choose();
		}
	});

	el('action-list').addEventListener('keydown', function (event) {
		if (event.key === 'ArrowDown' || event.key === 'ArrowUp') {
			event.preventDefault();
			focusAction(panelActive + (event.key === 'ArrowDown' ? 1 : -1));
		} else if (event.key === 'Home' || event.key === 'End') {
			event.preventDefault();
			focusAction(event.key === 'Home' ? 0 : el('action-list').children.length - 1);
		} else if (event.key === 'ArrowLeft') {
			event.preventDefault();
			closeActions();
		} else if (event.key === 'Enter' || event.key === ' ') {
			event.preventDefault();
			act(event.target.dataset.action, panel);
		}
	});
	el('action-list').addEventListener('click', function (event) {
		var item = event.target.closest('[role="menuitem"]');
		if (item) act(item.dataset.action, panel);
	});

	// The modifier lights the keycaps while it is held; with a digit it inserts
	// one of the first nine results. Escape steps back one level at a time.
	document.addEventListener('keydown', function (event) {
		if (event.isComposing || event.keyCode === 229) return;
		if (modifierHeld(event)) document.body.classList.add('modifier-held');
		if (modifierHeld(event) && el('create').hidden) {
			var index = digitIndex(event);
			if (index >= 0) {
				event.preventDefault();
				act('insert', results()[index]);
				return;
			}
		}
		if (event.key !== 'Escape') return;
		event.preventDefault();
		if (panel) closeActions();
		else if (!el('create').hidden) closeCreate();
		else if (query !== '') {
			query = '';
			historyAt = -1;
			el('search').value = '';
			active = 0;
			render();
		} else cancel();
	});
	document.addEventListener('keyup', function (event) {
		if (!modifierHeld(event)) document.body.classList.remove('modifier-held');
	});
	// Leaving the window closes it, as a palette does; a modifier released
	// elsewhere must not leave the keycaps lit.
	window.addEventListener('blur', function () {
		document.body.classList.remove('modifier-held');
		if (state) cancel();
	});

	el('results').addEventListener('click', function (event) {
		var row = event.target.closest('li[role="option"]');
		if (!row) return;
		if (row.id === 'result-pause') {
			choose();
			return;
		}
		active = Number(row.id.replace('result-', ''));
		choose();
	});
	el('pills').addEventListener('click', function (event) {
		var pill = event.target.closest('button.pill');
		if (!pill || !state) return;
		query = Search.acceptCategory(query, { id: pill.dataset.id });
		el('search').value = query;
		active = 0;
		render();
		el('search').focus();
	});
	el('btn-new').addEventListener('click', openCreate);
	el('create').addEventListener('submit', submitCreate);
	el('create-cancel').addEventListener('click', closeCreate);
	document.addEventListener('i18n:applied', function () {
		renderHint();
		render();
	});
	render();
	post('ready');
})();
