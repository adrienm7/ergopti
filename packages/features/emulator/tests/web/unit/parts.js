// packages/features/emulator/tests/web/unit/parts.js

/**
 * ==============================================================================
 * MODULE: Emulator Test Parts
 * DESCRIPTION:
 * Small stand-ins for the parts a page injects in the emulator, each answering
 * what the test says and recording what it was asked. They speak the adapters'
 * own interfaces, which the integration test holds the emulator to with the
 * real ones; here they put one part at a time in the state under test.
 * ==============================================================================
 */

import { PASS, SHORTCUT, TYPE, TYPE_PASS } from '@ergopti/layouts';
import { createEmulator } from '../../../src/web/index.js';

/**
 * A layout that types the letter of KeyX, nothing for another key, and what
 * `special` says for a code.
 * @param {Record<string, {decision: string, text: string|null}>} [special]
 */
export function typist(special = {}) {
	const asked = [];
	return {
		asked,
		resets: 0,
		press(code, flags, native) {
			asked.push({ code, flags, native });
			if (Object.hasOwn(special, code)) return special[code];
			if (code === 'Space') return { decision: TYPE, text: ' ' };
			const letter = /^Key([A-Z])$/.exec(code);
			if (!letter) return { decision: PASS, text: null };
			return { decision: TYPE, text: flags.shift ? letter[1] : letter[1].toLowerCase() };
		},
		reset() {
			this.resets += 1;
		}
	};
}

/** What a layout answers for a key that types a text. */
export const types = (text) => ({ decision: TYPE, text });
/** … for a pending dead key that lets the key through after its accent. */
export const typesAndPasses = (text) => ({ decision: TYPE_PASS, text });
/** … for a chord the layout spells itself. */
export const chord = (text) => ({ decision: SHORTCUT, text });

/** A recorder of what it is told. */
export function recorder() {
	return {
		events: [],
		ticks: [],
		record(event) {
			this.events.push(event);
		},
		tick(at) {
			this.ticks.push(at);
		}
	};
}

/** An undo that gives back `edit` once, and says when it is cleared or filled. */
export function undo(edit = null) {
	return {
		edit,
		cleared: 0,
		recorded: [],
		asked: [],
		clear() {
			this.cleared += 1;
			this.edit = null;
		},
		record(entry) {
			this.recorded.push(entry);
		},
		backspace(at) {
			this.asked.push(at);
			const given = this.edit;
			this.edit = null;
			return given;
		}
	};
}

/**
 * A matcher that answers for « buffer + typed » as a table lists it.
 * @param {Record<string, object>} table - `teh ` or `abEnter` → the expansion.
 */
export function matcher(table) {
	return {
		asked: [],
		match(buffer, typed) {
			this.asked.push([buffer, typed]);
			return table[buffer + typed] ?? null;
		}
	};
}

/**
 * Typography rules that answer for a character as a table lists it, and say
 * what they are told.
 */
export function typography(table = {}, taken = undo()) {
	const engine = {
		asked: [],
		held: [],
		undoneWith: [],
		erasures: [],
		forgets: 0,
		typed(char, buffer, startKnown) {
			this.asked.push([char, buffer, startKnown]);
			return table[char] ?? null;
		},
		hold(text) {
			this.held.push(text);
		},
		forget() {
			this.forgets += 1;
		},
		erased(char, leftEmpty) {
			this.erasures.push([char, leftEmpty]);
		},
		undone(text) {
			this.undoneWith.push(text);
		}
	};
	return { engine, undo: taken };
}

/** An emulator and a way to press its keys, one every 10 ms from 100. */
export function keyboard(parts) {
	const emulator = createEmulator({ typist: typist(), ...parts });
	let at = 90;
	return {
		emulator,
		press: (code, fields = {}) => emulator.keydown({ code, at: (at += 10), ...fields }),
		/** Presses the keys of some letters and spaces; gives every operation. */
		type(text) {
			return Array.from(text, (char) =>
				this.press(char === ' ' ? 'Space' : `Key${char.toUpperCase()}`)
			).flat();
		}
	};
}

// The engine's names of the keys used here, and the role of its modifiers.
export const names = {
	keyOfCode: (code) => `k:${code}`,
	codeOfKey: (key) => key.slice(2),
	modifierRole: (key) => (key.startsWith('m:') ? key.slice(2) : null)
};

/**
 * A tap-hold engine that answers each call with the next list of events given.
 * @param {{process?: object[][], tick?: object[][]}} [answers]
 */
export function engine({ process = [], tick = [] } = {}) {
	return {
		processed: [],
		ticks: [],
		active: 0,
		process(event) {
			this.processed.push(event);
			return process.shift() ?? [];
		},
		tick(at) {
			this.ticks.push(at);
			return tick.shift() ?? [];
		},
		activity() {
			this.active += 1;
		}
	};
}
