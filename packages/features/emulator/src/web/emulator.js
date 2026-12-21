// packages/features/emulator/src/web/emulator.js

/**
 * ==============================================================================
 * MODULE: Ergoptia Web Emulator
 * DESCRIPTION:
 * Composes the web adapters into one live emulation of Ergoptia: physical key
 * events go in, the edits a text field must apply come out. The order is the
 * drivers' own: the tap-hold engine decides taps and holds, a held layer key
 * routes keys to the navigation layer, the layout emulation types the rest,
 * CapsWord capitalises it, the magic key repeats a letter, the hotstring
 * matcher expands, and the recorder measures what was typed.
 *
 * FEATURES & RATIONALE:
 * 1. No rule of its own: every decision is one of an adapter's (layouts,
 *    tap-hold, keyboard-web, hotstrings with @ergopti/hotstrings-web,
 *    metrics). The composer only routes events between them, so the parity
 *    each adapter holds with the drivers holds here too.
 * 2. Injected parts: each feature is optional and passed in, so a page loads
 *    only what it demos and the TypeScript hotstring engine stays the page's
 *    import (it needs a build step).
 * 3. Own text buffer, as the drivers: hotstrings and the repeat key read what
 *    the emulator typed since the last caret move, never the field.
 * 4. Pure: no DOM and no clock; every event carries its time.
 * 5. Output is a list of operations a page applies: insert, delete, pass,
 *    key (a navigation keystroke), shortcut, action, layer, caps_word.
 * ==============================================================================
 */

import { SHORTCUT, TYPE, TYPE_PASS, emulation } from '@ergopti/layouts';
import { capsWordKeyName } from '@ergopti/keyboard-web';

// ============================
// ======= 1/ Constants =======
// ============================

/** The operations the emulator emits. */
export const OPS = Object.freeze({
	INSERT: 'insert', // { text }: insert at the caret
	DELETE: 'delete', // { count }: delete count UTF-16 units before the caret
	PASS: 'pass', // { code }: let the browser handle the physical key
	KEY: 'key', // { key, mods }: a keystroke the page applies (arrows, Home, selection)
	SHORTCUT: 'shortcut', // { mods, char }: a chord the OS would receive
	ACTION: 'action', // { action, labelKey? }: a system action, to show not run
	LAYER: 'layer', // { layer, active }
	CAPS_WORD: 'caps_word' // { active, reason }
});

// Keys whose press moves the caret or the focus: the typed buffer is forgotten,
// as the drivers reset theirs on a caret move.
const BUFFER_RESET_KEYS = new Set([
	'ArrowLeft',
	'ArrowRight',
	'ArrowUp',
	'ArrowDown',
	'Home',
	'End',
	'PageUp',
	'PageDown',
	'Escape'
]);
// The keys the hotstring matcher reads as end keys by their name.
const MATCHER_KEY_NAMES = Object.freeze({ Enter: 'Enter', Tab: 'Tab', Space: ' ' });
// The tap-hold hold-picker roles, as layout modifier flags.
const ROLE_FLAGS = Object.freeze({
	shift: 'shift',
	ctrl: 'ctrl',
	alt: 'alt',
	alt_gr: 'option',
	win: 'win'
});
const CAPS_WORD_ACTION = 'caps_word';

// ============================
// ======= 2/ Emulator ========
// ============================

/**
 * Creates an emulator.
 * @param {object} parts
 * @param {object} parts.typist - @ergopti/layouts createTypist(...) (required).
 * @param {{engine: object, names: object}} [parts.tapHold] - @ergopti/tap-hold engine and key names.
 * @param {object} [parts.nav] - @ergopti/keyboard-web createNavLayer(...), for a hold_layer.
 * @param {object} [parts.capsWord] - @ergopti/keyboard-web createCapsWord(policy).
 * @param {{magicKey: string, delimiterChars: unknown, resolve: Function}} [parts.repeat] -
 *   The magic key and keyboard-web's repeatKey.
 * @param {{matcher: object, undo?: object, expand?: Function}} [parts.hotstrings] -
 *   A @ergopti/hotstrings-web HotstringMatcher, its ExpansionUndo and expandOutput.
 * @param {object} [parts.recorder] - @ergopti/metrics createRecorder(...).
 * @returns {object} keydown, keyup, tick, pointer, toggleCapsWord, reset, buffer.
 */
