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

/* global REMAP_IMPORT, REMAP_IMPORT_PARTS */
REMAP_IMPORT_PARTS.KANATA_KEYS = {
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
REMAP_IMPORT_PARTS.KANATA_MODS = {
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

(function (parts) {
	'use strict';

	const TAP_HOLD =
		/^tap-hold(-press|-release|-next|-next-release|-press-timeout|-release-timeout)?$/;
	const LAYER_HOLD = /^layer-(while-held|toggle|switch)$/;
	const tapOf = (value) => (typeof value === 'string' ? parts.KANATA_KEYS[value] || value : null);

	/** What a hold action does: a layer, or the modifiers it names. */
	function holdOf(hold) {
		const { KANATA_MODS } = parts;
		if (typeof hold === 'string' && KANATA_MODS[hold]) return { modifiers: [KANATA_MODS[hold]] };
		if (Array.isArray(hold)) {
			const [head, ...rest] = hold;
			if (LAYER_HOLD.test(head)) return { layer: rest[0] };
			if (head === 'multi' && rest.every((part) => KANATA_MODS[part]))
				return { modifiers: rest.map((part) => KANATA_MODS[part]) };
		}
		return { modifiers: [String(hold)] };
	}

	/** The remap one action of the first layer makes, without its key, or null for none. */
	function remapOf(action, name, resolve, firstArgument, KIND) {
		if (action === undefined || action === '_' || action === name) return null;
		if (typeof action === 'string')
			return { tap: action === 'XX' ? 'none' : tapOf(action), kind: KIND.REMAP };
		const head = action[0];
		if (TAP_HOLD.test(head)) {
			const tap = resolve(action[firstArgument]);
			const hold = resolve(action[firstArgument + 1]);
			return typeof tap === 'string'
				? { tap: tapOf(tap), hold: holdOf(hold), kind: KIND.TAP_HOLD }
				: { kind: KIND.MACRO };
		}
		if (LAYER_HOLD.test(head)) return { hold: { layer: action[1] }, kind: KIND.TAP_HOLD };
		return { kind: head === 'chord' || head === 'defchords' ? KIND.COMBO : KIND.MACRO };
	}

	/** Reads the forms of one configuration file. */
	parts.readKanata = (file, ctx, firstArgument) => {
		const forms = ctx.parseSexp(file.text).filter(Array.isArray);
		const aliases = new Map();
		for (const form of forms.filter((candidate) => candidate[0] === 'defalias'))
			for (let index = 1; index + 1 < form.length; index += 2)
				aliases.set(form[index], form[index + 1]);
		const source = forms.find((form) => form[0] === 'defsrc');
		const layer = forms.find((form) => form[0] === 'deflayer');
		if (!source || !layer) return;
		const resolve = (action) =>
			typeof action === 'string' && action.startsWith('@')
				? aliases.get(action.slice(1)) || action
				: action;
		source.slice(1).forEach((name, index) => {
			const action = resolve(layer[index + 2]);
			const remap = remapOf(action, name, resolve, firstArgument, ctx.KIND);
			const key = parts.KANATA_KEYS[name] || name;
			if (remap) ctx.add({ key, ...remap, where: `${file.path}:${name}` });
		});
		for (const form of forms)
			if (/^(defchords|defchordsv2|defchordsv2-experimental)$/.test(form[0]))
				ctx.add({
					key: String(form[1] || ''),
					kind: ctx.KIND.COMBO,
					where: `${file.path}:${form[0]}`
				});
	};
})(REMAP_IMPORT_PARTS);

(function () {
	'use strict';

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
				for (const file of source.files) REMAP_IMPORT_PARTS.readKanata(file, ctx, firstArgument);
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
