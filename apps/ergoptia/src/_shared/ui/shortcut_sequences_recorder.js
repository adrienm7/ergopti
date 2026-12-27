// _shared/ui/shortcut_sequences_recorder.js

/**
 * ==============================================================================
 * MODULE: Shortcut Sequence Recorder (pages)
 * DESCRIPTION:
 * Records a double tap or a chord sequence the way the user will press it
 * (ADR 013): Ctrl+C twice quickly is a double tap, Shift tapped alone three
 * times is a triple Shift, Ctrl+K then S is a sequence, and a first step equal to
 * the leader is written with the leader token. The editor page feeds it the
 * keydown and keyup events of its record field and draws its steps as
 * keycaps; nothing here touches the DOM.
 *
 * FEATURES & RATIONALE:
 * 1. A key is read by its layout character when it types a plain letter or
 *    digit, by its physical code otherwise (Option+K on a Mac types ˚), so
 *    the step names the key the user sees on their keyboard.
 * 2. The command modifier is a role: Cmd on macOS and Ctrl elsewhere are
 *    "primary", the Mac's Ctrl is "secondary", the Windows or Super key is
 *    "meta"; AltGr is never Alt.
 * 3. A modifier pressed and released with no other key is its lone-tap step;
 *    an auto-repeat is ignored; Escape cancels the recording.
 * 4. Two modifiers of the release keys pressed together and let go with nothing
 *    else are a release, read by their physical side.
 * 5. The result goes through the page twin's grammar and conflict check, so
 *    the editor refuses exactly what a driver would refuse.
 * ==============================================================================
 */

