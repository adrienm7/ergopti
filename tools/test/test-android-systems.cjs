// tools/test/test-android-systems.cjs

/**
 * ==============================================================================
 * MODULE: Android Systems Gate
 * DESCRIPTION:
 * Holds, without a phone, what judges the keyboard on a real Android: which keys
 * lie under the bar of the system, whose crash counts, when Android's own
 * keyboard does better, which systems are tried,
 * and where the App Bundle of a release goes.
 *
 * ROOT CAUSES:
 * 1. The keyboard only made room for the navigation bar. A recent Android draws its
 *    arrow and its globe in the keyboard's own window and announces them as a
 *    caption bar, so the last row lay under them and no test could see it.
 * 2. The emulator ran on Android 14 alone.
 * 3. The phones install no package. A script of theirs came to load one through the
 *    build of the app, and stopped on every system before it did anything.
 * 4. The link to a phone broke for less than a second as its log was read, and the run
 *    said nothing of it: it looked like a fault of the keyboard (2026-12-30).
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const YAML = require('yaml');
const repoPaths = require('../lib/repo-paths.cjs');

const TOOLS = repoPaths.abs('ergoptia.android', 'tools');
const { covered, emptyBelow, moved, withControls } = require(path.join(TOOLS, 'key-places.cjs'));
const { APP, crashes } = require(path.join(TOOLS, 'phone.cjs'));
const Compared = require(path.join(TOOLS, 'compare-keyboards.cjs'));
const { frameTimes, memoryOf, processorOf, spread } = require(
	path.join(TOOLS, 'measure-frames.cjs')
);
const { stepsOf, table } = require(path.join(TOOLS, 'measure-opening.cjs'));
const { localTransport } = require(path.join(TOOLS, 'restore-backup.cjs'));
const { numbers } = require(path.join(TOOLS, 'build-bundle.cjs'));
const { emptied, groups, roles, typed, uinput } = require(
	path.join(TOOLS, 'type-with-keyboard.cjs')
);
const { keyCharacterMap, library } = require(path.join(TOOLS, 'make-system-layouts.cjs'));

const { checkPlaced } = require('./lib/android-fake-files.cjs');
const { checkLink, checkStart } = require('./lib/android-fake-link.cjs');
const FAKE_PHONE = path.join(__dirname, 'lib', 'android-fake-phone.cjs');
const none = { left: 0, top: 0, right: 0, bottom: 0 };

/** An answer of the probe: a window 1000 wide that ends at 2000, with one key on its last row. */
function answer({ api = 35, key, navigation = none, caption = none, button, ...rest }) {
	return {
		api,
		screen: [1000, 2000],
		usable: [1000, 2000],
		window: [0, 1000, 1000, 2000],
		insets: { navigationBars: navigation, captionBar: caption },
		keys: [
			{ says: 'e', place: [400, 1200, 500, 1300] },
			{ says: 'Espace', place: key }
		],
		tree: {
			class: 'DecorView',
			shown: true,
			inside: button
				? [
						{
							class: 'android.inputmethodservice.navigationbar.KeyButtonView',
							shown: button.shown,
							place: button.place
						}
					]
				: []
		},
		...rest
	};
}

