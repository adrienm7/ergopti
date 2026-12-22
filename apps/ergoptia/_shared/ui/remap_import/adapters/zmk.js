// _shared/ui/remap_import/adapters/zmk.js

/**
 * ==============================================================================
 * MODULE: Remap Import — ZMK Keymaps
 * DESCRIPTION:
 * Reads a ZMK .keymap: &mt is a mod-tap, &lt a layer-tap, a node of zmk,combos
 * a combo. Its tap-holds live in the keyboard's firmware, on positions of that
 * keyboard, so a key is named by what it taps. Ergoptia reproduces one when
 * the tapped key is a key of its tap-hold catalogue (Escape, Space, Enter…),
 * never on letters. Only the first (base) layer is read.
 * ==============================================================================
 */

/* global REMAP_IMPORT, REMAP_IMPORT_PARTS */
REMAP_IMPORT_PARTS.ZMK_KEYS = {
	ESC: 'escape',
	ESCAPE: 'escape',
	TAB: 'tab',
	CAPS: 'caps_lock',
	CAPSLOCK: 'caps_lock',
	SPACE: 'space',
	SPC: 'space',
	RET: 'enter',
	RETURN: 'enter',
	ENTER: 'enter',
	BSPC: 'backspace',
	BACKSPACE: 'backspace',
	DEL: 'delete',
	DELETE: 'delete',
	LSHFT: 'left_shift',
	RSHFT: 'right_shift',
	LCTRL: 'left_ctrl',
	RCTRL: 'right_ctrl',
	LALT: 'left_alt',
	RALT: 'alt_gr',
	LGUI: 'win',
	RGUI: 'right_win',
	UP: 'up',
	DOWN: 'down',
	LEFT: 'left',
	RIGHT: 'right',
	HOME: 'home',
	END: 'end',
	PG_UP: 'page_up',
	PG_DN: 'page_down'
};
REMAP_IMPORT_PARTS.ZMK_MODS = {
	LCTRL: 'ctrl',
	RCTRL: 'ctrl',
	LSHFT: 'shift',
	RSHFT: 'shift',
	LALT: 'alt',
	RALT: 'alt_gr',
	LGUI: 'win',
	RGUI: 'win'
};

(function (parts) {
	'use strict';

	/** The remap a binding makes, or null for a plain key. */
	function remapOf([behavior, first, second], { KIND, REASON }) {
		const tapHold = (hold) => {
			const tap = parts.ZMK_KEYS[second] || second.toLowerCase();
			return { key: tap, tap, hold, kind: KIND.TAP_HOLD };
		};
		if (behavior === 'mt' && parts.ZMK_MODS[first])
			return tapHold({ modifiers: [parts.ZMK_MODS[first]] });
		if (behavior === 'lt') return tapHold({ layer: first });
		return ['mo', 'tog', 'to', 'sl'].includes(behavior)
			? { key: `&${behavior} ${first}`, kind: KIND.LAYER_KEY, reason: REASON.LAYER_NOT_AVAILABLE }
			: null;
	}

	REMAP_IMPORT.registerFormat({
		id: 'zmk',
		detect(source) {
			return source.files.some((file) => /compatible\s*=\s*"zmk,keymap"/.test(file.text))
				? 0.99
				: 0;
		},
		parse(source, ctx) {
			for (const file of source.files) {
				const layer = /compatible\s*=\s*"zmk,keymap"[\s\S]*?bindings\s*=\s*<([\s\S]*?)>\s*;/.exec(
					file.text
				);
				if (!layer) continue;
				const bindings = layer[1]
					.split('&')
					.map((binding) => binding.trim().split(/\s+/))
					.filter((parts) => parts[0]);
				bindings.forEach((binding, index) => {
					const remap = remapOf(binding, ctx);
					if (remap) ctx.add({ ...remap, where: `${file.path}#${index + 1}` });
				});
				for (const combo of file.text.matchAll(/compatible\s*=\s*"zmk,combos"[\s\S]*?\n\s*\};/g))
					for (const node of combo[0].matchAll(/(\w+)\s*\{\s*[^{}]*key-positions/g))
						ctx.add({ key: node[1], kind: ctx.KIND.COMBO, where: `${file.path}:combos` });
			}
		}
	});
})(REMAP_IMPORT_PARTS);
