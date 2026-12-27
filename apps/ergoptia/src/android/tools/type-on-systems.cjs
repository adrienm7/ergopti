// apps/ergoptia/src/android/tools/type-on-systems.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard Under The System's Bar
 * DESCRIPTION:
 * On a running Android, with gestures then with three buttons, upright then on its
 * side: types a sentence with the keyboard, and measures the bar the system puts
 * in the keyboard's own window. Red when a key lies under that bar, when an empty
 * band hides the application, when the text is wrong or when the keyboard crashed.
 *
 * FEATURES & RATIONALE:
 * 1. The probe (tests/device) answers from inside the keyboard's process, so the
 *    insets and the views are those the keyboard gets, not a guess from outside.
 * 2. The keys are measured again once the sentence is typed and once the keyboard
 *    was closed and opened, then chosen anew: Android makes the window differently each time.
 * 3. The keyboard also floats, as low as it goes: its keys and its controls stay above the bar.
 * 4. A page made anew when the screen turns keeps its keyboard, and the Home screen has none.
 * 5. Another keyboard stays on, or Android would draw no globe.
 *
 * USAGE:  node {ergoptia.android}/tools/type-on-systems.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Phone = require('./phone.cjs');
const { APP, OUT, SERVICE, adb, shell, sleep, tap, until } = Phone;

const SYSTEMS = path.join(OUT, 'systems');
/** The sentence: a hotstring that ★ ends, words that a space ends, and a comma on the last rows. */
const PRESSED = [...'bjr★ etait la '];
const WANTED = 'bonjour était la';
/** A mistake of grammar that only the words of French correct, at the period. */
const MISTAKE = "j'ai manger.";
const CORRECTED = "j'ai mangé.";
/** Whether the build under test carries its words; without them nothing corrects a word. */
const CARRIES_WORDS = process.env.ANDROID_CARRY_WORDS === '1';
/** The time a slow phone takes to unpack and read the words of a language just chosen. */
const WORDS_MS = 15000;
const NAMES = { ' ': ['Espace'], '★': ['Touche magique ★'] };
/** Android has gestures since its version 10. */
const GESTURES_SINCE = 29;
/** Android tells each bar apart since its version 11. */
const BARS_SINCE = 30;
/** Android turns by a command of its own since its version 12, and no longer by the settings. */
const TURNED_BY_COMMAND_SINCE = 31;
const BAR = 'com.android.internal.systemui.navbar';
const MODES = [
	{ name: 'gestures', overlay: `${BAR}.gestural`, setting: '2' },
	{ name: 'buttons', overlay: `${BAR}.threebutton`, setting: '0' }
];
const TURNS = [
	{ name: 'upright', rotation: '0', turned: ([w, h]) => h > w },
	{ name: 'side', rotation: '1', turned: ([w, h]) => w > h }
];
/** The time a change of the bar takes to settle; the animations are off. */
const SETTLE_MS = 1500;
/** A keyboard opened again on its side lost the room of the line one time in three. */
const OPENINGS = 10;
/** The keyboard stayed over the Home screen in some turns only. */
const TURNINGS = 5;

/** Asks the probe or the field; the text they answer. */
function ask(action, what) {
	const said = shell('am', 'broadcast', '-a', `probe.${action}`, '--es', 'what', what);
	const found = /Broadcast completed: result=(-?\d+)(?:, data="([\s\S]*)")?/.exec(said);
	if (!found) throw new Error(`am broadcast said: ${said}`);
	const [, result, data] = found;
	if (result === '0') return null;
	if (result !== '1') throw new Error(`${action} ${what}: ${data}`);
	return data ?? '';
}

/** What the keyboard's window holds, or null while it is not on the screen. */
function look() {
	const text = ask('KEYBOARD', 'state');
	const state = text && JSON.parse(text);
	return state?.shown && state.keys.length > 0 ? state : null;
}

/**
 * What the system keeps for its bars on each side of the keyboard's window, in pixels.
 * @param {object} state An answer of the probe.
 * @returns {{left: number, top: number, right: number, bottom: number}}
 */