function checkCovered() {
	const last = [300, 1850, 700, 2000];
	const above = [300, 1700, 700, 1850];
	const bar = { ...none, bottom: 150 };
	assert.deepEqual(covered(answer({ key: last })), [], 'No bar covers nothing');
	for (const name of ['navigation', 'caption']) {
		assert.deepEqual(covered(answer({ key: last, [name]: bar })), ['Espace'], name);
		assert.deepEqual(
			covered(answer({ key: above, [name]: bar })),
			[],
			`${name}: a key may touch it`
		);
	}
	assert.deepEqual(
		covered(answer({ key: last, caption: bar, barFrame: 'hidden' })),
		[],
		'Android announces its arrow and its globe but draws them no more'
	);
	assert.deepEqual(covered(answer({ key: last, navigation: bar, barFrame: 'hidden' })), ['Espace']);
	// Android 14 counts the arrow and the globe in its navigation bar, twice as high as its line.
	const old14 = { api: 34, navigation: bar, barFrame: 'hidden', line: 75 };
	assert.deepEqual(covered(answer({ key: [300, 1800, 700, 1925], ...old14 })), []);
	assert.deepEqual(covered(answer({ key: [300, 1800, 700, 1926], ...old14 })), ['Espace']);
	const beside = [850, 1700, 1000, 1850];
	assert.deepEqual(
		covered(answer({ key: beside, navigation: { ...none, right: 100 } })),
		['Espace'],
		'On its side the bar is beside the keys'
	);
	const arrow = [0, 1850, 350, 2000];
	assert.deepEqual(covered(answer({ key: last, button: { shown: true, place: arrow } })), [
		'Espace'
	]);
	assert.deepEqual(covered(answer({ key: last, button: { shown: false, place: arrow } })), []);
	// Before Android 11 the bar is only known by what it leaves to an application.
	const old = { api: 26, insets: { systemWindow: none } };
	assert.deepEqual(covered(answer({ key: last, ...old, usable: [1000, 1900] })), ['Espace']);
	assert.deepEqual(covered(answer({ key: above, ...old, usable: [1000, 1900] })), []);
	assert.deepEqual(covered(answer({ key: beside, ...old, usable: [900, 2000] })), ['Espace']);
}

/** With its buttons on the side, Android stretched the window: the keys were free, and the application hidden. */
function checkEmptyBelow() {
	const at = (bottom, rest) => answer({ key: [300, bottom - 100, 700, bottom], ...rest });
	assert.equal(emptyBelow(at(1975)), 0);
	assert.equal(emptyBelow(at(1600)), 400);
	assert.equal(
		emptyBelow(at(1840, { navigation: { ...none, bottom: 150 } })),
		0,
		'The bar is no band'
	);
}

/** A floating keyboard ends with the bar that moves it, which is a view and no key. */
function checkFloating() {
	const names = ['Place du clavier', 'Déplacer le clavier', 'Changer la taille du clavier'];
	const floating = (bottom, says) => ({
		...answer({ key: [300, 1600, 700, 1700], navigation: { ...none, bottom: 150 } }),
		tree: {
			shown: true,
			inside: says.map((name) => ({ says: name, shown: true, place: [300, 1720, 400, bottom] }))
		}
	});
	assert.deepEqual(covered(withControls(floating(1850, names))), []);
	assert.deepEqual(covered(withControls(floating(1851, names))), names);
	assert.throws(() => withControls(floating(1850, names.slice(1))), /does not float: no Place/);
}

/** The first letters went to the wrong keys when Android took its band back under a finger. */
function checkMoved() {
	const at = (top, says = 'b') => ({ keys: [{ says, place: [0, top, 10, top + 10] }] });
	assert.equal(moved(at(100), at(100)), '');
	assert.equal(moved(at(100, 'B'), at(100)), '', 'A capital is the same key');
	assert.match(moved(at(100), at(163)), /« b » from 0,100,10,110 to 0,163,10,173/);
}

/** Only the keyboard's own crash is its red; a slow phone's other applications are not. */
function checkCrashes() {
	const lines = (app) => [
		'E AndroidRuntime: FATAL EXCEPTION: main',
		`E AndroidRuntime: Process: ${app}, PID: 1`
	];
	assert.equal(crashes(lines(APP).join('\n')).length, 1);
	assert.equal(crashes(lines('com.example.other').join('\n')).length, 0);
	assert.equal(crashes(`E ActivityManager: ANR in ${APP}`).length, 1);
	assert.equal(crashes(`F DEBUG : pid: 1, name: main >>> ${APP} <<<`).length, 1);
}

