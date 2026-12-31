// tools/test/mutation/tools/build/phone_fields.test.js

/**
 * ==============================================================================
 * MODULE: Android Keyboard In Other Applications Tests
 * DESCRIPTION:
 * Runs type-in-fields.cjs and type-from-bundle.cjs ({ergoptia.android}/tools) on a
 * scripted phone: which applications are opened, how their tree is read, how the
 * bundle of a store is installed, and what each run leaves to look at.
 *
 * ROOT CAUSE ENCODED:
 * A command Android does not understand opens nothing, and the field of the page before
 * is typed in: the run is green and no other application was tried.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { scriptedPhone } from './lib/scripted-phone.js';

/** The answers of a real phone to the few commands both tools read. */
const VIEWS = 'shell cat /sdcard/views.xml';
const written = (text) => text.replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;');
const node = (type, says, text, app, [left, top, right, bottom]) =>
	`<node class="${type}" content-desc="${says}" text="${text}" package="${app}" bounds="[${left},${top}][${right},${bottom}]" />`;

/** The run in four applications; `field` changes the text their field shows, `minutes` what each lasts. */
function fields(t, { field = (text) => text, extras = '', fresh = false, ms = 3000 } = {}) {
	let app;
	const world = scriptedPhone(t, {
		fault: (line, phone) => {
			if (line.startsWith('shell am start'))
				Object.assign(phone, { page: line, shown: !line.endsWith('.HOME'), text: '' });
			if (line.startsWith('shell dumpsys activity service')) return extras;
			if (line.startsWith('logcat')) return 'the log';
			if (line !== VIEWS) return undefined;
			const keys = phone.state().keys.map(({ says, place }) => node('Key', says, '', app, place));
			const text = written(field(phone.text)).replace(/"/g, '&quot;');
			const input = node('android.widget.EditText', '', text, 'com.other', [0, 100, 100, 150]);
			return `<hierarchy>${input}${keys.join('')}</hierarchy>`;
		}
	});
	app = world.Phone.APP;
	const old = world.out('e2e', 'old.png');
	fs.mkdirSync(world.out('e2e'));
	fs.writeFileSync(old, '');
	if (fresh) fs.rmSync(world.out(), { recursive: true });
	const clock = { now: 0 };
	t.mock.method(Date, 'now', () => (clock.now += ms));
	const { console: said, process } = world.run('type-in-fields.cjs');
	return { ...world, said, red: process.exitCode === 1, old };
}

test('each application is opened whole from the Home screen, by its own request', (t) => {
	const { phone, red, said, Phone } = fields(t);
	assert.equal(red, false, said.out.join('\n'));
	const start = 'shell am start -W';
	const home = `${start} -a android.intent.action.MAIN -c android.intent.category.HOME`;
	assert.deepEqual(
		phone.asked.filter((line) => line.startsWith('shell am start')),
		[
			...[home, `${start} -n ${Phone.APP}/keyboard.Reglages`],
			home,
			`${start} -a android.intent.action.INSERT -t vnd.android.cursor.dir/contact`,
			...[home, `${start} -a android.intent.action.SENDTO -d sms:5550100`],
			...[home, `${start} -a android.settings.APP_SEARCH_SETTINGS`]
		]
	);
	const [installed, listed, enabled, chosen] = phone.asked.slice(1, 5);
	assert.match(installed, /^install -r .*test\.apk$/);
	assert.equal(listed, 'shell ime list -a -s');
	assert.deepEqual(
		[enabled, chosen],
		[`shell ime enable ${Phone.SERVICE}`, `shell ime set ${Phone.SERVICE}`]
	);
	assert.deepEqual(phone.slept, Array(4).fill(Phone.WAIT_MS), 'the last key has its time');
});

test('the tree of every window is asked, the keyboard being in one of its own', (t) => {
	const { phone, Phone } = fields(t);
	const asked = new Set(phone.asked);
	assert.ok(asked.has('shell uiautomator dump --windows /sdcard/views.xml'));
	assert.ok(asked.has(`shell dumpsys activity service ${Phone.SERVICE}`));
	assert.equal(phone.asked.filter((line) => line === 'exec-out screencap -p').length, 4);
});

test('the text of a field is read as it was written', (t) => {
	const { said, red } = fields(t, { field: () => '<b>"&lt;"</b> & l’été', ms: 1_500_000 });
	assert.equal(red, true);
	assert.equal(
		said.out[2],
		'RED  message  1500 s  the field holds « <b>"&lt;"</b> & l’été »',
		'a sign that was typed as « &lt; » stays so'
	);
});

test('a run tells its time and what one application said, and keeps the log alone', (t) => {
	const { said, old, out } = fields(t, { ms: 1_500_000, extras: 'extras=emoji 15\n' });
	assert.equal(said.out[0], 'ok  settings-of-the-keyboard  1500 s');
	assert.equal(said.out[4], 'settings-of-the-keyboard tells emoji 15');
	assert.ok(!fs.existsSync(old));
	assert.equal(fs.readFileSync(out('e2e', 'logcat.txt'), 'utf8'), 'the log');
	const first = fields(t, { fresh: true });
	assert.equal(first.red, false);
	assert.ok(fs.existsSync(first.out('e2e', 'message.png')));
});

/** type-from-bundle.cjs, whose bundletool gives one APK. */
function bundled(t, { fresh = false } = {}) {
	const asked = [];
	let ran;
	const world = scriptedPhone(t, {
		fault: (line) => {
			if (line === 'shell getprop ro.product.cpu.abilist') return 'arm64-v8a\n';
			if (line === 'shell getprop ro.product.locale') return 'fr-FR\n';
			if (line === 'shell wm density') return 'Physical density: 440\n';
			if (line.startsWith('logcat')) return 'the log';
			return line.startsWith('shell pm path') ? 'package:/base.apk\npackage:/fr.apk\n' : undefined;
		}
	});
	const { APP } = world.Phone;
	fs.mkdirSync(world.out('from-bundle', 'apks'), { recursive: true });
	fs.writeFileSync(world.out('from-bundle', 'apks', 'old.apk'), '');
	if (fresh) fs.rmSync(world.out(), { recursive: true });
	const { console: said } = world.run('type-from-bundle.cjs', {
		fakes: {
			'./build-bundle.cjs': {
				TEST_APKS: 'test.apks',
				bundletool: (args) => {
					asked.push(...args);
					fs.mkdirSync(world.out('from-bundle', 'apks'));
					fs.writeFileSync(world.out('from-bundle', 'apks', 'base.apk'), '');
				}
			},
			'./libraries.cjs': { runTool: (tool) => (ran = tool) },
			'./type-on-systems.cjs': world.run('type-on-systems.cjs', { main: false }).exports
		}
	});
	ran();
	const read = (name) => fs.readFileSync(world.out('from-bundle', name), 'utf8');
	return { ...world, asked, read, said, APP };
}

test('bundletool chooses for this very phone, and nothing of an earlier choice is installed', (t) => {
	const { asked, out, read, phone, APP } = bundled(t);
	assert.deepEqual(asked, [
		...['extract-apks', `--apks=${out('test.apks')}`],
		...[`--device-spec=${out('from-bundle', 'phone.json')}`],
		`--output-dir=${out('from-bundle', 'apks')}`
	]);
	const spec = read('phone.json');
	const about = { supportedAbis: ['arm64-v8a'], supportedLocales: ['fr-FR'], screenDensity: 440 };
	assert.equal(spec, JSON.stringify({ ...about, sdkVersion: 34 }, null, '\t'));
	assert.ok(phone.asked.includes(`shell pm list packages ${APP}`));
	assert.ok(phone.asked.includes(`install-multiple ${out('from-bundle', 'apks', 'base.apk')}`));
});

test('what the store installed and what the screen showed are kept', (t) => {
	const { said, read, phone, APP } = bundled(t, { fresh: true });
	assert.deepEqual(said.out.slice(-1), [
		'Installed from the bundle:\npackage:/base.apk\npackage:/fr.apk\nThe field holds « bonjour était la  »'
	]);
	assert.ok(phone.asked.includes(`shell pm path ${APP}`));
	assert.equal(phone.asked.filter((line) => line === 'exec-out screencap -p').length, 2);
	assert.deepEqual(['opened.png', 'typed.png', 'logcat.txt'].map(read), [
		...['picture', 'picture', 'the log']
	]);
	const opened = read('opened.json');
	assert.equal(opened, JSON.stringify(JSON.parse(opened), null, '\t'));
});
