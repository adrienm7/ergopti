// _shared/ui/remap_import/adapters/xremap.js

/**
 * ==============================================================================
 * MODULE: Remap Import — xremap
 * DESCRIPTION:
 * Reads an xremap YAML configuration (Linux): each modmap's remap is a key
 * remap or, with held and alone, a tap-hold; each keymap's remap is a
 * shortcut; an application filter makes an entry app-specific.
 * ==============================================================================
 */

/* global REMAP_IMPORT, REMAP_IMPORT_PARTS, jsyaml */
REMAP_IMPORT_PARTS.XREMAP_KEYS = {
	esc: 'escape',
	tab: 'tab',
	capslock: 'caps_lock',
	shift_l: 'left_shift',
	shift_r: 'right_shift',
	leftshift: 'left_shift',
	rightshift: 'right_shift',
	control_l: 'left_ctrl',
	control_r: 'right_ctrl',
	ctrl_l: 'left_ctrl',
	ctrl_r: 'right_ctrl',
	leftctrl: 'left_ctrl',
	rightctrl: 'right_ctrl',
	alt_l: 'left_alt',
	alt_r: 'alt_gr',
	leftalt: 'left_alt',
	rightalt: 'alt_gr',
	super_l: 'win',
	super_r: 'right_win',
	leftmeta: 'win',
	rightmeta: 'right_win',
	space: 'space',
	enter: 'enter',
	backspace: 'backspace',
	delete: 'delete',
	up: 'up',
	down: 'down',
	left: 'left',
	right: 'right',
	home: 'home',
	end: 'end',
	pageup: 'page_up',
	pagedown: 'page_down'
};

(function (parts) {
	'use strict';

	const name = (value) => {
		const text = String(value).toLowerCase().replace(/^key_/, '');
		return parts.XREMAP_KEYS[text] || text;
	};

	/** What a key of a modmap becomes: another key, or a tap and a hold. */
	function remapOf(to, ctx) {
		if (!to || typeof to !== 'object' || Array.isArray(to))
			return { tap: name(Array.isArray(to) ? to[0] : to), kind: ctx.KIND.REMAP };
		const held = Array.isArray(to.held) ? to.held : [to.held];
		const modifiers = held.map((value) => ctx.MODIFIER_OF_KEY[name(value)]);
		const alone = Array.isArray(to.alone) ? to.alone : [to.alone];
		return {
			tap: alone.length === 1 ? name(alone[0]) : 'macro',
			hold: modifiers.every(Boolean) ? { modifiers } : { layer: held.join('+') },
			kind: ctx.KIND.TAP_HOLD
		};
	}

	/** Reads one modmap: its key remaps and tap-holds. */
	function readModmap(entry, where, ctx) {
		const specific = { kind: ctx.KIND.TAP_HOLD, reason: ctx.REASON.APP_SPECIFIC };
		for (const [from, to] of Object.entries(entry.remap || {}))
			ctx.add({
				key: name(from),
				...(entry.application || entry.window ? specific : remapOf(to, ctx)),
				where: `${where}:${from}`
			});
	}

	REMAP_IMPORT.registerFormat({
		id: 'xremap',

		detect(source) {
			return source.files.some(
				(file) => /^\s*(modmap|keymap)\s*:/m.test(file.text) && /\bremap\s*:/.test(file.text)
			)
				? 0.95
				: 0;
		},

		parse(source, ctx) {
			for (const file of source.files) {
				let document;
				try {
					document = jsyaml.load(file.text) || {};
				} catch (_) {
					ctx.add({ key: null, kind: ctx.KIND.OTHER, where: file.path });
					continue;
				}
				(document.modmap || []).forEach((entry, index) =>
					readModmap(entry, `${file.path}#modmap${index + 1}`, ctx)
				);
				(document.keymap || []).forEach((entry, index) => {
					for (const from of Object.keys(entry.remap || {}))
						ctx.add({
							key: from,
							kind: ctx.KIND.SHORTCUT,
							where: `${file.path}#keymap${index + 1}:${from}`
						});
				});
			}
		}
	});
})(REMAP_IMPORT_PARTS);
