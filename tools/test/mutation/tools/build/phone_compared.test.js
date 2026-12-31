// tools/test/mutation/tools/build/phone_compared.test.js

/**
 * ==============================================================================
 * MODULE: Keyboards Compared On A Running Android Tests
 * DESCRIPTION:
 * Runs compare-keyboards.cjs ({ergoptia.android}/tools) on a phone whose commands and
 * waits are noted in one order: what both keyboards go through, when they are looked
 * at, and which points of the screen say that keys are there.
 *
 * ROOT CAUSE ENCODED:
 * A keyboard goes away a while after the turn, not at once: looked at too early, the two
 * were as good as each other and the loss was never seen.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';
import { pathToFileURL } from 'node:url';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { OTHER, scriptedPhone } from './lib/scripted-phone.js';

const TOOL = 'compare-keyboards.cjs';
const { default: Compared } = await import(
	pathToFileURL(repoPaths.abs('ergoptia.android', 'tools', TOOL)).href
);
const [WIDTH, HEIGHT] = [40, 100];

/** A picture of the screen as Android gives it: its size, its format, then its points. */
function picture(width, height, color) {
	const raw = Buffer.alloc(16 + width * height * 4);
	raw.writeUInt32LE(width, 0);
	raw.writeUInt32LE(height, 4);
	for (let y = 0; y < height; y++)
		for (let x = 0; x < width; x++) raw.writeUInt32LE(color(x, y), 16 + (y * width + x) * 4);
	return raw;
}
/** The screen the way it is turned, whose points have these colors. */
const screen = ({ side }, color) =>
	side ? picture(HEIGHT, WIDTH, color) : picture(WIDTH, HEIGHT, color);
const keys = (phone) => screen(phone, (x) => x);
const plain = (phone) => screen(phone, () => 0);
const drawn = (visible) =>
	`  Window #1 Window{a1 u0 InputMethod}:\n    isOnScreen=true\n    isVisible=${visible}\n`;

/** The comparison; `log` holds each command and each wait in their order. */
function compared(t, { fault = () => undefined, fresh = false } = {}) {
	const log = [];
	const world = scriptedPhone(t, {
		fault: (line, phone) => {
			log.push(line);
			const own = fault(line, phone);
			if (own !== undefined) return own;
			if (line === 'shell dumpsys window windows') return drawn(phone.shown);
			if (line === 'exec-out screencap') return phone.shown ? keys(phone) : plain(phone);
			if (line.startsWith('shell input tap')) phone.shown = phone.page !== 'Home';
			return undefined;
		}
	});
	world.phone.slept = { push: (ms) => log.push(`wait ${ms}`) };
	const systems = world.run('type-on-systems.cjs', { main: false }).exports;
	if (fresh) fs.rmSync(world.out(), { recursive: true });
	const { console: told, process } = world.run(TOOL, {
		fakes: { './type-on-systems.cjs': systems }
	});
	const read = (name) => fs.readFileSync(world.out('compared', name), 'utf8');
	return { ...world, log, told, process, read };
}

const turn = (rotation) => `shell wm user-rotation lock ${rotation}`;
const HOME = 'shell input keyevent KEYCODE_HOME';
const SIZE = 'exec-out screencap';
const LOOK = ['shell dumpsys window windows', SIZE];
/** A page opened, then its field pressed as a person does. */
const start = (page, app) => [
	'shell getprop ro.build.version.sdk',
	`shell am start -W -n ${app}.probe/probe.${page}`
];
const open = (page, app, side) => [
	...[...start(page, app), turn(side), 'wait 1500', SIZE],
	...[`shell input tap ${side ? '50 11' : '20 28'}`, 'wait 1500', ...LOOK]
];
/** A page turned on its side: the screen is measured before and after, then looked at. */
const TURNED = [SIZE, turn(1), 'wait 4000', SIZE, ...LOOK];
const BELIEFS = ['shell dumpsys input_method', 'shell dumpsys window'];

test('each keyboard does each thing eight times, and is looked at once it had time to go', (t) => {
	const { log, Phone, process } = compared(t);
	assert.equal(process.exitCode, undefined);
	const times = (...steps) => Array(8).fill(steps.flat()).flat();
	const page = (name, side) => open(name, Phone.APP, side);
	const anew = times(turn(0), page('Remade', 0), BELIEFS, TURNED, BELIEFS);
	const end = [...start('Field', Phone.APP), turn(0), 'wait 1500', HOME];
	const chosen = (id) => [`shell ime enable ${id}`, `shell ime set ${id}`, 'wait 1500'];
	const both = [
		...times(HOME, 'wait 1500', page('Field', 1), SIZE, HOME, 'wait 4000', LOOK[0]),
		...times(turn(0), page('Field', 0), TURNED),
		...[...anew, ...end]
	];
	const first = log.indexOf(`shell ime enable ${OTHER}`);
	assert.deepEqual(log.slice(first), [
		...[...chosen(OTHER), ...both, ...chosen(Phone.SERVICE), ...both],
		...[...chosen(`${Phone.APP}.probe/probe.Plain`), ...anew, ...end],
		// Whatever stopped it, the phone is given back.
		...end
	]);
	assert.deepEqual(log.slice(0, 2), ['shell getprop ro.build.version.sdk', 'shell ime list -a -s']);
});

