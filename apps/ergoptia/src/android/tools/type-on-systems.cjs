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
 * 6. The wallpaper shows nowhere through the keyboard, nor is it given: its picture is chosen by hand.
 *
 * USAGE:  node {ergoptia.android}/tools/type-on-systems.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const carriedFiles = require('./carried-files.cjs');
const Phone = require('./phone.cjs');
const Places = require('./key-places.cjs');
const { APP, OUT, SERVICE, adb, openPage, shell, sleep, tap, told, turnTo, until } = Phone;
const { BARS_SINCE, barsOf, buttonsOf, covered, middle, moved, placed, viewsOf, withControls } =
	Places;

const SYSTEMS = path.join(OUT, 'systems');
/** The sentence: a hotstring that ★ ends, words that a space ends, and a comma on the last rows. */
const PRESSED = [...'bjr★ etait la '];
const WANTED = 'bonjour était la';
/** A mistake of grammar that only the words of French correct, at the period. */
const MISTAKE = "j'ai manger.";
const CORRECTED = "j'ai mangé.";
/** Whether the build under test carries its words; without them nothing corrects a word. */
const CARRIES_WORDS = carriedFiles.variant() === carriedFiles.COMPLETE;
/** The time a slow phone takes to unpack and read the words of a language just chosen. */
const WORDS_MS = 15000;
const NAMES = { ' ': ['Espace'], '★': ['Touche magique ★'] };
const GESTURES_SINCE = 29; // Android 10
const WALLPAPER_REFUSED_SINCE = 34; // system-api: Android 14, without the access to all files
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

/** What only looks at the keyboard or the field; all the rest acts on them, and is never asked twice. */
const LOOKS = ['state', 'text'];

/** Asks the probe or the field; the text they answer. */
function ask(action, what) {
	const send = LOOKS.includes(what) ? told : shell;
	const said = send('am', 'broadcast', '-a', `probe.${action}`, '--es', 'what', what);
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

/** Types the sentence where the keys are now; the text of the field. */
function type(state, pressed = PRESSED) {
	ask('FIELD', 'clear');
	// Emptied by its page, the field takes a new connection: a letter pressed at once would go to the former one
	sleep(SETTLE_MS);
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

/** Keeps the screen as it is when a check fails, and what Android then believes of the keyboard. */
function keepRed(name) {
	fs.writeFileSync(path.join(SYSTEMS, `${name}-red.png`), adb(['exec-out', 'screencap', '-p']));
	fs.writeFileSync(path.join(SYSTEMS, `${name}-red-input.txt`), told('dumpsys', 'input_method'));
}

const openField = () => openPage('Field');

/** What the keyboard's window holds, after asking for the keyboard while it is not there. */
function shown(page = 'FIELD') {
	const state = look();
	if (!state) ask(page, 'show');
	return state;
}

/** Closes the keyboard and opens it again, at once or after a pause. */
function reopen(pause = 0) {
	shell('input', 'keyevent', 'KEYCODE_HOME');
	until('The closed keyboard', () => !look());
	sleep(pause);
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
	let askedAgain = 0;
	try {
		for (let i = 1; i <= TURNINGS; i++) {
			const when = `at turn ${i} of ${TURNINGS}`;
			openPage('Remade');
			turnTo(api, upright);
			until(`The keyboard of the page made anew, ${when}`, () => {
				const state = shown('REMADE');
				return state && upright.turned(state.screen);
			});
			sleep(SETTLE_MS);
			// Android 16 once took back at once the keyboard asked for while the page was being made: it was gone before
			// the turn, which proves nothing then
			if (!look()) {
				askedAgain++;
				until(`The keyboard of the page made anew, once settled, ${when}`, () => shown('REMADE'));
				sleep(SETTLE_MS);
				if (!look()) throw new Error(`the page made anew does not keep its keyboard, ${when}`);
			}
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
		keepRed(name);
	}
	turnTo(api, upright);
	return { name, problems, ...(askedAgain && { askedAgain }) };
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
		Phone.keepStacks(SYSTEMS);
		return { name, problems: [error.message] };
	}
}

/**
 * Leaves for another keyboard and comes back, so that Android makes the window anew the way the screen is now.
 * @returns {boolean} Whether Android took the keyboard back once, so that it was asked for again.
 */
function chooseAgain() {
	const other = Phone.keyboards().find((id) => /latin/i.test(id));
	if (!other) throw new Error(`no other keyboard among ${Phone.keyboards()}`);
	shell('ime', 'set', other);
	until('The other keyboard', () => !look());
	// Android forgets the choice of a keyboard while it is still starting the one before
	sleep(SETTLE_MS);
	openField();
	const chosen = 'The keyboard chosen again';
	until(chosen, () => {
		const state = shown();
		if (!state) shell('ime', 'set', SERVICE);
		return state;
	});
	sleep(SETTLE_MS);
	// Android 14 once brought the keyboard and took it back at once: the request to show it had crossed the change
	if (look()) return false;
	until(`${chosen}, once settled`, shown);
	sleep(SETTLE_MS);
	return true;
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
	// Android 15 sometimes shows nothing of a keyboard opened while its home screen still turns
	reopen(SETTLE_MS);
	ask('FIELD', 'clear'); // Without a word before the cursor, the bar shows its buttons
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
		// The page first: from the Home screen Android forgets a turn
		openField();
		turnTo(api, turn);
		until(`The screen ${turn.name}`, () => {
			const state = shown();
			return state && turn.turned(state.screen);
		});
		sleep(SETTLE_MS);
		// Android 15 may give up its own show while the bar changes and the screen turns: it is asked again
		const before = until('The keyboard once turned', shown);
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
			const askedAgain = act();
			const again = keep(`${name}-${way}`);
			row[way] = { ...figures(again), ...(askedAgain && { askedAgain }) };
			problems.push(...placed(again, when));
		}
		if (turn.name === 'side') problems.push(...openOften(name));
		problems.push(...float(name));
	} catch (error) {
		problems.push(error.message);
		keepRed(name);
	}
	fs.writeFileSync(path.join(SYSTEMS, `${name}-windows.txt`), told('dumpsys', 'window'));
	return row;
}

