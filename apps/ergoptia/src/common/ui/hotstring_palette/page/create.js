// common/ui/hotstring_palette/page/create.js

/**
 * ==============================================================================
 * MODULE: Hotstring Palette — New Hotstring
 * DESCRIPTION:
 * The New form, filled with the clipboard the host read. A clipboard the host
 * flags as a password manager's is never shown: the form says so and stays
 * empty.
 * ==============================================================================
 */

/* global HOTSTRING_PALETTE_PAGE */
(function (page) {
	'use strict';

	var el = page.el;
	var post = page.post;
	var t = page.t;

	/** Opens the New form, its text taken from the clipboard the host read. */
	function openCreate() {
		if (!page.state) return;
		var clip = page.state.clipboard || {};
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
		if (page.busy || !page.state) return;
		var trigger = el('create-trigger').value.trim();
		var output = el('create-output').value;
		if (trigger === '' || output.trim() === '') {
			SearchStatus.tell(el('status'), t('hotstring_palette.new.missing'));
			(trigger === '' ? el('create-trigger') : el('create-output')).focus();
			return;
		}
		page.busy = true;
		post({
			action: 'create',
			session: page.state.session,
			trigger: trigger,
			output: output,
			history: page.history
		});
	}

	el('btn-new').addEventListener('click', openCreate);
	el('create').addEventListener('submit', submitCreate);
	el('create-cancel').addEventListener('click', closeCreate);

	Object.assign(page, { closeCreate: closeCreate });
})(HOTSTRING_PALETTE_PAGE);
