// common/ui/emoji_picker/page/view.js

/**
 * ==============================================================================
 * MODULE: Emoji Picker — Drawing
 * DESCRIPTION:
 * Draws the tabs, the emojis of the group or of the search, the skin tone
 * chosen for all and the lines under them. One group is drawn at a time, so
 * the window opens on a few dozen buttons and never on two thousand.
 * ==============================================================================
 */

/* global EMOJI_PICKER_PAGE */
(function (page) {
	'use strict';

	var el = page.el;

	/** The hand that shows a skin tone. */
	var HAND = '✋';
	var RECENT_ICON = '🕘';

	/**
	 * The button of one emoji.
	 * @param {string} written
	 * @returns {HTMLElement} Its list item.
	 */
	page.cell = function (written) {
		var item = document.createElement('li');
		var button = document.createElement('button');
		button.type = 'button';
		button.className = 'emoji';
		button.tabIndex = -1;
		button.textContent = written;
		button.dataset.emoji = written;
		button.setAttribute('aria-label', page.nameOf(written));
		if (page.hasTones(page.catalogue.get(written)) && !page.toned)
			button.classList.add('has-tones');
		item.appendChild(button);
		return item;
	};

	/** Fills a list with the buttons of some emojis; the first one takes the Tab key. */
	page.fill = function (list, emojis) {
		var cells = document.createDocumentFragment();
		emojis.forEach(function (written) {
			cells.appendChild(page.cell(written));
		});
		list.textContent = '';
		list.appendChild(cells);
		list.scrollTop = 0;
		list.hidden = !emojis.length;
		var first = list.querySelector('button');
		if (first) first.tabIndex = 0;
	};

	/** The picture of a group: its first emoji the font draws. */
	function icon(id) {
		if (id === 'recent') return RECENT_ICON;
		return page.catalogue.all.filter(function (emoji) {
			return emoji.group === id && page.draws(emoji);
		})[0].text;
	}

	/** Draws the tabs, once the emojis are known. */
	page.drawGroups = function () {
		el('groups').textContent = '';
		page.GROUPS.forEach(function (group, at) {
			var tab = document.createElement('button');
			tab.type = 'button';
			tab.id = 'group-' + at;
			tab.className = 'group';
			tab.setAttribute('role', 'tab');
			tab.setAttribute('aria-controls', 'panel');
			tab.setAttribute('aria-label', page.t(group.key));
			tab.dataset.group = group.id;
			tab.textContent = icon(group.id);
			el('groups').appendChild(tab);
		});
	};

	/** Marks the tab of the group shown; a search leaves them all unmarked, and one still takes Tab. */
	function markGroup() {
		var searching = page.searching();
		el('groups')
			.querySelectorAll('.group')
			.forEach(function (tab) {
				var current = tab.dataset.group === page.group;
				tab.setAttribute('aria-selected', String(current && !searching));
				tab.tabIndex = current ? 0 : -1;
			});
	}

	/** Draws the skin tones one of which applies to every emoji. */
	page.drawTones = function () {
		var fieldset = el('default-tone');
		fieldset.querySelectorAll('label').forEach(function (label) {
			label.remove();
		});
		var hand = page.catalogue.get(HAND);
		page.TONES.forEach(function (key, tone) {
			var label = document.createElement('label');
			var radio = document.createElement('input');
			var picture = [hand.text].concat(hand.tones)[tone];
			radio.type = 'radio';
			radio.name = 'tone';
			radio.value = String(tone);
			radio.checked = tone === page.state.tone;
			// The name holds what is seen too (WCAG 2.5.3).
			radio.setAttribute('aria-label', picture + ' ' + page.t(key));
			label.appendChild(radio);
			label.appendChild(document.createTextNode(picture));
			fieldset.appendChild(label);
		});
	};

	/** Says what an emoji is and what may be done with it. */
	page.describe = function (written) {
		SearchStatus.tell(el('status'), page.nameOf(written));
		el('hint').textContent = page.t(
			page.hasTones(page.catalogue.get(written)) && !page.toned
				? 'emoji_picker.hint_tones'
				: 'emoji_picker.hint'
		);
	};

	/** Says what the search found, or why nothing was typed. */
	function tellResults(shown) {
		if (page.state.notice) SearchStatus.tell(el('status'), page.t(page.state.notice));
		else if (!page.searching()) SearchStatus.tell(el('status'), '');
		else
			SearchStatus.tellFound(
				el('status'),
				shown.length
					? page.t('emoji_picker.count', shown.length, page.nameOf(shown[0]))
					: page.t('emoji_picker.no_match')
			);
		el('hint').textContent = page.t('emoji_picker.hint');
	}

	/** Draws the emojis shown now. */
	page.render = function () {
		if (!page.state) return;
		var shown = page.shown();
		var group = page.GROUPS.filter(function (one) {
			return one.id === page.group;
		})[0];
		markGroup();
		el('panel-title').textContent = page.searching()
			? page.t('emoji_picker.search_label')
			: page.t(group.key);
		page.fill(el('emojis'), shown);
		// Enter types the first emoji found, so it is seen before the key is pressed.
		el('emojis').classList.toggle('searched', page.searching());
		tellResults(shown);
	};
})(EMOJI_PICKER_PAGE);
