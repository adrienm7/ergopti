// apps/ergoptia/src/android/tools/type-in-fields.cjs

/**
 * ==============================================================================
 * MODULE: Android Keyboard In Real Fields
 * DESCRIPTION:
 * Installs the test build on a running Android, turns the keyboard on, opens a
 * field in several applications and presses the keys where a screen reader finds
 * them. The text is then read back from the field itself.
 *
 * FEATURES & RATIONALE:
 * 1. Nothing is simulated: Android starts the service, draws it and gives it its
 *    connection to the field, which Robolectric only imitates.
 * 2. The keys are found by the names a screen reader says, so the test needs no
 *    coordinates and proves those names on the way.
 * 3. An application that sets the text of its field anew puts the cursor at its start, with any keyboard: the
 *    contacts of Android 16 did it once after the first word. Android then logs the change, and only that proof
 *    gives a second try. A keyboard that writes at a wrong place leaves no such line, and stays red.
 * 4. In our own settings the button of the drawn keyboard is pressed over the real one, then the field again: only one
 *    keyboard may ever be there. A tablet showed both.
 * 5. Every field leaves a picture and its tree in out/e2e, whatever its result.
 *
 * USAGE:  node {ergoptia.android}/tools/type-in-fields.cjs   (after build-apk.cjs --test-key)
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('#paths');
const {
	APP,
	OUT,
	SERVICE,
	WAIT_MS,
	adb,
	choose,
	install,
	listen,
	shell,
	sleep,
	tap,
	until
} = require('./phone.cjs');

/** What the phones share, that a scenario reads as well. */
const shared = (...file) =>
	JSON.parse(
		fs.readFileSync(repoPaths.abs('packages', 'features', 'touch-keyboard', ...file), 'utf8')
	);
const SHOTS = path.join(OUT, 'e2e');
/** What the button of the drawn keyboard says in our settings. */
const DRAWING = shared('catalog', 'common', 'texts.json').drawing;
const STEPS = shared('tests', 'android', 'unit', 'drawn_keyboard.json');
/** What is pressed: a hotstring that ★ ends, one that a space ends. The field must then hold WANTED. */
const PRESSED = ['b', 'j', 'r', '★', ' ', 'e', 't', 'a', 'i', 't', ' '];
const WANTED = 'bonjour était';

/** What Android logs when the application, and not the keyboard, sets the text of the field in use. */
const REWRITTEN = /RemoteInputConnectionImpl: Session id mismatch/;

const FIELDS = [
	{ name: 'settings-of-the-keyboard', start: ['-n', `${APP}/keyboard.Reglages`] },
	{
		name: 'new-contact',
		start: ['-a', 'android.intent.action.INSERT', '-t', 'vnd.android.cursor.dir/contact']
	},
	{ name: 'message', start: ['-a', 'android.intent.action.SENDTO', '-d', 'sms:5550100'] },
	{ name: 'search-of-the-settings', start: ['-a', 'android.settings.APP_SEARCH_SETTINGS'] }
];

/** Every view on the screen, those of the keyboard included. */
function views() {
	const file = '/sdcard/views.xml';
	shell('uiautomator', 'dump', '--windows', file);
	const xml = shell('cat', file);
	const list = [...xml.matchAll(/<node ([^>]*?)\/?>/g)].map(([, text]) => {
		const attributes = Object.fromEntries(
			[...text.matchAll(/([\w-]+)="([^"]*)"/g)].map(([, key, value]) => [
				key,
				value
					.replace(/&quot;/g, '"')
					.replace(/&#(\d+);/g, (_, code) => String.fromCodePoint(Number(code)))
					.replace(/&lt;/g, '<')
					.replace(/&gt;/g, '>')
					.replace(/&amp;/g, '&')
			])
		);
		const [left, top, right, bottom] = (attributes.bounds.match(/-?\d+/g) || []).map(Number);
		return { ...attributes, x: Math.round((left + right) / 2), y: Math.round((top + bottom) / 2) };
	});
	return { xml, list };
}

const fieldOf = ({ list }) =>
	list.find((view) => view.class === 'android.widget.EditText' && view.package !== APP) ||
	list.find((view) => view.class === 'android.widget.EditText');

