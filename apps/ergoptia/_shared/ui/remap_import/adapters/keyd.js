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

/* global REMAP_IMPORT */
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
		const KEYS = {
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
		const LAYER_MODS = {
			control: 'ctrl',
			shift: 'shift',
			alt: 'alt',
			meta: 'win',
			altgr: 'alt_gr'
		};
		const holdOf = (name) => {
			const parts = name.split('+').map((part) => part.trim());
			if (parts.every((part) => LAYER_MODS[part]))
				return { modifiers: parts.map((part) => LAYER_MODS[part]) };
			return { layer: name };
		};
		for (const file of source.files) {
			let section = '';
			file.text.split(/\r?\n/).forEach((raw, index) => {
				const line = raw.replace(/#.*$/, '').trim();
				const header = /^\[([^\]]+)\]$/.exec(line);
				if (header) return void (section = header[1].trim());
				const pair = /^(\S+)\s*=\s*(.+)$/.exec(line);
				if (!pair || section === 'ids' || section === 'global') return;
				const where = `${file.path}:${index + 1}`;
				const [, from, action] = pair;
				if (from.includes('+')) return ctx.add({ key: from, kind: ctx.KIND.COMBO, where });
				const keyId = KEYS[from] || from;
				if (section !== 'main')
					return ctx.add({ key: keyId, kind: ctx.KIND.SHORTCUT, where, label: section });
				const call = /^(\w+)\((.*)\)$/.exec(action.trim());
				if (!call)
					return ctx.add({
						key: keyId,
						tap: KEYS[action.trim()] || action.trim(),
						kind: ctx.KIND.REMAP,
						where
					});
				const args = call[2].split(',').map((part) => part.trim());
				if (
					call[1] === 'overload' ||
					call[1] === 'overloadt' ||
					call[1] === 'overloadt2' ||
					call[1] === 'lettermod'
				)
					return ctx.add({
						key: keyId,
						tap: KEYS[args[1]] || args[1],
						hold: holdOf(args[0]),
						kind: ctx.KIND.TAP_HOLD,
						where
					});
				if (call[1] === 'layer')
					return ctx.add({ key: keyId, hold: holdOf(args[0]), kind: ctx.KIND.TAP_HOLD, where });
				if (call[1] === 'oneshot' && args[0] === 'shift')
					return ctx.add({ key: keyId, tap: 'one_shot_shift', kind: ctx.KIND.REMAP, where });
				return ctx.add({ key: keyId, kind: ctx.KIND.MACRO, where });
			});
		}
	}
});
