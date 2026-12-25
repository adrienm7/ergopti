// apps/site/src/web/lib/keyboard/keyboardLabels.js

/**
 * ==============================================================================
 * MODULE: Site Keyboard Labels
 * DESCRIPTION:
 * The words @ergopti/keyviz writes on and around a drawing (its labels), read
 * from a locale catalogue of the app. The pages that fetch the catalogue and
 * the server build that reads the file share it.
 * ==============================================================================
 */

/** One catalogue entry, refusing a missing key. */
export function text(locale, key) {
	const value = locale[key];
	if (typeof value !== 'string') throw new Error(`The locale has no ${key}`);
	return value;
}

/** The catalogue entries under a prefix, by the rest of their key. */
export function family(locale, prefix) {
	return Object.fromEntries(
		Object.keys(locale)
			.filter((key) => key.startsWith(prefix))
			.map((key) => [key.slice(prefix.length), locale[key]])
	);
}

/**
 * The words of the drawings (keyviz labels), from the locale catalogue.
 * @param {object} locale - A catalogue of the app, its product names filled.
 * @returns {object} keyviz labels, plus the frequency legend's words.
 */
export function keyboardLabels(locale) {
	const word = (key) => text(locale, `keyviz.${key}`);
	return Object.freeze({
		layers: family(locale, 'keyviz.layer.'),
		legends: family(locale, 'keyviz.legend.'),
		hands: family(locale, 'keyviz.hand.'),
		fingers: family(locale, 'keyviz.finger.'),
		finger: word('finger_label'),
		deadKey: word('dead_key'),
		deadKeyOpen: word('dead_key_open'),
		deadKeyClosed: word('dead_key_closed'),
		empty: word('empty'),
		key: word('key'),
		tap: word('tap'),
		hold: word('hold'),
		keyboard: word('keyboard'),
		instructions: word('instructions'),
		tableView: word('table_view'),
		tableCaption: word('table_caption'),
		tableDeadCaption: word('table_dead_caption'),
		terminator: word('terminator'),
		allLayers: word('all_layers'),
		deadKeyChoice: word('dead_key_choice'),
		layerSelector: word('layer_selector'),
		geometrySelector: word('geometry_selector'),
		exportSvg: word('export_svg'),
		exportPng: word('export_png'),
		legendTitle: word('legend_title'),
		legendToggle: word('legend_toggle'),
		legendSlots: word('legend_slots'),
		legendDead: word('legend_dead'),
		legendEmpty: word('legend_empty'),
		legendSpace: word('legend_space'),
		fingersTitle: word('fingers_title'),
		deadPanel: word('dead_panel'),
		deadPanelClose: word('dead_panel_close'),
		layerShown: word('layer_shown'),
		frequencyTitle: word('frequency_title'),
		frequencyLow: word('frequency_low'),
		frequencyHigh: word('frequency_high')
	});
}
