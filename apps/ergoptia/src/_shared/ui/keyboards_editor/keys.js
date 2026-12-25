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
		windows: Object.freeze({ ctrl: 'ctrl', alt: 'alt', shift: 'shift', super: 'win' }),
		macos: Object.freeze({ ctrl: 'ctrl', alt: 'option', shift: 'shift', super: 'cmd' })
	});
	const MODIFIER_CODE = /^(?:Shift|Control|Alt|Meta)(?:Left|Right)$/;
	const CODE = /^[A-Z][A-Za-z0-9]*$/;
	const CODE_AT_END = /[A-Za-z0-9]+$/;
	// A key that has no code is its HID usage: its page, then its number there.
	const USAGE = /usage_([0-9a-f]{4})_([0-9a-f]{4})$/;
	// As Karabiner-EventViewer has its parts, or in one piece as evtest prints it (c0184).
	const NUMBERS = Object.freeze([
		/^(?:0x)?([0-9a-f]{1,4})[\s:/]+(?:0x)?([0-9a-f]{1,4})$/i,
		/^(?:0x)?([0-9a-f]{1,2})([0-9a-f]{4})$/i
	]);
	// The keyboard page and the consumer page, which holds the media keys.
	const KEY_PAGES = Object.freeze([0x07, 0x0c]);

	// The keys that type a character, which only the layout names.
	const NO_BREAK_SPACE = '\u00A0';
	const CHARACTER_KEY =
		/^(?:Key[A-Z]|Digit\d|Intl\w+|Bracket\w+|Backquote|Backslash|Minus|Equal|Semicolon|Quote|Comma|Period|Slash)$/;

	const typesCharacter = (code) => CHARACTER_KEY.test(code);

	/** What a keycap prints: bare, never absent, where the driver could not read the layout. */
	const capOf = (code, text) => (text === code && typesCharacter(code) ? NO_BREAK_SPACE : text);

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
		const code = (USAGE.exec(name) || CODE_AT_END.exec(name))[0];
		return { code, held: name.slice(0, -code.length).split('_').filter(Boolean) };
	}

	/** The HID number of a key that has no name, as people write it (0C:0184), null for the others. */
	function numberOf(code) {
		const usage = USAGE.exec(code);
		return usage && `${usage[1].slice(-2)}:${usage[2]}`.toUpperCase();
	}

	/**
	 * The file's name of a key from its HID number (0C:0184, c0184), null for a
	 * number that is of no key: only two pages hold the keys of a keyboard.
	 */
	function fromNumber(text) {
		const number = NUMBERS.map((form) => form.exec(text.trim())).find(Boolean);
		const page = number && parseInt(number[1], 16);
		const usage = number && parseInt(number[2], 16);
		if (!KEY_PAGES.includes(page) || !(usage > 0)) return null;
		const hex = (value) => value.toString(16).padStart(4, '0');
		return `usage_${hex(page)}_${hex(usage)}`;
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

	return {
		capOf,
		MODIFIERS,
		NAMES,
		fromNumber,
		isModifier,
		nameOf,
		numberOf,
		parse,
		read,
		settingOf,
		settings,
		typesCharacter
	};
})();