function barsOf({ api, barFrame, insets, line, screen, usable, window }) {
	const free = { left: 0, top: 0, right: 0, bottom: 0 };
	if (api < BARS_SINCE) {
		// These systems keep their bar out of what an application may use, below or beside it
		const [right, bottom] = [0, 1].map((i) => Math.max(0, window[i + 2] - usable[i]));
		return screen[0] === usable[0] ? { ...free, bottom } : { ...free, right };
	}
	const { navigationBars, captionBar } = insets;
	// Once their frame is hidden, Android still announces its arrow and its globe but draws the line alone:
	// before its version 15 it counts them in the navigation bar, from then on in a bar of their own
	if (barFrame === 'hidden')
		return { ...navigationBars, bottom: Math.min(navigationBars.bottom, line || Infinity) };
	return Object.fromEntries(
		Object.keys(free).map((side) => [side, Math.max(navigationBars[side], captionBar[side])])
	);
}

/** Every view of a tree that a test keeps. */
function viewsOf(tree, kept) {
	return [
		...(kept(tree) ? [tree] : []),
		...(tree.inside ?? []).flatMap((view) => viewsOf(view, kept))
	];
}

/** The buttons Android draws in the keyboard's window and that are on the screen. */
const buttonsOf = ({ tree }) =>
	viewsOf(tree, ({ class: name, shown }) => shown && /navigationbar\.KeyButtonView$/.test(name));

const overlaps = (a, b) => a[0] < b[2] && b[0] < a[2] && a[1] < b[3] && b[1] < a[3];

/**
 * The keys that the system covers.
 * @param {object} state An answer of the probe.
 * @returns {string[]} Their names, those outside the free part of the window first.
 */
function covered(state) {
	const { window, keys } = state;
	const bars = barsOf(state);
	const free = [window[0] + bars.left, window[1], window[2] - bars.right, window[3] - bars.bottom];
	const buttons = buttonsOf(state);
	return keys
		.filter(
			({ place }) =>
				place[0] < free[0] ||
				place[2] > free[2] ||
				place[3] > free[3] ||
				buttons.some((button) => overlaps(button.place, place))
		)
		.map(({ says }) => says);
}

/**
 * The empty band under the last keys, which hides the application for nothing.
 * @param {object} state An answer of the probe.
 * @returns {number} Its height in pixels; 0 when less than a key would fit in it.
 */
function emptyBelow(state) {
	const [, top, , bottom] = state.keys
		.map(({ place }) => place)
		.reduce((lowest, place) => (place[3] > lowest[3] ? place : lowest));
	const empty = state.window[3] - barsOf(state).bottom - bottom;
	return empty >= bottom - top ? empty : 0;
}

/** The controls under a floating keyboard: Android's bar must not cover them either. */
const CONTROLS = ['Place du clavier', 'Déplacer le clavier', 'Changer la taille du clavier'];

/**
 * The controls of a floating keyboard as more keys to judge.
 * @param {object} state An answer of the probe.
 * @returns {object} The same with its controls among its keys.
 */
function withControls(state) {
	const controls = viewsOf(state.tree, ({ says, shown }) => shown && CONTROLS.includes(says));
	const missing = CONTROLS.filter((name) => !controls.some(({ says }) => says === name));
	if (missing.length > 0) throw new Error(`the keyboard does not float: no ${missing.join(', ')}`);
	return { ...state, keys: [...state.keys, ...controls] };
}

/** What is wrong in the places of the keys. */
function placed(state, when) {
	const under = covered(state);
	const empty = emptyBelow(state);
	return [
		...(under.length > 0 ? [`under the bar of Android${when}: ${under.join(', ')}`] : []),
		...(empty > 0 ? [`an empty band of ${empty} pixels under the keys${when}`] : [])
	];
}

const middle = ([left, top, right, bottom]) => ({
	x: Math.round((left + right) / 2),
	y: Math.round((top + bottom) / 2)
});

/**
 * Whether the keys are no longer where they were; a finger would then press the wrong one.
 * @param {object} before An answer of the probe.
 * @param {object} after A later one.
 * @returns {string} The first key that moved and its two places, or an empty text.
 */
function moved(before, after) {
	const places = new Map(before.keys.map(({ says, place }) => [says.toLowerCase(), place]));
	const key = (after?.keys ?? []).find(({ says, place }) => {
		const was = places.get(says.toLowerCase());
		return was && says.length === 1 && String(was) !== String(place);
	});
	return key ? `« ${key.says} » from ${places.get(key.says.toLowerCase())} to ${key.place}` : '';
}

