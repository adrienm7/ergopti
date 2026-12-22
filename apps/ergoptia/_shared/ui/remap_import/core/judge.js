// _shared/ui/remap_import/core/judge.js

/**
 * ==============================================================================
 * MODULE: Remap Import — What Ergoptia Can Do
 * DESCRIPTION:
 * Applies Ergoptia's own rules to one remap: the keys of the tap-hold
 * catalogue, the tap actions of the action catalogue, and the modifiers and
 * layers of the hold picker.
 * ==============================================================================
 */

/* global REMAP_IMPORT_PARTS */
(function (parts) {
	'use strict';

	/**
	 * The tap-hold rules the judge applies, from the generated
	 * REMAP_IMPORT_CATALOG (_shared/tap_hold/data/defaults.toml and
	 * _shared/shortcuts/data/actions/actions.toml).
	 * @param {Object} data - { keys, actions, layers, modifiers } arrays.
	 * @returns {Object} The same as sets, modifiers in the hold picker's order.
	 */
	function catalogue(data) {
		for (const field of ['keys', 'actions', 'layers', 'modifiers'])
			if (!Array.isArray(data[field]) || !data[field].length)
				throw new Error(`remap import: the catalogue has no ${field}`);
		return {
			keys: new Set(data.keys),
			actions: new Set(data.actions),
			layers: new Set(data.layers),
			modifiers: new Set(data.modifiers)
		};
	}

	// The kinds that never map, each with its reason.
	const REFUSED_KINDS = {
		[parts.KIND.SHORTCUT]: parts.REASON.SHORTCUT,
		[parts.KIND.COMBO]: parts.REASON.COMBO,
		[parts.KIND.MACRO]: parts.REASON.MACRO,
		[parts.KIND.OTHER]: parts.REASON.UNREADABLE
	};

	/**
	 * Decides what Ergoptia can do with one remap.
	 * @param {Object} item - { key, tap, hold, kind, where, label }.
	 * @param {Object} catalog - catalogue() of the generated REMAP_IMPORT_CATALOG.
	 * @returns {Object} The item with { maps, reason, setting }.
	 */
	function judge(item, catalog) {
		const result = Object.assign({ maps: false, reason: null, setting: null }, item);
		const fail = (reason) => Object.assign(result, { reason });
		const refused = item.reason || REFUSED_KINDS[item.kind];
		if (refused) return fail(refused);
		if (!catalog.keys.has(item.key)) return fail(parts.REASON.KEY_NOT_IN_CATALOG);
		// A key remapped to a modifier holds it and taps nothing.
		const modifier =
			item.kind === parts.KIND.REMAP && !item.hold && parts.MODIFIER_OF_KEY[item.tap];
		if (modifier && !catalog.modifiers.has(modifier)) return fail(parts.REASON.HOLD_NOT_AVAILABLE);
		if (modifier)
			return Object.assign(result, {
				maps: true,
				setting: { tap_action: 'none', hold_modifier: modifier }
			});
		const setting = {};
		if (item.tap !== undefined && item.tap !== null) {
			setting.tap_action = parts.tapAction(item, catalog);
			if (setting.tap_action === undefined) return fail(parts.REASON.TAP_NOT_AN_ACTION);
		}
		const hold = parts.holdSetting(item.hold, catalog);
		if (hold.reason) return fail(hold.reason);
		return Object.assign(result, { maps: true, setting: Object.assign(setting, hold.setting) });
	}

	Object.assign(parts, { catalogue, judge });
})(REMAP_IMPORT_PARTS);
