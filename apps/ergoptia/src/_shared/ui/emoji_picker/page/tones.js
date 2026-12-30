// _shared/ui/emoji_picker/page/tones.js

/**
 * ==============================================================================
 * MODULE: Emoji Picker — Skin Tones
 * DESCRIPTION:
 * The skin tones of one emoji, in place of the emojis while they are open: two
 * people have a tone each, so an emoji may have twenty-five. The tone chosen
 * for all the emojis is the row of the footer, which the host keeps.
 * ==============================================================================
 */

/* global EMOJI_PICKER_PAGE */
(function (page) {
	'use strict';

	var el = page.el;

	/** Opens the skin tones of an emoji; one without any has nothing to open. */
	page.openTones = function (written) {
		var emoji = page.catalogue.get(written);
		if (!page.hasTones(emoji)) return;
		page.toned = written;
		el('tones-title').textContent = page.t('emoji_picker.tones_of', emoji.title);
		page.fill(el('tone-list'), [emoji.text].concat(page.tonesDrawn(emoji)));
		el('panel').hidden = true;
		el('tones').hidden = false;
		el('tone-list').querySelector('button').focus();
	};

	/** Shows the emojis again, whether or not skin tones were open. */
	page.leaveTones = function () {
		page.toned = null;
		el('tones').hidden = true;
		el('panel').hidden = false;
	};

	/** Goes back to the emojis, on the one whose tones were open. */
	page.closeTones = function () {
		var written = page.toned;
		page.leaveTones();
		page.focusEmoji(
			Array.from(el('emojis').querySelectorAll('button')).filter(function (button) {
				return button.dataset.emoji === written;
			})[0]
		);
	};

	el('default-tone').addEventListener('change', function (event) {
		if (!page.state) return;
		page.state.tone = Number(event.target.value);
		page.post({ action: 'tone', session: page.state.session, tone: page.state.tone });
		page.leaveTones();
		page.render();
	});
})(EMOJI_PICKER_PAGE);
