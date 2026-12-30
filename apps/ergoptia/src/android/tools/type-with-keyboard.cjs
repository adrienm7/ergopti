// apps/ergoptia/src/android/tools/type-with-keyboard.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard With A Real Keyboard
 * DESCRIPTION:
 * On a running Android, types with a hardware keyboard: the letters, the levels, a
 * dead key, a hotstring and a correction, the shortcuts of the application, then
 * the keys with two roles, tapped several times or held after a tap, the layer and
 * what the user puts on it, and the letters that hold a modifier. Red when the field holds something else,
 * when the keys of the screen stay, or when the keyboard crashed.
 *
 * FEATURES & RATIONALE:
 * 1. The events enter Android by its kernel, with their scan codes and their time, so
 *    they cross all that a Bluetooth keyboard crosses. « input keyevent » does not: it
 *    gives no scan code, by which the keyboard knows the place of a key.
 * 2. Since Android 12 the shell plugs a keyboard of its own (uinput): it has a name,
 *    which the keyboard must remember. Before, the emulated phone's own one is used.
 * 3. The places are those of the layout, read from the library the application is built from.
 *
 * USAGE:  node {ergoptia.android}/tools/type-with-keyboard.cjs   (after build-probe.cjs)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const carriedFiles = require('./carried-files.cjs');
const systemLayouts = require('./make-system-layouts.cjs');
const Phone = require('./phone.cjs');
const { SETTLE_MS, ask, look, start } = require('./type-on-systems.cjs');
const { OUT, adb, shell, sleep, until } = Phone;

const FOLDER = path.join(OUT, 'keyboard');
const LAYOUT = 'ergopti';
const REGISTRY = JSON.parse(
	fs.readFileSync(
		repoPaths.abs(...['ergoptia.shared', 'layouts', 'data', 'keycodes', 'physical_keys.json']),
		'utf8'
	)
).keys;
/** Android has the command that plugs a keyboard since its version 12. */
const PLUGGED_SINCE = 31;
const NAME = 'Test keyboard';
/** The numbers of linux/uinput.h and linux/input.h. */
const UINPUT = { eventBit: 100, keyBit: 101, key: 1, sync: 0 };
/** How long a finger stays, how long a hold lasts before its key, and what a hand waits between two keys. */
const PRESS_MS = 80;
const HOLD_MS = 350;
const BETWEEN_MS = 60;
/** After this rest, a letter of the home row held is a modifier: in the middle of a word it stays a letter. */
const REST_MS = 500;
/** What Android takes to see a keyboard just plugged. */
const PLUG_MS = 2000;
/** How many answers in a row must be the same before a text is taken for the last one. */
const STILL = 5;
/**
 * Android is still making a new keyboard ready when its first key comes, which it then repeats for half a second as if
 * it were held: a key that writes nothing takes that place.
 */
const FIRST = 'F12';
/** A slow phone may lose a line: it is typed again, and the table says so. */
const ATTEMPTS = 3;
/** The levels of the layout, with the keys that open them. */
const LEVELS = [[], ['ShiftLeft'], ['AltRight'], ['ShiftLeft', 'AltRight']];
const CARRIES_WORDS = carriedFiles.variant() === 'offline';

const layout = systemLayouts.library().layouts.find(({ id }) => id === LAYOUT);

/** The key and the modifiers that write a sign. */
function placeOf(sign) {
	if (sign === ' ') return { code: 'Space', held: [] };
	for (const [level, held] of LEVELS.entries())
		for (const [code, values] of Object.entries(layout.rows))
			if (values[level] === sign) return { code, held };
	throw new Error(`no key writes « ${sign} » on ${LAYOUT}`);
}

/** One key struck with others held: what goes down and up, with its time. */
const chord = (code, held = [], before = BETWEEN_MS) => [
	...held.map((key) => ({ key, down: true, wait: BETWEEN_MS })),
	{ key: code, down: true, wait: held.length ? before : BETWEEN_MS },
	{ key: code, down: false, wait: PRESS_MS },
	...held.toReversed().map((key) => ({ key, down: false, wait: BETWEEN_MS }))
];
/** A hand that rests. */
const rest = { wait: REST_MS };
const written = (text) =>
	[...text].flatMap((sign) => chord(placeOf(sign).code, placeOf(sign).held));