export function createEmulator(parts) {
	if (!parts || !parts.typist || typeof parts.typist.press !== 'function')
		throw new Error('emulator: a layout typist is required');
	const { typist, tapHold, nav, capsWord, repeat, hotstrings, recorder } = parts;
	if (tapHold && (!tapHold.engine || !tapHold.names))
		throw new Error('emulator: tap-hold needs its engine and key names');
	if (hotstrings && (!hotstrings.matcher || typeof hotstrings.matcher.match !== 'function'))
		throw new Error('emulator: hotstrings need a matcher');
	if (repeat && (typeof repeat.magicKey !== 'string' || typeof repeat.resolve !== 'function'))
		throw new Error('emulator: the repeat key needs the magic key and its rule');

	let buffer = '';
	let lastAt = -Infinity;
	// Modifiers the tap-hold holds put down, by role.
	const held = new Map();
	let layer = null;

	function clock(at) {
		if (typeof at !== 'number' || !Number.isFinite(at))
			throw new TypeError('emulator: a time is required');
		if (at < lastAt) throw new Error('emulator: time went back');
		lastAt = at;
	}

	function record(event) {
		if (recorder) recorder.record(event);
	}

	function forget() {
		buffer = '';
		if (hotstrings && hotstrings.undo) hotstrings.undo.clear();
	}

	// Types one character through the repeat key and the hotstring matcher.
	function typeChar(char, code, at, ops) {
		if (repeat && char === repeat.magicKey) {
			const result = repeat.resolve(buffer + char, repeat.magicKey, {
				delimiterChars: repeat.delimiterChars
			});
			const expansion = hotstrings ? hotstrings.matcher.match(buffer, char) : null;
			if (!expansion && result.fires) {
				buffer += result.replacement;
				ops.push({ op: OPS.INSERT, text: result.replacement });
				record({ kind: 'repeat', at, code, text: result.replacement });
				return;
			}
			if (expansion) return expand(expansion, char, code, at, ops);
		}
		const expansion = hotstrings ? hotstrings.matcher.match(buffer, char) : null;
		if (expansion) return expand(expansion, char, code, at, ops);
		if (hotstrings && hotstrings.undo) hotstrings.undo.clear();
		buffer += char;
		ops.push({ op: OPS.INSERT, text: char });
		record({ kind: 'char', at, code, text: char });
	}

	function expand(expansion, typed, code, at, ops) {
		const output = hotstrings.expand ? hotstrings.expand(expansion.insert).text : expansion.insert;
		const tail = expansion.consumedKey || typed.length !== 1 ? '' : typed;
		const text = output + tail;
		buffer = buffer.slice(0, buffer.length - expansion.deleteCount) + text;
		if (expansion.deleteCount > 0) ops.push({ op: OPS.DELETE, count: expansion.deleteCount });
		ops.push({ op: OPS.INSERT, text });
		if (hotstrings.undo) hotstrings.undo.record({ trigger: expansion.restore, insert: text, at });
		record({ kind: 'hotstring', at, code: null, text, deletes: expansion.deleteCount });
	}

	// The text of one press through CapsWord, then character by character.
	function typeText(text, code, at, ops) {
		let out = text;
		if (capsWord && capsWord.active && text !== '') {
			const result = capsWord.typeText(text, at);
			out = result.text;
			if (result.ended) ops.push({ op: OPS.CAPS_WORD, active: false, reason: result.reason });
		}
		if (out === '') {
			record({ kind: 'char', at, code, text: '' });
			return;
		}
		for (const char of out) typeChar(char, code, at, ops);
	}

	function backspace(code, at, ops) {
		const edit = hotstrings && hotstrings.undo ? hotstrings.undo.backspace(at) : null;
		if (edit) {
			ops.push({ op: OPS.DELETE, count: edit.deleteCount }, { op: OPS.INSERT, text: edit.insert });
			buffer = buffer.slice(0, buffer.length - edit.deleteCount) + edit.insert;
			record({ kind: 'hotstring', at, code: null, text: edit.insert, deletes: edit.deleteCount });
			return;
		}
		buffer = buffer.slice(0, -1);
		ops.push({ op: OPS.PASS, code });
		record({ kind: 'backspace', at, code });
	}

	// A key that types no text: CapsWord's exit keys, the matcher's end keys.
	function keyWithoutText(code, at, ops) {
		const name = capsWordKeyName(code);
		if (capsWord && capsWord.active && name !== null) {
			const ended = capsWord.pressKey(name, at);
			if (ended.ended) ops.push({ op: OPS.CAPS_WORD, active: false, reason: ended.reason });
		}
		if (code === 'Backspace') return backspace(code, at, ops);
		if (hotstrings && Object.hasOwn(MATCHER_KEY_NAMES, code) && code !== 'Space') {
			const expansion = hotstrings.matcher.match(buffer, MATCHER_KEY_NAMES[code]);
			if (expansion) {
				expand(expansion, MATCHER_KEY_NAMES[code], code, at, ops);
				if (!expansion.consumedKey) ops.push({ op: OPS.PASS, code });
				forget();
				return;
			}
		}
		if (BUFFER_RESET_KEYS.has(code) || code === 'Enter' || code === 'Tab') forget();
		ops.push({ op: OPS.PASS, code });
	}

	function modifiers(physical) {
		const flags = { ...physical };
		for (const role of held.keys()) flags[ROLE_FLAGS[role]] = true;
		return flags;
	}

	// One key reaching applications, after the tap-hold decision.
	function logicalDown(code, physical, native, at, ops) {
		if (layer !== null && nav) {
			const action = nav.press(code);
			if (action !== null) return navOps(action, ops);
		}
		const flags = modifiers(physical);
		const { decision, text } = typist.press(code, flags, native);
		if (decision === SHORTCUT) {
			const mods = ['ctrl', 'alt', 'win', 'shift'].filter((name) => flags[name]);
			ops.push({ op: OPS.SHORTCUT, mods, char: text });
			return;
		}
		if (decision === TYPE || decision === TYPE_PASS) {
			typeText(text, code, at, ops);
			if (decision === TYPE_PASS) keyWithoutText(code, at, ops);
			return;
		}
		if (flags.ctrl || flags.alt || flags.win) {
			const mods = ['ctrl', 'alt', 'win', 'shift'].filter((name) => flags[name]);
			ops.push({ op: OPS.SHORTCUT, mods, char: null, code });
			return;
		}
		keyWithoutText(code, at, ops);
	}

	function navOps(action, ops) {
		if (action.emulation === 'text') {
			forget();
			for (const chord of action.chords)
				ops.push({ op: OPS.KEY, key: chord.key, mods: chord.mods || [] });
		} else if (action.emulation === 'announce')
			ops.push({
				op: OPS.ACTION,
				action: action.action || action.canonical,
				labelKey: action.labelKey
			});
	}

	// The tap-hold engine's events, turned into logical presses.
	function tapHoldEvents(events, physical, native, at, ops) {
		const { names } = tapHold;
		for (const event of events) {
			if (event.type === 'down' || event.type === 'repeat') {
				const role = names.modifierRole(event.key);
				if (role !== null) held.set(role, true);
				else logicalDown(names.codeOfKey(event.key), physical, native, at, ops);
			} else if (event.type === 'up') {
				const role = names.modifierRole(event.key);
				if (role !== null) held.delete(role);
			} else if (event.type === 'text') typeText(event.text, null, at, ops);
			else if (event.type === 'layer') {
				layer = event.active ? event.layer : null;
				if (nav) event.active ? nav.enter() : nav.leave();
				ops.push({ op: OPS.LAYER, layer: event.layer, active: event.active });
			} else if (event.type === 'layer_key' && event.edge === 'down' && nav) {
				const action = nav.press(names.codeOfKey(event.key));
				if (action !== null) navOps(action, ops);
			} else if (event.type === 'action') {
				if (event.action === CAPS_WORD_ACTION && capsWord) toggleCapsWord(at, ops);
				else ops.push({ op: OPS.ACTION, action: event.action });
			}
		}
	}

	function toggleCapsWord(at, ops = []) {
		if (!capsWord) throw new Error('emulator: no CapsWord session');
		const active = capsWord.toggle(at);
		ops.push({ op: OPS.CAPS_WORD, active, reason: null });
		return ops;
	}

	return Object.freeze({
		/**
		 * A physical key went down.
		 * @param {{code: string, key?: string, at: number, repeat?: boolean, shift?: boolean,
		 *   caps?: boolean, option?: boolean, ctrl?: boolean, alt?: boolean, win?: boolean}} event
		 * @returns {object[]} The operations to apply.
		 */
		keydown(event) {
			clock(event.at);
			const ops = [];
			const physical = {
				shift: !!event.shift,
				caps: !!event.caps,
				option: !!event.option,
				ctrl: !!event.ctrl,
				alt: !!event.alt,
				win: !!event.win
			};
			const native =
				typeof event.key === 'string' && [...event.key].length === 1 ? event.key : undefined;
			if (tapHold) {
				const key = tapHold.names.keyOfCode(event.code);
				const events = [
					...tapHold.engine.tick(event.at),
					...tapHold.engine.process({ type: event.repeat ? 'repeat' : 'down', key, at: event.at })
				];
				tapHoldEvents(events, physical, native, event.at, ops);
			} else logicalDown(event.code, physical, native, event.at, ops);
			return ops;
		},
		/**
		 * A physical key came up.
		 * @param {{code: string, at: number}} event
		 * @returns {object[]}
		 */
		keyup(event) {
			clock(event.at);
			const ops = [];
			if (tapHold) {
				const key = tapHold.names.keyOfCode(event.code);
				const events = [
					...tapHold.engine.tick(event.at),
					...tapHold.engine.process({ type: 'up', key, at: event.at })
				];
				tapHoldEvents(events, {}, undefined, event.at, ops);
			}
			return ops;
		},
		/**
		 * The page's timer: tap-hold thresholds and the CapsWord idle timeout.
		 * @param {number} at
		 * @returns {object[]}
		 */
		tick(at) {
			clock(at);
			const ops = [];
			if (tapHold) tapHoldEvents(tapHold.engine.tick(at), {}, undefined, at, ops);
			if (capsWord && capsWord.active) {
				const ended = capsWord.tick(at);
				if (ended.ended) ops.push({ op: OPS.CAPS_WORD, active: false, reason: ended.reason });
			}
			if (recorder) recorder.tick(at);
			return ops;
		},
		/**
		 * A click or another pointer event: the caret may move, CapsWord may end.
		 * @param {string|null} kind - keyboard-web pointerKindOfEvent(event).
		 * @param {number} at
		 * @returns {object[]}
		 */
		pointer(kind, at) {
			clock(at);
			const ops = [];
			forget();
			typist.reset();
			if (tapHold) tapHold.engine.activity();
			if (capsWord) {
				const ended = capsWord.pointer(kind);
				if (ended.ended) ops.push({ op: OPS.CAPS_WORD, active: false, reason: ended.reason });
			}
			return ops;
		},
		/** Switches CapsWord (a menu or a tap action). */
		toggleCapsWord: (at) => {
			clock(at);
			return toggleCapsWord(at);
		},
		/** Forgets the typed buffer and any pending dead key (a new field). */
		reset() {
			forget();
			typist.reset();
		},
		/** What the emulator typed since the last caret move. */
		get buffer() {
			return buffer;
		},
		/** The layer held, or null. */
		get layer() {
			return layer;
		}
	});
}

