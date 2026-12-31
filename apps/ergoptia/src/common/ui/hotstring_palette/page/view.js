// common/ui/hotstring_palette/page/view.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — View
 * DESCRIPTION:
 * Draws what the query keeps: the results, the pills, the active result and
 * the status line.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE, HotstringPaletteSearch */
(function (page) {
	'use strict';

	var el = page.el;
	var fill = page.fill;
	var pauseWords = page.pauseWords;
	var results = page.results;
	var t = page.t;

	/** Draws the category pills while « # » is typed. */
	function renderPills() {
		var box = el('pills');
		var label = el('pills-label');
		box.textContent = '';
		box.appendChild(label);
		var offered = page.state
			? HotstringPaletteSearch.categorySuggestions(page.state.categories, page.query)
			: [];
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

	/** Says the refusal of the host, else what the search found. */
	function tellStatus(count, minutes) {
		var line = el('status');
		if (page.state && page.state.notice) SearchStatus.tell(line, t(page.state.notice));
		else if (!page.state || minutes !== null) SearchStatus.tell(line, '');
		else
			SearchStatus[page.query === '' ? 'tell' : 'tellFound'](
				line,
				count ? fill('common.search_results', count) : t('hotstring_palette.no_match')
			);
	}

	/** Names the active result on the list, and on the field once it moved it. */
	function pointAt(id) {
		var list = el('results');
		[el('search'), list].forEach(function (owner) {
			if (id && (owner === list || page.fieldPoints))
				owner.setAttribute('aria-activedescendant', id);
			else owner.removeAttribute('aria-activedescendant');
		});
		var row = id ? el(id) : null;
		if (row && typeof row.scrollIntoView === 'function') row.scrollIntoView({ block: 'nearest' });
	}

	/** Draws the results, the pills, the active result and the status. */
	function render() {
		var shown = results();
		var minutes = HotstringPaletteSearch.pauseMinutes(page.query, pauseWords());
		page.active = Math.max(0, Math.min(page.active, shown.length - 1));
		var list = el('results');
		list.textContent = '';
		if (minutes !== null) list.appendChild(page.pauseRow(minutes));
		else
			shown.forEach(function (entry, index) {
				list.appendChild(page.resultRow(entry, index));
			});
		renderPills();
		tellStatus(shown.length, minutes);
		if (minutes !== null) pointAt('result-pause');
		else pointAt(shown.length ? 'result-' + page.active : null);
	}

	/** Draws the hint naming the palette's keys with the host's modifier. */
	function renderHint() {
		el('hint').textContent = page.state
			? fill('hotstring_palette.hint', page.state.keys.modifier_label)
			: '';
	}

	Object.assign(page, { render: render, renderHint: renderHint });
})(HOTSTRING_PALETTE_PAGE);
