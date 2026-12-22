// _shared/ui/remap_import/adapters/karabiner.js

/**
 * ==============================================================================
 * MODULE: Remap Import — Karabiner-Elements
 * DESCRIPTION:
 * Reads karabiner.json (~/.config/karabiner) or a complex-modification rule
 * file: simple_modifications (one key to another), and the basic
 * manipulators of complex_modifications (to_if_alone with to = a tap-hold,
 * from with modifiers = a shortcut, simultaneous = a combo, frontmost
 * application conditions = app-specific, mouse buttons and shell commands).
 * ==============================================================================
 */

/* global REMAP_IMPORT, REMAP_IMPORT_PARTS */
REMAP_IMPORT_PARTS.KARABINER_KEYS = {
	escape: 'escape',
	tab: 'tab',
	caps_lock: 'caps_lock',
	left_shift: 'left_shift',
	right_shift: 'right_shift',
	left_control: 'left_ctrl',
	right_control: 'right_ctrl',
	left_option: 'left_alt',
	right_option: 'alt_gr',
	left_command: 'win',
	right_command: 'right_win',
	spacebar: 'space',
	return_or_enter: 'enter',
	delete_or_backspace: 'backspace',
	delete_forward: 'delete',
	fn: 'fn',
	application: 'context_menu',
	up_arrow: 'up',
	down_arrow: 'down',
	left_arrow: 'left',
	right_arrow: 'right',
	home: 'home',
	end: 'end',
	page_up: 'page_up',
	page_down: 'page_down'
};
REMAP_IMPORT_PARTS.KARABINER_MODS = {
	control: 'ctrl',
	left_control: 'ctrl',
	right_control: 'ctrl',
	shift: 'shift',
	left_shift: 'shift',
	right_shift: 'shift',
	option: 'alt',
	left_option: 'alt',
	right_option: 'alt_gr',
	command: 'win',
	left_command: 'win',
	right_command: 'win'
};

(function (parts) {
	'use strict';

	const key = (event) =>
		event && event.key_code ? parts.KARABINER_KEYS[event.key_code] || event.key_code : null;

	/** The kind of a manipulator Ergoptia cannot reproduce, with its reason, or null. */
	function refusal(manipulator, { KIND, REASON }) {
		const { from = {}, to = [], to_if_alone: alone = [], to_if_held_down: held = [] } = manipulator;
		const sent = [...to, ...alone];
		const conditional = (manipulator.conditions || []).some((condition) =>
			/application|device|input_source/.test(condition.type)
		);
		if (conditional) return { kind: KIND.TAP_HOLD, reason: REASON.APP_SPECIFIC };
		if (from.simultaneous) return { kind: KIND.COMBO, key: from.simultaneous.map(key).join('+') };
		if (from.pointing_button || sent.some((event) => event.pointing_button || event.mouse_key))
			return { kind: KIND.TAP_HOLD, reason: REASON.MOUSE };
		if ([...sent, ...held].some((event) => event.shell_command || event.select_input_source))
			return { kind: KIND.MACRO };
		if (((from.modifiers && from.modifiers.mandatory) || []).length) return { kind: KIND.SHORTCUT };
		return to.length > 1 || alone.length > 1 ? { kind: KIND.MACRO } : null;
	}

	/** What a held event does: the layer its variable names, or its modifiers. */
	function holdOf(event) {
		if (!event) return null;
		if (event.set_variable) return { layer: String(event.set_variable.name) };
		const own = parts.KARABINER_MODS[event.key_code] ? [event.key_code] : [];
		const modifiers = [...(event.modifiers || []), ...own].map(
			(name) => parts.KARABINER_MODS[name] || name
		);
		return { modifiers: modifiers.length ? modifiers : [key(event)] };
	}

	/** The remap a basic manipulator makes. */
	parts.readKarabiner = (manipulator, ctx) => {
		const refused = refusal(manipulator, ctx);
		const from = key(manipulator.from || {});
		if (refused) return { key: from, ...refused };
		const { to = [], to_if_alone: alone = [], to_if_held_down: held = [] } = manipulator;
		const tap = alone.length ? alone[0] : to[0];
		if (tap && (tap.modifiers || []).length) return { key: from, kind: ctx.KIND.SHORTCUT };
		const hold = holdOf(held.length ? held[0] : alone.length ? to[0] : null);
		return {
			key: from,
			tap: tap ? key(tap) : undefined,
			hold,
			kind: hold ? ctx.KIND.TAP_HOLD : ctx.KIND.REMAP
		};
	};
	parts.karabinerKey = key;
})(REMAP_IMPORT_PARTS);

REMAP_IMPORT.registerFormat({
	id: 'karabiner',

	detect(source) {
		return source.files.some((file) => /"(simple_modifications|manipulators)"\s*:/.test(file.text))
			? 0.99
			: 0;
	},

	parse(source, ctx) {
		const { karabinerKey, readKarabiner } = REMAP_IMPORT_PARTS;
		for (const file of source.files) {
			let document;
			try {
				document = JSON.parse(file.text);
			} catch (_) {
				ctx.add({ key: null, kind: ctx.KIND.OTHER, where: file.path });
				continue;
			}
			const profiles = document.profiles
				? document.profiles.filter(
						(profile) => profile.selected !== false || document.profiles.length === 1
					)
				: [{ complex_modifications: { rules: document.rules || [] } }];
			for (const profile of profiles) {
				(profile.simple_modifications || []).forEach((modification, index) =>
					ctx.add({
						key: karabinerKey(modification.from),
						tap: karabinerKey((modification.to || [])[0] || modification.to),
						kind: ctx.KIND.REMAP,
						where: `${file.path}#simple${index + 1}`
					})
				);
				((profile.complex_modifications || {}).rules || []).forEach((rule, ruleIndex) =>
					(rule.manipulators || []).forEach((manipulator, index) =>
						ctx.add({
							...readKarabiner(manipulator, ctx),
							where: `${file.path}#rule${ruleIndex + 1}.${index + 1}`,
							label: rule.description || ''
						})
					)
				);
			}
		}
	}
});
