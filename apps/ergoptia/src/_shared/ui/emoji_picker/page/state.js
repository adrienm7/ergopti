// _shared/ui/emoji_picker/page/state.js

/**
 * ==============================================================================
 * MODULE: Emoji Picker — Page State
 * DESCRIPTION:
 * The state of the page and what every part of it uses: the elements, the
 * texts, the emojis shown now, and how each is written with the skin tone
 * chosen for all.
 * ==============================================================================
 */

/* global makeHostBridge, EMOJI_CATALOGUE */
// A classic script's top-level var is a global of the page.
var EMOJI_PICKER_PAGE = {
	// The host's state, null until it answers « ready ».
	state: null,
	// Every emoji and its search, built once (script.js).
	catalogue: null,
	// An emoji was sent: nothing else is until the host answers.
	busy: false,
	query: '',
	// The group shown while nothing is searched: the recent emojis, then those of Unicode.
	group: 'recent',
	// The emoji whose skin tones are open, null when none is.
	toned: null,
	post: makeHostBridge('emoji_picker_bridge'),
	el: function (id) {
		return document.getElementById(id);
	}
};

(function (page) {
	'use strict';

	/** The text key of each group, in the order of the tabs; the ids are Unicode's. */
	page.GROUPS = [
		{ id: 'recent', key: 'emoji_picker.recent' },
		{ id: 'Smileys & Emotion', key: 'emoji_picker.group.smileys' },
		{ id: 'People & Body', key: 'emoji_picker.group.people' },
		{ id: 'Animals & Nature', key: 'emoji_picker.group.animals' },
		{ id: 'Food & Drink', key: 'emoji_picker.group.food' },
		{ id: 'Travel & Places', key: 'emoji_picker.group.travel' },
		{ id: 'Activities', key: 'emoji_picker.group.activities' },
		{ id: 'Objects', key: 'emoji_picker.group.objects' },
		{ id: 'Symbols', key: 'emoji_picker.group.symbols' },
		{ id: 'Flags', key: 'emoji_picker.group.flags' }
	];
	/** The skin tones, none first, in the order of Unicode. */
	page.TONES = [
		'emoji_picker.tone.none',
		'emoji_picker.tone.light',
		'emoji_picker.tone.medium_light',
		'emoji_picker.tone.medium',
		'emoji_picker.tone.medium_dark',
		'emoji_picker.tone.dark'
	];

	/** The active locale's text of a key, its {1}, {2} filled; the key itself until the strings land. */
	page.t = function (key) {
		var args = Array.prototype.slice.call(arguments, 1);
		var value = (window._i18n_strings || {})[key];
		return (typeof value === 'string' ? value : key).replace(/\{(\d)\}/g, function (whole, at) {
			var filled = args[Number(at) - 1];
			return filled === undefined ? whole : String(filled);
		});
	};

	/** The name of an emoji as written. */
	page.nameOf = function (written) {
		return EMOJI_CATALOGUE.nameOf(
			page.catalogue.get(written),
			written,
			page.TONES.slice(1).map(function (key) {
				return page.t(key);
			})
		);
	};

	/** The emojis written most recently, then the usual ones, without a twin. */
	function recent() {
		var known = page.state.recents.filter(function (written) {
			return page.catalogue.get(written);
		});
		var seen = known.map(function (written) {
			return page.catalogue.get(written).text;
		});
		return known
			.concat(
				page.usual.filter(function (text) {
					return seen.indexOf(text) < 0 && page.draws(page.catalogue.get(text));
				})
			)
			.slice(0, page.state.most);
	}

	/** How much an emoji is used: the one written last counts the most. */
	function used(text) {
		var at = page.recentTexts.indexOf(text);
		return at < 0 ? 0 : page.recentTexts.length - at;
	}

	/** An emoji with the skin tone chosen for all, where the font draws it. */
	function inDefaultTone(emoji) {
		return page.hasTones(emoji) ? EMOJI_CATALOGUE.toned(emoji, page.state.tone) : emoji.text;
	}

	/** Whether the query holds a word to search. */
	page.searching = function () {
		return EMOJI_CATALOGUE.split(page.query).length > 0;
	};

	/** The emojis to show, as written: those the search finds, or those of the group. */
	page.shown = function () {
		if (!page.state) return [];
		if (page.searching()) {
			page.recentTexts = page.state.recents.map(function (written) {
				var emoji = page.catalogue.get(written);
				return emoji ? emoji.text : written;
			});
			return page.catalogue.find(page.query, used, page.draws).map(inDefaultTone);
		}
		if (page.group === 'recent') return recent();
		return page.catalogue.all
			.filter(function (emoji) {
				return emoji.group === page.group && page.draws(emoji);
			})
			.map(inDefaultTone);
	};

	/** Types an emoji: the host closes the window and keeps the recent ones. */
	page.pick = function (written) {
		if (page.busy || !page.state) return;
		page.busy = true;
		page.post({
			action: 'pick',
			session: page.state.session,
			emoji: written,
			recents: [written]
				.concat(
					page.state.recents.filter(function (past) {
						return past !== written;
					})
				)
				.slice(0, page.state.most)
		});
	};

	/** Closes the window; it may close before the host answered. */
	page.close = function () {
		page.post({ action: 'close', session: page.state ? page.state.session : '' });
	};
})(EMOJI_PICKER_PAGE);