/** A keyboard is there when Android draws its window; one that is hidden or of an application is not. */
function checkDrawn() {
	const window = (name, on, visible) =>
		`  Window #7 Window{69c2adc u0 ${name}}:\n    mIsImWindow=true\n    isOnScreen=${on}\n    isVisible=${visible}\n`;
	assert.ok(Compared.drawn(window('InputMethod', true, true)));
	assert.ok(!Compared.drawn(window('InputMethod', true, false)));
	assert.ok(!Compared.drawn(window('InputMethod', false, true)));
	assert.ok(!Compared.drawn(window('probe/probe.Field', true, true)));
	assert.ok(
		!Compared.drawn(window('InputMethod', false, false) + window('probe/probe.Field', true, true)),
		'Another window on the screen does not count for the keyboard'
	);
}

/** Keys have many colors; the plain page has few, whatever comes before the points. */
function checkKeyed() {
	const picture = (color, header = 16) => {
		const [width, height] = [100, 100];
		const raw = Buffer.alloc(header + width * height * 4);
		raw.writeUInt32LE(width, 0);
		raw.writeUInt32LE(height, 4);
		for (let y = 0; y < height; y++)
			for (let x = 0; x < width; x++) raw.writeUInt32LE(color(x, y), header + (y * width + x) * 4);
		return raw;
	};
	for (const header of [12, 16]) {
		assert.ok(!Compared.keyed(picture(() => 7, header)), 'a plain page');
		assert.ok(Compared.keyed(picture((x) => x, header)), 'keys');
	}
	assert.ok(!Compared.keyed(picture((x, y) => (y < 50 ? x : 7))), 'the top of the page is not it');
}

/** One failure more than Android's own keyboard may be chance; two, or never being there, are not. */
function checkWorse() {
	const did = (good, tried = Compared.TIMES) => ({ deed: { good, tried } });
	const all = Compared.TIMES;
	assert.deepEqual(Compared.worse(did(all), did(all)), []);
	assert.deepEqual(Compared.worse(did(all - 1), did(all)), []);
	assert.deepEqual(Compared.worse(did(all - 2), did(all)), ['deed']);
	assert.deepEqual(
		Compared.worse(did(all - 3), did(all - 3)),
		[],
		'A fault of Android is not ours'
	);
	assert.deepEqual(Compared.worse(did(0, 0), did(all)), ['deed']);
}

/** Each thing is tried as often with each keyboard, and a tool that lacks time says so instead of being stopped. */
function checkCounted() {
	const visits = [
		{ deeds: ['opens', 'leaves'], visit: () => [true, false] },
		{ deeds: ['turns'], visit: () => [null] }
	];
	const all = Compared.TIMES;
	assert.deepEqual(
		Compared.count(visits, 34, () => false),
		{
			counts: {
				opens: { good: all, tried: all },
				leaves: { good: 0, tried: all },
				turns: { good: 0, tried: 0 }
			},
			whole: true
		}
	);
	let asked = 0;
	const late = () => asked++ === 2;
	const { counts, whole } = Compared.count(visits, 34, late);
	assert.deepEqual([counts.opens, whole], [{ good: 2, tried: 2 }, false]);
	const deeds = Compared.VISITS.flatMap((one) => one.deeds);
	assert.equal(deeds.length, 6, 'what the two keyboards are compared on');
	assert.equal(new Set(deeds).size, deeds.length);
	const { steps } = yaml('github.workflows', 'android-emulator.yml').jobs.type;
	const step = steps.find(({ run }) => run?.includes('compare-keyboards.cjs'));
	assert.ok(Compared.GIVEN_MS < step['timeout-minutes'] * 60000, 'it ends before it is stopped');
}

/** The comparison on a phone that turns, or that stays upright. */
const onAFakePhone = (how) =>
	spawnSync(process.execPath, [FAKE_PHONE, path.join(TOOLS, 'compare-keyboards.cjs'), how], {
		encoding: 'utf8'
	});

