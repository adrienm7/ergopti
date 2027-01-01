// tools/test/mutation/tools/build/lib/scripted-phone.js

/**
 * ==============================================================================
 * MODULE: A Scripted Phone
 * DESCRIPTION:
 * An Android with the keyboard, its probe and one field, small enough to hold in a
 * file: it answers adb as a real one does, so the tools that type on a phone run whole.
 *
 * FEATURES & RATIONALE:
 * 1. It has a state: a key pressed writes in the field, the Home key hides the
 *    keyboard, another keyboard takes its place. A tool that presses the wrong place
 *    or forgets a step reads a wrong answer, as on a phone.
 * 2. A test gives it one fault at a time, by answering a command itself.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';

import { fakeProcess, load } from '../../lib/load-source.js';
import { linkOver, sandbox, toolOf } from './phone-tools.js';

export const OTHER = 'com.other.inputmethod.latin/.LatinIME';
const PAGE = /^shell am start .*\/probe\.(\w+)$/;
const ASKED = /^shell am broadcast -a probe\.(\w+) --es what (.+)$/;
const VIEWS = [
	...['À une main ou flottant', 'Flottant', 'Place du clavier', 'Toute la largeur'],
	...['Déplacer le clavier', 'Changer la taille du clavier']
];
const NONE = { left: 0, top: 0, right: 0, bottom: 0 };
/** What the keyboard makes of the end of the text. */
const WRITES = [
	['bjr★', 'bonjour'],
	['etait ', 'était '],
	['manger.', 'mangé.']
];

/** A phone that answers adb. */
class ScriptedPhone {
	constructor(api) {
		Object.assign(this, { api, page: 'Home', shown: false, side: false, buttons: false });
		Object.assign(this, { chosen: OTHER, installed: [], text: '', log: '', asked: [], wants: [] });
		this.slept = [];
		this.keyboards = [OTHER];
	}

	/** The room Android keeps for its bar: below, or beside when it holds buttons on its side. */
	get bar() {
		return this.side && this.buttons ? { ...NONE, right: 50 } : { ...NONE, bottom: 100 };
	}

	/** What the probe says of the keyboard's window. */
	state() {
		const [width, height] = this.side ? [2000, 1000] : [1000, 2000];
		const low = height - this.bar.bottom;
		const usable = [width - this.bar.right, low];
		const signs = [...'abcdefghijklmnopqrstuvwxyz', "'", '.', ' ', '★'];
		const says = (sign) =>
			({ ' ': 'Espace', '★': 'Touche magique ★', b: this.text ? 'b' : 'B majuscule' })[sign] ??
			sign;
		const row = (i) => [i * 20, low - 100, i * 20 + 20, low];
		const button = { class: 'x.navigationbar.KeyButtonView', shown: true };
		const inside = VIEWS.map((name, i) => ({
			...{ says: name, shown: true, place: [i * 100, height - 500, i * 100 + 100, height - 400] }
		}));
		const place = [0, height - 10, 40, height];
		if (!this.buttons) inside.push({ ...button, says: 'Retour', place }, { ...button, place });
		return {
			...{ api: this.api, shown: this.shown, screen: [width, height], usable },
			window: [0, height - 800, width, height],
			insets: { navigationBars: this.bar, captionBar: { ...NONE, visible: false } },
			keys: signs.map((sign, i) => ({ sign, says: says(sign), place: row(i) })),
			tree: { class: 'DecorView', shown: true, inside },
			...{ density: 2, line: 48, told: 'gestures', barFrame: 'shown' }
		};
	}

	/** The screen as « screencap » gives it, of one color: its size, its format and its colors, then its points. */
	raw(color) {
		const [width, height] = this.state().screen;
		const head = Buffer.alloc(16);
		head.writeUInt32LE(width, 0);
		head.writeUInt32LE(height, 4);
		return Buffer.concat([
			head,
			Buffer.alloc(width * height * 4, Buffer.from(`${color}ff`, 'hex'))
		]);
	}

	/** A finger on the screen. */
	press(x, y) {
		if (!this.shown) return;
		const { keys } = this.state();
		const key = keys.find(({ place: [l, t, r, b] }) => x >= l && x < r && y >= t && y < b);
		if (!key) return;
		this.text += key.sign;
		for (const [from, to] of WRITES)
			if (this.text.endsWith(from)) this.text = this.text.slice(0, -from.length) + to;
	}

