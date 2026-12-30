// _shared/ui/clipboard_history/page/detail.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — The Active Copy
 * DESCRIPTION:
 * Shows the active copy whole beside the list, with what can be done of it: its
 * parts, its link with or without its trackers, its pin.
 * ==============================================================================
 */

/* global CLIPBOARD_HISTORY_PAGE */
(function (page) {
	'use strict';

	var el = page.el;
	var t = page.t;

	/** Whether the page holds the whole text of a copy. */
	function isWhole(clip) {
		return clip.length === page.rules.kinds.lengthOf(clip.text);
	}

	/** What is pasted for a copy: its cleaned text, or itself by its id. */
	function itemOf(clip, clean) {
		if (clean && !clip.picture && isWhole(clip)) {
			var cleaned = page.rules.clean(clip.text);
			if (cleaned !== clip.text) return { text: cleaned };
		}
		return { id: clip.id };
	}

	/** Shows the picture of a copy, asked from the host the first time. */
	function drawPicture(clip) {
		var image = el('detail-picture');
		var known = page.pictures.get(clip.id);
		image.hidden = !known;
		if (known) {
			image.src = known;
			image.alt = page.fill('clipboard_history.picture_alt', page.moment(clip));
		} else {
			image.removeAttribute('src');
		}
		if (known === undefined) {
			page.pictures.set(clip.id, null);
			page.send('picture', { id: clip.id });
		}
		return known === '' ? t('clipboard_history.picture_lost') : '';
	}

	/** The parts worth pasting alone. */
	function drawParts(clip, hidden) {
		var list = el('part-list');
		var parts = hidden || clip.picture || !isWhole(clip) ? [] : page.rules.kinds.partsOf(clip.text);
		el('parts').hidden = parts.length === 0;
		list.textContent = '';
		parts.forEach(function (part) {
			var button = document.createElement('button');
			button.type = 'button';
			button.dataset.text = part.text;
			button.textContent = part.text;
			// The button says what the part is too: « 4821 » alone tells little.
			button.setAttribute('aria-label', t('clipboard_history.kind.' + part.kind) + ' ' + part.text);
			list.appendChild(button);
		});
	}

	/** The link the other way than it is pasted by default. */
	function drawOtherLink(clip) {
		var button = el('other-link');
		button.hidden = itemOf(clip, true).text === undefined;
		button.textContent = t(
			page.state.clean
				? 'clipboard_history.action.paste_whole_link'
				: 'clipboard_history.action.paste_clean'
		);
	}

	/**
	 * Draws the active copy.
	 * @param {object|null} clip
	 */
	function drawDetail(clip) {
		el('detail').hidden = !clip;
		if (!clip) return;
		var hidden = page.masked(clip);
		var text = el('detail-text');
		el('detail-title').textContent = clip.name || t('clipboard_history.kind.' + page.kindOf(clip));
		el('detail-facts').textContent = page.facts(clip);
		if (clip.picture && !hidden) {
			text.textContent = drawPicture(clip);
		} else {
			el('detail-picture').hidden = true;
			text.textContent = hidden ? page.DOTS : clip.text;
		}
		text.hidden = text.textContent === '';
		el('detail-more').hidden = hidden || clip.picture !== undefined || isWhole(clip);
		el('show').hidden = !hidden;
		drawParts(clip, hidden);
		drawOtherLink(clip);
		el('pin').textContent = t(
			clip.pinned ? 'clipboard_history.action.unpin' : 'clipboard_history.action.pin'
		);
		el('choose').hidden = clip.picture !== undefined;
		el('choose').textContent = t(
			page.chosen.indexOf(clip.id) >= 0
				? 'clipboard_history.action.unchoose'
				: 'clipboard_history.action.choose'
		);
	}

	Object.assign(page, { itemOf: itemOf, drawDetail: drawDetail });
})(CLIPBOARD_HISTORY_PAGE);
