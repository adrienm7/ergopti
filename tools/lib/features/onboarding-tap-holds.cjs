// tools/lib/features/onboarding-tap-holds.cjs

/**
 * ==============================================================================
 * MODULE: Onboarding Tap-Hold Labels
 * DESCRIPTION:
 * The label segments of the tap, its tap dance and the hold an engine ships for
 * a key, named as that platform's tray names them. The onboarding catalogue's
 * generator writes them on its tap-hold page.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const TOML = require('smol-toml');
const { shared } = require('../paths.cjs');
const repoPaths = require('../repo-paths.cjs');
const KeyNames = require('../layouts/key-names.cjs');
const TapDanceFields = require('./tap-dance-fields.cjs');

const ACTIONS_PATH = shared('shortcuts', 'data', 'actions', 'actions.toml');
const KARABINER_ACTIONS_PATH = repoPaths.abs('ergoptia.macos', 'keyboard/data/actions.json');

/**
 * Creates the resolver of macOS tap-hold action labels, named as its tray
 * names them (macos/keyboard/engine/runtime/config.lua localise_action_labels): the
 * action registry's label under the action's Karabiner alias, else the
 * Karabiner catalogue's own short label.
 * @param {object} labels Label helpers.
 * @returns {function(string, string): object[]} Action id, context → segments.
 */
function createKarabinerLabels(labels) {
	const aliases = TOML.parse(fs.readFileSync(ACTIONS_PATH, 'utf8')).karabiner_aliases || {};
	const actions = JSON.parse(fs.readFileSync(KARABINER_ACTIONS_PATH, 'utf8'));
	return function karabinerActionSegments(action, context) {
		const registryKey = `sg_actions.${aliases[action] || action}`;
		// A modifier set names its modifiers from the key name table, as the tray
		// does (« Cmd + Maj »).
		const modifierSegments = (modifiers) => {
			const segments = [];
			modifiers.forEach((modifier, index) => {
				if (index > 0) segments.push({ text: ' + ' });
				segments.push({ key: labels.requireKey(KeyNames.i18n(modifier, 'hs'), context) });
			});
			return segments;
		};
		// A sticky label is a template its modifiers fill, as
		// _shared/shortcuts/engine/actions/sticky_label.lua fills it (« 📌 {1} rémanents »).
		const sticky = KeyNames.stickyModifiers(action);
		if (sticky !== null && labels.hasKey(registryKey))
			return [
				{ template: labels.requireKey(registryKey, context), args: [modifierSegments(sticky)] }
			];
		if (labels.hasKey(registryKey)) return [{ key: labels.requireKey(registryKey, context) }];
		const entry = actions.find((candidate) => candidate.id === action);
		if (entry && Array.isArray(entry.modifiers)) return modifierSegments(entry.modifiers);
		// A layer hold reads as the hold picker names that layer, as the tray's
		// name_held_layers does.
		if (entry && typeof entry.hold_layer === 'string')
			return [{ key: labels.requireKey(`tap_hold.hold.${entry.hold_layer}_layer`, context) }];
		const text = entry && (entry.short_label || entry.label);
		if (typeof text !== 'string' || text === '') {
			throw new Error(`${context}: Karabiner action ${action} has no label`);
		}
		return [{ text }];
	};
}

/**
 * The tap and the hold a platform's engine ships for one key, as label
 * segments named the way its tray names them: Windows and Linux through the
 * action registry and the hold picker's labels, macOS through its Karabiner
 * actions.
 * @param {string} platform Manifest platform token.
 * @param {string} key The key's id on the platform.
 * @param {object} defaults Parsed defaults.toml.
 * @param {object} labels Label helpers.
 * @param {function(string, string): object[]} karabinerLabel macOS action labels.
 * @param {string} context Error context.
 * @returns {{tap: object[], hold: object[]}} Segments.
 */
function tapHoldAssignment(platform, key, defaults, labels, karabinerLabel, context) {
	const dance = (slots, label) => TapDanceFields.tapSegments(slots, label, context);
	if (platform === 'hs') {
		const slots = defaults.hs_tap_hold[key];
		return {
			tap: [...karabinerLabel(slots.tap, `${context} tap`), ...dance(slots, karabinerLabel)],
			hold: karabinerLabel(slots.hold, `${context} hold`)
		};
	}
	const preset = defaults.tap_hold.keys[key];
	const tap =
		typeof preset.tap_action === 'string' && preset.tap_action !== ''
			? [{ key: labels.actionLabelKey(preset.tap_action, `${context} tap`) }]
			: [{ key: labels.requireKey('tap_hold.tap.none', context) }];
	tap.push(...dance(preset, (action, where) => [{ key: labels.actionLabelKey(action, where) }]));
	let hold;
	if (typeof preset.hold_layer === 'string' && preset.hold_layer !== '') {
		hold = [{ key: labels.requireKey(`tap_hold.hold.${preset.hold_layer}_layer`, context) }];
	} else if (typeof preset.hold_modifier === 'string' && preset.hold_modifier !== '') {
		// A combination reads as the tray draws it: its modifiers joined by " + ".
		hold = [];
		for (const modifier of preset.hold_modifier.split('+')) {
			if (hold.length > 0) hold.push({ text: ' + ' });
			hold.push({ key: labels.requireKey(KeyNames.i18n(modifier.trim(), platform), context) });
		}
	} else {
		hold = [{ key: labels.requireKey('tap_hold.hold.none', context) }];
	}
	return { tap, hold };
}

module.exports = { createKarabinerLabels, tapHoldAssignment };
