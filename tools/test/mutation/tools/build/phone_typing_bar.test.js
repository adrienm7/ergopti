// tools/test/mutation/tools/build/phone_typing_bar.test.js

/**
 * ==============================================================================
 * MODULE: Android Keyboard Typed In Time Tests
 * DESCRIPTION:
 * Runs type-on-systems.cjs ({ergoptia.android}/tools) on a phone that needs its time
 * (phone_in_time.js): each wait, each step of a run that is right, the pictures it
 * leaves, and the words of a red.
 *
 * ROOT CAUSE ENCODED:
 * A run too quick for a real phone was red or green by chance, and a red that names no
 * step sent nobody to the right place.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { phoneInTime, said } from './lib/phone_in_time.js';
import { OTHER } from './lib/scripted-phone.js';

const TOOL = 'type-on-systems.cjs';
const STATE = 'shell am broadcast -a probe.KEYBOARD --es what state';
const NAV = 'com.android.internal.systemui.navbar';

/** The whole run, on a phone whose folder of results is stale unless `fresh`. */
function typed(t, { fresh = false, ...options } = {}) {
	const world = phoneInTime(t, options);
	fs.mkdirSync(world.out('systems'));
	fs.writeFileSync(world.out('systems', 'old.png'), '');
	if (fresh) fs.rmSync(world.out(), { recursive: true });
	const { process, console: told } = world.run(TOOL);
	const read = (name) => fs.readFileSync(world.out('systems', name), 'utf8');
	const rows = JSON.parse(read('results.json'));
	const problems = Object.fromEntries(rows.map((row) => [row.name, row.problems]));
	const files = fs.readdirSync(world.out('systems')).sort();
	return { ...world, rows, problems, told: told.out, red: process.exitCode === 1, read, files };
}

/** The tool without its run, over a phone whose field and keyboard are open since long. */
function opened(t, options) {
	const world = phoneInTime(t, options);
	Object.assign(world.phone, { chosen: world.Phone.SERVICE, page: 'Field', shown: true });
	return { ...world, ...world.run(TOOL, { main: false }).exports };
}

/** Changes what the probe says of the keyboard at some moments. */
const changed = (change) => (line, phone, times) => {
	if (line !== STATE || !phone.isOurs()) return undefined;
	const state = JSON.parse(/data="([^]*)"/.exec(times.answer(line))[1]);
	change(state, phone, times);
	return said(JSON.stringify(state));
};

test('a run that is right loses no key, no turn and no keyboard, and asks nothing twice', (t) => {
	const { red, rows, times, phone, told } = typed(t);
	assert.equal(red, false, told.at(-1));
	assert.deepEqual([times.lost, times.needless], [[], []]);
	const four = ['gestures-upright', 'gestures-side', 'buttons-upright', 'buttons-side'];
	assert.deepEqual(
		rows.map(({ name, text }) => [name, text]),
		[...four.map((name) => [`34-${name}`, 'bonjour était la ']), ['34-remade', undefined]]
	);
	const floated = ['À une main ou flottant', 'Flottant', 'Place du clavier', 'Toute la largeur'];
	assert.deepEqual(times.pressed, Array(4).fill(floated).flat(), 'it floats, then goes back');
	const homes = phone.asked.filter((line) => line.endsWith('KEYCODE_HOME'));
	// Closed twice each way up, ten times more on its side, and once for each turn made anew.
	assert.equal(homes.length, 4 * 2 + 2 * 10 + 5);
	assert.deepEqual([...new Set(phone.slept)].sort(), [0, 1000, 1500]);
	assert.equal(phone.asked.at(-2), 'shell wm user-rotation lock 0', 'left upright, then its log');
});

