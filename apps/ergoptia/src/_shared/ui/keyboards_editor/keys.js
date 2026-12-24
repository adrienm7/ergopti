// _shared/ui/keyboards_editor/keys.js

/**
 * ==============================================================================
 * MODULE: Keyboards Editor Keys
 * DESCRIPTION:
 * What the editor calls a key of one keyboard and what it does there: a key is
 * its physical code (KeyA), a shortcut its modifiers in the file's order, then
 * its key (ctrl_shift_KeyA), as tap_hold.toml spells them. No DOM: the page
 * draws from here and the tests read it alone.
 *
 * FEATURES & RATIONALE:
 * 1. A key pressed is read by its place (KeyboardEvent.code), never by its
 *    letter: the setting is of a key, whatever the layout types.
 * 2. AltGr picks a level of the layout: held, it makes no shortcut, and Ctrl
 *    and Alt, which some systems press with it, are not read.
 * ==============================================================================
 */

const KeyboardsEditorKeys = (function () {
	'use strict';

	// The order the file spells a shortcut's modifiers in, with the event's own flag.
	const MODIFIERS = Object.freeze([
		Object.freeze({ id: 'ctrl', flag: 'ctrlKey' }),
		Object.freeze({ id: 'alt', flag: 'altKey' }),
		Object.freeze({ id: 'shift', flag: 'shiftKey' }),
		Object.freeze({ id: 'super', flag: 'metaKey' })
	]);
	// What each system calls them, by the shared key names (key_names.json).
	const NAMES = Object.freeze({
		linux: Object.freeze({ ctrl: 'ctrl', alt: 'alt', shift: 'shift', super: 'super' }),
		macos: Object.freeze({ ctrl: 'ctrl', alt: 'option', shift: 'shift', super: 'cmd' })
	});
	const MODIFIER_CODE = /^(?:Shift|Control|Alt|Meta)(?:Left|Right)$/;
	const CODE = /^[A-Z][A-Za-z0-9]*$/;

	// The keys that type a character, which only the layout names.
	const CHARACTER_KEY =
		/^(?:Key[A-Z]|Digit\d|Intl\w+|Bracket\w+|Backquote|Backslash|Minus|Equal|Semicolon|Quote|Comma|Period|Slash)$/;

	const typesCharacter = (code) => CHARACTER_KEY.test(code);

	/** Whether a code is a modifier key, which ends no shortcut. */
	const isModifier = (code) => MODIFIER_CODE.test(code);

	/**
	 * The name the file gives a key held with modifiers.
	 * @param {string} code - The key's physical code.
	 * @param {string[]} held - Modifier ids, in any order.
	 * @returns {string}
	 */
	const nameOf = (code, held) =>
		[...MODIFIERS.map(({ id }) => id).filter((id) => held.includes(id)), code].join('_');

	/** A key's or a shortcut's name, taken apart. */
	function parse(name) {
		const parts = name.split('_');
		return { code: parts[parts.length - 1], held: parts.slice(0, -1) };
	}

	/**
	 * What a key event names, null while it names nothing yet.
	 * A modifier alone names itself when it comes back up with nothing struck under it.
	 * @param {KeyboardEvent} event
	 * @param {string|null} lone - The modifier key down alone, from the event before.
	 * @returns {{name: string|null, lone: string|null}}
	 */
	function read(event, lone) {
		if (!CODE.test(event.code || '')) return { name: null, lone };
		if (event.type === 'keyup')
			return { name: event.code === lone ? event.code : null, lone: null };
		if (event.repeat) return { name: null, lone };
		if (isModifier(event.code)) return { name: null, lone: lone === null ? event.code : lone };
		const held = event.getModifierState('AltGraph')
			? []
			: MODIFIERS.filter(({ flag }) => event[flag]).map(({ id }) => id);
		return { name: nameOf(event.code, held), lone: null };
	}

	/** The setting of a key or a shortcut on a keyboard, null for none. */
	function settingOf(keyboard, name) {
		const { held } = parse(name);
		if (held.length > 0) {
			const chord = keyboard.chords.find((one) => one.name === name);
			return chord ? { name, tap: chord.action, label: chord.label, native: false } : null;
		}
		const key = keyboard.keys.find((one) => one.code === name);
		return key ? { ...key, name } : null;
	}

	/** Every setting of a keyboard, its keys then its shortcuts. */
	const settings = (keyboard) =>
		[...keyboard.keys.map((one) => one.code), ...keyboard.chords.map((one) => one.name)].map(
			(name) => settingOf(keyboard, name)
		);

	return { MODIFIERS, NAMES, isModifier, nameOf, parse, read, settingOf, settings, typesCharacter };
})();