test('the windows log what they decide of a keyboard, and the other one is no part of ours', (t) => {
	const { log, told, Phone } = compared(t, {
		fault: (line, { keyboards }) => {
			if (line.startsWith('shell cmd window')) return 'enabled\n';
			// Ours and one that only listens come first in the list.
			return line.includes('ime list')
				? ['com.other/.Voice', ...[...keyboards].reverse()].join('\n')
				: undefined;
		}
	});
	const groups = 'WM_DEBUG_IME WM_DEBUG_CONFIGURATION WM_DEBUG_STATES';
	assert.ok(log.includes(`shell cmd window logging enable-text ${groups}`));
	assert.equal(told.out[0], 'enabled');
	assert.ok(log.includes(`shell ime set ${OTHER}`));
	assert.ok(log.indexOf(`shell ime set ${OTHER}`) < log.indexOf(`shell ime set ${Phone.SERVICE}`));
});

test('what Android believed is kept with its last requests, and the counts of each', (t) => {
	const requests = Array.from({ length: 700 }, (_, i) => `request ${i}`);
	const { read } = compared(t, {
		fresh: true,
		// The history may be the very first line of the report.
		fault: (line) =>
			line === BELIEFS[0] ? ['mSoftInputShowHideHistory:', ...requests].join('\n') : undefined
	});
	const believed = read('believed.txt').split('\n');
	assert.deepEqual(believed.slice(0, 3), [
		...[`==== ${OTHER}`, '== before the turn', 'mSoftInputShowHideHistory:']
	]);
	assert.deepEqual(believed.slice(601, 604), ['request 598', '== after the turn', believed[2]]);
	const results = read('results.json');
	assert.equal(results, JSON.stringify(JSON.parse(results), null, '\t'));
	const none = compared(t, { fault: (line) => (line === BELIEFS[0] ? 'a\nb\nc' : undefined) });
	assert.deepEqual(none.read('believed.txt').split('\n').slice(0, 3), [
		...[`==== ${OTHER}`, '== before the turn', '== after the turn']
	]);
});

test('keys that no window draws are those of the picture before', (t) => {
	const { read } = compared(t, {
		fault: (line, phone) => (line === SIZE ? keys(phone) : undefined)
	});
	// On the Home screen of the turn made anew, only the window tells that nothing is there.
	const [counts] = Object.values(JSON.parse(read('results.json')));
	assert.ok(Object.values(counts).every(({ good, tried }) => good === tried));
	const blind = () =>
		compared(t, {
			fault: (line, phone) => {
				if (line === SIZE) return keys(phone);
				return line === 'shell dumpsys window windows' ? drawn(false) : undefined;
			}
		});
	assert.throws(blind, { message: `${OTHER} does nothing well: the comparison sees no keyboard` });
});

test('only the foot of the screen between its quarters tells of keys, by nine colors', () => {
	const { keyed } = Compared;
	/** A plain screen but for these points, each of a color of its own. */
	const only = (width, height, keep) =>
		keyed(picture(width, height, (x, y) => (keep(x, y) ? y * width + x + 1 : 0)));
	assert.equal(
		only(40, 100, (x, y) => y === 77 && x >= 10 && x < 18),
		true,
		'eight and the page'
	);
	assert.equal(
		only(40, 100, (x, y) => y === 77 && x >= 10 && x < 17),
		false
	);
	assert.equal(
		only(40, 1000, (x) => x < 10 || x >= 30),
		false,
		'the sides hold no key'
	);
	assert.equal(
		only(40, 100, (x, y) => y === 77 && x >= 22 && x < 30),
		true
	);
	assert.equal(
		only(40, 75, (x, y) => y < 52 || y >= 66),
		false
	);
});

test('a keyboard that was never tried is as bad as one that always failed', () => {
	const { TIMES, worse } = Compared;
	const did = (good, tried) => ({ deed: { good, tried } });
	assert.deepEqual(worse(did(0, 0), did(0, TIMES)), []);
	assert.deepEqual(worse(did(0, 0), did(1, TIMES)), []);
	assert.deepEqual(worse(did(TIMES - 1, TIMES), did(0, 0)), []);
});
