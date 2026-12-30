// _shared/ui/clipboard_history/page/words.js

/**
 * ==============================================================================
 * MODULE: Clipboard History — Words
 * DESCRIPTION:
 * What the page says of a copy, in the user's language: its kind, its first
 * line, when and where it was made, its size, and the words a search finds it
 * by.
 * ==============================================================================
 */

/* global CLIPBOARD_HISTORY_PAGE, ClipboardSearch */
(function (page) {
	'use strict';

	var DOTS = '••••••••';
	// As much of a copy as a row shows.
	var BRIEF = 200;
	var UNITS = ['byte', 'kilobyte', 'megabyte', 'gigabyte'];
	var UNIT_STEP = 1024;
	// The words of each copy, found once: a search runs at every key.
	var indexed = new Map();

	function locale() {
		return document.documentElement.lang || 'en';
	}

	/** What a copy is: one of the kinds of the rules, or a picture. */
	function kindOf(clip) {
		return clip.picture ? 'image' : page.rules.kinds.kindOf(clip.text);
	}

	function kindName(clip) {
		return page.t('clipboard_history.kind.' + kindOf(clip));
	}

	/** Whether a copy is masked for now. */
	function masked(clip) {
		return clip.sensitive && !page.shown.has(clip.id);
	}

	/** The one line a row shows. */
	function brief(clip) {
		if (clip.name) return clip.name;
		if (masked(clip)) return DOTS;
		if (clip.picture) return page.t('clipboard_history.kind.image');
		var line = clip.text
			.slice(0, BRIEF * 2)
			.trim()
			.replace(/\s+/g, ' ');
		var letters = Array.from(line);
		return letters.length > BRIEF ? letters.slice(0, BRIEF).join('') + '…' : line;
	}

	/** When a copy was made: the hour alone today, with its day before. */
	function moment(clip) {
		var at = new Date(clip.at);
		var now = new Date();
		var hour = { hour: '2-digit', minute: '2-digit' };
		if (at.toDateString() === now.toDateString()) return at.toLocaleTimeString(locale(), hour);
		var day = { day: 'numeric', month: 'short' };
		if (at.getFullYear() !== now.getFullYear()) day.year = 'numeric';
		return at.toLocaleString(locale(), Object.assign(day, hour));
	}

	function count(number) {
		return number.toLocaleString(locale());
	}

	/** A size in the largest unit it fills. */
	function size(bytes) {
		var unit = 0;
		while (unit < UNITS.length - 1 && bytes >= UNIT_STEP) {
			bytes /= UNIT_STEP;
			unit += 1;
		}
		return bytes.toLocaleString(locale(), {
			style: 'unit',
			unit: UNITS[unit],
			maximumFractionDigits: bytes < 10 && unit > 0 ? 1 : 0
		});
	}

	/** What a copy is, when, where, and how long. */
	function facts(clip) {
		return [
			kindName(clip),
			moment(clip),
			clip.label,
			clip.picture
				? size(clip.picture.bytes)
				: page.fill('clipboard_history.characters', count(clip.length))
		]
			.filter(Boolean)
			.join(' · ');
	}

	/** What a search finds a copy by. */
	function indexOf(clip) {
		var known = indexed.get(clip.id);
		var told = [clip.name, clip.group, clip.sensitive, clip.at].join('\n');
		if (known && known.told === told) return known.words;
		var words = ClipboardSearch.indexOf(clip, {
			kindOf: kindName,
			sensitive: page.t('clipboard_history.sensitive'),
			locale: locale()
		});
		indexed.set(clip.id, { told: told, words: words });
		return words;
	}

	Object.assign(page, {
		DOTS: DOTS,
		kindOf: kindOf,
		masked: masked,
		brief: brief,
		moment: moment,
		count: count,
		size: size,
		facts: facts,
		indexOf: indexOf,
		/** The language changed: every word is found again. */
		forgetWords: function () {
			indexed.clear();
		}
	});
})(CLIPBOARD_HISTORY_PAGE);
