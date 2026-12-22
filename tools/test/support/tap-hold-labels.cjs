// tools/test/support/tap-hold-labels.cjs

/**
 * ==============================================================================
 * MODULE: Shipped Tap-Hold Labels
 * DESCRIPTION:
 * What a driver's shipped tap-holds read as in English, computed from the
 * shipped data and the registries, for the tests that hold a page to it.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const TOML = require('smol-toml');
const repoPaths = require('../../lib/repo-paths.cjs');
const { fillCatalogue } = require('../../lib/products.cjs');
const KeyNames = require('../../lib/key-names.cjs');
const { filledTaps } = require('../../lib/tap-dance-fields.cjs');

const SHARED = repoPaths.abs('ergoptia.shared');
const MACOS = repoPaths.abs('ergoptia.macos');
const TAP_HOLD_DEFAULTS = TOML.parse(
	fs.readFileSync(path.join(SHARED, 'tap_hold/data/defaults.toml'), 'utf8')
);

/**
 * The English label of a tap and of a hold an engine ships for one key, as its
 * tray names them: Windows and Linux through the action registry and the hold
 * picker, macOS through its Karabiner actions (registry label under the
 * Karabiner alias, else the catalogue's short label).
 * @param {string} driver
 * @param {string} key The key's id on the driver.
 * @returns {{tap: string, hold: string}}
 */
function tapHoldLabels(driver, key) {
	const en = fillCatalogue(
		JSON.parse(fs.readFileSync(path.join(SHARED, 'core/i18n/data/locales/en.json'), 'utf8'))
	);
	/** The single tap, then each count of the tap dance the key ships. */
	const taps = (single, slots, name) =>
		[single, ...filledTaps(slots).map(([count, action]) => `×${count} ${name(action)}`)].join(
			' / '
		);
	if (driver === 'macos') {
		const aliases = TOML.parse(
			fs.readFileSync(path.join(SHARED, 'shortcuts/data/actions/actions.toml'), 'utf8')
		).karabiner_aliases;
		const karabiner = JSON.parse(
			fs.readFileSync(path.join(MACOS, 'keyboard/data/actions.json'), 'utf8')
		);
		// A modifier hold reads as its modifiers' key names (« Cmd + Shift »), a
		// sticky one fills its template with them, and the layer hold reads as
		// the hold picker names the layer: until 2026-11-03 the sticky labels
		// spelled « Cmd+Shift » and the layer hold « Layer (hold) » in every locale.
		const names = (modifiers) =>
			modifiers.map((modifier) => en[KeyNames.i18n(modifier, 'hs')]).join(' + ');
		const name = (action) => {
			const entry = karabiner.find((candidate) => candidate.id === action);
			const registry = en['sg_actions.' + (aliases[action] || action)];
			const sticky = KeyNames.stickyModifiers(action);
			if (registry && sticky !== null) return registry.replace('{1}', names(sticky));
			if (registry) return registry;
			if (Array.isArray(entry.modifiers)) return names(entry.modifiers);
			if (typeof entry.hold_layer === 'string')
				return en['tap_hold.hold.' + entry.hold_layer + '_layer'];
			return entry.short_label;
		};
		const slots = TAP_HOLD_DEFAULTS.hs_tap_hold[key];
		return { tap: taps(name(slots.tap), slots, name), hold: name(slots.hold) };
	}
	const preset = TAP_HOLD_DEFAULTS.tap_hold.keys[key];
	const tap = preset.tap_action ? en['sg_actions.' + preset.tap_action] : en['tap_hold.tap.none'];
	let hold = en['tap_hold.hold.none'];
	if (preset.hold_layer) hold = en['tap_hold.hold.' + preset.hold_layer + '_layer'];
	else if (preset.hold_modifier) {
		hold = preset.hold_modifier
			.split('+')
			.map((modifier) => en[KeyNames.i18n(modifier, driver)])
			.join(' + ');
	}
	return { tap: taps(tap, preset, (action) => en['sg_actions.' + action]), hold };
}

module.exports = { tapHoldLabels };