/** The comparison leaves for the Home screen from a page on its side, or says that it tried nothing. */
function checkTurnsOfTheComparison() {
	const { status, stdout, stderr } = onAFakePhone('turns');
	assert.equal(status, 0, stderr);
	const { counts, left } = JSON.parse(stdout);
	assert.ok(left.length >= Compared.TIMES, 'the Home screen is visited');
	assert.ok(
		left.every((side) => side),
		'each time from a page on its side'
	);
	for (const [deed, { good, tried }] of Object.entries(counts))
		assert.deepEqual([good, tried], [Compared.TIMES, Compared.TIMES], deed);
	const loses = onAFakePhone('loses');
	assert.equal(loses.status, 0, loses.stderr);
	const told = Object.entries(JSON.parse(loses.stdout).counts);
	for (const [deed, { tried }] of told)
		assert.equal(tried, Compared.TIMES, `one loss takes no other try: ${deed}`);
	const missed = told.map(([, { good, tried }]) => tried - good);
	assert.equal(
		missed.reduce((sum, one) => sum + one),
		1,
		'a keyboard that did not come is one failure, and is said'
	);
	const stuck = JSON.parse(onAFakePhone('stays').stdout).counts;
	assert.deepEqual(
		Compared.untried(stuck),
		Object.keys(counts).filter((deed) => !deed.startsWith('opens') || deed.endsWith('side')),
		'a phone that does not turn proves nothing but that it opens upright'
	);
	const none = { good: 0, tried: 0 };
	assert.deepEqual(Compared.untried({ a: none, b: { good: 0, tried: 1 } }), ['a']);
}

/** The bundle is linked with the numbers aapt gave: a line that is not understood would lose one. */
function checkNumbers() {
	const found = numbers(
		'int color page 0x7f020001\nint styleable Key 0x7f030000\nint xml method 0x7f040000\n'
	);
	assert.deepEqual(
		[...found],
		[
			['color/page', '0x7f020001'],
			['xml/method', '0x7f040000']
		]
	);
}

const yaml = (key, file) => YAML.parse(fs.readFileSync(repoPaths.abs(key, file), 'utf8'));

/** The oldest and the newest Android of the manifest are both tried. */
function checkSystems() {
	const text = fs.readFileSync(repoPaths.abs('ergoptia.android', 'AndroidManifest.xml'), 'utf8');
	const [, oldest, newest] = /minSdkVersion="(\d+)" android:targetSdkVersion="(\d+)"/.exec(text);
	const { jobs } = yaml('github.workflows', 'android-emulator.yml');
	const tried = jobs.type.strategy.matrix.api;
	for (const api of [oldest, newest]) assert.ok(tried.includes(Number(api)), `Android ${api}`);
	const commands = jobs.type.steps.map(({ run }) => run ?? '').join('\n');
	for (const script of [
		'type-on-systems.cjs',
		'type-with-keyboard.cjs',
		'compare-keyboards.cjs',
		'type-from-bundle.cjs',
		'type-in-fields.cjs',
		'measure-frames.cjs',
		'measure-opening.cjs',
		'restore-backup.cjs'
	])
		assert.ok(commands.includes(script), script);
}

/** Loads one script as a phone does: whatever is found in a folder of packages is as absent. */
const LOAD_WITHOUT_PACKAGES = `
	const Module = require('node:module');
	const { sep } = require('node:path');
	const find = Module._resolveFilename;
	Module._resolveFilename = (name, ...rest) => {
		const file = find(name, ...rest);
		if (file.includes(sep + 'node_modules' + sep)) throw new Error('a phone has no package ' + name);
		return file;
	};
	require(process.argv[1]);
`;
const loadWithoutPackages = (file) =>
	spawnSync(process.execPath, ['-e', LOAD_WITHOUT_PACKAGES, file], { encoding: 'utf8' });

