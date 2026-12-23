// packages/layout/keyviz/src/common/legends.js

/**
 * ==============================================================================
 * MODULE: Functional Legends
 * DESCRIPTION:
 * The legends of keys that type no character (modifiers, editing and
 * navigation keys), by id. Geometries and customizations name a legend by its
 * id; only this table spells its symbol, and its accessible name comes from
 * the labels a caller passes (English by default).
 *
 * FEATURES & RATIONALE:
 * 1. One table: a geometry never spells a symbol, so the gate that refuses
 *    hand-typed characters in keyboard data has a single admitted place.
 * 2. Names are labels, overridable as a whole or one by one, so a French page
 *    or a localized WebView passes its own words.
 * 3. The classic look prints a few legends as words, as Ergopti's first site
 *    drew them (Win, Option, a padlock): a `classic` spelling beside the symbol.
 * ==============================================================================
 */

/** Symbol and default English name of each functional legend. */
export const LEGENDS = Object.freeze({
	escape: Object.freeze({ symbol: 'Esc', name: 'Escape' }),
	tab: Object.freeze({ symbol: '↹', name: 'Tab' }),
	caps_lock: Object.freeze({ symbol: '⇪', classic: '🔒', name: 'Caps Lock' }),
	shift: Object.freeze({ symbol: '⇧', name: 'Shift' }),
	control: Object.freeze({ symbol: 'Ctrl', name: 'Control' }),
	alt: Object.freeze({ symbol: 'Alt', name: 'Alt' }),
	alt_graph: Object.freeze({ symbol: 'AltGr', name: 'AltGr' }),
	meta: Object.freeze({ symbol: '⊞', classic: 'Win', name: 'Windows' }),
	command: Object.freeze({ symbol: '⌘', name: 'Command' }),
	option: Object.freeze({ symbol: '⌥', classic: 'Option', name: 'Option' }),
	fn: Object.freeze({ symbol: 'Fn', name: 'Function' }),
	menu: Object.freeze({ symbol: '☰', name: 'Menu' }),
	space: Object.freeze({ symbol: '␣', name: 'Space' }),
	// U+FE0E asks for the text glyph: some fonts draw U+21A9 as a colour emoji.
	enter: Object.freeze({ symbol: '\u21A9\uFE0E', name: 'Enter' }),
	backspace: Object.freeze({ symbol: '⌫', name: 'Backspace' }),
	delete: Object.freeze({ symbol: '⌦', name: 'Delete' }),
	print_screen: Object.freeze({ symbol: 'PrtSc', name: 'Print Screen' }),
	insert: Object.freeze({ symbol: 'Ins', name: 'Insert' }),
	home: Object.freeze({ symbol: '⇱', name: 'Home' }),
	end: Object.freeze({ symbol: '⇲', name: 'End' }),
	page_up: Object.freeze({ symbol: '⇞', name: 'Page Up' }),
	page_down: Object.freeze({ symbol: '⇟', name: 'Page Down' }),
	arrow_left: Object.freeze({ symbol: '←', name: 'Left' }),
	arrow_right: Object.freeze({ symbol: '→', name: 'Right' }),
	arrow_up: Object.freeze({ symbol: '↑', name: 'Up' }),
	arrow_down: Object.freeze({ symbol: '↓', name: 'Down' }),
	layer: Object.freeze({ symbol: 'Layer', name: 'Layer' }),
	layer_lower: Object.freeze({ symbol: '▽', name: 'Lower layer' }),
	layer_raise: Object.freeze({ symbol: '△', name: 'Raise layer' }),
	one_shot: Object.freeze({ symbol: 'OneShot', name: 'One-shot Shift' }),
	caps_word: Object.freeze({ symbol: 'CapsWord', name: 'Caps Word' }),
	copy: Object.freeze({ symbol: 'Ⓒ', name: 'Copy' }),
	paste: Object.freeze({ symbol: 'Ⓥ', name: 'Paste' }),
	cut: Object.freeze({ symbol: 'Ⓧ', name: 'Cut' }),
	alt_tab: Object.freeze({ symbol: 'Alt ↹', name: 'Alt+Tab' }),
	magic: Object.freeze({ symbol: '★', name: 'Magic key' }),
	convert: Object.freeze({ symbol: '変換', name: 'Convert' }),
	non_convert: Object.freeze({ symbol: '無変換', name: 'Non-convert' }),
	kana: Object.freeze({ symbol: 'かな', name: 'Kana' }),
	hankaku: Object.freeze({ symbol: '半/全', name: 'Hankaku/Zenkaku' }),
	eisu: Object.freeze({ symbol: '英数', name: 'Eisu' }),
	touch_id: Object.freeze({ symbol: '◎', name: 'Touch ID' }),
	...Object.fromEntries(
		Array.from({ length: 12 }, (_, index) => `F${index + 1}`).map((key) => [
			key.toLowerCase(),
			Object.freeze({ symbol: key, name: key })
		])
	)
});

/** Every legend id. */
export const LEGEND_IDS = Object.freeze(Object.keys(LEGENDS));

/**
 * The looks a board is drawn in: `contrast`, the default (7:1 legends on
 * light or dark keys), and `classic`, the translucent finger colours, light
 * type and black function keys of Ergopti's first site.
 */
export const LOOKS = Object.freeze(['contrast', 'classic']);

/**
 * Throws unless a look is one of LOOKS.
 * @param {string} look - The look asked for.
 * @returns {string} The same look.
 * @throws {Error} On an unknown look.
 */
export function checkLook(look) {
	if (!LOOKS.includes(look)) throw new Error(`keyviz: unknown look « ${look} »`);
	return look;
}

/**
 * The symbol and name of a legend.
 * @param {string} id - A LEGENDS id.
 * @param {Object<string,string>} [names] - Accessible names by id, overriding English.
 * @param {string} [look] - One of LOOKS; the classic look prints a legend's classic spelling.
 * @returns {{symbol: string, name: string}}
 * @throws {Error} On an unknown id or look.
 */
export function legend(id, names = {}, look = LOOKS[0]) {
	if (!Object.prototype.hasOwnProperty.call(LEGENDS, id))
		throw new Error(`keyviz: unknown legend « ${id} »`);
	const { symbol, classic, name } = LEGENDS[id];
	return {
		symbol: checkLook(look) === 'classic' && classic !== undefined ? classic : symbol,
		name: names[id] ?? name
	};
}

/**
 * A functional legend's symbol and name; a list of ids is a chord, its symbols
 * and names one after another, which stands for no single modifier.
 * @param {string|string[]} id - A LEGENDS id, or the ids of a chord.
 * @param {{legends: Object<string,string>}} labels - The caller's words.
 * @param {string} look - One of LOOKS.
 * @returns {{text: string, name: string, legend: string|null}} What a key shows and says.
 * @throws {Error} On an unknown id or look, or an empty chord.
 */
export function legendEntry(id, labels, look) {
	if (Array.isArray(id)) {
		if (id.length === 0) throw new Error('keyviz: a chord names at least one legend');
		const parts = id.map((part) => legend(part, labels.legends, look));
		return {
			text: parts.map((part) => part.symbol).join(' '),
			name: parts.map((part) => part.name).join(' + '),
			legend: null
		};
	}
	const { symbol, name } = legend(id, labels.legends, look);
	return { text: symbol, name, legend: id };
}