/** Types the sentence where the keys are now; the text of the field. */
function type(state, pressed = PRESSED) {
	ask('FIELD', 'clear');
	const places = new Map();
	for (const sign of new Set(pressed)) {
		const names = NAMES[sign] ?? [sign, `${sign.toUpperCase()} majuscule`];
		const key = state.keys.find(({ says }) => names.includes(says));
		if (!key) throw new Error(`no key « ${sign} » among ${state.keys.map((k) => k.says)}`);
		places.set(sign, middle(key.place));
	}
	for (const sign of pressed) tap(places.get(sign));
	sleep(Phone.WAIT_MS);
	return ask('FIELD', 'text') ?? '';
}

/**
 * Keeps the picture of the screen and what the probe says of that very moment: the probe
 * is asked on both sides of the picture, again while the keyboard moves or comes.
 * @param {string} name The name of both files.
 * @returns {object} The answer of the probe.
 */
function keep(name) {
	const state = until('A keyboard that stands still', () => {
		const before = look();
		const picture = adb(['exec-out', 'screencap', '-p']);
		fs.writeFileSync(path.join(SYSTEMS, `${name}.png`), picture);
		return before && JSON.stringify(before) === JSON.stringify(look()) ? before : null;
	});
	fs.writeFileSync(path.join(SYSTEMS, `${name}.json`), JSON.stringify(state, null, '\t'));
	return state;
}

const openPage = (page) => shell('am', 'start', '-W', '-n', `${APP}.probe/probe.${page}`);
const openField = () => openPage('Field');

/** Turns the screen. */
function turnTo(api, { rotation }) {
	if (api >= TURNED_BY_COMMAND_SINCE) shell('wm', 'user-rotation', 'lock', rotation);
	else shell('settings', 'put', 'system', 'user_rotation', rotation);
}

/** What the keyboard's window holds, after asking for the keyboard while it is not there. */
function shown() {
	const state = look();
	if (!state) ask('FIELD', 'show');
	return state;
}

/** Closes the keyboard and opens it again. */
function reopen() {
	shell('input', 'keyevent', 'KEYCODE_HOME');
	until('The closed keyboard', () => !look());
	openField();
	until('The keyboard opened again', shown);
	sleep(SETTLE_MS);
}

/**
 * Turns a page that Android makes anew, with its keyboard open, then goes to the Home screen, several times.
 * The keyboard must come back by itself in the first case, and stay away in the second.
 * @param {number} api The version of Android.
 * @returns {object} The row of the table.
 */
function turnRemade(api) {
	const name = `${api}-remade`;
	const problems = [];
	const [upright, side] = TURNS;
	try {
		for (let i = 1; i <= TURNINGS; i++) {
			const when = `at turn ${i} of ${TURNINGS}`;
			turnTo(api, upright);
			openPage('Remade');
			until(`The keyboard of the page made anew, ${when}`, () => {
				const state = look();
				if (!state) ask('REMADE', 'show');
				return state && upright.turned(state.screen);
			});
			sleep(SETTLE_MS);
			turnTo(api, side);
			// Nothing asks for it here: the page had its keyboard, so it has it again
			until(`The keyboard once turned, ${when}`, () => {
				const state = look();
				return state && side.turned(state.screen);
			});
			sleep(SETTLE_MS);
			problems.push(...placed(keep(name), ` ${when}`));
			shell('input', 'keyevent', 'KEYCODE_HOME');
			until(`The Home screen without the keyboard, ${when}`, () => !look());
			sleep(SETTLE_MS);
			if (look()) problems.push(`the keyboard came back over the Home screen, ${when}`);
		}
	} catch (error) {
		problems.push(error.message);
		fs.writeFileSync(path.join(SYSTEMS, `${name}-red.png`), adb(['exec-out', 'screencap', '-p']));
	}
	turnTo(api, upright);
	return { name, problems };
}