/** The commands of « uinput » for some strokes: a keyboard plugged, its keys, and the time they take. */
function uinput(strokes) {
	const codes = Object.values(REGISTRY)
		.filter(({ kind, evdev }) => kind === 'key' && Number.isInteger(evdev))
		.map(({ evdev }) => evdev);
	const one = (command, more) => ({ id: 1, command, ...more });
	return [
		one('register', {
			...{ name: NAME, vid: 0x1209, pid: 0x0001, bus: 'bluetooth' },
			configuration: [
				{ type: UINPUT.eventBit, data: [UINPUT.key] },
				{ type: UINPUT.keyBit, data: codes }
			]
		}),
		one('delay', { duration: PLUG_MS }),
		...[...chord(FIRST), { wait: PLUG_MS }, ...strokes].flatMap(({ key, down, wait }) => {
			const pause = one('delay', { duration: wait });
			if (!key) return [pause];
			const code = REGISTRY[key].evdev;
			return [
				pause,
				one('inject', { events: [UINPUT.key, code, down ? 1 : 0, UINPUT.sync, 0, 0] })
			];
		}),
		one('delay', { duration: PLUG_MS })
	];
}

/** Strikes the keys. */
function strike(api, strokes) {
	if (api >= PLUGGED_SINCE) {
		const input = uinput(strokes)
			.map((command) => JSON.stringify(command))
			.join('\n');
		adb(['shell', 'uinput', '-'], { input });
	} else
		for (const { key, down, wait } of strokes) {
			sleep(wait);
			if (key) adb(['emu', 'event', 'send', `1:${REGISTRY[key].evdev}:${down ? 1 : 0}`, '0:0:0']);
		}
}

/** The text of the field, once it is the one wanted or has stopped changing: a slow phone writes late. */
function settled(wanted) {
	let text = null;
	for (let same = 0; same < STILL; ) {
		sleep(Phone.WAIT_MS);
		const now = ask('FIELD', 'text') ?? '';
		if (now === wanted) return now;
		same = now === text ? same + 1 : 0;
		text = now;
	}
	return text;
}

/**
 * The key that Android takes for A. Since its version 15 it gives a keyboard nobody set up the layout of the language of
 * the keyboard in use: ours is French, so an AZERTY one, where the letter is on the place of Q.
 */
const FRENCH_SINCE = 35;
const keyOfA = (api) => (api >= FRENCH_SINCE ? 'KeyQ' : 'KeyA');

/** What is typed, in order, and what the field must hold then; the field is emptied before each. */
const typed = (api) => [
	{ name: 'letters', strokes: written('le chat et la souris'), wanted: 'le chat et la souris' },
	{ name: 'levels', strokes: written('Ab{}(1)'), wanted: 'Ab{}(1)' },
	{
		name: 'dead key',
		strokes: [...chord('Backslash'), ...chord(placeOf('a').code)],
		wanted: 'â'
	},
	{ name: 'hotstring', strokes: written('bjr★'), wanted: 'bonjour ' },
	{ name: 'correction', strokes: written('il etait '), wanted: 'il était ', words: true },
	{
		// Ctrl and the key of A for Android: all is selected, and the next letter takes its place.
		name: 'shortcut',
		strokes: [...written('le chat'), ...chord(keyOfA(api), ['ControlLeft']), ...written('b')],
		wanted: 'b'
	}
];
/** The same once a shortcut follows the letter our layout has on the key, whatever Android has there. */
const followed = () => [
	{
		name: 'shortcut of the layout',
		strokes: [...written('le chat'), ...chord(placeOf('a').code, ['ControlLeft']), ...written('b')],
		wanted: 'b'
	}
];
/** The same once the keys have two roles, as the computers advise them. */
const roles = (api) => [
	{
		name: 'Caps Lock tapped, then held',
		strokes: [
			...[...written('le'), ...chord('CapsLock'), ...written('la')],
			...[...chord(keyOfA(api), ['CapsLock'], HOLD_MS), ...written('b')]
		],
		wanted: 'b'
	},
	{ name: 'Caps Lock is Enter', strokes: [...written('le'), ...chord('CapsLock')], wanted: 'le\n' },
	{
		name: 'one capital',
		strokes: [...chord('ControlRight'), ...written('le')],
		wanted: 'Le'
	},
	{
		// The left Alt holds the layer, where the key of K goes left.
		name: 'layer',
		strokes: [...written('ab'), ...chord('KeyK', ['AltLeft'], HOLD_MS), ...written('c')],
		wanted: 'acb'
	},
	{
		name: 'thumb Backspace',
		strokes: [...written('ab'), ...chord('AltLeft')],
		wanted: 'a'
	}
];