	/** The answer of the probe, as « am broadcast » prints it. */
	probe(who, what) {
		const said = (data) => `Broadcast completed: result=1, data="${data}"\n`;
		if (who !== 'KEYBOARD') {
			if (what === 'text') return said(this.text);
			if (what === 'clear') this.text = '';
			if (what === 'show') this.shown = this.page !== 'Home' && this.isOurs();
			return said('');
		}
		if (!this.isOurs()) return 'Broadcast completed: result=0\n';
		if (what === 'see-through') return said('refused');
		if (what === 'state') return said(JSON.stringify(this.state()));
		this.wants.push(what);
		return said(what === 'keyboards' ? 'Test keyboard' : '');
	}

	isOurs() {
		return this.chosen !== OTHER;
	}

	/** Changes the state as one command does; its answer. */
	answer(line) {
		const page = PAGE.exec(line)?.[1];
		if (page) return Object.assign(this, { page, shown: false }) && '';
		const asked = ASKED.exec(line);
		if (asked) return this.probe(asked[1], asked[2]);
		const words = line.split(' ');
		const [, tool, verb, ...rest] = words;
		if (tool === 'input' && verb === 'tap') this.press(...rest.map(Number));
		if (line === 'shell input keyevent KEYCODE_HOME') this.shown = false;
		if (/user.rotation/.test(line)) this.side = words.at(-1) === '1';
		if (tool === 'ime' && verb === 'list') return `${this.keyboards.join('\n')}\n`;
		if (tool === 'ime' && verb === 'set' && rest[0] !== this.chosen)
			Object.assign(this, { chosen: rest[0], shown: false });
		if (tool === 'cmd' && verb === 'overlay') this.buttons = line.endsWith('threebutton');
		return this.told(line, words);
	}

	/** What reads the phone and changes nothing. */
	told(line, words) {
		if (line === 'get-state') return 'device\n';
		if (line.endsWith('get global boot_count')) return '1\n';
		if (line.includes('ro.build.version.sdk')) return `${this.api}\n`;
		if (line.endsWith('navigation_mode')) return this.buttons ? '0\n' : '2\n';
		if (words[0] === 'install') this.installed.push(words.at(-1));
		if (words[0] === 'exec-out') return words.includes('-p') ? 'picture' : this.raw('101418');
		if (words[0] === 'logcat') return this.log;
		return line.startsWith('shell date') ? 'since\n' : '';
	}
}

/**
 * The tools of the phone over a scripted one.
 * @param {import('node:test').TestContext} t The test.
 * @param {{api?: number, fault?: Function, env?: object}} [options] `fault` is asked
 *   first, with a command and the phone: an answer of its own, an error `{stderr}`, or nothing.
 * @returns {object} The phone, its sandbox, phone.cjs over it, and `run` for another tool.
 */
export function scriptedPhone(t, { api = 34, fault = () => undefined, env = {} } = {}) {
	const phone = new ScriptedPhone(api);
	const box = sandbox(t);
	fs.mkdirSync(box.at('ergoptia.android', 'out'), { recursive: true });
	const spawnSync = (program, args, { input } = {}) => {
		assert.equal(program, 'adb');
		const line = args.join(' ');
		phone.asked.push(input ? `${line}\n${input}` : line);
		const said = fault(line, phone, input) ?? phone.answer(line);
		return typeof said === 'string' || Buffer.isBuffer(said)
			? { status: 0, stdout: Buffer.from(said), stderr: '' }
			: { status: 1, stdout: '', ...said };
	};
	const { exports: Phone } = load(toolOf('android', 'phone.cjs'), {
		fakes: { fs, ...linkOver(spawnSync, box.paths), '#paths': box.paths },
		globals: { Atomics: { wait: (_, __, ___, ms) => phone.slept.push(ms) } }
	});
	phone.keyboards.push(Phone.SERVICE);
	/** Runs another tool on this phone; `argv` is what it is asked, `fakes` answers for the modules it adds. */
	const run = (name, { main = true, argv = [], fakes = {} } = {}) =>
		load(toolOf('android', name), {
			main,
			process: fakeProcess({ argv: ['node', name, ...argv], env }),
			fakes: {
				...{ fs, '#paths': box.paths, './phone.cjs': Phone },
				'./carried-files.cjs': {
					COMPLETE: 'complete',
					variant: () => env.PHONE_DATA ?? 'light'
				},
				...fakes
			}
		});
	const out = (...parts) => box.at('ergoptia.android', 'out', ...parts);
	return { phone, box, Phone, run, out };
}
