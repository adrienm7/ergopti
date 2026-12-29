// _shared/ui/metrics_typing/find_bar.js

/**
 * ==============================================================================
 * MODULE: Find in Page
 * DESCRIPTION:
 * The search bar over the words on screen (Ctrl+F, Cmd+F). window.find() is
 * unreliable in Hammerspoon's WKWebView: this walks the visible text nodes with a
 * TreeWalker, wraps each match in a <mark class="find-highlight"> and moves
 * between them under an "i / n" counter. A new query scans again; the same query
 * only advances, unless a redrawn table left stale marks. The search over the
 * measures is answer_page.js.
 * ==============================================================================
 */

// Internal state — all private (underscore prefix, not exported)
let _find_matches = []; // Ordered array of .find-highlight <mark> elements
let _find_index = -1; // Index of the currently active match
let _find_query = ''; // Lower-cased query that produced _find_matches

/**
 * Shows the find-in-page bar and focuses the text input.
 */
function show_find_bar() {
	const bar = document.getElementById('find_bar');
	if (!bar) return;
	bar.style.display = 'flex';
	const input = document.getElementById('find_input');
	if (input) {
		input.focus();
		input.select();
	}
}

/**
 * Hides the find bar, removes all highlights, and resets internal state.
 */
function close_find_bar() {
	const bar = document.getElementById('find_bar');
	if (bar) bar.style.display = 'none';
	_clear_highlights();
	_find_matches = [];
	_find_index = -1;
	_find_query = '';
	_set_find_status('', false);
}

/**
 * Removes every .find-highlight mark from the DOM, restoring plain text nodes.
 * Adjacent text nodes are merged afterwards so the DOM stays clean.
 */
function _clear_highlights() {
	const parents = new Set();
	document.querySelectorAll('mark.find-highlight').forEach((span) => {
		const parent = span.parentNode;
		if (!parent) return;
		parent.replaceChild(document.createTextNode(span.textContent), span);
		parents.add(parent);
	});
	// Merge adjacent text nodes so the next scan produces clean results
	parents.forEach((p) => {
		try {
			p.normalize();
		} catch (_) {}
	});
}

/**
 * Walks all visible text nodes in document.body and wraps every occurrence of
 * lower_query (matched case-insensitively against the original text) in a
 * <mark class="find-highlight">. Populates _find_matches with the new spans.
 * @param {string} lower_query - Already lower-cased search string.
 */
function _scan_and_highlight(lower_query) {
	const walker = document.createTreeWalker(document.body, NodeFilter.SHOW_TEXT, {
		acceptNode(node) {
			const parent = node.parentElement;
			if (!parent) return NodeFilter.FILTER_REJECT;
			const tag = parent.tagName.toLowerCase();
			// Skip containers that hold no user-visible text
			if (['script', 'style', 'input', 'textarea', 'canvas'].includes(tag)) {
				return NodeFilter.FILTER_REJECT;
			}
			// Skip the find bar and the hidden app modal to avoid self-referential matches
			if (parent.closest && (parent.closest('#find_bar') || parent.closest('#app_modal'))) {
				return NodeFilter.FILTER_REJECT;
			}
			return NodeFilter.FILTER_ACCEPT;
		}
	});

	// Collect nodes before mutating the DOM to avoid invalidating the walker
	const text_nodes = [];
	let node;
	while ((node = walker.nextNode())) text_nodes.push(node);

	const q_len = lower_query.length;

	text_nodes.forEach((text_node) => {
		const text = text_node.textContent;
		const lower_text = text.toLowerCase();
		if (!lower_text.includes(lower_query)) return;

		// Lowercasing can expand a source character, such as İ into i + dot.
		// Keep matching against the whole folded text (including contextual sigma),
		// but map its UTF-16 offsets back before slicing the original text node.
		let source_offsets = null;
		if (lower_text.length !== text.length) {
			source_offsets = [];
			for (let source_idx = 0; source_idx < text.length; source_idx++) {
				for (let unit = 0; unit < text[source_idx].toLowerCase().length; unit++) {
					source_offsets.push(source_idx);
				}
			}
		}

		const fragment = document.createDocumentFragment();
		let last_idx = 0;
		let search_idx = 0;
		let idx;

		while ((idx = lower_text.indexOf(lower_query, search_idx)) !== -1) {
			const start = source_offsets ? source_offsets[idx] : idx;
			const end = source_offsets ? source_offsets[idx + q_len - 1] + 1 : idx + q_len;
			if (start > last_idx) {
				fragment.appendChild(document.createTextNode(text.slice(last_idx, start)));
			}
			const span = document.createElement('mark');
			span.className = 'find-highlight';
			span.textContent = text.slice(start, end);
			fragment.appendChild(span);
			_find_matches.push(span);
			last_idx = end;
			search_idx = idx + q_len;
		}

		if (last_idx < text.length) {
			fragment.appendChild(document.createTextNode(text.slice(last_idx)));
		}

		text_node.parentNode.replaceChild(fragment, text_node);
	});
}