'use strict';
{
	const Core = window.ShortcutSequences;
	if (!Core) throw new Error('shortcut sequence recorder: load the shortcut sequence core first');

	const ROLE_ORDER = ['primary', 'secondary', 'alt', 'meta', 'shift'];
	// The event code of each key whose step id is not its character.
	const KEY_OF_CODE = {
		Space: 'space',
		Enter: 'enter',
		NumpadEnter: 'enter',
		Period: 'period',
		Comma: 'comma',
		Quote: 'quote',
		CapsLock: 'capslock',
		Backquote: 'sc029'
	};

	// The release key each physical modifier key is.
	const RELEASE_KEY_OF_CODE = {
		ControlLeft: 'left_ctrl',
		ShiftLeft: 'left_shift',
		ShiftRight: 'right_shift'
	};

	// The key a page event's Control and Meta stand for, as role_keys names it.
	const CONTROL_KEYS = ['ctrl'];
	const META_KEYS = ['cmd', 'win', 'super'];

	/**
	 * The roles Control and Meta play where a driver's roles sit on these keys.
	 * @param {Record<string, string>} roleKeys One driver's row of DATA.role_keys.
	 * @returns {{control: string, meta: string}}
	 */
	function rolesOfKeys(roleKeys) {
		const roleOn = (keys) => Object.keys(roleKeys).find((role) => keys.includes(roleKeys[role]));
		return { control: roleOn(CONTROL_KEYS), meta: roleOn(META_KEYS) };
	}

	/**
	 * The role a modifier key plays, or null.
	 * @param {string} key KeyboardEvent.key.
	 * @param {{control: string, meta: string}} roles
	 * @returns {string|null}
	 */
	function roleOfModifier(key, roles) {
		if (key === 'Shift') return 'shift';
		if (key === 'Alt') return 'alt';
		if (key === 'Control') return roles.control;
		if (key === 'Meta' || key === 'OS') return roles.meta;
		return null;
	}

	/** The roles an event holds, in the slot grammar's order. */
	function heldRoles(event, roles) {
		const held = new Set();
		// AltGr selects a level: where Ctrl is the command modifier, it also
		// reports Ctrl and Alt held.
		const altGr =
			typeof event.getModifierState === 'function' && event.getModifierState('AltGraph');
		if (event.shiftKey) held.add('shift');
		if (event.altKey && !altGr) held.add('alt');
		if (event.ctrlKey && !(altGr && roles.control === 'primary')) held.add(roles.control);
		if (event.metaKey) held.add(roles.meta);
		return ROLE_ORDER.filter((role) => held.has(role));
	}

	/**
	 * The step key of a key event: its letter or digit as the layout types it,
	 * else the id its physical code names, else null.
	 * @param {{key: string, code: string}} event
	 * @returns {string|null}
	 */
	function keyOf(event) {
		if (typeof event.key === 'string' && /^[a-z0-9]$/i.test(event.key))
			return event.key.toLowerCase();
		if (KEY_OF_CODE[event.code]) return KEY_OF_CODE[event.code];
		const letter = /^Key([A-Z])$/.exec(event.code);
		if (letter) return letter[1].toLowerCase();
		const digit = /^Digit([0-9])$/.exec(event.code);
		if (digit) return digit[1];
		return null;
	}

	/** A recorder of one trigger. */
	class Recorder {
		/**
		 * @param {{platform: string, doubleWindowMs: number, leader?: string|null}} opts
		 */
		constructor(opts) {
			if (!Object.prototype.hasOwnProperty.call(Core.DATA.role_keys, opts.platform))
				throw new Error('shortcut sequence recorder: unknown platform ' + opts.platform);
			if (!Number.isInteger(opts.doubleWindowMs) || opts.doubleWindowMs < 1)
				throw new Error(
					'shortcut sequence recorder: doubleWindowMs must be a positive whole number'
				);
			this.roles = rolesOfKeys(Core.DATA.role_keys[opts.platform]);
			this.doubleWindowMs = opts.doubleWindowMs;
			this.leader = opts.leader || null;
			this.steps = [];
			this.times = [];
			this.cancelled = false;
			// The last modifier pressed and not yet let go: its role, and whether it
			// went down with no other modifier and no key since.
			this.modifier = null;
			// The modifier keys down now, and those pressed since the last pause.
			this.held = new Set();
			this.together = [];
			this.released = null;
		}

		/** Notes a modifier key going down, for a release of two of them. */
		modifierPressed(code) {
			if (this.held.size === 0) this.together = [];
			this.held.add(code);
			this.together.push(code);
		}

		/** Whether a modifier key going up ends a release of two of them. */
		modifierReleased(code) {
			this.held.delete(code);
			if (this.held.size > 0 || this.steps.length > 0) return false;
			const keys = this.together
				.map((pressed) => RELEASE_KEY_OF_CODE[pressed])
				.sort((a, b) => Core.DATA.release_keys.indexOf(a) - Core.DATA.release_keys.indexOf(b));
			// A modifier that is no release key leaves a hole, which the grammar refuses.
			this.released = Core.id('release', keys);
			return this.released !== null;
		}

		/** Records one step at a time. */
		push(step, at) {
			// The same step again may still be a run of taps, which counts further.
			const limit = this.steps.every((earlier) => earlier === step)
				? Math.max(Core.DATA.max_steps, Core.DATA.max_taps)
				: Core.DATA.max_steps;
			if (this.steps.length >= limit) return { full: true };
			this.steps.push(step);
			this.times.push(at);
			return { step };
		}

		/**
		 * Reads a keydown.
		 * @param {KeyboardEvent|object} event
		 * @param {number} at The event's time in milliseconds.
		 * @returns {{step?: string, cancelled?: boolean, ignored?: boolean, full?: boolean}}
		 */
		keyDown(event, at) {
			if (this.cancelled) return { ignored: true };
			if (event.repeat) return { ignored: true };
			if (event.key === 'Escape') {
				this.cancelled = true;
				return { cancelled: true };
			}
			const role = roleOfModifier(event.key, this.roles);
			if (role) {
				this.modifierPressed(event.code);
				this.modifier = { role, alone: this.modifier === null };
				return { ignored: true };
			}
			if (this.modifier) this.modifier.alone = false;
			this.together.push(event.code);
			const key = keyOf(event);
			if (key === null) return { ignored: true };
			const roles = heldRoles(event, this.roles);
			return this.push([...roles, key].join('_'), at);
		}

		/**
		 * Reads a keyup: a modifier released with no other key is its lone tap.
		 * @param {KeyboardEvent|object} event
		 * @param {number} at
		 * @returns {{step?: string, released?: boolean, ignored?: boolean}}
		 */
		keyUp(event, at) {
			const role = roleOfModifier(event.key, this.roles);
			if (this.cancelled || role === null) return { ignored: true };
			if (this.modifierReleased(event.code)) return { released: true };
			if (role !== this.modifier?.role) return { ignored: true };
			const { alone } = this.modifier;
			this.modifier = null;
			return alone ? this.push(role, at) : { ignored: true };
		}

		/**
		 * The trigger the steps make.
		 * @returns {{trigger: string, kind: string, steps: string[]}|{refusal: string}}
		 */
		result() {
			if (this.cancelled) return { refusal: 'cancelled' };
			const steps = this.steps;
			if (this.released && steps.length === 0)
				return {
					trigger: this.released,
					kind: 'release',
					steps: Core.parse(this.released).steps
				};
			if (steps.length === 0) return { refusal: 'empty' };
			const quick = this.times.every(
				(at, index) => index === 0 || at - this.times[index - 1] <= this.doubleWindowMs
			);
			const [first] = steps;
			if (steps.length > 1 && quick && steps.every((step) => step === first)) {
				const trigger = Core.id('taps', [first], steps.length);
				return trigger
					? { trigger, kind: 'taps', count: steps.length, steps: [first] }
					: { refusal: 'invalid' };
			}
			if (steps.length === 1) return { refusal: 'one_step' };
			const written =
				this.leader && first === this.leader ? [Core.DATA.leader_token, ...steps.slice(1)] : steps;
			const trigger = Core.id('sequence', written);
			return trigger ? { trigger, kind: 'sequence', steps: written } : { refusal: 'invalid' };
		}
	}

	window.ShortcutSequenceRecorder = { Recorder };
}