/** What the user may add to these keys: several taps, a hold after a tap, a layer of their own. */
const added = () => [
	{
		// Shift tapped twice cuts, Ctrl tapped pastes. Only copied, the text would stay before the « c ».
		// To the right and not End, which hangs up on the emulated phone of Android 8 and turns its screen off.
		name: 'two taps cut',
		strokes: [
			...[...written('ab'), ...chord(placeOf('a').code, ['ControlLeft'], HOLD_MS), rest],
			...[...chord('ShiftLeft'), ...chord('ShiftLeft'), rest],
			...[...chord('ArrowRight'), ...written('c'), rest, ...chord('ControlLeft')]
		],
		wanted: 'cab'
	},
	{
		// The key Delete does nothing at the end of a text; held after one tap, it is Shift here.
		name: 'held after a tap',
		strokes: [
			...[...written('a'), ...chord('Delete')],
			...chord(placeOf('b').code, ['Delete'], HOLD_MS)
		],
		wanted: 'aB'
	},
	{
		// The place of E selects all here and that of K writes its letter, where they go to the end and to the left.
		name: 'layer of the user',
		strokes: [
			...[...written('ab'), ...chord('KeyE', ['AltLeft'], HOLD_MS)],
			...chord(placeOf('n').code, ['AltLeft'], HOLD_MS)
		],
		wanted: 'n'
	},
	{
		// On the layer, the left index is Shift for the next key: the one that goes left selects.
		name: 'one-shot modifier of the layer',
		strokes: [
			...[...written('ab'), { key: 'AltLeft', down: true, wait: BETWEEN_MS }, rest],
			...[...chord('KeyF'), ...chord('KeyJ')],
			...[{ key: 'AltLeft', down: false, wait: BETWEEN_MS }, ...written('c')]
		],
		wanted: 'c'
	}
];
/** Once the letters of the home row hold a modifier for the other hand. */
const home = (api) => [
	{
		name: 'home row typed',
		strokes: written('le chat et la souris'),
		wanted: 'le chat et la souris'
	},
	{
		name: 'home row Shift',
		strokes: [
			...[...written('le '), rest],
			...chord(placeOf('t').code, ['KeyF'], HOLD_MS),
			...[rest, ...written('a')]
		],
		wanted: 'le Ta'
	},
	{
		name: 'home row Ctrl',
		strokes: [
			...[...written('le chat'), rest],
			...[...chord(keyOfA(api), ['KeyK'], HOLD_MS), rest, ...written('b')]
		],
		wanted: 'b'
	}
];

/** The settings below as a new user has them: the phone keeps those of the last run, even when the keyboard is installed anew. */
const DEFAULTS = [
	...['turn-off:roles', 'turn-off:homeOnce', 'turn-off:home', 'choose:physicalShortcuts:place'],
	...['choose:role_delete_hold2:', 'choose:nav_KeyE:', 'choose:nav_KeyK:']
];