/**
 * Marks the span at idx as the active match: applies the current class and
 * scrolls it into view. Removes the current class from all others first.
 * @param {number} idx - Index into _find_matches.
 */
function _activate_match(idx) {
	_find_matches.forEach((m) => m.classList.remove('find-highlight-current'));
	if (idx < 0 || idx >= _find_matches.length) return;
	const current = _find_matches[idx];
	// Guard: the span may have been removed if the table re-rendered since the scan
	if (!document.contains(current)) return;
	current.classList.add('find-highlight-current');
	current.scrollIntoView({ behavior: 'smooth', block: 'center', inline: 'nearest' });
}

/**
 * Updates the status text shown next to the navigation buttons.
 * @param {string}  text       - The string to display (e.g. "3 / 42" or _t('ui_typing.not_found')).
 * @param {boolean} not_found  - Whether to apply the red "not found" color class.
 */
function _set_find_status(text, not_found) {
	const status = document.getElementById('find_status');
	if (!status) return;
	status.textContent = text;
	status.classList.toggle('find-not-found', not_found);
}

/**
 * Executes a forward or backward find, highlighting all matches and showing
 * "i\u202F/\u202Fn" in the status area. On first call (or after query change)
 * a full DOM scan runs; repeated calls with the same query only advance the index.
 * If a redraw detached the current mark or the one asked for, a transparent
 * re-scan fires before navigating.
 * @param {boolean} forward - true = find next, false = find previous.
 */
function find_in_page(forward) {
	const raw_query = document.getElementById('find_input')?.value ?? '';
	const lower_query = raw_query.toLowerCase();

	if (!lower_query) {
		_clear_highlights();
		_find_matches = [];
		_find_index = -1;
		_find_query = '';
		_set_find_status('', false);
		return;
	}

	if (lower_query !== _find_query) {
		// Query changed: full DOM scan
		_clear_highlights();
		_find_matches = [];
		_find_query = lower_query;
		_scan_and_highlight(lower_query);

		if (_find_matches.length === 0) {
			_find_index = -1;
			_set_find_status(_t('ui_typing.not_found'), true);
			return;
		}
		_find_index = forward ? 0 : _find_matches.length - 1;
	} else {
		// Same query: advance the cursor. A native render can introduce matches
		// after an empty scan, or detach the current mark or the one asked for.
		const step = forward ? 1 : -1;
		const wrapped = (index) => (index + _find_matches.length) % _find_matches.length;
		const on_page = (index) => document.contains(_find_matches[index]);
		const lost = _find_matches.length === 0 || !on_page(_find_index);
		if (lost || !on_page(wrapped(_find_index + step))) {
			const previous = _find_index;
			_clear_highlights();
			_find_matches = [];
			_scan_and_highlight(lower_query);
			if (_find_matches.length === 0) {
				_find_index = -1;
				_set_find_status(_t('ui_typing.not_found'), true);
				return;
			}
			// A lost place starts over; a kept one goes on from where it was.
			_find_index = lost ? (forward ? 0 : _find_matches.length - 1) : wrapped(previous + step);
		} else {
			_find_index = wrapped(_find_index + step);
		}
	}

	_activate_match(_find_index);
	// \u202F = narrow no-break space for tighter "i / n" display
	_set_find_status(`${_find_index + 1}\u202F/\u202F${_find_matches.length}`, false);
}
