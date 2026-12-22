// _shared/ui/remap_import/adapters/autohotkey_remaps.js

/**
 * ==============================================================================
 * MODULE: Remap Import — AutoHotkey remaps and hotkeys
 * DESCRIPTION:
 * Reads the remaps (`CapsLock::Esc`) and hotkeys (`^j::…`, `CapsLock::{…}`)
 * of an AutoHotkey script; its hotstrings are the hotstring importer's.
 * A hotkey with a modifier prefix is a shortcut; one that runs code is a
 * macro; a key remapped to one key is a remap.
 * ==============================================================================
 */

/* global REMAP_IMPORT */
REMAP_IMPORT.registerFormat({
	id: 'autohotkey_remaps',

	detect(source) {
		return source.files.some(
			(file) =>
				['ahk', 'ah2'].includes(file.extension) && /^[ \t]*[~*$]*[\^!+#<>]*\w+::/m.test(file.text)
		)
			? 0.8
			: 0;
	},

	parse(source, ctx) {
		const KEYS = {
			esc: 'escape',
			escape: 'escape',
			tab: 'tab',
			capslock: 'caps_lock',
			lshift: 'left_shift',
			rshift: 'right_shift',
			lctrl: 'left_ctrl',
			rctrl: 'right_ctrl',
			lalt: 'left_alt',
			ralt: 'alt_gr',
			lwin: 'win',
			rwin: 'right_win',
			space: 'space',
			enter: 'enter',
			backspace: 'backspace',
			bs: 'backspace',
			delete: 'delete',
			del: 'delete',
			appskey: 'context_menu',
			up: 'up',
			down: 'down',
			left: 'left',
			right: 'right',
			home: 'home',
			end: 'end',
			pgup: 'page_up',
			pgdn: 'page_down',
			ctrl: 'left_ctrl',
			control: 'left_ctrl',
			shift: 'left_shift',
			alt: 'left_alt'
		};
		const name = (value) => KEYS[value.toLowerCase()] || value.toLowerCase();
		for (const file of source.files) {
			file.text.split(/\r?\n/).forEach((line, index) => {
				const where = `${file.path}:${index + 1}`;
				if (/^\s*:[^:]*:/.test(line)) return;
				const hotkey = /^[ \t]*[~*$]*([\^!+#<>]*)(\w+)(\s+up)?::(.*)$/.exec(line);
				if (!hotkey) return;
				const [, prefix, key, , body] = hotkey;
				if (prefix.replace(/[<>]/g, ''))
					return ctx.add({ key: name(key), kind: ctx.KIND.SHORTCUT, where });
				const target = body.replace(/\s+;.*$/, '').trim();
				if (/^\w+$/.test(target))
					return ctx.add({ key: name(key), tap: name(target), kind: ctx.KIND.REMAP, where });
				ctx.add({ key: name(key), kind: ctx.KIND.MACRO, where });
			});
		}
	}
});
