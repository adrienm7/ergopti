// _shared/ui/clipboard_history/page/actions.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Actions
 * DESCRIPTION:
 * What each button does. « Forget everything now » asks once more, in the page:
 * it cannot be undone.
 * ==============================================================================
 */

/* global CLIPBOARD_HISTORY_PAGE */
(function (page) {
	'use strict';

	var el = page.el;

	function active() {
		return page.activeOf(page.copies());
	}

	/** Pastes or copies one copy, its links cleaned when the setting says so. */
	function give(action, clip) {
		if (!clip) return;
		page.send(action, { items: [page.itemOf(clip, page.state.clean)], join: '' }, true);
	}

	/** Pastes the copies chosen together, or the active one when none is. */
	function paste() {
		if (page.chosen.length === 0) return give('paste', active());
		var clips = page.chosen.map(function (id) {
			return page.state.clips.filter(function (clip) {
				return clip.id === id;
			})[0];
		});
		page.send(
			'paste',
			{
				items: clips.map(function (clip) {
					return page.itemOf(clip, page.state.clean);
				}),
				join: page.join.text
			},
			true
		);
	}

	/** Adds a copy to those pasted together, or takes it back. */
	function toggleChosen(clip) {
		if (!clip || clip.picture) return;
		var at = page.chosen.indexOf(clip.id);
		if (at >= 0) page.chosen.splice(at, 1);
		else page.chosen.push(clip.id);
		page.render();
	}

	function chooseNone() {
		page.chosen = [];
		page.render();
		el('search').focus();
	}

	/** Shows or leaves the question before everything is forgotten. */
	function ask(asking) {
		el('confirm').hidden = !asking;
		el('keeping').hidden = asking;
		el(asking ? 'forget-not' : 'forget').focus();
	}

	/** Leaves the question; tells whether it was open. */
	function leaveQuestion() {
		if (el('confirm').hidden) return false;
		ask(false);
		return true;
	}

	function on(id, action) {
		el(id).addEventListener('click', action);
	}
	on('paste', function () {
		give('paste', active());
	});
	on('copy', function () {
		give('copy', active());
	});
	on('other-link', function () {
		var clip = active();
		page.send('paste', { items: [page.itemOf(clip, !page.state.clean)], join: '' }, true);
	});
	on('pin', function () {
		var clip = active();
		page.send('patch', { id: clip.id, pinned: !clip.pinned });
	});
	on('choose', function () {
		toggleChosen(active());
	});
	on('remove', function () {
		page.send('remove', { ids: [active().id] });
	});
	on('show', function () {
		page.shown.add(active().id);
		page.render();
		el('detail-text').focus();
	});
	on('paste-chosen', paste);
	on('choose-none', chooseNone);
	on('undo', function () {
		page.send('undo');
	});
	on('clear', function () {
		page.send('clear');
	});
	on('forget', function () {
		ask(true);
	});
	on('forget-not', function () {
		ask(false);
	});
	on('forget-now', function () {
		page.send('forget');
		el('confirm').hidden = true;
		el('keeping').hidden = false;
		el('search').focus();
	});
	on('part-list', function (event) {
		var button = event.target.closest('button');
		if (button) page.send('paste', { items: [{ text: button.dataset.text }], join: '' }, true);
	});
	on('app-list', function (event) {
		var button = event.target.closest('button');
		if (!button) return;
		page.app = button.dataset.value;
		page.active = null;
		page.render();
	});
	on('join-list', function (event) {
		var button = event.target.closest('button');
		if (!button) return;
		page.join = page.rules.data.joins.filter(function (join) {
			return join.id === button.dataset.value;
		})[0];
		page.render();
	});

	Object.assign(page, {
		paste: paste,
		give: give,
		toggleChosen: toggleChosen,
		chooseNone: chooseNone,
		leaveQuestion: leaveQuestion
	});
})(CLIPBOARD_HISTORY_PAGE);
