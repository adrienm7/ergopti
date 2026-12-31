// tools/test/mutation/tools/build/lib/phone_typist.js

/**
 * ==============================================================================
 * MODULE: What Strokes Write
 * DESCRIPTION:
 * A field, a layout and the keys with two roles, small enough to hold in a file: it
 * reads keys that go down and up at their time, and says what the field then holds.
 *
 * FEATURES & RATIONALE:
 * 1. It knows only what the lines of type-with-keyboard.cjs try, in the plainest way
 *    the settings read: a key alone is its tap, a key with another one is its hold. It
 *    judges those lines, never the keyboard.
 * 2. A key that stays down, or a role that its settings did not turn on, writes something
 *    else: a line that is mistyped is wrong here as on a phone.
 * ==============================================================================
 */

/** A letter held this long before the next key is a modifier, after a rest as long. */
const HOLDS_MS = 300;
const RESTS_MS = 400;
const MAGIC = [
	['bjr★', 'bonjour '],
	['il etait ', 'il était ']
];
const SHIFTS = ['ShiftLeft', 'ShiftRight'];
const MODIFIERS = [...SHIFTS, 'AltRight', 'ControlLeft', 'ControlRight', 'AltLeft'];
/** The keys that have two roles once the settings say so. */
const ROLES = ['CapsLock', 'ControlLeft', 'ControlRight', 'AltLeft', 'ShiftLeft', 'Delete'];
/** The letters of the home row that hold a modifier. */
const HOME = { KeyF: 'shift', KeyK: 'ctrl' };
/** What a long press makes of a key that is a letter or a lock otherwise. */
const LONG = { ...HOME, CapsLock: 'ctrl' };
/** The setting that gives the second press of Delete a hold. */
const DELETE_HOLDS = 'role_delete_hold2:shift';

/** A text with a cursor and a selection. */
class Field {
	constructor() {
		Object.assign(this, { text: '', from: 0, to: 0, copied: '' });
	}

	write(sign) {
		this.text = this.text.slice(0, this.from) + sign + this.text.slice(this.to);
		this.from = this.to = this.from + sign.length;
		for (const [typed, wanted] of MAGIC)
			if (this.text.slice(0, this.from).endsWith(typed)) {
				this.from -= typed.length;
				this.write(wanted);
			}
	}

	act(name, selects) {
		const { text, from, to } = this;
		if (name === 'all') Object.assign(this, { from: 0, to: text.length });
		if (name === 'cut') {
			this.copied = text.slice(from, to);
			this.write('');
		}
		if (name === 'paste') this.write(this.copied);
		if (name === 'erase') {
			if (from === to) this.from = Math.max(0, from - 1);
			this.write('');
		}
		if (name === 'delete' && from === to) this.text = text.slice(0, from) + text.slice(from + 1);
		if (name === 'left' || name === 'word') {
			this.from = name === 'left' ? Math.max(0, from - 1) : text.lastIndexOf(' ', from - 1) + 1;
			if (!selects) this.to = this.from;
		}
		if (name === 'right') this.from = this.to = Math.min(text.length, to + (from === to ? 1 : 0));
	}
}

/** The keyboard, from the first key of a line to its last. */
class Typist {
	constructor({ rows, dead, settings, android }) {
		Object.assign(this, { rows, dead, settings, android, field: new Field() });
		Object.assign(this, { down: new Map(), now: 0, last: -Infinity, once: false, waits: null });
		this.taps = new Map();
	}

	isOn(name) {
		return this.settings.has(name);
	}

	/** Whether a key stands for something else while it is held. */
	holds(key) {
		if (this.isOn('home') && HOME[key]) return this.down.get(key)?.rested;
		return MODIFIERS.includes(key) || (this.isOn('roles') && ROLES.includes(key));
	}

	/** What one key that is down makes of the next one, if anything. */
	roleOf(key, { at, again }) {
		if (SHIFTS.includes(key)) return 'shift';
		if (key === 'AltRight') return 'altgr';
		if (key.startsWith('Control')) return 'ctrl';
		if (this.now - at < HOLDS_MS) return undefined;
		if (key === 'AltLeft') return this.isOn('roles') ? 'layer' : undefined;
		if (key === 'Delete') return again && this.isOn(DELETE_HOLDS) ? 'shift' : undefined;
		return LONG[key];
	}

