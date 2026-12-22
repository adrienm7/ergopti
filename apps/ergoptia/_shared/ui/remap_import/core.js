// _shared/ui/remap_import/core.js

/**
 * ==============================================================================
 * MODULE: Remap Import Core
 * DESCRIPTION:
 * Reads the key remaps of other tools (Karabiner-Elements, Kanata, KMonad,
 * keyd, xremap, AutoHotkey, PowerToys Keyboard Manager, QMK and ZMK keymaps)
 * and says, item by item, what Ergoptia's tap-hold settings can reproduce
 * and why the rest cannot. The hotstring import dialog and `npm run migrate
 * -- --remaps` both run it; nothing here writes a setting.
 *
 * FEATURES & RATIONALE:
 * 1. One model: a reader reports each remap as { key, tap, hold, kind,
 *    where } in a common key vocabulary (the readers translate their own
 *    names); kind is tap_hold, remap, shortcut, combo, layer_key, macro or
 *    other.
 * 2. The mapping rules are Ergoptia's own: a tap-hold lives on a key of the
 *    tap-hold catalogue (_shared/tap_hold/data/defaults.toml, passed in), taps
 *    an action of the action catalogue or the key itself, and holds a
 *    modifier of the hold picker or the nav layer. Everything else is listed
 *    with a closed reason code (import.remap_reason.* in every locale).
 * 3. The result is a TOML fragment of [tap_hold.keys.<id>] sections the user
 *    reviews and pastes, or applies from the tap-hold settings of each driver:
 *    the drivers' writers own tap_hold.toml (it keeps other drivers' leaves).
 *
 * The library is one object in several classic scripts (core/), each registering
 * its functions on REMAP_IMPORT_PARTS; this last one publishes them.
 *
 * Contract: the design page hotstring-import.md (section « Remaps »).
 * ==============================================================================
 */

/* global REMAP_IMPORT_PARTS */
// eslint-disable-next-line no-unused-vars
var REMAP_IMPORT = (function (parts) {
	'use strict';

	return Object.freeze({
		KIND: parts.KIND,
		REASON: parts.REASON,
		registerFormat: parts.registerFormat,
		catalogue: parts.catalogue,
		parseSexp: parts.parseSexp,
		detect: parts.detect,
		reports: parts.reports,
		parse: parts.parse,
		judge: parts.judge,
		fragment: parts.fragment,
		get formats() {
			return parts.formats.slice();
		}
	});
})(REMAP_IMPORT_PARTS);