test('each picture has its name and what the probe said then, and none is of an earlier run', (t) => {
	const { files, read, rows, told } = typed(t, {
		fault: (line) => {
			if (line === 'shell dumpsys window') return 'the windows';
			return line.startsWith('shell am instrument') ? 'The probe runs\n' : undefined;
		}
	});
	const ways = ['', '-chosen', '-floating', '-reopened'];
	const turns = ['buttons-side', 'buttons-upright', 'gestures-side', 'gestures-upright'];
	const names = turns.flatMap((turn) => ways.map((way) => `34-${turn}${way}`));
	const pictures = [...names, '34-remade'].flatMap((name) => [`${name}.json`, `${name}.png`]);
	const windows = turns.map((turn) => `34-${turn}-windows.txt`);
	assert.deepEqual(files, [...pictures, ...windows, 'logcat.txt', 'results.json'].sort());
	assert.equal(read('34-buttons-side-windows.txt'), 'the windows');
	assert.equal(read('34-remade.png'), 'picture');
	const state = read('34-gestures-upright.json');
	assert.equal(state, JSON.stringify(JSON.parse(state), null, '\t'));
	assert.equal(read('results.json'), JSON.stringify(rows, null, '\t'));
	assert.equal(told[0], 'The probe runs');
	assert.match(told[1], /^Android 34, keyboards: \S+,\S+$/);
	assert.equal(told[2], JSON.stringify(rows[0], null, '\t'));
	assert.ok(!told.some((line) => line.includes('crash')));
	assert.ok(typed(t, { fresh: true }).files.includes('results.json'));
});

test('the phone is made ready before the keyboard is opened', (t) => {
	const { phone, Phone } = typed(t);
	const first = phone.asked.findIndex((line) => line.startsWith('shell am start'));
	assert.deepEqual(phone.asked.slice(first - 5, first - 1), [
		'shell settings put secure show_ime_with_hard_keyboard 1',
		'shell settings put system accelerometer_rotation 0',
		'shell getprop ro.build.version.sdk',
		'shell wm user-rotation lock 0'
	]);
	const overlays = phone.asked.filter((line) => line.includes('overlay'));
	assert.deepEqual(
		overlays,
		['gestural', 'threebutton'].map(
			(name) => `shell cmd overlay enable-exclusive --category ${NAV}.${name}`
		)
	);
	assert.ok(phone.asked.includes(`shell am instrument ${Phone.APP}.probe/probe.Probe`));
});

test('the gestures are tried since Android 10, and each bar told since Android 11', (t) => {
	const names = (api) => typed(t, { api }).rows.map(({ name }) => name.replace(/^\d+-/, ''));
	assert.deepEqual(names(28), ['buttons-upright', 'buttons-side', 'remade']);
	assert.equal(names(29)[0], 'gestures-upright');
	const modes = typed(t, { api: 29 }).phone.asked.filter((line) => line.includes('overlay'));
	assert.equal(modes.length, 2, 'both are asked of Android 10');
	const figures = (api) => Object.keys(typed(t, { api }).rows[0].figures);
	assert.ok(figures(29).includes('bars') && !figures(29).includes('navigationBars'));
	assert.ok(figures(30).includes('navigationBars') && !figures(30).includes('bars'));
	const { TURNS, SETTLE_MS } = opened(t);
	assert.deepEqual(
		TURNS.map(({ turned }) => [turned([5, 5]), turned([4, 5]), turned([5, 4])]),
		[
			[false, true, false],
			[false, false, true]
		]
	);
	assert.equal(SETTLE_MS, 1500);
});

test('a keyboard wrong at each opening is pictured the first time only', (t) => {
	const { problems, files } = typed(t, {
		fault: changed((state, { side }) => {
			// Two keys of the last row, on the side alone.
			if (side) for (const key of state.keys.slice(0, 2)) key.place[3] += 400;
		})
	});
	assert.equal(
		problems['34-gestures-side'].filter((one) => /at opening \d+ of 10: a, b$/i.test(one)).length,
		10
	);
	assert.deepEqual(
		files.filter((name) => name.includes('-again-')),
		['buttons', 'gestures'].flatMap((mode) =>
			['json', 'png'].map((end) => `34-${mode}-side-again-1.${end}`)
		)
	);
	assert.deepEqual(problems['34-gestures-upright'], []);
});

test('an opening that shows nothing yet is waited for and pictured by its number', (t) => {
	let homes = 0;
	const { red, files, told } = typed(t, {
		fault: (line, phone) => {
			if (!phone.side) homes = 0;
			if (line.endsWith('KEYCODE_HOME')) homes++;
			// Closed once before the ten openings: at the third one, it came and is gone for one question.
			if (line !== STATE || homes !== 4 || !phone.shown || phone.slept.at(-1) !== 1500)
				return undefined;
			homes = 100;
			return 'Broadcast completed: result=0';
		}
	});
	assert.equal(red, false, told.at(-1));
	assert.deepEqual(
		files.filter((name) => name.includes('-again-')),
		['buttons', 'gestures'].flatMap((mode) =>
			['json', 'png'].map((end) => `34-${mode}-side-again-3.${end}`)
		)
	);
});