	/** What the keys that are down make of the next one. */
	held() {
		const found = new Set();
		for (const [key, state] of this.down) {
			if (this.holds(key)) found.add(this.roleOf(key, state));
			state.used = true;
		}
		return found;
	}

	press(key) {
		const held = this.held();
		const rested = this.now - this.last >= RESTS_MS;
		const again = this.taps.has(key);
		this.down.set(key, { at: this.now, used: false, rested, again });
		this.last = this.now;
		// What holds something waits to know which of its two roles it has.
		if (this.holds(key) && !held.has('layer')) return;
		if (key !== 'Delete') this.taps.clear();
		if (held.has('layer')) this.layer(key);
		else if (held.has('ctrl')) this.shortcut(key);
		else this.strike(key, held);
	}

	release(key) {
		const state = this.down.get(key);
		this.down.delete(key);
		this.last = this.now;
		if (!state || state.used || !this.holdsOf(key, state)) return;
		if (HOME[key]) return this.strike(key, new Set());
		if (this.isOn('roles') && ROLES.includes(key)) this.tap(key);
	}

	/** Whether a key now released was one that waited. */
	holdsOf(key, { rested }) {
		return HOME[key] ? this.isOn('home') && rested : this.holds(key);
	}

	tap(key) {
		const count = (this.taps.get(key) ?? 0) + 1;
		this.taps.set(key, count);
		if (key === 'CapsLock') this.field.write('\n');
		if (key === 'ControlRight') this.once = true;
		if (key === 'ControlLeft') this.field.act('paste');
		if (key === 'AltLeft') this.field.act('erase');
		if (key === 'Delete') this.field.act('delete');
		if (key !== 'ShiftLeft' || count !== 2) return;
		const { text, from, to } = this.field;
		this.field.act('cut');
		// A keyboard that is wrong: what it had to cut stays, still selected.
		if (this.isOn('copies-only')) Object.assign(this.field, { text, from, to });
	}

	/** The layer of the left Alt, with what the user put on it. */
	layer(key) {
		if (key === 'KeyF' && this.isOn('homeOnce')) this.once = true;
		else if (key === 'KeyE' && this.isOn('nav_KeyE:all')) this.field.act('all');
		else if (key === 'KeyK' && this.isOn('nav_KeyK:letter')) this.strike(key, new Set());
		else {
			this.field.act({ KeyK: 'left', KeyJ: 'word' }[key], this.once);
			this.once = false;
		}
	}

	/** A shortcut asks for the letter of the layout, or for the one Android has on the place. */
	shortcut(key) {
		const isLayout = this.isOn('physicalShortcuts:layout');
		if ((isLayout ? this.rows[key]?.[0] : this.android[key]) === 'a') this.field.act('all');
	}

	strike(key, held) {
		if (key === 'ArrowRight') return this.field.act('right');
		if (key === 'Delete') return this.field.act('delete');
		if (key === 'Space') return this.field.write(' ');
		let sign = this.rows[key]?.[(held.has('shift') ? 1 : 0) + (held.has('altgr') ? 2 : 0)];
		if (!sign) return undefined;
		if (sign.dead) return void (this.waits = this.dead[sign.dead]);
		if (this.waits) sign = this.waits[sign] ?? sign;
		this.waits = null;
		if (this.once) sign = sign.toUpperCase();
		this.once = false;
		return this.field.write(sign);
	}
}

/**
 * What a field holds after some strokes.
 * @param {{key?: string, down?: boolean, wait: number}[]} strokes Keys, each after its wait.
 * @param {{rows: object, dead: object, settings: Set<string>, android: object}} keyboard The
 *   layout, what is turned on, and the letter Android has on each place.
 * @returns {string} The text; a key left down is an error.
 */
export function written(strokes, keyboard) {
	const typist = new Typist(keyboard);
	for (const { key, down, wait } of strokes) {
		typist.now += wait;
		if (!key) continue;
		if (down) typist.press(key);
		else typist.release(key);
	}
	if (typist.down.size > 0) throw new Error(`${[...typist.down.keys()]} stay down`);
	return typist.field.text;
}