/** The lines in their order, each group after the settings it needs. */
const groups = (api) => [
	{ settings: DEFAULTS, lines: typed(api) },
	{ settings: ['choose:physicalShortcuts:layout'], lines: followed() },
	// Before the roles: Android turns its Caps Lock on and off by itself although the key has another role there,
	// and what it left on is seen once the roles are off.
	{ settings: ['choose:physicalShortcuts:place', 'turn-on:home'], lines: home(api) },
	{ settings: ['turn-off:home', 'turn-on:roles'], lines: roles(api) },
	{
		settings: [
			...['choose:physicalShortcuts:layout', 'choose:role_delete_hold2:shift'],
			...['choose:nav_KeyE:all', 'choose:nav_KeyK:letter', 'turn-on:homeOnce']
		],
		lines: added()
	}
];

/**
 * What a field just emptied takes before its first letter: its page gives it a new connection, and a letter struck at
 * once goes to the former one, « jrr » for « bonjour » once. A keyboard that is plugged comes long after that.
 */
const emptied = (api) => (api >= PLUGGED_SINCE ? 0 : SETTLE_MS);

/** Types one line, again when it is wrong, and says what the field held each time. */
function play(api, { name, strokes, wanted }) {
	const wrong = [];
	let ok = false;
	for (let i = 0; i < ATTEMPTS && !ok; i++) {
		ask('FIELD', 'clear');
		sleep(emptied(api));
		strike(api, strokes);
		const text = settled(wanted);
		ok = text === wanted;
		if (!ok) wrong.push(`« ${text} »`);
	}
	const file = name.replaceAll(/\W+/g, '-');
	fs.writeFileSync(path.join(FOLDER, `${api}-${file}.png`), adb(['exec-out', 'screencap', '-p']));
	return { name, ok, why: wrong.length ? `${wrong.join(', then ')}, not « ${wanted} »` : '' };
}

/** The keys of the screen give their place to the bar, and a keyboard with a name is remembered. */
function around(api) {
	const { keys } = until('The bar alone', look);
	const letters = keys.filter(({ says }) => /^\p{L}$/u.test(says));
	const known = api < PLUGGED_SINCE || ask('KEYBOARD', 'keyboards').includes(NAME);
	return [
		{
			name: 'the bar alone',
			ok: letters.length === 0,
			why: letters.length ? `${letters.length} letters on the screen` : ''
		},
		{
			name: 'the keyboard remembered',
			ok: known,
			why: known ? '' : `not among ${ask('KEYBOARD', 'keyboards')}`
		}
	];
}

function main() {
	fs.rmSync(FOLDER, { recursive: true, force: true });
	fs.mkdirSync(FOLDER, { recursive: true });
	const logged = Phone.listen();
	const api = Number(shell('getprop', 'ro.build.version.sdk'));
	// The keyboard installed anew while it is the chosen one: Android 16 then starts none, and shows none
	const other = Phone.keyboards().find((id) => /latin/i.test(id));
	if (other) shell('ime', 'set', other);
	start(() => Phone.install('test.apk'), FOLDER);
	ask('KEYBOARD', 'write-french');
	// The capital of a sentence is not what is measured here
	ask('KEYBOARD', 'turn-off:caps');
	const results = [];
	for (const { settings, lines } of groups(api)) {
		for (const setting of settings) ask('KEYBOARD', setting);
		const possible = lines.filter(({ words }) => CARRIES_WORDS || !words);
		results.push(...possible.map((line) => play(api, line)));
	}
	results.push(...around(api));
	// The next tool finds letters that are letters
	for (const setting of DEFAULTS) ask('KEYBOARD', setting);
	for (const { name, ok, why } of results)
		console.log(`${ok ? 'ok ' : 'RED'}  ${name}  ${why && ok ? `at last: ${why}` : why}`);
	const log = logged();
	fs.writeFileSync(path.join(FOLDER, 'logcat.txt'), log);
	const crashes = Phone.crashes(log);
	if (crashes.length > 0) console.log(`RED  ${crashes.length} crash(es): ${crashes.join('\n')}`);
	if (crashes.length > 0 || results.some(({ ok }) => !ok)) process.exitCode = 1;
}

if (require.main === module) main();

module.exports = Object.freeze({ emptied, groups, roles, typed, uinput });