/** A phone where something never comes, from the moment `when` says. */
const never = (when) => (line, phone, times) =>
	line === STATE && when(phone, times) ? 'Broadcast completed: result=0' : undefined;
/** A keyboard that stays on the screen, wherever the phone is. */
const stays = (when) => (line, phone, times) => {
	if (line !== STATE || !when(phone, times)) return undefined;
	return said(JSON.stringify({ ...phone.state(), shown: true }));
};

test('a red names the step that never came', (t) => {
	const pages = (phone) => phone.asked.filter((line) => line.endsWith('.Field')).length;
	const problem = (fault, row = '34-gestures-upright') => typed(t, { fault }).problems[row];
	for (const [fault, message] of [
		[stays(({ page, asked }) => page === 'Home' && pages({ asked }) > 1), 'The closed keyboard'],
		[never((phone) => pages(phone) === 3), 'The keyboard opened again'],
		[stays(({ page }) => page === 'Left'), 'The other keyboard'],
		[never((phone) => pages(phone) === 4), 'The keyboard chosen again'],
		[
			changed((state) => {
				for (const view of state.tree.inside) if (view.says === 'Flottant') view.shown = false;
			}),
			'« Flottant »'
		]
	])
		assert.deepEqual(problem(fault), [`${message} never came`]);
	const { read: kept } = typed(t, { fault: never((phone) => pages(phone) === 3) });
	assert.equal(kept('34-gestures-upright-red.png'), 'picture');
	const remade = (fault) => typed(t, { fault }).problems['34-remade'];
	const on = (page, side) => (phone) => phone.page === page && phone.side === side;
	assert.deepEqual(remade(never(on('Remade', false))), [
		'The keyboard of the page made anew, at turn 1 of 5 never came'
	]);
	const { problems, read } = typed(t, {
		fault: stays(
			({ page, asked }) => page === 'Home' && asked.some((line) => line.endsWith('.Remade'))
		)
	});
	assert.deepEqual(problems['34-remade'], [
		'The Home screen without the keyboard, at turn 1 of 5 never came'
	]);
	assert.equal(read('34-remade-red.png'), 'picture');
});

test('a keyboard that comes once and goes, or never stands still, is told too', (t) => {
	let turned = 0;
	const gone = typed(t, {
		// Seen once the screen is turned, then away while the tool waits for it to settle.
		fault: never((phone) => phone.side && phone.shown && ++turned > 1)
	});
	assert.deepEqual(gone.problems['34-gestures-side'], ['The keyboard once turned never came']);
	let moves = 0;
	const moving = typed(t, {
		fault: changed((state) => {
			state.keys.at(-1).place[0] -= ++moves % 5;
		})
	});
	assert.deepEqual(moving.problems['34-remade'], ['A keyboard that stands still never came']);
	const world = phoneInTime(t, {
		fault: (line) => (line.includes('navigation_mode') ? '1\n' : undefined)
	});
	assert.throws(() => world.run(TOOL), { message: 'The bar with gestures never came' });
});

test('a picture is kept with the state the keyboard had on both sides of it', (t) => {
	let asked = 0;
	const { read } = typed(t, {
		// It still moves when the first picture of the run is taken.
		fault: changed((state, phone) => {
			const pictured = phone.asked.filter((line) => line.includes('screencap')).length;
			if (pictured === 0) asked++;
			state.line = pictured === 0 ? 1 : 2;
		})
	});
	assert.ok(asked > 0);
	assert.equal(JSON.parse(read('34-gestures-upright.json')).line, 2);
});

test('a keyboard that comes back over the Home screen after a moment is seen', (t) => {
	const { problems } = typed(t, {
		fault: (line, phone, times) => {
			if (line.endsWith('KEYCODE_HOME')) times.home = times.now;
			const late = phone.page === 'Home' && times.now - times.home >= 1400;
			if (line !== STATE || !late || phone.asked.some((one) => one.endsWith('.Remade')) === false)
				return undefined;
			return said(JSON.stringify({ ...phone.state(), shown: true }));
		}
	});
	assert.deepEqual(
		problems['34-remade'],
		[1, 2, 3, 4, 5].map((i) => `the keyboard came back over the Home screen, at turn ${i} of 5`)
	);
});

