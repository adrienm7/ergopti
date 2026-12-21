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

/* global REMAP_IMPORT */
REMAP_IMPORT.registerFormat({
	id: 'karabiner',

	detect(source) {
		return source.files.some((file) => /"(simple_modifications|manipulators)"\s*:/.test(file.text))
			? 0.99
			: 0;
	},

	parse(source, ctx) {
		const KEYS = {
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
		const MODS = {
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
		const key = (event) =>
			event && event.key_code ? KEYS[event.key_code] || event.key_code : null;
		const read = (manipulator, where, label) => {
			const from = manipulator.from || {};
			const to = manipulator.to || [];
			const alone = manipulator.to_if_alone || [];
			const held = manipulator.to_if_held_down || [];
			if (
				(manipulator.conditions || []).some((condition) =>
					/application|device|input_source/.test(condition.type)
				)
			)
				return ctx.add({
					key: key(from),
					kind: ctx.KIND.TAP_HOLD,
					reason: ctx.REASON.APP_SPECIFIC,
					where,
					label
				});
			if (from.simultaneous)
				return ctx.add({
					key: (from.simultaneous || []).map(key).join('+'),
					kind: ctx.KIND.COMBO,
					where,
					label
				});
			if (
				from.pointing_button ||
				[...to, ...alone].some((event) => event.pointing_button || event.mouse_key)
			)
				return ctx.add({
					key: key(from),
					kind: ctx.KIND.TAP_HOLD,
					reason: ctx.REASON.MOUSE,
					where,
					label
				});
			if (
				[...to, ...alone, ...held].some((event) => event.shell_command || event.select_input_source)
			)
				return ctx.add({ key: key(from), kind: ctx.KIND.MACRO, where, label });
			const mandatory = (from.modifiers && from.modifiers.mandatory) || [];
			if (mandatory.length)
				return ctx.add({ key: key(from), kind: ctx.KIND.SHORTCUT, where, label });
			if (to.length > 1 || alone.length > 1)
				return ctx.add({ key: key(from), kind: ctx.KIND.MACRO, where, label });
			const holdEvents = held.length ? held : alone.length ? to : [];
			const tapEvent = alone.length ? alone[0] : to[0];
			let hold = null;
			if (holdEvents.length) {
				const event = holdEvents[0];
				if (event.set_variable) hold = { layer: String(event.set_variable.name) };
				else {
					const modifiers = [
						...(event.modifiers || []),
						...(MODS[event.key_code] ? [event.key_code] : [])
					].map((name) => MODS[name] || name);
					hold = modifiers.length ? { modifiers } : { modifiers: [key(event)] };
				}
			}
			if (tapEvent && (tapEvent.modifiers || []).length)
				return ctx.add({ key: key(from), kind: ctx.KIND.SHORTCUT, where, label });
			ctx.add({
				key: key(from),
				tap: tapEvent ? key(tapEvent) : undefined,
				hold,
				kind: hold ? ctx.KIND.TAP_HOLD : ctx.KIND.REMAP,
				where,
				label
			});
		};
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
						key: key(modification.from),
						tap: key((modification.to || [])[0] || modification.to),
						kind: ctx.KIND.REMAP,
						where: `${file.path}#simple${index + 1}`
					})
				);
				((profile.complex_modifications || {}).rules || []).forEach((rule, ruleIndex) =>
					(rule.manipulators || []).forEach((manipulator, index) =>
						read(
							manipulator,
							`${file.path}#rule${ruleIndex + 1}.${index + 1}`,
							rule.description || ''
						)
					)
				);
			}
		}
	}
});
