// apps/ergoptia/src/android/tools/compare-keyboards.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Beside Android's Own
 * DESCRIPTION:
 * On a running Android, leaves for the Home screen with the keyboard open, and turns
 * a page that Android makes anew, with the keyboard then with the one Android brings.
 * Red when the keyboard fails more often than the other: a fault of its own.
 *
 * FEATURES & RATIONALE:
 * 1. Android sometimes loses a keyboard while the screen turns, or leaves it over the
 *    Home screen. Only another keyboard, seen the same way, tells whose fault that is.
 * 2. Both are seen from outside, since the probe answers only from inside ours: by the
 *    window Android gives to the keyboard in use, and by the colors of the screen, for
 *    Android 15 sometimes holds a window on the screen that it shows to nobody.
 * 3. A deed done on a screen that did not turn is not counted: Android forgets a turn asked from the
 *    Home screen, and the second keyboard once left it eight times upright, where nothing goes wrong.
 * 4. Android 14 sometimes believes a keyboard shown that nobody sees, when the page turns as it comes: no
 *    touch brings it then, even with the bare keyboard. That is one failure to open, counted as such, and the
 *    page is left and opened again, so that one loss does not take the seven tries that follow.
 *
 * USAGE:  node {ergoptia.android}/tools/compare-keyboards.cjs android|ours|bare   (after build-probe.cjs),
 *         then judge
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Phone = require('./phone.cjs');
const Systems = require('./type-on-systems.cjs');
const { APP, OUT, SERVICE, adb, openPage, shell, sleep, tap, turnTo, until } = Phone;
const { MODES, SETTLE_MS, TURNS } = Systems;
const [UPRIGHT, SIDE] = TURNS;

const COMPARED = path.join(OUT, 'compared');
/** How many times each keyboard does each thing. */
const TIMES = 8;
/** The time after which a keyboard still there, or still away, stays so. */
const SETTLED_MS = 4000;
/** The time it gives itself, under the eight minutes of its step: stopped from outside, it would leave its page over the next test. */
const GIVEN_MS = 360000;
const ANEW = 'stays with a page made anew';
/** The least a keyboard may be: what it does badly too is the part of Android. */
const BARE = `${APP}.probe/probe.Plain`;
/** One point of a picture without a format. */
const BYTES = Uint32Array.BYTES_PER_ELEMENT;
/** The part of the height where any keyboard has keys, above the bar of Android. */
const FOOT = { from: 0.7, to: 0.88, step: 7 };
/** A point of the field that no keyboard covers and no bar of Android either, as a share of the height. */
const FIELD = 0.28;
/** What tells whether Android means to bring the keyboard back to a page. */
const BELIEFS =
	/mLastImeShown|mInputShown|mShowRequested|mWindowVisible|mDecorViewVisible|mImeWindowVis|imeInputTarget|imeControlTarget|mServerVisible|mClientVisible|type=ime|mRequestedVisibleTypes|hasImeSurface/;
/** The lines of its last requests worth keeping. */
const HISTORY = 600;
/** The page, the line under its field and their edges. */
const PLAIN = 8;

/**
 * Whether Android draws the window of a keyboard.
 * @param {string} said What « dumpsys window windows » says.
 * @returns {boolean} Whether one such window is on the screen.
 */