/**
 * The emulator's event of a browser KeyboardEvent.
 * @param {KeyboardEvent} event
 * @returns {object}
 */
export function fromKeyboardEvent(event) {
	const altGraph = event.getModifierState('AltGraph');
	return {
		code: event.code,
		key: event.key,
		at: event.timeStamp,
		repeat: event.repeat,
		shift: event.shiftKey,
		caps: event.getModifierState('CapsLock'),
		option: altGraph,
		ctrl: event.ctrlKey && !altGraph,
		alt: event.altKey && !altGraph,
		win: event.metaKey
	};
}

/**
 * Plans how to type a text with a layout, for the tap-hold one-shot Shift:
 * the key and modifiers of each character, or null when the layout cannot.
 * @param {object} model - The compiled layout.
 * @param {(code: string) => string} keyOf - KeyboardEvent.code -> engine key name.
 * @returns {(text: string) => {key: string, mods: string[]}[] | null}
 */
export function textPlanner(model, keyOf) {
	const levels = [
		[false, false, []],
		[true, false, ['shift']],
		[false, true, ['altgr']],
		[true, true, ['shift', 'altgr']]
	];
	const byChar = new Map();
	for (const [shift, option, mods] of levels) {
		const index = model.levels[emulation.comboKey(shift, false, option)];
		for (const [code, mac] of model.macCodes) {
			const resolved = emulation.resolve(model, index, mac);
			if (resolved.kind === 'text' && !byChar.has(resolved.text))
				byChar.set(resolved.text, { key: keyOf(code), mods });
		}
	}
	return (text) => {
		const plan = [];
		for (const char of text) {
			const step = byChar.get(char);
			if (!step) return null;
			plan.push(step);
		}
		return plan;
	};
}
