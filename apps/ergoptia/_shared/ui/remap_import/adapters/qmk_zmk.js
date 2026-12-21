// _shared/ui/remap_import/adapters/qmk_zmk.js

/**
 * ==============================================================================
 * MODULE: Remap Import — QMK and ZMK keymaps
 * DESCRIPTION:
 * Reads a QMK keymap.c or a ZMK .keymap. Their tap-holds live in the
 * keyboard's firmware, on positions of that keyboard, so a key is named by
 * what it taps: MT()/LCTL_T() (QMK) and &mt (ZMK) are mod-taps, LT() and &lt
 * layer-taps, a combo a combo. Ergoptia reproduces one when the tapped key is
 * a key of its tap-hold catalogue (Escape, Space, Enter…), never on letters.
 * Only the first (base) layer is read.
 * ==============================================================================
 */

/* global REMAP_IMPORT */
(function () {
	const QMK_KEYS = {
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
	const QMK_MODS = {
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
	const ZMK_KEYS = {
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
	const ZMK_MODS = {
		LCTRL: 'ctrl',
		RCTRL: 'ctrl',
		LSHFT: 'shift',
		RSHFT: 'shift',
		LALT: 'alt',
		RALT: 'alt_gr',
		LGUI: 'win',
		RGUI: 'win'
	};
	const keyName = (table, raw) => table[raw] || raw.toLowerCase();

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
				const text = file.text.replace(/\/\/[^\n]*|\/\*[\s\S]*?\*\//g, '');
				const start = /\[[^\]]*\]\s*=\s*LAYOUT\w*\s*\(/.exec(text);
				if (!start) continue;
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
				cells.forEach((value, index) => {
					const where = `${file.path}#${index + 1}`;
					let match =
						/^MT\(\s*MOD_(\w+)\s*,\s*KC_(\w+)\s*\)$/.exec(value) ||
						/^(\w+?)_T\(\s*KC_(\w+)\s*\)$/.exec(value);
					if (match && QMK_MODS[match[1].replace(/^MOD_/, '')]) {
						const tap = keyName(QMK_KEYS, match[2]);
						return ctx.add({
							key: tap,
							tap,
							hold: { modifiers: [QMK_MODS[match[1]]] },
							kind: ctx.KIND.TAP_HOLD,
							where
						});
					}
					match = /^LT\(\s*(\w+)\s*,\s*KC_(\w+)\s*\)$/.exec(value);
					if (match) {
						const tap = keyName(QMK_KEYS, match[2]);
						return ctx.add({
							key: tap,
							tap,
							hold: { layer: match[1] },
							kind: ctx.KIND.TAP_HOLD,
							where
						});
					}
					if (/^(MO|TG|TO|OSL|TT|DF)\(/.test(value))
						return ctx.add({
							key: value,
							kind: ctx.KIND.LAYER_KEY,
							reason: ctx.REASON.LAYER_NOT_AVAILABLE,
							where
						});
				});
				for (const combo of file.text.matchAll(/\bCOMBO\s*\(\s*(\w+)/g))
					ctx.add({ key: combo[1], kind: ctx.KIND.COMBO, where: `${file.path}:combo` });
			}
		}
	});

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
				bindings.forEach(([behavior, first, second], index) => {
					const where = `${file.path}#${index + 1}`;
					if (behavior === 'mt' && ZMK_MODS[first]) {
						const tap = keyName(ZMK_KEYS, second);
						return ctx.add({
							key: tap,
							tap,
							hold: { modifiers: [ZMK_MODS[first]] },
							kind: ctx.KIND.TAP_HOLD,
							where
						});
					}
					if (behavior === 'lt') {
						const tap = keyName(ZMK_KEYS, second);
						return ctx.add({
							key: tap,
							tap,
							hold: { layer: first },
							kind: ctx.KIND.TAP_HOLD,
							where
						});
					}
					if (['mo', 'tog', 'to', 'sl'].includes(behavior))
						return ctx.add({
							key: `&${behavior} ${first}`,
							kind: ctx.KIND.LAYER_KEY,
							reason: ctx.REASON.LAYER_NOT_AVAILABLE,
							where
						});
				});
				for (const combo of file.text.matchAll(/compatible\s*=\s*"zmk,combos"[\s\S]*?\n\s*\};/g))
					for (const node of combo[0].matchAll(/(\w+)\s*\{\s*[^{}]*key-positions/g))
						ctx.add({ key: node[1], kind: ctx.KIND.COMBO, where: `${file.path}:combos` });
			}
		}
	});
})();