/** The color of the wallpaper Field.java puts, which nothing else on the screen has. */
const PAPER = 'ff00ff';

/** The color of one point of the screen. */
function colorAt(x, y) {
	const raw = adb(['exec-out', 'screencap']);
	const [wide, high] = [raw.readUInt32LE(0), raw.readUInt32LE(4)];
	// The points come last, four bytes each, after a header that grew with Android 9.
	const at = raw.length - (wide * high - (y * wide + x)) * 4;
	return raw.subarray(at, at + 3).toString('hex');
}

/**
 * No keyboard reads the wallpaper, nor shows it through its window: behind the keys stands the page. The picture of the
 * wallpaper is therefore chosen by hand (Wallpaper.java), until this says otherwise.
 */
function seeThrough(api) {
	const problems = [];
	const row = { name: `${api}-wallpaper`, problems };
	try {
		openField();
		ask('FIELD', 'wallpaper');
		sleep(SETTLE_MS);
		const { screen } = until('The keyboard', shown);
		row.read = ask('KEYBOARD', 'see-through');
		sleep(SETTLE_MS);
		row.behind = colorAt(Math.round(screen[0] / 2), Math.round(screen[1] * 0.8));
		if (row.behind === PAPER) problems.push(`behind the keys: ${row.behind}`);
		if (api >= WALLPAPER_REFUSED_SINCE && row.read !== 'refused')
			problems.push(`given: ${row.read}`);
		// The keyboard that lost its views is not the one of the next check.
		shell('am', 'force-stop', APP);
	} catch (error) {
		problems.push(error.message);
		keepRed(row.name);
	}
	return row;
}

/** Puts the bar of Android in one mode. */
function useMode({ name, overlay, setting }) {
	shell('cmd', 'overlay', 'enable-exclusive', '--category', overlay);
	until(
		`The bar with ${name}`,
		() => told('settings', 'get', 'secure', 'navigation_mode').trim() === setting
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
	turnTo(Phone.api(), TURNS[0]);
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
	const api = Phone.api();
	start(() => Phone.install('test.apk'), SYSTEMS);
	console.log(`Android ${api}, keyboards: ${told('ime', 'list', '-s').trim().split(/\s+/)}`);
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
	rows.push(seeThrough(api));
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
	...{ MODES, SETTLE_MS, TURNS, WANTED },
	...{ ask, look, start, type, useMode }
});
