// _shared/ui/remap_import/adapters/qmk.js

/**
 * ==============================================================================
 * MODULE: Remap Import — QMK Keymaps
 * DESCRIPTION:
 * Reads a QMK keymap.c: MT() and LCTL_T() are mod-taps, LT() a layer-tap,
 * COMBO() a combo. Its tap-holds live in the keyboard's firmware, on positions
 * of that keyboard, so a key is named by what it taps. The app reproduces one
 * when the tapped key is a key of its tap-hold catalogue (Escape, Space,
 * Enter…), never on letters. Only the first (base) layer is read.
 * ==============================================================================
 */

/* global REMAP_IMPORT, REMAP_IMPORT_PARTS */
REMAP_IMPORT_PARTS.QMK_KEYS = {
	ESC: 'escape',
	ESCAPE: 'escape',
	TAB: 'tab',
	CAPS: 'caps_lock',
	CAPS_LOCK: 'caps_lock',
	SPC: 'space',
	SPACE: 'space',
	ENT: 'enter',
	ENTER: 'enter',
	BSPC: 'backspace',
	BACKSPACE: 'backspace',
	DEL: 'delete',
	DELETE: 'delete',
	LSFT: 'left_shift',
	RSFT: 'right_shift',
	LCTL: 'left_ctrl',
	RCTL: 'right_ctrl',
	LALT: 'left_alt',
	RALT: 'alt_gr',
	LGUI: 'win',
	RGUI: 'right_win',
	APP: 'context_menu',
	UP: 'up',
	DOWN: 'down',
	LEFT: 'left',
	RGHT: 'right',
	RIGHT: 'right',
	HOME: 'home',
	END: 'end',
	PGUP: 'page_up',
	PGDN: 'page_down'
};
REMAP_IMPORT_PARTS.QMK_MODS = {
	LCTL: 'ctrl',
	RCTL: 'ctrl',
	CTL: 'ctrl',
	LSFT: 'shift',
	RSFT: 'shift',
	SFT: 'shift',
	LALT: 'alt',
	ALT: 'alt',
	RALT: 'alt_gr',
	LGUI: 'win',
	RGUI: 'win',
	GUI: 'win',
	LOPT: 'alt',
	ROPT: 'alt_gr',
	LCMD: 'win',
	RCMD: 'win'
};

(function (parts) {
	'use strict';

	/** The keys of the first LAYOUT(…), split at its own commas. */
	function layoutCells(text) {
		const start = /\[[^\]]*\]\s*=\s*LAYOUT\w*\s*\(/.exec(text);
		if (!start) return null;
		const cells = [];
		let depth = 0;
		let cell = '';
		for (const character of text.slice(start.index + start[0].length)) {
			if (character === ')' && depth === 0) break;
			if (character === '(') depth++;
			if (character === ')') depth--;
			if (character === ',' && depth === 0) {
				cells.push(cell.trim());
				cell = '';
			} else cell += character;
		}
		if (cell.trim()) cells.push(cell.trim());
		return cells;
	}

	/** The remap a keycode makes, or null for a plain key. */
	function remapOf(value, { KIND, REASON }) {
		const tapHold = (raw, hold) => {
			const tap = parts.QMK_KEYS[raw] || raw.toLowerCase();
			return { key: tap, tap, hold, kind: KIND.TAP_HOLD };
		};
		const modTap =
			/^MT\(\s*MOD_(\w+)\s*,\s*KC_(\w+)\s*\)$/.exec(value) ||
			/^(\w+?)_T\(\s*KC_(\w+)\s*\)$/.exec(value);
		if (modTap && parts.QMK_MODS[modTap[1].replace(/^MOD_/, '')])
			return tapHold(modTap[2], { modifiers: [parts.QMK_MODS[modTap[1]]] });
		const layerTap = /^LT\(\s*(\w+)\s*,\s*KC_(\w+)\s*\)$/.exec(value);
		if (layerTap) return tapHold(layerTap[2], { layer: layerTap[1] });
		return /^(MO|TG|TO|OSL|TT|DF)\(/.test(value)
			? { key: value, kind: KIND.LAYER_KEY, reason: REASON.LAYER_NOT_AVAILABLE }
			: null;
	}

	REMAP_IMPORT.registerFormat({
		id: 'qmk',
		detect(source) {
			return source.files.some(
				(file) => /\bkeymaps\s*\[\s*\]\s*\[/.test(file.text) && /\bLAYOUT\w*\s*\(/.test(file.text)
			)
				? 0.95
				: 0;
		},
		parse(source, ctx) {
			for (const file of source.files) {
				// A commented-out key or combo is not part of the keymap.
				const code = file.text.replace(/\/\/[^\n]*|\/\*[\s\S]*?\*\//g, '');
				const cells = layoutCells(code);
				if (!cells) continue;
				cells.forEach((value, index) => {
					const remap = remapOf(value, ctx);
					if (remap) ctx.add({ ...remap, where: `${file.path}#${index + 1}` });
				});
				for (const combo of code.matchAll(/\bCOMBO\s*\(\s*(\w+)/g))
					ctx.add({ key: combo[1], kind: ctx.KIND.COMBO, where: `${file.path}:combo` });
			}
		}
	});
})(REMAP_IMPORT_PARTS);