function drawn(said) {
	return said
		.split(/^ {2}Window #/m)
		.filter((one) => /^\d+ Window\{\S+ u\d+ InputMethod\}/.test(one))
		.some((one) => /\bisOnScreen=true\b/.test(one) && /\bisVisible=true\b/.test(one));
}
const there = () => drawn(shell('dumpsys', 'window', 'windows'));

/**
 * Whether the foot of the screen holds keys: the page of the test has one plain color there.
 * @param {Buffer} raw What « screencap » gives: the width, the height, then four bytes a point.
 * @returns {boolean} Whether there are more colors than a plain page has.
 */
function keyed(raw) {
	const width = raw.readUInt32LE(0);
	const height = raw.readUInt32LE(4);
	const start = raw.length - width * height * BYTES;
	const colors = new Set();
	for (let y = Math.floor(height * FOOT.from); y < height * FOOT.to; y += FOOT.step)
		for (let x = Math.floor(width / 4); x < (width * 3) / 4; x++)
			colors.add(raw.readUInt32LE(start + (y * width + x) * BYTES));
	return colors.size > PLAIN;
}
/** Whether a person sees the keyboard over the page of the test. */
const seen = () => there() && keyed(adb(['exec-out', 'screencap']));

/** The size of the screen, the way it is turned. */
function size() {
	const raw = adb(['exec-out', 'screencap']);
	return { width: raw.readUInt32LE(0), height: raw.readUInt32LE(4) };
}

/** Whether the screen is this way up. */
function isTurned({ turned }) {
	const { width, height } = size();
	return turned([width, height]);
}

/** Turns the phone with a page on it, for Android forgets a turn asked from the Home screen. */
function turnPage(api, turn) {
	openPage('Field');
	turnTo(api, turn);
	until(`The screen ${turn.name}`, () => isTurned(turn));
	sleep(SETTLE_MS);
}

/**
 * Opens a page and presses its field, which fills it: both keyboards are asked for the same way,
 * and as a person does, whether Android had already brought them back or not.
 */
function open(page) {
	openPage(page);
	sleep(SETTLE_MS);
	const { width, height } = size();
	tap({ x: Math.round(width / 2), y: Math.round(height * FIELD) });
	sleep(SETTLE_MS);
	return seen();
}

/**
 * Opens a page, and once more from the Home screen when no keyboard came, as a person does.
 * @returns {{first: boolean, now: boolean}} Whether the first touch brought the keyboard, and whether it is there now.
 */
function openAtLast(page) {
	if (open(page)) return { first: true, now: true };
	shell('input', 'keyevent', 'KEYCODE_HOME');
	sleep(SETTLE_MS);
	return { first: false, now: open(page) };
}

/** What Android believes of the keyboard, for who looks for the cause of a loss. */
const believed = [];
function note(when) {
	const keyboards = shell('dumpsys', 'input_method').split('\n');
	const lines = [...shell('dumpsys', 'window').split('\n'), ...keyboards];
	believed.push(`== ${when}`, ...lines.filter((line) => BELIEFS.test(line)));
	// The requests Android had last, with the window and the field of each
	const history = keyboards.findIndex((line) =>
		/StartInput ?History|mSoftInputShowHideHistory/.test(line)
	);
	if (history >= 0) believed.push(...keyboards.slice(history, history + HISTORY));
}

/** Asks the windows of Android to log what they decide, where this version can. */
function tellMore(api) {
	if (api < 34) return;
	const groups = ['WM_DEBUG_IME', 'WM_DEBUG_CONFIGURATION', 'WM_DEBUG_STATES'];
	try {
		console.log(shell('cmd', 'window', 'logging', 'enable-text', ...groups).trim());
	} catch (error) {
		console.log(`Android ${api} logs no more: ${error.message}`);
	}
}

const LEAVES = 'leaves the Home screen free, on its side';
const AGAIN = 'opens again, on its side';
/** Whether the first touch brings the keyboard, in a page that stays and in one made anew. */
const OPENS = 'opens upright';
const OPENS_ANEW = 'opens anew';
const TURNS_TOO = 'stays with a page that turns';

/** Whether the page keeps its keyboard once turned on its side, or null when the screen did not turn. */
function keptOnItsSide(api) {
	const before = isTurned(UPRIGHT);
	turnTo(api, SIDE);
	sleep(SETTLED_MS);
	return before && isTurned(SIDE) ? seen() : null;
}

/**
 * What each keyboard does. `first` puts the phone the way the visits need it; one visit answers for each of its deeds: whether the keyboard was where it
 * had to be, or null when the deed could not be tried.
 */
const VISITS = [
	{
		deeds: [AGAIN, LEAVES],
		first: (api) => turnPage(api, SIDE),
		visit() {
			shell('input', 'keyevent', 'KEYCODE_HOME');
			sleep(SETTLE_MS);
			const opened = open('Field');
			if (!isTurned(SIDE)) return [null, null];
			if (!opened) return [false, null];
			shell('input', 'keyevent', 'KEYCODE_HOME');
			sleep(SETTLED_MS);
			return [true, !there()];
		}
	},
	{
		deeds: [OPENS, TURNS_TOO],
		first: (api) => turnPage(api, UPRIGHT),
		visit(api) {
			turnTo(api, UPRIGHT);
			const { first, now } = openAtLast('Field');
			return [first, now ? keptOnItsSide(api) : null];
		}
	},
	{
		deeds: [OPENS_ANEW, ANEW],
		first: (api) => turnPage(api, UPRIGHT),
		visit(api) {
			turnTo(api, UPRIGHT);
			const { first, now } = openAtLast('Remade');
			if (!now) return [first, null];
			note('before the turn');
			const kept = keptOnItsSide(api);
			note('after the turn');
			return [first, kept];
		}
	}
];

/**
 * Counts how often a keyboard does each thing well, among the times it could be tried.
 * @param {{deeds: string[], first?: (api: number) => void, visit: (api: number) => (boolean|null)[]}[]} visits What it does.
 * @param {number} api The version of Android.
 * @param {() => boolean} late Whether the time given to the tool is over: the rest is then left out.
 * @returns {{counts: Object<string, {good: number, tried: number}>, whole: boolean}}
 */
function count(visits, api, late) {
	const counts = {};
	for (const { deeds, first, visit } of visits) {
		for (const deed of deeds) counts[deed] = { good: 0, tried: 0 };
		for (let i = 0; i < TIMES; i++) {
			if (late()) return { counts, whole: false };
			if (i === 0) first?.(api);
			visit(api).forEach((good, at) => {
				if (good === null) return;
				counts[deeds[at]].tried++;
				if (good) counts[deeds[at]].good++;
			});
		}
	}
	return { counts, whole: true };
}

/** Leaves the phone upright on its Home screen: what stays over it is in the way of the next test. */
function putBack(api) {
	// Android forgets a turn asked from the Home screen, and the next test found the phone on its side
	openPage('Field');
	turnTo(api, UPRIGHT);
	sleep(SETTLE_MS);
	shell('input', 'keyevent', 'KEYCODE_HOME');
}

/**
 * What a keyboard does less well than the other. One failure more may be chance; two are not taken for it.
 * @param {object} ours The counts of the keyboard.
 * @param {object} other The counts of Android's own.
 * @returns {string[]} The things done less well.
 */
function worse(ours, other) {
	return Object.keys(ours).filter((deed) => {
		const missed = ({ good, tried }) => (tried === 0 ? 1 : (tried - good) / tried);
		return (missed(ours[deed]) - missed(other[deed])) * TIMES > 1;
	});
}

/**
 * What a keyboard never had the occasion to do: two keyboards that both tried nothing are not alike.
 * @param {Object<string, {tried: number}>} counts The counts of the keyboard.
 * @returns {string[]} The deeds never tried.
 */
const untried = (counts) => Object.keys(counts).filter((deed) => counts[deed].tried === 0);

/** The keyboards tried, each by a run of its own: together they took nearly all the time one step has. */
const WHO = {
	android() {
		const found = Phone.keyboards().find((id) => id !== SERVICE && /latin/i.test(id));
		if (!found) throw new Error(`Android brings no other keyboard among ${Phone.keyboards()}`);
		return found;
	},
	ours: () => SERVICE,
	bare: () => BARE
};
const JUDGE = 'judge';
const resultOf = (who) => path.join(COMPARED, `${who}.json`);

/** Tries one keyboard, and keeps what it counted. */
function tryOne(who) {
	fs.mkdirSync(COMPARED, { recursive: true });
	// The count of an earlier run must not be judged in the place of this one
	fs.rmSync(resultOf(who), { force: true });
	const api = Phone.api();
	const keyboard = WHO[who]();
	const [gestures] = MODES;
	Systems.useMode(gestures);
	const end = Date.now() + GIVEN_MS;
	tellMore(api);
	try {
		shell('ime', 'enable', keyboard);
		shell('ime', 'set', keyboard);
		sleep(SETTLE_MS);
		const visits = VISITS.filter(({ deeds }) => keyboard !== BARE || deeds.includes(ANEW));
		const { counts, whole } = count(visits, api, () => Date.now() > end);
		fs.writeFileSync(resultOf(who), JSON.stringify({ keyboard, counts, whole }, null, '\t'));
		for (const [deed, { good, tried }] of Object.entries(counts))
			console.log(`Android ${api}  ${keyboard}  ${deed}: ${good} of ${tried}`);
		if (!whole)
			throw new Error(`${GIVEN_MS / 60000} minutes were not enough: ${keyboard} not wholly tried`);
	} finally {
		// Whatever stopped it, the phone is given back and what was seen is kept
		fs.writeFileSync(path.join(COMPARED, `${who}-believed.txt`), believed.join('\n'));
		putBack(api);
	}
}

/**
 * Compares the keyboards once each was tried; one that was not, or not wholly, leaves nothing to compare.
 * @param {Object<string, {keyboard: string, counts: object, whole: boolean}|null>} results What each run kept.
 * @returns {string[]} The deeds our keyboard does less well than Android's own.
 */
function judge(results) {
	for (const who of Object.keys(WHO))
		if (!results[who]?.whole) throw new Error(`The keyboard « ${who} » was not wholly tried`);
	const { android, ours } = results;
	if (Object.values(android.counts).every(({ good }) => good === 0))
		throw new Error(`${android.keyboard} does nothing well: the comparison sees no keyboard`);
	for (const { keyboard, counts } of [android, ours]) {
		const never = untried(counts);
		if (never.length > 0) throw new Error(`${keyboard} never tried: ${never.join(', ')}`);
	}
	return worse(ours.counts, android.counts);
}

function main() {
	const [, , what] = process.argv;
	if (Object.hasOwn(WHO, what)) return tryOne(what);
	if (what !== JUDGE) throw new Error(`Say which: ${[...Object.keys(WHO), JUDGE].join(', ')}`);
	const kept = Object.keys(WHO).filter((who) => fs.existsSync(resultOf(who)));
	const faults = judge(
		Object.fromEntries(kept.map((who) => [who, JSON.parse(fs.readFileSync(resultOf(who), 'utf8'))]))
	);
	for (const deed of faults) console.log(`RED  less often than the keyboard of Android: ${deed}`);
	if (faults.length > 0) process.exitCode = 1;
}

if (require.main === module) main();

module.exports = Object.freeze({
	...{ GIVEN_MS, JUDGE, TIMES, VISITS, WHO },
	...{ count, drawn, judge, keyed, untried, worse }
});
