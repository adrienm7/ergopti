// _shared/ui/remap_import/core/settings.js

/**
 * ==============================================================================
 * MODULE: Remap Import — Tap and Hold Settings
 * DESCRIPTION:
 * What the tap and the hold of a remap become in Ergoptia's settings, or why
 * they cannot.
 * ==============================================================================
 */

/* global REMAP_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/** The tap_action of a remap ('' for the key itself), or undefined when no action does it. */
	function tapAction(item, catalog) {
		if (item.tap === item.key) return '';
		const action = parts.KEY_TAP_ACTIONS[item.tap];
		if (action && catalog.actions.has(action)) return action;
		return item.tap === 'none' || catalog.actions.has(item.tap) ? item.tap : undefined;
	}

	/** What a hold becomes: { setting } or { reason }. */
	function holdSetting(hold, catalog) {
		if (!hold) return { setting: { hold_modifier: '' } };
		if (hold.layer !== undefined)
			return catalog.layers.has(hold.layer)
				? { setting: { hold_layer: hold.layer } }
				: { reason: parts.REASON.LAYER_NOT_AVAILABLE };
		const modifiers = hold.modifiers || [];
		if (!modifiers.length || modifiers.some((modifier) => !catalog.modifiers.has(modifier)))
			return { reason: parts.REASON.HOLD_NOT_AVAILABLE };
		// The order of the hold picker, as tap_hold.toml writes it.
		const ordered = [...catalog.modifiers].filter((modifier) => modifiers.includes(modifier));
		return { setting: { hold_modifier: ordered.join('+') } };
	}

	Object.assign(parts, { tapAction, holdSetting });
})(REMAP_IMPORT_PARTS);
