// tools/test/mutation/tools/build/android-type-in-fields.test.js

/**
 * ==============================================================================
 * MODULE: Android Keyboard In Real Fields Tests
 * DESCRIPTION:
 * Runs type-in-fields.cjs and type-from-bundle.cjs ({ergoptia.android}/tools) on a
 * scripted phone: where the keys are read, what a store installs, and what is red.
 *
 * ROOT CAUSE ENCODED:
 * The keys are pressed where a screen reader finds them, and the text is read back
 * from the field. A field that holds something else must be red whatever was pressed.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import repoPaths from '#paths';

import { scriptedPhone } from './lib/scripted-phone.js';

const TEXTS = repoPaths.abs(
	'packages',
	'features',
	'touch-keyboard',
	'catalog',
	'common',
	'texts.json'
);
const { drawing: DRAWING } = JSON.parse(fs.readFileSync(TEXTS, 'utf8'));
/** Where the button of the drawn keyboard stands. */
const BUTTON = [0, 200, 10, 210];

const escaped = (text) =>
	text
		.replace(/&/g, '&amp;')
		.replace(/"/g, '&quot;')
		.replace(/★/g, '&#9733;')
		.replace(/>/g, '&gt;');
const node = (name, says, text, app, [left, top, right, bottom]) =>
	`<node class="${name}" content-desc="${escaped(says)}" text="${escaped(text)}" package="${app}" bounds="[${left},${top}][${right},${bottom}]" />`;

/**
 * What « uiautomator » sees: the field of another application beside one of ours, or on a page
 * of ours its field alone, and the keys of our keyboard.
 */
function screen(phone, APP, isOurs) {
	const keys = phone.state().keys.map(({ says, place }) => node('Key', says, '', APP, place));
	if (isOurs)
		keys.push(node('Button', phone.isDrawn ? DRAWING.hide : DRAWING.show, '', APP, BUTTON));
	const own = isOurs ? '' : node('android.widget.EditText', '', '', APP, [0, 0, 100, 50]);
	const input = node(
		'android.widget.EditText',
		'',
		phone.text,
		isOurs ? APP : 'com.other',
		[0, 100, 100, 150]
	);
	return `<hierarchy><node class="Frame" package="x" bounds="">${own}${input}${keys.join('')}</node></hierarchy>`;
}

/** The run on one phone; `sees` changes the tree of the screen. */
function fields(
	t,
	{ sees = (xml) => xml, fault = () => undefined, isOurs = false, staysOpen = false } = {}
) {
	const world = scriptedPhone(t, {
		fault: (line, phone) => {
			const own = fault(line, phone);
			if (own !== undefined) return own;
			if (line === 'shell input tap 5 205')
				Object.assign(phone, { isDrawn: true, isReal: staysOpen });
			if (line === 'shell input tap 50 125') Object.assign(phone, { isDrawn: false, isReal: true });
			if (line === 'shell dumpsys input_method') return `mInputShown=${phone.isReal}`;
			if (line.startsWith('shell am start -W'))
				Object.assign(phone, { page: line, shown: !line.includes('.HOME'), text: '' });
			if (line === 'shell cat /sdcard/views.xml')
				return sees(screen(phone, world.Phone.APP, isOurs), phone);
			return undefined;
		}
	});
	const { console: said, process } = world.run('type-in-fields.cjs');
	// A busy machine takes its time, which is no part of what is held here.
	const told = { out: said.out.map((line) => line.replace(/ \d+ s\b/, ' 0 s')) };
	return { ...world, told, red: process.exitCode === 1, read: (name) => world.out('e2e', name) };
}

const NAMES = ['settings-of-the-keyboard', 'new-contact', 'message', 'search-of-the-settings'];

test('each application is typed in, and its field read back', (t) => {
	const { told, red, read, phone } = fields(t, {
		fault: (line) =>
			line.includes('activity service')
				? 'extras=emoji 15 \n  extras=mail\nextras=mail\n'
				: undefined
	});
	assert.equal(red, false, told.out.join('\n'));
	assert.deepEqual(told.out, [
		...NAMES.map((name) => `ok  ${name}  0 s`),
		...NAMES.map((name) => `${name} tells emoji 15 ; mail`)
	]);
	assert.ok(phone.installed[0].endsWith('test.apk'));
	assert.ok(phone.asked.includes('shell input tap 50 125'), 'the field of the application itself');
	assert.equal(fs.readFileSync(read('message.png'), 'utf8'), 'picture');
	assert.match(fs.readFileSync(read('message.xml'), 'utf8'), /text="bonjour était "/);
	const homes = phone.asked.filter((line) => line.endsWith('android.intent.category.HOME'));
	assert.equal(homes.length, 4, 'each field is opened from the Home screen');
});

test('a page of the keyboard itself is typed in by its own field', (t) => {
	const { red, told, phone } = fields(t, { isOurs: true });
	assert.equal(red, false, told.out.join('\n'));
	assert.ok(phone.asked.includes('shell input tap 50 125'));
	assert.ok(phone.asked.includes('shell input tap 5 205'), 'the drawn keyboard is asked for');
});

test('two keyboards at once are red', (t) => {
	const behind = fields(t, { isOurs: true, staysOpen: true });
	assert.match(behind.told.out[0], /^RED .* The real keyboard stays behind the drawn one$/);
	const twice = (xml, { isDrawn }) =>
		isDrawn ? xml.replace(/<node [^>]*content-desc="Espace"[^>]*>/, '$&$&') : xml;
	const both = fields(t, { isOurs: true, sees: twice });
	assert.match(both.told.out[0], /^RED .* The drawn keyboard alone never came$/);
});

test('a wrong text, a key that is not there or a field that never came is red', (t) => {
	const wrong = fields(t, { sees: (xml) => xml.replaceAll('bonjour', 'bnojour') });
	assert.equal(wrong.red, true);
	assert.equal(wrong.told.out[1], 'RED  new-contact  0 s  the field holds « bnojour était  »');
	assert.equal(wrong.told.out[5], 'new-contact tells nothing: it was not typed in');
	const magic = fields(t, { sees: (xml) => xml.replaceAll('&#9733;', '') });
	assert.match(magic.told.out[0], /^RED .* The keys never came$/);
	const bare = fields(t, { sees: () => '<node class="Frame" package="x" bounds=""/>' });
	assert.match(bare.told.out[0], /^RED .* A field never came$/);
	assert.ok(fs.existsSync(bare.read('message.png')), 'the picture of a red is kept');
});

test('a tree Android refuses to give is noted beside the picture, and a crash is red', (t) => {
	const { told, red, read } = fields(t, {
		fault: (line, phone) => {
			if (line.startsWith('logcat')) return 'E FATAL EXCEPTION: main\n';
			// The last question of each field, once its text was read.
			const kept = phone.asked.at(-2)?.startsWith('exec-out');
			return line.startsWith('shell uiautomator') && kept ? { stderr: 'no idle state' } : undefined;
		}
	});
	assert.match(fs.readFileSync(read('message.txt'), 'utf8'), /no idle state$/);
	assert.ok(!fs.existsSync(read('message.xml')));
	assert.equal(red, true);
	assert.equal(told.out[0], 'ok  settings-of-the-keyboard  0 s');
	assert.equal(
		told.out[4],
		'settings-of-the-keyboard tells nothing that the report of Android shows'
	);
	assert.equal(told.out.at(-1), '1 crash(es), see logcat.txt');
});

/** type-from-bundle.cjs, whose bundletool chooses these APKs. */
function bundled(t, { apks = ['base.apk', 'fr.apk'], fault = () => undefined, main = true } = {}) {
	const asked = [];
	let ran = () => assert.fail('the tool did not start');
	const world = scriptedPhone(t, {
		fault: (line, phone) => {
			const own = fault(line, phone);
			if (own !== undefined) return own;
			if (line.endsWith('product.cpu.abilist')) return 'x86_64,arm64-v8a\n';
			if (line === 'shell wm density') return 'Physical density: 440\nOverride density: 420\n';
			return line.startsWith('shell pm path') ? 'package:/base.apk\n' : undefined;
		}
	});
	const bundletool = (args) => {
		asked.push(...args);
		const folder = args.find((one) => one.startsWith('--output-dir=')).split('=')[1];
		fs.mkdirSync(folder);
		for (const apk of apks) fs.writeFileSync(`${folder}/${apk}`, '');
	};
	world.run('type-from-bundle.cjs', {
		main,
		fakes: {
			'./bundletool.cjs': { TEST_APKS: 'test.apks', bundletool },
			'./libraries.cjs': { runTool: (tool) => (ran = tool) },
			'./type-on-systems.cjs': world.run('type-on-systems.cjs', { main: false }).exports
		}
	});
	const read = (name) => fs.readFileSync(world.out('from-bundle', name), 'utf8');
	return { ...world, ran: () => ran(), asked, read };
}

test('the APKs a store would send are installed in place of the keyboard, which types', (t) => {
	const { ran, asked, phone, read, out, Phone } = bundled(t, {
		fault: (line) => (line.startsWith('shell pm list') ? `package:${Phone.APP}\n` : undefined)
	});
	ran();
	assert.deepEqual(JSON.parse(read('phone.json')), {
		supportedAbis: ['x86_64', 'arm64-v8a'],
		supportedLocales: ['en-US'],
		screenDensity: 420,
		sdkVersion: 34
	});
	assert.deepEqual(asked.slice(0, 2), ['extract-apks', `--apks=${out('test.apks')}`]);
	const installs = phone.asked.filter((line) => /^(?:un)?install/.test(line));
	const chosen = ['base.apk', 'fr.apk'].map((apk) => out('from-bundle', 'apks', apk));
	assert.deepEqual(installs, [
		`uninstall ${Phone.APP}`,
		`install-multiple ${chosen.join(' ')}`,
		`install -r ${out('probe.apk')}`
	]);
	assert.equal(JSON.parse(read('opened.json')).shown, true);
	assert.equal(read('typed.png'), 'picture');
});

test('a keyboard that was not there is not taken away, and its language is told', (t) => {
	const { ran, phone, read } = bundled(t, {
		fault: (line, { keyboards }) => {
			if (line.startsWith('shell pm list')) return `package:${keyboards[1].split('/')[0]}.probe\n`;
			return line.endsWith('ro.product.locale') ? 'fr-FR\n' : undefined;
		}
	});
	ran();
	assert.ok(!phone.asked.some((line) => line.startsWith('uninstall')));
	assert.deepEqual(JSON.parse(read('phone.json')).supportedLocales, ['fr-FR']);
});

test('what a store would break is an error', (t) => {
	assert.throws(bundled(t, { apks: [] }).ran, {
		message: 'bundletool chose no APK for this phone'
	});
	const covered = (line, phone) => {
		if (!line.endsWith('what state') || !phone.isOurs()) return undefined;
		const state = phone.state();
		state.insets.navigationBars.bottom = 101;
		return `Broadcast completed: result=1, data="${JSON.stringify(state)}"`;
	};
	assert.throws(bundled(t, { fault: covered }).ran, /under the bar of Android just after the ins/);
	const crash = (line, { keyboards }) =>
		line.startsWith('logcat') ? `ANR in ${keyboards[1].split('/')[0]}` : undefined;
	assert.throws(bundled(t, { fault: crash }).ran, /^Error: ANR in /);
	const mute = (line) =>
		line.endsWith('what text') ? 'Broadcast completed: result=1, data="b"' : undefined;
	assert.throws(bundled(t, { fault: mute }).ran, { message: '« bonjour était la » was expected' });
	assert.throws(bundled(t, { main: false }).ran, /did not start/);
});
