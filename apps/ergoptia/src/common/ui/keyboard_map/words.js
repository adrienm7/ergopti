// common/ui/keyboard_map/words.js

/**
 * ==============================================================================
 * MODULE: Keyboard Map Words
 * DESCRIPTION:
 * How « My keyboard » says a key, a layer, an effect and the way an entry is
 * asked for: « Left Alt, then Caps Lock ». The drawing, the list and the names
 * a screen reader hears all come from here, so they say the same.
 *
 * FEATURES & RATIONALE:
 * 1. A key that types a character is named by it, as the layout in use has it;
 *    the others by the shared key names (key_names.js).
 * 2. That character is the capital Shift types on that key, never one the browser's
 *    language chooses: on a Turkish system the i key of a French layout read « İ ».
 * 3. On a drawn key an action of the layers has its own short words
 *    (layer_short.*); any other shows its label, wrapped by keyviz.
 * ==============================================================================
 */

const KeyboardMapWords = (function () {
	'use strict';

	// The layout's own levels, by the catalogue key of their names.
	const LEVEL_NAMES = Object.freeze({
		base: 'keyviz.layer.base',
		shift: 'keyviz.layer.shift',
		altgr: 'keyviz.layer.option',
		shift_altgr: 'keyviz.layer.shift_option'
	});
	const NAV_LAYER = 'nav';
	const CAPITAL = /^\p{Lu}$/u;
	const DOTTED_CAPITAL = 'İ';
	const SOFT_HYPHEN = /\u00AD/g;
	// The codes whose key name is not their own spelling (CapsLock is caps_lock).
	const NAME_IDS = Object.freeze({
		ShiftLeft: 'left_shift',
		ShiftRight: 'right_shift',
		ControlLeft: 'left_ctrl',
		ControlRight: 'right_ctrl',
		AltLeft: 'left_alt',
		AltRight: 'alt_gr'
	});
	const META_IDS = Object.freeze({
		windows: { MetaLeft: 'win', MetaRight: 'win' },
		macos: { MetaLeft: 'left_command', MetaRight: 'right_command' },
		linux: { MetaLeft: 'super', MetaRight: 'super' }
	});

	/** The active locale's text of a key, its {names} filled in. */
	function t(key, values) {
		const text = (window._i18n_strings || {})[key];
		return Object.entries(values || {}).reduce(
			(filled, [name, value]) => filled.split(`{${name}}`).join(value),
			typeof text === 'string' ? text : key
		);
	}

	/** t() for the layer editor's model, whose texts number their one value. */
	const translate = (key, value) => t(key, { 1: value });

	/** The word « Hold », as a drawn key breaks it and as it is said. */
	const hold = () => t('layout_editor.board.hold');
	const whole = (text) => text.replace(SOFT_HYPHEN, '');

	/** The character a key types on a level of the layout, '' for none. */
	function typed(of, code, level = 'base') {
		const cell = (of.map.levels[level] || {})[code];
		return (typeof cell === 'string' ? cell : (cell && cell.dead) || '').trim();
	}

	/** Whether the layout has two letters whose capital reads I, as Turkish does. */
	const dotsItsCapital = (of) =>
		Object.keys(of.map.levels.base || {}).filter((code) => typed(of, code).toUpperCase() === 'I')
			.length > 1;

	/** The capital of a character in a layout whose Shift level is not known. */
	function capital(of, character) {
		if (character === 'i' && dotsItsCapital(of)) return DOTTED_CAPITAL;
		const upper = character.toUpperCase();
		// ß has no capital of one letter.
		return Array.from(upper).length === 1 ? upper : character;
	}

	/**
	 * What the keycap of a key reads, '' for a key that types nothing: the capital
	 * Shift types on it, or, when the system tells only what a key types alone, the
	 * capital of that letter in this layout.
	 */
	function cap(of, code) {
		const alone = typed(of, code);
		const shifted = typed(of, code, 'shift');
		return CAPITAL.test(shifted) ? shifted : capital(of, alone);
	}

	/** A key's whole name: « Left Alt », « É ». */
	function keyName(of, code) {
		if (typed(of, code)) return cap(of, code);
		const spelled = code.replace(/(?!^)([A-Z])/g, '_$1').toLowerCase();
		const ids = [META_IDS[of.map.os][code], NAME_IDS[code], spelled, code.toLowerCase()];
		const id = ids.find((each) => KEY_NAMES_DATA.keys[each] || KEY_NAMES_DATA.aliases[each]);
		return id ? keyNameLabel(id, of.map.os) : code;
	}

	/** A key's name as its keycap prints it: « Shift », « ⌘ ». */
	const shortName = (of, code) => LayerModel.keyLegend(code, keyView(of));

	/** What the layer editor's model needs to name a key or a binding. */
	const keyView = (of) => ({
		os: of.map.os,
		data: LAYER_EDITOR_DATA,
		t: translate,
		legends: Object.fromEntries(
			Object.keys(of.map.levels.base || {}).map((code) => [code, cap(of, code)])
		)
	});

	/** A modifier's name: a driver's id (ctrl, shift) or a key's code. */
	const modifierName = (of, id) =>
		/^[A-Z]/.test(id) ? keyName(of, id) : keyNameLabel(id, of.map.os);

	const layerName = (of, id) =>
		LEVEL_NAMES[id]
			? t(LEVEL_NAMES[id])
			: of.map.layers[id] || (id === NAV_LAYER ? t('keyviz.layer.layer') : id);

	/** What an entry does, in words. */
	function effect(of, entry) {
		if (entry.opens) return t('keyboard_map.opens', { layer: layerName(of, entry.opens) });
		return entry.binding === undefined
			? entry.label
			: LayerModel.describeBinding(entry.binding, keyView(of));
	}

	/** One key after another: « Ctrl + K, then S ». */
	const inOrder = (names) =>
		names.reduce((first, second) => t('keyboard_map.trigger.then', { first, second }));

	/** A step of a sequence: « Ctrl + K », « Shift », or that no leader is set. */
	function step(of, { modifiers, key }) {
		const names = modifiers.map((id) => modifierName(of, id));
		if (key) names.push(key.code ? keyName(of, key.code) : capital(of, key.character));
		return names.join(' + ') || t('shortcut_sequences.leader_unset');
	}

	/** The programs a setting is kept to, or kept from. */
	const scope = (of, entry) =>
		`${t(`shortcut_sequences.editor.scope.${entry.scope}`)} (${entry.apps.join(', ')})`;

	/** What is pressed, as many times as it takes: « Ctrl + C, 2 times ». */
	const often = (entry, key) =>
		entry.taps > 1 ? t('keyboard_map.trigger.times', { key, count: entry.taps }) : key;

	/** How an entry is asked for, in words: « Left Alt, then Caps Lock ». */
	function trigger(of, entry) {
		if (entry.where) return entry.where;
		if (entry.steps) return often(entry, inOrder(entry.steps.map((each) => step(of, each))));
		const names = entry.codes.map((code, index) =>
			code ? keyName(of, code) : capital(of, entry.characters[index])
		);
		const together = names.join(' + ');
		if (entry.family === 'release') return t('keyboard_map.trigger.released', { keys: together });
		if (entry.family === 'chord' || entry.family === 'script') return together;
		if (entry.family === 'layer') {
			const [holder] = of.holders(entry.layer);
			return holder ? `${keyName(of, holder)} + ${together}` : together;
		}
		const first = [...entry.modifiers.map((id) => modifierName(of, id)), names[0]].join(' + ');
		const asked = often(entry, inOrder([first, ...names.slice(1)]));
		return entry.hold ? t('keyboard_map.trigger.held', { key: asked }) : asked;
	}

	/** An entry's sign, short words and whole name, for a drawn key. */
	function caption(of, entry) {
		if (entry.opens) {
			const words =
				entry.opens === NAV_LAYER ? t('keyboard_map.nav_short') : layerName(of, entry.opens);
			return { words, name: effect(of, entry) };
		}
		const action = entry.binding === undefined ? entry.action : entry.binding;
		if (LAYER_EDITOR_DATA.actions[action])
			return LayerModel.actionCaption(action, LAYER_EDITOR_DATA, translate);
		const name = effect(of, entry);
		const { icon, text } =
			entry.binding === undefined
				? LayerModel.splitCaption(name)
				: LayerModel.bindingCaption(entry.binding, keyView(of));
		return { sign: icon.replace(/\s+/g, ''), words: text || name, name };
	}

	const SAYS = {
		cap,
		caption,
		effect,
		keyName,
		layerName,
		modifierName,
		scope,
		shortName,
		trigger
	};

	/**
	 * What says one map.
	 * @param {object} map - KeyboardMapModel.read's result.
	 * @param {function(string): string[]} [holders] - The keys that open a layer, for the
	 *   entries of a layer (trigger); a page that shows no entry gives none.
	 */
	function speaker(map, holders) {
		return KeyboardMapModel.bind({ map, holders }, SAYS);
	}

	return { LEVEL_NAMES, hold, speaker, t, whole };
})();
