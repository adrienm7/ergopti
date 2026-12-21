// _shared/ui/remap_import/adapters/kanata.js

/**
 * ==============================================================================
 * MODULE: Remap Import — Kanata and KMonad
 * DESCRIPTION:
 * Reads a Kanata or KMonad configuration (.kbd): (defsrc …) names the keys,
 * the first (deflayer …) says what each does, (defalias …) names actions.
 * tap-hold (and its -press, -release and -next variants) is a tap-hold,
 * layer-while-held and layer-toggle a layer hold, multi and macro a macro,
 * defchords and chord a combo; a plain key name is a remap.
 * ==============================================================================
 */

/* global REMAP_IMPORT */
(function () {
	const KEYS = {
		esc: 'escape',
		tab: 'tab',
		caps: 'caps_lock',
		capslock: 'caps_lock',
		lsft: 'left_shift',
		rsft: 'right_shift',
		lctl: 'left_ctrl',
		rctl: 'right_ctrl',
		lalt: 'left_alt',
		ralt: 'alt_gr',
		lmet: 'win',
		rmet: 'right_win',
		spc: 'space',
		ret: 'enter',
		enter: 'enter',
		bspc: 'backspace',
		del: 'delete',
		menu: 'context_menu',
		comp: 'context_menu',
		up: 'up',
		down: 'down',
		left: 'left',
		rght: 'right',
		right: 'right',
		home: 'home',
		end: 'end',
		pgup: 'page_up',
		pgdn: 'page_down',
		lsht: 'left_shift',
		lshift: 'left_shift',
		lctrl: 'left_ctrl',
		lmeta: 'win',
		lgui: 'win'
	};
	const MODS = {
		lctl: 'ctrl',
		rctl: 'ctrl',
		lsft: 'shift',
		rsft: 'shift',
		lalt: 'alt',
		ralt: 'alt_gr',
		lmet: 'win',
		rmet: 'win',
		lsht: 'shift',
		lctrl: 'ctrl',
		lshift: 'shift',
		lmeta: 'win',
		lgui: 'win'
	};
	const TAP_HOLD =
		/^tap-hold(-press|-release|-next|-next-release|-press-timeout|-release-timeout)?$/;

	function register(id, detectPattern, score, firstArgument) {
		REMAP_IMPORT.registerFormat({
			id,
			detect(source) {
				return source.files.some(
					(file) => /\(\s*defsrc\b/.test(file.text) && detectPattern.test(file.text)
				)
					? score
					: 0;
			},
			parse(source, ctx) {
				for (const file of source.files) {
					const forms = ctx.parseSexp(file.text);
					const aliases = new Map();
					for (const form of forms)
						if (Array.isArray(form) && form[0] === 'defalias')
							for (let index = 1; index + 1 < form.length; index += 2)
								aliases.set(form[index], form[index + 1]);
					const source = forms.find((form) => Array.isArray(form) && form[0] === 'defsrc');
					const layer = forms.find((form) => Array.isArray(form) && form[0] === 'deflayer');
					if (!source || !layer) continue;
					const names = source.slice(1);
					const actions = layer.slice(2);
					const resolve = (action) =>
						typeof action === 'string' && action.startsWith('@')
							? aliases.get(action.slice(1)) || action
							: action;
					const tapOf = (value) => (typeof value === 'string' ? KEYS[value] || value : null);
					names.forEach((name, index) => {
						const action = resolve(actions[index]);
						const keyId = KEYS[name] || name;
						const where = `${file.path}:${name}`;
						if (action === undefined || action === '_' || action === name) return;
						if (typeof action === 'string') {
							if (action === 'XX')
								return ctx.add({ key: keyId, tap: 'none', kind: ctx.KIND.REMAP, where });
							return ctx.add({ key: keyId, tap: tapOf(action), kind: ctx.KIND.REMAP, where });
						}
						const head = action[0];
						if (TAP_HOLD.test(head)) {
							const [tap, hold] = [
								resolve(action[firstArgument]),
								resolve(action[firstArgument + 1])
							];
							let holdValue = null;
							if (typeof hold === 'string' && MODS[hold]) holdValue = { modifiers: [MODS[hold]] };
							else if (Array.isArray(hold) && /^layer-(while-held|toggle|switch)$/.test(hold[0]))
								holdValue = { layer: hold[1] };
							else if (
								Array.isArray(hold) &&
								hold[0] === 'multi' &&
								hold.slice(1).every((part) => MODS[part])
							)
								holdValue = { modifiers: hold.slice(1).map((part) => MODS[part]) };
							else holdValue = { modifiers: [String(hold)] };
							if (typeof tap !== 'string')
								return ctx.add({ key: keyId, kind: ctx.KIND.MACRO, where });
							return ctx.add({
								key: keyId,
								tap: tapOf(tap),
								hold: holdValue,
								kind: ctx.KIND.TAP_HOLD,
								where
							});
						}
						if (/^layer-(while-held|toggle|switch)$/.test(head))
							return ctx.add({
								key: keyId,
								hold: { layer: action[1] },
								kind: ctx.KIND.TAP_HOLD,
								where
							});
						if (head === 'chord' || head === 'defchords')
							return ctx.add({ key: keyId, kind: ctx.KIND.COMBO, where });
						return ctx.add({ key: keyId, kind: ctx.KIND.MACRO, where });
					});
					for (const form of forms)
						if (
							Array.isArray(form) &&
							/^(defchords|defchordsv2|defchordsv2-experimental)$/.test(form[0])
						)
							ctx.add({
								key: String(form[1] || ''),
								kind: ctx.KIND.COMBO,
								where: `${file.path}:${form[0]}`
							});
				}
			}
		});
	}

	// KMonad's defcfg names its input device; Kanata's does not, so KMonad ranks above.
	register('kanata', /\(\s*defcfg\b|\(\s*deflayer\b/, 0.9, 3);
	register(
		'kmonad',
		/\(\s*defcfg\b[\s\S]*\binput\s+\(device-file|\blow-level-hook\b|\biokit-name\b/,
		0.97,
		2
	);
})();
