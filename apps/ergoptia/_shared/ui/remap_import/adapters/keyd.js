// _shared/ui/remap_import/adapters/keyd.js

/**
 * ==============================================================================
 * MODULE: Remap Import — keyd
 * DESCRIPTION:
 * Reads a keyd configuration (/etc/keyd/*.conf, Linux): the [main] section's
 * `key = action` lines; overload(hold, tap) and lettermod() are tap-holds,
 * layer() a layer hold, oneshot() a one-shot, macro() and command() macros,
 * a chord (`a+b = …`) a combo; another section's lines are shortcuts of
 * that layer.
 * ==============================================================================
 */

/* global REMAP_IMPORT, REMAP_IMPORT_PARTS */
REMAP_IMPORT_PARTS.KEYD_KEYS = {
	esc: 'escape',
	escape: 'escape',
	tab: 'tab',
	capslock: 'caps_lock',
	leftshift: 'left_shift',
	rightshift: 'right_shift',
	leftcontrol: 'left_ctrl',
	rightcontrol: 'right_ctrl',
	leftalt: 'left_alt',
	rightalt: 'alt_gr',
	leftmeta: 'win',
	rightmeta: 'right_win',
	space: 'space',
	enter: 'enter',
	backspace: 'backspace',
	delete: 'delete',
	compose: 'context_menu',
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

	const LAYER_MODS = {
		control: 'ctrl',
		shift: 'shift',
		alt: 'alt',
		meta: 'win',
		altgr: 'alt_gr'
	};
	const OVERLOADS = ['overload', 'overloadt', 'overloadt2', 'lettermod'];
	const keyOf = (name) => parts.KEYD_KEYS[name] || name;
	const holdOf = (name) => {
		const parts = name.split('+').map((part) => part.trim());
		if (parts.every((part) => LAYER_MODS[part]))
			return { modifiers: parts.map((part) => LAYER_MODS[part]) };
		return { layer: name };
	};

	/** What one `key = action` line of [main] does. */
	function actionOf(action, KIND) {
		const call = /^(\w+)\((.*)\)$/.exec(action);
		if (!call) return { tap: keyOf(action), kind: KIND.REMAP };
		const args = call[2].split(',').map((part) => part.trim());
		if (OVERLOADS.includes(call[1]))
			return { tap: keyOf(args[1]), hold: holdOf(args[0]), kind: KIND.TAP_HOLD };
		if (call[1] === 'layer') return { hold: holdOf(args[0]), kind: KIND.TAP_HOLD };
		if (call[1] === 'oneshot' && args[0] === 'shift')
			return { tap: 'one_shot_shift', kind: KIND.REMAP };
		return { kind: KIND.MACRO };
	}

	/** The remap of one line of a section. */
	function remapOf(section, from, action, KIND) {
		if (from.includes('+')) return { key: from, kind: KIND.COMBO };
		if (section !== 'main') return { key: keyOf(from), kind: KIND.SHORTCUT, label: section };
		return { key: keyOf(from), ...actionOf(action.trim(), KIND) };
	}

	REMAP_IMPORT.registerFormat({
		id: 'keyd',

		detect(source) {
			return source.files.some(
				(file) => /^\s*\[ids\]/m.test(file.text) && /^\s*\[main\]/m.test(file.text)
			)
				? 0.97
				: 0;
		},

		parse(source, ctx) {
			for (const file of source.files) {
				let section = '';
				file.text.split(/\r?\n/).forEach((raw, index) => {
					const line = raw.replace(/#.*$/, '').trim();
					const header = /^\[([^\]]+)\]$/.exec(line);
					if (header) section = header[1].trim();
					const pair = header ? null : /^(\S+)\s*=\s*(.+)$/.exec(line);
					if (!pair || section === 'ids' || section === 'global') return;
					const remap = remapOf(section, pair[1], pair[2], ctx.KIND);
					ctx.add({ ...remap, where: `${file.path}:${index + 1}` });
				});
			}
		}
	});
})(REMAP_IMPORT_PARTS);
