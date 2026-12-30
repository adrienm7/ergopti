// tools/test/mutation/tools/build/lib/phone_in_time.js

/**
 * ==============================================================================
 * MODULE: A Phone That Needs Its Time
 * DESCRIPTION:
 * The scripted phone (scripted-phone.js) with what a real Android does between two
 * commands: a key pressed too early is lost, a turn asked twice at once is forgotten,
 * a keyboard that has just come still moves. Its clock is the waits of the tool.
 *
 * FEATURES & RATIONALE:
 * 1. Every rule was seen on a real phone and is written beside the wait of the tool that
 *    answers it: a tool that no longer waits is red here, as it would be there.
 * 2. `lost` counts what was asked too early, `needless` what the phone had said was done.
 *    A run that is right leaves both empty.
 * 3. A command Android does not know answers nothing, where the plain phone is kind.
 * ==============================================================================
 */

import { scriptedPhone } from './scripted-phone.js';

/** What a change of the screen takes, and what the last key of a text takes. */
const SETTLES_MS = 1500;
const WRITES_MS = 1000;
/** How much of a keyboard still moving is under the bar, in pixels; its keys slide too. */
const LOWER = 50;
const BAR_BUTTON = 'À une main ou flottant';
const STATE = 'shell am broadcast -a probe.KEYBOARD --es what state';
/** The commands of which one word wrong gives nothing, by what tells them apart. */
const EXACT = {
	'exec-out': 'exec-out screencap -p',
	'ro.build.version.sdk': 'shell getprop ro.build.version.sdk',
	navigation_mode: 'shell settings get secure navigation_mode'
};

/** The answer of the probe, as « am broadcast » prints it. */
export const said = (data) => `Broadcast completed: result=1, data="${data}"`;

/** What the phone did, and when, on the clock of the waits. */
class Times {
	constructor(phone) {
		Object.assign(this, { phone, at: {}, lost: [], needless: [], pressed: [] });
		Object.assign(this, { shown: false, told: false });
	}

	get now() {
		return this.phone.slept.reduce((sum, ms) => sum + ms, 0);
	}

	since(name) {
		return this.now - (this.at[name] ?? -Infinity);
	}

	/** Notes a change of the screen, during which the keyboard moves. */
	change(name) {
		this.at[name] = this.at.screen = this.now;
	}

	/** Whether a command comes too early after another; it is then lost. */
	isEarly(line, after) {
		if (this.since(after) >= SETTLES_MS) return false;
		this.lost.push(line);
		return true;
	}

	/** A finger: a button of the keyboard's bar, or a key. */
	tap(line) {
		const [x, y] = line.split(' ').slice(-2).map(Number);
		const { tree } = this.phone.state();
		const view = tree.inside.find(
			({ says, place: [left, top, right, bottom] }) =>
				says !== 'Retour' && says && x >= left && x < right && y >= top && y < bottom
		);
		if (view && this.phone.shown) {
			if (this.isEarly(line, 'view')) return '';
			this.pressed.push(view.says);
			this.change('view');
			return '';
		}
		if (this.isEarly(line, 'clear')) return '';
		this.at.key = this.now;
		return undefined;
	}

	/** Chooses a keyboard. */
	choose(line, id) {
		const { phone } = this;
		if (id === phone.chosen) {
			if (this.told) this.needless.push(line);
			return undefined;
		}
		if (this.isEarly(line, 'ime')) return '';
		this.change('ime');
		// The field keeps no connection with a keyboard that left: its page is opened again.
		if (phone.isOurs()) phone.page = 'Left';
		return undefined;
	}

	/** What the probe says while the keyboard comes, moves or stands still. */
	state(line) {
		const { phone } = this;
		if (phone.shown !== this.shown) this.change('shown');
		this.shown = phone.shown;
		this.told = phone.shown && phone.isOurs();
		if (!phone.isOurs()) return undefined;
		const state = JSON.parse(/data="([^]*)"/.exec(phone.answer(line))[1]);
		if (this.since('screen') < SETTLES_MS) {
			state.insets.navigationBars.bottom += LOWER;
			for (const { place } of state.keys) place[0] += 1;
		}
		// The bar shows the words instead of its buttons once a word is begun.
		for (const view of state.tree.inside)
			if (view.says === BAR_BUTTON) view.shown = phone.text === '';
		return said(JSON.stringify(state));
	}

	/** The answer of the field, or of the page that asks for the keyboard. */
	field(line) {
		const { phone } = this;
		if (line.endsWith('what clear')) this.at.clear = this.now;
		if (line.endsWith('what show') && this.told) this.needless.push(line);
		if (line.endsWith('what text') && this.since('key') < WRITES_MS)
			return said(phone.text.slice(0, -2));
		return undefined;
	}

	/** What moves the whole screen: a turn, a page, a bar of the system, a finger that slides. */
	turn(line) {
		const { phone } = this;
		if (/user.rotation/.test(line)) {
			const side = line.endsWith(' 1');
			if (side !== phone.side && this.isEarly(line, 'turn')) return '';
			this.change('turn');
		}
		if (line.startsWith('shell am start ')) {
			if (this.isEarly(line, 'overlay')) return '';
			this.change('page');
		}
		if (line.startsWith('shell cmd overlay ')) {
			phone.page = 'Home';
			this.change('overlay');
		}
		if (line === 'shell input keyevent KEYCODE_HOME') phone.page = 'Home';
		if (line.startsWith('shell input swipe ')) this.change('swipe');
		return undefined;
	}

	/** The answer of one command, or nothing when the plain phone answers it well. */
	answer(line) {
		const { phone } = this;
		for (const [part, whole] of Object.entries(EXACT))
			if (line.includes(part) && line !== whole) return '';
		if (line === STATE) return this.state(line);
		if (line.includes(' probe.FIELD ') || line.includes(' probe.REMADE ')) return this.field(line);
		if (line.startsWith('shell input tap ')) return this.tap(line);
		if (line.startsWith('shell ime set ')) return this.choose(line, line.split(' ').at(-1));
		return this.turn(line);
	}
}

/**
 * The tools of the phone over one that needs its time.
 * @param {import('node:test').TestContext} t The test.
 * @param {{api?: number, env?: object, fault?: Function}} [options] As scriptedPhone takes them;
 *   `fault` also gets the times.
 * @returns {object} What scriptedPhone gives, and `times`.
 */
export function phoneInTime(t, { fault = () => undefined, ...options } = {}) {
	let times;
	const world = scriptedPhone(t, {
		...options,
		fault: (line, phone, input) => {
			times ??= new Times(phone);
			return fault(line, phone, times, input) ?? times.answer(line);
		}
	});
	times = new Times(world.phone);
	return { ...world, times };
}
