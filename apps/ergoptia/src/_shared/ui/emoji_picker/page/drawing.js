// _shared/ui/emoji_picker/page/drawing.js

/**
 * ==============================================================================
 * MODULE: Emoji Picker — What The Font Draws
 * DESCRIPTION:
 * An older system lacks the latest emojis and would show empty boxes. The font
 * is asked by width: the emojis of one font are as wide as each other, and a
 * joined one it cannot join is several side by side. One of about that width is
 * drawn: a box takes the color of the text, an emoji has its own.
 *
 * FEATURES & RATIONALE:
 * 1. Each emoji is measured once, when it is about to be shown: measuring all
 *    of them would delay the opening.
 * 2. Flags are always offered: Windows draws a country's two letters in their
 *    place, which still name it, and the flag shows in the application that
 *    receives it.
 * ==============================================================================
 */

/* global EMOJI_PICKER_PAGE */
(function (page) {
	'use strict';

	/** An emoji of the first emoji fonts, which any of them draws. */
	var REFERENCE = '😀';
	/** How far from the reference an emoji may be: a pair is well past. */
	var TOLERANCE = 0.25;
	var FLAGS = 'Flags';
	/** The side of the canvas and the size of the text on it, in pixels of the canvas. */
	var SIDE = 32;
	var SIZE = SIDE / 2;
	/** The ink of the measure, never shown: pure magenta, which no emoji is made of. */
	var INK_BYTES = [255, 0, 255];

	var known = new Map();
	var context = null;
	var reference = 0;

	/** The width of a text in the font of the emojis. */
	function width(text) {
		return context.measureText(text).width;
	}

	/** Prepares the canvas and measures the reference, once. */
	function prepare() {
		var canvas = document.createElement('canvas');
		canvas.width = canvas.height = SIDE;
		context = canvas.getContext('2d', { willReadFrequently: true });
		context.font = SIZE + 'px ' + getComputedStyle(page.el('emojis')).fontFamily;
		context.fillStyle = 'rgb(' + INK_BYTES.join(',') + ')';
		context.textBaseline = 'middle';
		reference = width(REFERENCE);
	}

	/** Whether a text is drawn in colors of its own; the edges of a plain one are only fainter. */
	function hasColors(text) {
		context.clearRect(0, 0, SIDE, SIDE);
		context.fillText(text, 0, SIZE);
		var pixels = context.getImageData(0, 0, SIDE, SIDE).data;
		for (var at = 0; at < pixels.length; at += 4) {
			// A faint pixel loses its color to the rounding of its transparency.
			if (pixels[at + 3] < 128) continue;
			for (var channel = 0; channel < INK_BYTES.length; channel += 1)
				if (Math.abs(pixels[at + channel] - INK_BYTES[channel]) > 8) return true;
		}
		return false;
	}

	/** Whether the font of this system draws a text as one emoji. */
	function drawn(text) {
		if (known.has(text)) return known.get(text);
		if (!context) prepare();
		var wide = width(text);
		var one =
			wide === reference ||
			(Math.abs(wide - reference) <= TOLERANCE * reference && hasColors(text));
		known.set(text, one);
		return one;
	}

	/** Whether the font of this system draws an emoji. */
	page.draws = function (emoji) {
		return emoji.group === FLAGS || drawn(emoji.text);
	};

	/** The skin tones of an emoji the font draws: a font may have an emoji and lack its newer tones. */
	page.tonesDrawn = function (emoji) {
		return emoji.tones.filter(drawn);
	};

	/** Whether an emoji has skin tones to open; its first one answers for all. */
	page.hasTones = function (emoji) {
		return emoji.tones.length > 0 && drawn(emoji.tones[0]);
	};
})(EMOJI_PICKER_PAGE);