test('the controls of a floating keyboard under the bar are named, one or two', (t) => {
	for (const names of [['Déplacer le clavier'], ['Place du clavier', 'Déplacer le clavier']]) {
		const { problems } = typed(t, {
			fault: changed((state, { side }) => {
				for (const view of state.tree.inside)
					if (!side && names.includes(view.says)) view.place[3] = 1950;
			})
		});
		assert.deepEqual(problems['34-gestures-upright'], [
			`under the bar of Android while floating: ${names.join(', ')}`
		]);
	}
});

test('a mistake is corrected upright, whatever apostrophe the keyboard writes', (t) => {
	const { problems, files, rows, phone } = typed(t, {
		env: { ANDROID_CARRY_WORDS: '1' },
		fault: (line, one) => {
			if (line.endsWith('write-french')) one.wasSide = one.side;
			if (line.endsWith('FIELD --es what text')) one.text = one.text.replace("j'", 'j’');
		}
	});
	assert.deepEqual(problems['34-corrected'], []);
	assert.equal(rows.at(-1).text, 'j’ai mangé.');
	assert.equal(phone.wasSide, false);
	assert.equal(phone.asked.at(-2), 'shell wm user-rotation lock 0', 'the next tool finds it so');
	assert.ok(files.includes('34-corrected.png'));
	const never_ = typed(t, {
		env: { ANDROID_CARRY_WORDS: '1' },
		fault: (line, one) =>
			line === STATE && one.wants.includes('write-french')
				? 'Broadcast completed: result=0'
				: undefined
	});
	assert.deepEqual(never_.problems['34-corrected'], ['The keyboard never came']);
});

test('the keyboard is given to the next tool once it stands still', (t) => {
	let shows = 0;
	const { start, phone, box } = opened(t, {
		// It comes late: the third time it is asked for.
		fault: (line) => (line.endsWith('what show') && ++shows < 3 ? said('') : undefined)
	});
	Object.assign(phone, { side: true, shown: false, page: 'Home' });
	const state = start(() => {}, box.at());
	assert.equal(state.insets.navigationBars.bottom, 100, 'it no longer moves');
	assert.equal(phone.side, false);
	assert.deepEqual(phone.slept.slice(-1), [1500]);
});

test('a keyboard that never comes leaves the beginning of what the probe says', (t) => {
	const world = phoneInTime(t, {
		fault: changed((state) => {
			state.keys = [];
			state.told = 'x'.repeat(3000);
		})
	});
	const { exports, console: told } = world.run(TOOL, { main: false });
	assert.throws(() => exports.start(() => {}, world.box.at()), {
		message: 'The keyboard never came'
	});
	const last = told.out.at(-1);
	assert.match(last, /^The probe says: \{"api":34,/);
	assert.equal(last.length, 'The probe says: '.length + 2000);
	assert.ok(fs.existsSync(world.box.at('red.png')));
});

test('a keyboard that came and left at once did not come', (t) => {
	let seen = 0;
	const { start, phone, box } = opened(t, {
		fault: never((one) => one.shown && one.isOurs() && ++seen > 1)
	});
	Object.assign(phone, { shown: false, page: 'Home' });
	assert.throws(() => start(() => {}, box.at()), { message: 'The keyboard never came' });
	assert.ok(seen > 1);
});

test('a text is typed in an empty field', (t) => {
	const { type, look, phone } = opened(t);
	phone.text = 'what was there ';
	assert.equal(type(look(), ['a', 'b', 'c']), 'abc');
});

test('a button of the bar may be a view behind others, or a key', (t) => {
	const { problems, times } = typed(t, {
		fault: changed((state) => {
			const { inside } = state.tree;
			inside.unshift({ says: 'Micro', shown: true, place: [900, 1400, 1000, 1500] });
			const [button] = inside.splice(
				inside.findIndex(({ says }) => says === 'Flottant'),
				1
			);
			state.keys.push({ ...button, sign: '' });
		})
	});
	assert.deepEqual(problems['34-gestures-upright'], []);
	assert.deepEqual(times.pressed.slice(0, 2), ['À une main ou flottant', 'Flottant']);
});

test('a keyboard with one key is a keyboard', (t) => {
	const { look } = opened(t, {
		fault: changed((state) => {
			state.keys = state.keys.slice(0, 1);
		})
	});
	assert.equal(look()?.keys.length, 1);
});