/** Where each key to press stands, by its name; a capital at the start of a sentence says so. */
function keysOf({ list }) {
	const named = (names) =>
		list.find((view) => view.package === APP && names.includes(view['content-desc']));
	const places = new Map();
	for (const sign of new Set(PRESSED)) {
		const names = { ' ': ['Espace'], '★': ['Touche magique ★'] }[sign] || [
			sign,
			`${sign.toUpperCase()} majuscule`
		];
		const view = named(names);
		if (!view) return null;
		places.set(sign, view);
	}
	return places;
}

/** Keeps the picture and the tree of the screen. */
function keep(name) {
	fs.writeFileSync(path.join(SHOTS, `${name}.png`), adb(['exec-out', 'screencap', '-p']));
	try {
		fs.writeFileSync(path.join(SHOTS, `${name}.xml`), views().xml);
	} catch (error) {
		fs.writeFileSync(path.join(SHOTS, `${name}.txt`), String(error));
	}
}

/**
 * What the application tells the keyboard beside its field, such as how recent its emojis are: Android writes it in the
 * report of the keyboard's service. No such line at all means that nothing was read, not that nothing was told.
 */
function told() {
	const said = shell('dumpsys', 'activity', 'service', SERVICE);
	const extras = [...said.matchAll(/extras=(.*)$/gm)].map(([, text]) => text.trim());
	return extras.length > 0
		? [...new Set(extras)].join(' ; ')
		: 'nothing that the report of Android shows';
}

/** Draws the keyboard while the real one is open, then touches the field again: one leaves before the other comes. */
function drawOne(name) {
	const alone = (button) => () => {
		const { list } = views();
		const keyboards = list.filter((view) => view['content-desc'] === 'Espace').length;
		return keyboards === 1 && list.find((view) => view['content-desc'] === button);
	};
	tap(until(STEPS.real, alone(DRAWING.show)));
	until(STEPS.drawn, alone(DRAWING.hide));
	if (/mInputShown=true/.test(shell('dumpsys', 'input_method'))) throw new Error(STEPS.behind);
	keep(`${name}-drawn`);
	tap(fieldOf(views()));
	until(STEPS.again, alone(DRAWING.show));
}

/** Types in one field and reads it; once more, and no more, when the application set its text meanwhile. */
function tryField({ name, start }, isSecond = false) {
	const began = Date.now();
	try {
		const logged = listen();
		// The Home key acts when it likes, which covered the first field once it was open: this waits.
		shell(
			'am',
			'start',
			'-W',
			'-a',
			'android.intent.action.MAIN',
			'-c',
			'android.intent.category.HOME'
		);
		shell('am', 'start', '-W', ...start);
		tap(until('A field', () => fieldOf(views())));
		const keys = until('The keys', () => keysOf(views()));
		for (const sign of PRESSED) tap(keys.get(sign));
		sleep(WAIT_MS);
		const { text, package: application } = fieldOf(views());
		if (!text.toLowerCase().includes(WANTED)) {
			const why = `the field holds « ${text} »`;
			if (isSecond || application === APP || !REWRITTEN.test(logged())) throw new Error(why);
			console.log(
				`::warning::${application} set the text of its own field, tried once more: ${why}`
			);
			keep(`${name}-rewritten`);
			shell('am', 'force-stop', application);
			return tryField({ name, start }, true);
		}
		if (application === APP) drawOne(name);
		return { name, ok: true, seconds: (Date.now() - began) / 1000, told: told() };
	} catch (error) {
		return { name, ok: false, seconds: (Date.now() - began) / 1000, why: error.message };
	} finally {
		keep(name);
	}
}

function main() {
	fs.rmSync(SHOTS, { recursive: true, force: true });
	fs.mkdirSync(SHOTS, { recursive: true });
	const logged = listen();
	install('test.apk');
	choose();
	const results = FIELDS.map(tryField);
	const log = logged();
	fs.writeFileSync(path.join(SHOTS, 'logcat.txt'), log);
	for (const { name, ok, seconds, why } of results)
		console.log(`${ok ? 'ok' : 'RED'}  ${name}  ${seconds.toFixed(0)} s${why ? `  ${why}` : ''}`);
	for (const { name, told: extras } of results)
		console.log(`${name} tells ${extras ?? 'nothing: it was not typed in'}`);
	const crash = log.split('\n').filter((line) => line.includes('FATAL EXCEPTION'));
	if (crash.length > 0) console.log(`${crash.length} crash(es), see logcat.txt`);
	if (crash.length > 0 || results.some(({ ok }) => !ok)) process.exitCode = 1;
}

if (require.main === module) main();

module.exports = Object.freeze({ FIELDS, PRESSED, fieldOf, shared, tryField, views });