/** Every script of a job that installs no package loads without any. */
function checkWithoutPackages() {
	const refused = loadWithoutPackages(require.resolve('yaml'));
	assert.match(refused.stderr, /a phone has no package/, 'a package is out of reach');
	const { jobs } = yaml('github.workflows', 'android-emulator.yml');
	const bare = Object.values(jobs)
		.map(({ steps }) => steps.map(({ run }) => run ?? '').join('\n'))
		.filter((commands) => !/^\s*npm ci\b/m.test(commands));
	assert.ok(bare.length > 0, 'the phones install no package');
	const scripts = bare.flatMap((commands) =>
		[...commands.matchAll(/\bnode (\S+\.[cm]js)\b/g)].map(([, script]) => script)
	);
	assert.ok(scripts.length > 0, 'the phones run scripts');
	for (const script of scripts) {
		const [file, ...others] = fs.globSync(script, { cwd: repoPaths.REPO_ROOT });
		assert.ok(file && others.length === 0, `${script}: one file was expected`);
		const { status, stderr } = loadWithoutPackages(path.join(repoPaths.REPO_ROOT, file));
		assert.equal(status, 0, `${file} does not load on a phone:\n${stderr}`);
	}
}

/** What Android prints of its frames, its memory and its processes is read as it means. */
function checkMeasures() {
	const said = [
		'Total frames rendered: 3',
		'---PROFILEDATA---',
		'Flags,HandleInputStart,SyncQueued,FrameCompleted,',
		'0,1000000,3000000,9000000,',
		'1,1000000,90000000,99000000,',
		'0,2000000,7000000,9000000,',
		'---PROFILEDATA---',
		'View hierarchy:',
		'0,1,2,3,'
	].join('\n');
	assert.deepEqual(
		frameTimes(said),
		[2, 5],
		'the frame with a flag and the other tables are left out'
	);
	assert.deepEqual(spread([3, 1, 2]), { median: 2, high: 2, most: 3 });
	assert.equal(memoryOf('  TOTAL PSS:    51234   TOTAL RSS: 90000'), 51234);
	assert.equal(memoryOf('   TOTAL    41234    30000'), 41234, 'as an older Android writes it');
	assert.throws(() => memoryOf('No process found'), /No process found/);
	const opening = (ms) =>
		stepsOf(`created 0 ${ms}000;view ${ms}000 ${ms}500;shown 0 1000;drawn 0 2000;words 1000 9000`);
	assert.deepEqual(opening(4).view, { took: 0.5, at: 4.5 }, 'microseconds became milliseconds');
	const rows = table([opening(4), opening(6), opening(20)]);
	assert.deepEqual(rows.mainThread, { median: 9.5, worst: 23.5 }, 'the words are read beside');
	assert.deepEqual(rows.wordsReadyAt, { median: 9, worst: 9 });
	const fields = ['S', ...Array.from({ length: 10 }, () => '0'), '7', '5', '99'];
	assert.equal(processorOf(`12 (a name) of it) ${fields.join(' ')}`), 120);
}

/** The bundle stays with the run: a file of assets-android would be offered to every user. */
function checkBundleUpload() {
	const { steps } = yaml('github', 'actions/build-android/action.yml').runs;
	const holding = steps.filter((step) => step.with?.path?.includes('.aab'));
	assert.deepEqual(
		holding.map((step) => [step.with.name, step.if]),
		[['android-app-bundle', "inputs.release == 'true'"]]
	);
}