/** Types a sentence with a mistake; what is wrong when the keyboard leaves it. */
function correct(api) {
	const name = `${api}-corrected`;
	try {
		ask('KEYBOARD', 'write-french');
		openField();
		until('The keyboard', shown);
		sleep(WORDS_MS);
		const text = type(look(), [...MISTAKE]);
		keep(name);
		const said = text.trim().toLowerCase().replaceAll('’', "'");
		return { name, text, problems: said === CORRECTED ? [] : [`« ${MISTAKE} » gives « ${text} »`] };
	} catch (error) {
		return { name, problems: [error.message] };
	}
}

/** Leaves for another keyboard and comes back, so that Android makes the window anew the way the screen is now. */
function chooseAgain() {
	const other = Phone.keyboards().find((id) => /latin/i.test(id));
	if (!other) throw new Error(`no other keyboard among ${Phone.keyboards()}`);
	shell('ime', 'set', other);
	until('The other keyboard', () => !look());
	// Android forgets the choice of a keyboard while it is still starting the one before
	sleep(SETTLE_MS);
	openField();
	until('The keyboard chosen again', () => {
		const state = shown();
		if (!state) shell('ime', 'set', SERVICE);
		return state;
	});
	sleep(SETTLE_MS);
}

/** Opens the keyboard again and again, and keeps the picture of the first time something is wrong. */
function openOften(name) {
	const wrong = [];
	for (let i = 1; i <= OPENINGS; i++) {
		reopen();
		const problems = placed(
			look() ?? keep(`${name}-again-${i}`),
			` at opening ${i} of ${OPENINGS}`
		);
		if (problems.length > 0 && wrong.length === 0) keep(`${name}-again-${i}`);
		wrong.push(...problems);
	}
	return wrong;
}

/** Presses what a screen reader calls by this name, a key or a view. */
function press(name) {
	const found = until(`« ${name} »`, () => {
		const state = look();
		if (!state) return null;
		const views = viewsOf(state.tree, ({ says, shown }) => shown && says?.startsWith(name));
		return state.keys.find(({ says }) => says === name) ?? views[0];
	});
	tap(middle(found.place));
	sleep(SETTLE_MS);
}

/** Makes the keyboard float, as low as it goes, and says what is wrong there; then puts it back. */
function float(name) {
	// Without a word before the cursor, the bar shows its buttons
	ask('FIELD', 'clear');
	press('À une main ou flottant');
	press('Flottant');
	const [grip] = viewsOf(look().tree, ({ says }) => says === 'Déplacer le clavier');
	if (!grip) throw new Error('the floating keyboard has no bar to move it');
	const { x, y } = middle(grip.place);
	const { screen } = look();
	shell('input', 'swipe', String(x), String(y), String(x), String(screen[1] - 1), '600');
	sleep(SETTLE_MS);
	const under = covered(withControls(keep(`${name}-floating`)));
	press('Place du clavier');
	press('Toute la largeur');
	return under.length > 0 ? [`under the bar of Android while floating: ${under.join(', ')}`] : [];
}

/** The figures of one state that the table shows. */
function figures(state) {
	const px = ({ left, right, bottom }) => `${bottom}${left || right ? ` (${left}/${right})` : ''}`;
	return {
		density: state.density,
		...(state.api < BARS_SINCE
			? { bars: JSON.stringify(barsOf(state)) }
			: {
					navigationBars: px(state.insets.navigationBars),
					captionBar: px(state.insets.captionBar),
					captionVisible: state.insets.captionBar.visible
				}),
		line: state.line,
		told: state.told,
		barFrame: state.barFrame,
		buttons: buttonsOf(state).map(({ says }) => says ?? '?'),
		covered: covered(state).length
	};
}

/** Types and measures in one mode, one way up. */
function measure(api, mode, turn) {
	const name = `${api}-${mode.name}-${turn.name}`;
	const problems = [];
	const row = { name, problems };
	try {
		turnTo(api, turn);
		openField();
		until(`The screen ${turn.name}`, () => {
			const state = shown();
			return state && turn.turned(state.screen);
		});
		sleep(SETTLE_MS);
		const before = look();
		row.text = type(before);
		const jump = moved(before, look());
		if (jump) problems.push(`the keys moved while typing: ${jump}`);
		if (!row.text.toLowerCase().includes(WANTED)) problems.push(`the field holds « ${row.text} »`);
		const state = keep(name);
		row.figures = figures(state);
		problems.push(...placed(state, ''));
		for (const [way, when, act] of [
			['reopened', ' once opened again', reopen],
			['chosen', ' once chosen again', chooseAgain]
		]) {
			act();
			const again = keep(`${name}-${way}`);
			row[way] = figures(again);
			problems.push(...placed(again, when));
		}
		if (turn.name === 'side') problems.push(...openOften(name));
		problems.push(...float(name));
	} catch (error) {
		problems.push(error.message);
		fs.writeFileSync(path.join(SYSTEMS, `${name}-red.png`), adb(['exec-out', 'screencap', '-p']));
	}
	fs.writeFileSync(path.join(SYSTEMS, `${name}-windows.txt`), shell('dumpsys', 'window'));
	return row;
}

