// _shared/ui/hotstring_palette/page/shell.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — Page Events
 * DESCRIPTION:
 * The keys and the clicks that work anywhere on the page: the modifier with a
 * digit, Escape, which steps back one level at a time (the actions, the form,
 * the search, then the window), and leaving the window, which closes it as a
 * palette does.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE, HotstringPaletteSearch */
(function (page) {
	'use strict';

	var el = page.el;
	var results = page.results;

	el('search').addEventListener('input', function () {
		page.query = el('search').value;
		page.active = 0;
		page.historyAt = -1;
		page.fieldPoints = true;
		page.render();
	});
	el('search').addEventListener('focus', function () {
		page.fieldPoints = false;
		el('search').removeAttribute('aria-activedescendant');
	});

	/** Steps back one level. */
	function stepBack() {
		if (page.panel) page.closeActions();
		else if (!el('create').hidden) page.closeCreate();
		else if (page.query !== '') {
			page.historyAt = -1;
			page.setQuery('');
		} else page.cancel();
	}

	// The modifier lights the keycaps while it is held; with a digit it inserts
	// one of the first nine results.
	document.addEventListener('keydown', function (event) {
		if (page.choiceList || event.isComposing || event.keyCode === 229) return;
		var held = page.modifierHeld(event);
		if (held) document.body.classList.add('modifier-held');
		var index = held && el('create').hidden ? page.digitIndex(event) : -1;
		if (index < 0 && event.key !== 'Escape') return;
		event.preventDefault();
		if (index >= 0) page.act('insert', results()[index]);
		else stepBack();
	});
	document.addEventListener('keyup', function (event) {
		if (!page.modifierHeld(event)) document.body.classList.remove('modifier-held');
	});
	// A modifier released elsewhere must not leave the keycaps lit.
	window.addEventListener('blur', function () {
		document.body.classList.remove('modifier-held');
		if (page.state) page.cancel();
	});

	// A pointer chooses a result; the keys that do are on the list (navigation.js).
	document.addEventListener('click', function (event) {
		var row = event.target.closest('li[role="option"]');
		if (!row) return;
		if (row.id !== 'result-pause') page.active = Number(row.id.replace('result-', ''));
		page.choose();
	});
	el('pills').addEventListener('click', function (event) {
		var pill = event.target.closest('button.pill');
		if (!pill || !page.state) return;
		page.setQuery(HotstringPaletteSearch.acceptCategory(page.query, { id: pill.dataset.id }));
		el('search').focus();
	});
	document.addEventListener('i18n:applied', function () {
		if (page.choiceList) {
			page.choiceList.render();
			return;
		}
		page.renderHint();
		page.render();
	});
})(HOTSTRING_PALETTE_PAGE);