/** A key left down by one line would hold in the next, and Android wants each command of uinput whole. */
function checkStrokes() {
	const lines = [34, 35].flatMap((api) => groups(api).flatMap((group) => group.lines));
	for (const { name, strokes } of lines) {
		const down = new Set();
		for (const { key, down: pressed } of strokes.filter((stroke) => stroke.key)) {
			assert.equal(down.has(key), !pressed, `${name}: ${key}`);
			if (pressed) down.add(key);
			else down.delete(key);
		}
		assert.equal(down.size, 0, `${name}: ${[...down]} stay down`);
	}
	// Android keeps the Caps Lock a line struck: only lines whose settings give that key a role may follow
	const order = groups(35);
	const locks = order.findIndex(({ lines: own }) =>
		own.some(({ strokes }) => strokes.some(({ key }) => key === 'CapsLock'))
	);
	const later = order.slice(locks + 1).flatMap(({ settings }) => settings);
	assert.ok(locks > 0 && !later.includes('turn-off:roles'), 'The roles stay on after Caps Lock');
	// Android 8 lost the first letter of a line struck in the very moment its field was emptied
	assert.ok(emptied(26) > 0);
	assert.equal(emptied(35), 0, 'the keyboard plugged there comes seconds later');
	const [plugged, ...rest] = uinput(lines[0].strokes);
	const first = rest.find(({ command }) => command === 'inject');
	assert.ok(rest.every(({ command }) => ['delay', 'inject'].includes(command)));
	assert.equal(plugged.command, 'register');
	const { data } = plugged.configuration.find(({ type }) => type === 101);
	assert.ok(data.includes(first.events[1]), 'The keyboard has the keys it strikes');
	assert.deepEqual(first.events.slice(3), [0, 0, 0], 'Each key ends with its report');
	// Android 15 gives a new keyboard the French layout, where the place of Q is the letter A
	const under = (api, set, wanted) => {
		const { strokes } = set(api).find(({ name }) => name.startsWith(wanted));
		return strokes.filter(({ key, down }) => down && /^Key[AQ]$/.test(key)).at(-1).key;
	};
	for (const [set, wanted] of [
		[typed, 'shortcut'],
		[roles, 'Caps Lock tapped']
	])
		assert.notEqual(under(34, set, wanted), under(35, set, wanted), wanted);
}

/** The layouts given to Android: each key once, its letter for the shortcuts, and none that lost its accents. */
function checkSystemLayouts() {
	const { layouts } = library();
	const map = (id) =>
		keyCharacterMap(
			layouts.find((one) => one.id === id),
			(place) => place
		);
	const text = map('ergopti');
	const codes = [...text.matchAll(/^map key \S+ (\S+)$/gm)].map(([, code]) => code);
	const keys = [...text.matchAll(/^key (\S+) \{$/gm)].map(([, code]) => code);
	assert.ok(codes.length > 45, `${codes.length} keys`);
	assert.equal(
		new Set(codes).size,
		codes.length,
		'Two places with one key code would write the same'
	);
	assert.deepEqual(keys, codes);
	assert.match(text, /^map key KeyO C$/m, 'Ctrl and the key that writes c copies');
	assert.match(
		text,
		/key C \{\n\tlabel: 'C'\n\tbase: 'c'\n\tshift, capslock: 'C'\n\tralt: '\\u00e7'/
	);
	assert.match(text, /base: '\\u0302'/, 'The circumflex is the dead key of Android');
	assert.throws(() => map('ergol'), /ergol cannot write/);
}

/** The transport that keeps a backup on the phone itself, by its name of Android 8 and by the later one. */
function checkLocalTransport() {
	const google = '    com.google.android.gms/.backup.BackupTransportService\n';
	for (const name of [
		'android/com.android.internal.backup.LocalTransport',
		'com.android.localtransport/.LocalTransport'
	])
		assert.equal(localTransport(`${google}  * ${name}\n`), name);
	assert.throws(() => localTransport(google), /no local transport/);
}

checkStrokes();
checkLink();
checkPlaced();
checkStart(yaml('github.workflows', 'android-emulator.yml').jobs.type.steps);
checkLocalTransport();
checkSystemLayouts();
checkCovered();
checkFloating();
checkMoved();
checkEmptyBelow();
checkCrashes();
checkDrawn();
checkKeyed();
checkWorse();
checkCounted();
checkTurnsOfTheComparison();
checkNumbers();
checkSystems();
checkWithoutPackages();
checkMeasures();
checkBundleUpload();
console.log(
	'Android systems: the bar, the crashes, the bundle, the systems tried and what the phones load OK'
);