/** Puts the bar of Android in one mode. */
function useMode({ name, overlay, setting }) {
	shell('cmd', 'overlay', 'enable-exclusive', '--category', overlay);
	until(
		`The bar with ${name}`,
		() => shell('settings', 'get', 'secure', 'navigation_mode').trim() === setting
	);
	sleep(SETTLE_MS);
}

/**
 * Starts the probe in the keyboard's process, then the keyboard, with another one beside it.
 * @param {() => void} install How the keyboard comes on the phone.
 * @param {string} folder Where to keep what tells why it did not come.
 * @returns {object} The first answer of the probe.
 */
function start(install, folder) {
	const logged = Phone.listen();
	install();
	Phone.install('probe.apk');
	console.log(shell('am', 'instrument', `${APP}.probe/probe.Probe`).trim());
	for (const other of Phone.keyboards().filter((id) => id !== SERVICE))
		shell('ime', 'enable', other);
	Phone.choose();
	// The emulated phone has keys of its own: a recent Android would then show no keyboard
	shell('settings', 'put', 'secure', 'show_ime_with_hard_keyboard', '1');
	shell('settings', 'put', 'system', 'accelerometer_rotation', '0');
	turnTo(Number(shell('getprop', 'ro.build.version.sdk')), TURNS[0]);
	openField();
	try {
		until('The keyboard', shown);
		// Nobody presses a key in the very moment the keyboard appears, and a slow phone would lose it
		sleep(SETTLE_MS);
		return until('The keyboard', shown);
	} catch (error) {
		console.log(`The probe says: ${ask('KEYBOARD', 'state')?.slice(0, 2000)}`);
		Phone.keepWhy(folder, logged);
		throw error;
	}
}

function main() {
	fs.rmSync(SYSTEMS, { recursive: true, force: true });
	fs.mkdirSync(SYSTEMS, { recursive: true });
	const logged = Phone.listen();
	const api = Number(shell('getprop', 'ro.build.version.sdk'));
	start(() => Phone.install('test.apk'), SYSTEMS);
	console.log(`Android ${api}, keyboards: ${shell('ime', 'list', '-s').trim().split(/\s+/)}`);
	const rows = [];
	for (const mode of api < GESTURES_SINCE ? MODES.slice(1) : MODES) {
		if (api >= GESTURES_SINCE) useMode(mode);
		for (const turn of TURNS) {
			const row = measure(api, mode, turn);
			rows.push(row);
			console.log(JSON.stringify(row, null, '\t'));
		}
	}
	rows.push(turnRemade(api));
	if (CARRIES_WORDS) rows.push(correct(api));
	// First of all: a phone that stops answering must not take the measurements with it
	fs.writeFileSync(path.join(SYSTEMS, 'results.json'), JSON.stringify(rows, null, '\t'));
	for (const { name, problems } of rows)
		console.log(`${problems.length === 0 ? 'ok ' : 'RED'}  ${name}  ${problems.join('; ')}`);
	// The next test finds the phone upright
	turnTo(api, TURNS[0]);
	const log = logged();
	fs.writeFileSync(path.join(SYSTEMS, 'logcat.txt'), log);
	const crashes = Phone.crashes(log);
	if (crashes.length > 0) console.log(`RED  ${crashes.length} crash(es): ${crashes.join('\n')}`);
	if (crashes.length > 0 || rows.some(({ problems }) => problems.length > 0)) process.exitCode = 1;
}

if (require.main === module) main();

module.exports = Object.freeze({
	WANTED,
	barsOf,
	buttonsOf,
	covered,
	emptyBelow,
	moved,
	placed,
	start,
	type,
	withControls
});
