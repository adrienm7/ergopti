// _shared/ui/remap_import/adapters/powertoys.js

/**
 * ==============================================================================
 * MODULE: Remap Import — PowerToys Keyboard Manager
 * DESCRIPTION:
 * Reads Keyboard Manager's default.json (Windows,
 * %LOCALAPPDATA%\Microsoft\PowerToys\Keyboard Manager): remapKeys maps a
 * virtual key to another (or to a shortcut), remapShortcuts a shortcut to
 * another, globally or for one application.
 * ==============================================================================
 */

/* global REMAP_IMPORT */
REMAP_IMPORT.registerFormat({
	id: 'powertoys',

	detect(source) {
		return source.files.some(
			(file) => /"remapKeys"\s*:/.test(file.text) && /"remapShortcuts"\s*:/.test(file.text)
		)
			? 0.99
			: 0;
	},

	parse(source, ctx) {
		// Windows virtual-key codes (WinUser.h).
		const VK = {
			8: 'backspace',
			9: 'tab',
			13: 'enter',
			20: 'caps_lock',
			27: 'escape',
			32: 'space',
			33: 'page_up',
			34: 'page_down',
			35: 'end',
			36: 'home',
			37: 'left',
			38: 'up',
			39: 'right',
			40: 'down',
			46: 'delete',
			91: 'win',
			92: 'right_win',
			93: 'context_menu',
			160: 'left_shift',
			161: 'right_shift',
			162: 'left_ctrl',
			163: 'right_ctrl',
			164: 'left_alt',
			165: 'alt_gr',
			16: 'left_shift',
			17: 'left_ctrl',
			18: 'left_alt'
		};
		// Letters and digits are their own ASCII codes.
		const name = (code) => {
			const number = Number(code);
			if ((number >= 65 && number <= 90) || (number >= 48 && number <= 57))
				return String.fromCharCode(number).toLowerCase();
			return VK[number] || `vk${code}`;
		};
		for (const file of source.files) {
			let document;
			try {
				document = JSON.parse(file.text);
			} catch (_) {
				ctx.add({ key: null, kind: ctx.KIND.OTHER, where: file.path });
				continue;
			}
			((document.remapKeys || {}).inProcess || []).forEach((entry, index) => {
				const targets = String(entry.newRemapKeys || '').split(';');
				const where = `${file.path}#remapKeys${index + 1}`;
				if (entry.unicodeText !== undefined || targets.length > 1)
					return ctx.add({ key: name(entry.originalKeys), kind: ctx.KIND.MACRO, where });
				ctx.add({
					key: name(entry.originalKeys),
					tap: targets[0] === '0' ? 'none' : name(targets[0]),
					kind: ctx.KIND.REMAP,
					where
				});
			});
			const shortcuts = document.remapShortcuts || {};
			[...(shortcuts.global || []), ...(shortcuts.appSpecific || [])].forEach((entry, index) =>
				ctx.add({
					key: String(entry.originalKeys || '')
						.split(';')
						.map(name)
						.join('+'),
					kind: ctx.KIND.SHORTCUT,
					reason: entry.targetApp ? ctx.REASON.APP_SPECIFIC : undefined,
					where: `${file.path}#remapShortcuts${index + 1}`
				})
			);
		}
	}
});
