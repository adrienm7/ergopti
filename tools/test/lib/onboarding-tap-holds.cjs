// tools/test/lib/onboarding-tap-holds.cjs

/**
 * ==============================================================================
 * MODULE: Expected Tap-Hold Labels
 * DESCRIPTION:
 * What the onboarding page must say of the tap and the hold an engine ships for
 * a key, derived apart from the catalogue's generator so the wizard check does
 * not compare the generator with itself.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const TOML = require('smol-toml');
const { shared } = require('../../lib/paths.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const KeyNames = require('../../lib/layouts/key-names.cjs');
const TapDanceFields = require('../../lib/features/tap-dance-fields.cjs');

const DEFAULTS = TOML.parse(fs.readFileSync(shared('tap_hold/data/defaults.toml'), 'utf8'));

/** The single tap, then each count of the tap dance the key ships. */
function taps(single, slots, name) {
	const dance = TapDanceFields.tapActions(slots).map(([count, id]) => `×${count} ${name(id)}`);
	return [single, ...dance].join(' / ');
}

/** The English name of each macOS action, from its Karabiner entry. */
function karabinerNames(en) {
	const aliases = TOML.parse(
		fs.readFileSync(shared('shortcuts/data/actions/actions.toml'), 'utf8')
	).karabiner_aliases;
	const karabiner = JSON.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.macos', 'keyboard/data/actions.json'), 'utf8')
	);
	// A modifier hold reads as its modifiers' key names (« Cmd + Shift »), a
	// sticky one fills its template with them, and the layer hold reads as
	// the hold picker names the layer: until 2026-11-03 the sticky labels
	// spelled « Cmd+Shift » and the layer hold « Layer (hold) » in every locale.
	const names = (modifiers) =>
		modifiers.map((modifier) => en[KeyNames.i18n(modifier, 'hs')]).join(' + ');
	return (action) => {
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
}

/** The hold of a Windows or Linux key, as the hold picker names it. */
function holdName(preset, driver, en) {
	if (preset.hold_layer) return en['tap_hold.hold.' + preset.hold_layer + '_layer'];
	if (!preset.hold_modifier) return en['tap_hold.hold.none'];
	return preset.hold_modifier
		.split('+')
		.map((modifier) => en[KeyNames.i18n(modifier, driver)])
		.join(' + ');
}

/**
 * The English label of a tap and of a hold an engine ships for one key, as its
 * tray names them: Windows and Linux through the action registry and the hold
 * picker, macOS through its Karabiner actions (registry label under the
 * Karabiner alias, else the catalogue's short label).
 * @param {string} driver
 * @param {string} key The key's id on the driver.
 * @param {Record<string, string>} en The English locale.
 * @returns {{tap: string, hold: string}}
 */
function expectedTapHold(driver, key, en) {
	if (driver === 'macos') {
		const name = karabinerNames(en);
		const slots = DEFAULTS.hs_tap_hold[key];
		return { tap: taps(name(slots.tap), slots, name), hold: name(slots.hold) };
	}
	const preset = DEFAULTS.tap_hold.keys[key];
	const name = (action) => en['sg_actions.' + action];
	const single = preset.tap_action ? name(preset.tap_action) : en['tap_hold.tap.none'];
	return { tap: taps(single, preset, name), hold: holdName(preset, driver, en) };
}

module.exports = { expectedTapHold };
