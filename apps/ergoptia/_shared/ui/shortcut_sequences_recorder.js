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
 * 4. The result goes through the page twin's grammar and conflict check, so
 *    the editor refuses exactly what a driver would refuse.
 * ==============================================================================
 */

(function (root, factory) {
	if (!root.ShortcutSequences)
		throw new Error('shortcut sequence recorder: load the shortcut sequence core first');
	root.ShortcutSequenceRecorder = factory(root.ShortcutSequences);
})(window, function (Core) {
	'use strict';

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

	/**
	 * The role a modifier key plays on a platform, or null.
	 * @param {string} key KeyboardEvent.key.
	 * @param {string} platform "windows", "macos" or "linux".
	 * @returns {string|null}
	 */
	function roleOfModifier(key, platform) {
		if (key === 'Shift') return 'shift';
		if (key === 'Alt') return 'alt';
		if (key === 'Control') return platform === 'macos' ? 'secondary' : 'primary';
		if (key === 'Meta' || key === 'OS') return platform === 'macos' ? 'primary' : 'meta';
		return null;
	}

	/** The roles an event holds, in the slot grammar's order. */
	function heldRoles(event, platform) {
		const held = new Set();
		// AltGr selects a level: on Windows it also reports Ctrl and Alt held.
		const altGr =
			typeof event.getModifierState === 'function' && event.getModifierState('AltGraph');
		if (event.shiftKey) held.add('shift');
		if (event.altKey && !altGr) held.add('alt');
		if (event.ctrlKey && !(altGr && platform !== 'macos'))
			held.add(platform === 'macos' ? 'secondary' : 'primary');
		if (event.metaKey) held.add(platform === 'macos' ? 'primary' : 'meta');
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
		const letter = /^Key([A-Z])$/.exec(event.code || '');
		if (letter) return letter[1].toLowerCase();
		const digit = /^Digit([0-9])$/.exec(event.code || '');
		if (digit) return digit[1];
		return null;
	}

	/** A recorder of one trigger. */
	class Recorder {
		/**
		 * @param {{platform: string, doubleWindowMs: number, leader?: string|null}} opts
		 */
		constructor(opts) {
			if (!['windows', 'macos', 'linux'].includes(opts.platform))
				throw new Error('shortcut sequence recorder: unknown platform ' + opts.platform);
			if (!Number.isInteger(opts.doubleWindowMs) || opts.doubleWindowMs < 1)
				throw new Error(
					'shortcut sequence recorder: doubleWindowMs must be a positive whole number'
				);
			this.platform = opts.platform;
			this.doubleWindowMs = opts.doubleWindowMs;
			this.leader = opts.leader || null;
			this.steps = [];
			this.times = [];
			this.cancelled = false;
			this.modifierDown = null;
			this.modifierClean = false;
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
			const role = roleOfModifier(event.key, this.platform);
			if (role) {
				this.modifierClean = this.modifierDown === null;
				this.modifierDown = role;
				return { ignored: true };
			}
			this.modifierClean = false;
			const key = keyOf(event);
			if (key === null) return { ignored: true };
			const roles = heldRoles(event, this.platform);
			return this.push(roles.length ? [...roles, key].join('_') : key, at);
		}

		/**
		 * Reads a keyup: a modifier released with no other key is its lone tap.
		 * @param {KeyboardEvent|object} event
		 * @param {number} at
		 * @returns {{step?: string, ignored?: boolean}}
		 */
		keyUp(event, at) {
			const role = roleOfModifier(event.key, this.platform);
			if (this.cancelled || role === null || role !== this.modifierDown) return { ignored: true };
			const lone = this.modifierClean;
			this.modifierDown = null;
			this.modifierClean = false;
			return lone ? this.push(role, at) : { ignored: true };
		}

		/**
		 * The trigger the steps make.
		 * @returns {{trigger: string, kind: string, steps: string[]}|{refusal: string}}
		 */
		result() {
			if (this.cancelled) return { refusal: 'cancelled' };
			const steps = this.steps;
			if (steps.length === 0) return { refusal: 'empty' };
			const quick = this.times.every(
				(at, index) => index === 0 || at - this.times[index - 1] <= this.doubleWindowMs
			);
			if (steps.length > 1 && quick && steps.every((step) => step === steps[0])) {
				const trigger = Core.id('taps', [steps[0]], steps.length);
				return trigger
					? { trigger, kind: 'taps', count: steps.length, steps: [steps[0]] }
					: { refusal: 'invalid' };
			}
			if (steps.length === 1) return { refusal: 'one_step' };
			const written =
				this.leader && steps[0] === this.leader
					? [Core.DATA.leader_token, ...steps.slice(1)]
					: steps;
			const trigger = Core.id('sequence', written);
			return trigger ? { trigger, kind: 'sequence', steps: written } : { refusal: 'invalid' };
		}
	}

	return { Recorder, roleOfModifier, heldRoles, keyOf };
});
