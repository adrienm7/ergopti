// common/ui/clipboard_history/page/view.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — View
 * DESCRIPTION:
 * Draws the page: the list, the applications, the copies chosen together, the
 * space used and the status line.
 * ==============================================================================
 */

/* global CLIPBOARD_HISTORY_PAGE, ClipboardSearch */
(function (page) {
	'use strict';

	var el = page.el;
	var t = page.t;
	var fill = page.fill;
	// The applications offered: past these, a search by name is quicker.
	var APPS_SHOWN = 6;

	/** One choice of a row of pills. */
	function pill(value, text, pressed) {
		var button = document.createElement('button');
		button.type = 'button';
		button.className = 'pill';
		button.dataset.value = value;
		button.setAttribute('aria-pressed', String(pressed));
		button.textContent = text;
		return button;
	}

	/** Fills a row of pills, keeping the focus on the one that has it. */
	function drawPills(list, pills) {
		var focused = list.contains(document.activeElement)
			? document.activeElement.dataset.value
			: null;
		list.textContent = '';
		pills.forEach(function (one) {
			list.appendChild(one);
			if (one.dataset.value === focused) one.focus();
		});
	}

	function drawApps() {
		var apps = page.state ? ClipboardSearch.apps(page.state.clips) : [];
		var offered = apps.slice(0, APPS_SHOWN);
		el('apps').hidden = apps.length < 2;
		drawPills(
			el('app-list'),
			[pill('', t('clipboard_history.apps_all'), page.app === '')].concat(
				offered.map(function (one) {
					return pill(one.app, one.label, page.app === one.app);
				})
			)
		);
	}

	function drawChosen() {
		el('chosen').hidden = page.chosen.length === 0;
		if (page.chosen.length === 0) return;
		el('chosen-title').textContent = fill(
			'clipboard_history.chosen',
			page.count(page.chosen.length)
		);
		drawPills(
			el('join-list'),
			page.rules.data.joins.map(function (join) {
				return pill(join.id, t('clipboard_history.join.' + join.id), page.join === join);
			})
		);
	}

	/** Says the host's words, else what the search found. */
	function tellStatus(count) {
		var line = el('status');
		if (!page.state) SearchStatus.tell(line, '');
		else if (page.state.notice) SearchStatus.tell(line, t(page.state.notice));
		else if (page.state.clips.length === 0) SearchStatus.tell(line, t('clipboard_history.empty'));
		else if (count && page.query === '' && page.app === '') SearchStatus.tell(line, '');
		else
			SearchStatus.tellFound(
				line,
				count ? fill('clipboard_history.count', page.count(count)) : t('clipboard_history.no_match')
			);
	}

	function drawKeeping() {
		var usage = page.state.usage;
		el('memory-only').hidden = usage.stored;
		el('usage').textContent = fill(
			'clipboard_history.usage',
			page.count(usage.count),
			page.count(usage.letters),
			page.count(usage.pictures),
			page.size(usage.bytes)
		);
		// While copies are chosen together, their panel takes the place of what keeps the history.
		el('hint').hidden = page.chosen.length > 0;
		if (el('confirm').hidden) el('keeping').hidden = page.chosen.length > 0;
		el('hint').textContent = fill('clipboard_history.hint', page.state.keys.modifier_label);
		el('undo').hidden = page.state.undo === 0;
		[el('clear'), el('forget')].forEach(function (button) {
			button.hidden = usage.count === 0;
		});
	}

	/** Names the active copy on the list, and on the field once it moved it. */
	function pointAt(clip) {
		var list = el('copies');
		[el('search'), list].forEach(function (owner) {
			if (clip && (owner === list || page.fieldPoints))
				owner.setAttribute('aria-activedescendant', 'copy-' + clip.id);
			else owner.removeAttribute('aria-activedescendant');
		});
		if (clip) el('copy-' + clip.id).scrollIntoView({ block: 'nearest' });
	}

	/** Draws the whole page. */
	function render() {
		var found = page.copies();
		var active = page.activeOf(found);
		var place = found.indexOf(active);
		page.active = active ? active.id : null;
		while (page.drawn <= place) page.drawn += page.DRAWN_STEP;
		var list = el('copies');
		var top = list.scrollTop;
		list.textContent = '';
		found.slice(0, page.drawn).forEach(function (clip, index) {
			list.appendChild(page.row(clip, index, clip === active));
		});
		list.scrollTop = top;
		tellStatus(found.length);
		el('copies-title').textContent = fill('clipboard_history.count', page.count(found.length));
		drawApps();
		if (!page.state) return;
		drawChosen();
		drawKeeping();
		page.drawDetail(active);
		pointAt(active);
	}

	Object.assign(page, { render: render });
})(CLIPBOARD_HISTORY_PAGE);
