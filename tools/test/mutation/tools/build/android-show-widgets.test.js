// tools/test/mutation/tools/build/android-show-widgets.test.js

/**
 * ==============================================================================
 * MODULE: Android Widgets On A Home Screen Tests
 * DESCRIPTION:
 * Runs show-widgets.cjs ({ergoptia.android}/tools) on a scripted phone: every widget
 * is put on a screen in two sizes, and what shows nothing, opens nothing or tells a
 * locked phone's secret is red.
 *
 * ROOT CAUSE ENCODED:
 * On 2026-12-31 the emulated phones were all green with the widgets installed, and not
 * one had been on a screen: no picture showed it.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { scriptedPhone } from './lib/scripted-phone.js';

const ALL = [
	{ id: 'mine', sizes: ['2x2', '4x4'] },
	{ id: 'goal', sizes: ['1x1', '2x2', '4x2'] },
	{ id: 'note', sizes: ['2x2', '4x2'] }
];
/** How many widgets the screen of this phone takes. */
const ROOM = 2;

/** The run on one phone; `held` changes what a widget shows, `fault` answers a command itself. */
function shown(t, { api = 34, held = (one) => one, fault = () => undefined } = {}) {
	const home = { list: [], locked: false, page: '', night: 'no', note: '' };
	const said = (data) => `Broadcast completed: result=1, data="${data}"\n`;
	const widget = (one, i) => {
		const [name, wide, high] = one.split(':');
		const place = [0, i * 100, Number(wide), i * 100 + Number(high)];
		const says = name === 'note' && !home.locked ? home.note : `what ${name} says`;
		const touched = [place, [10, 20, 30, 40]];
		return held({ name, place, drawn: true, says, touched }, home);
	};
	const world = scriptedPhone(t, {
		api,
		fault: (line, phone) => {
			const own = fault(line, home);
			if (own !== undefined) return own;
			const what = / --es what (.+)$/.exec(line)?.[1] ?? '';
			if (what.startsWith('busy:')) return (home.note = what.slice(5)) && said('done');
			if (what.startsWith('show=')) {
				home.list = what.slice(5).split(',').slice(0, ROOM);
				return said(home.list.length);
			}
			if (line.includes('probe.SHELF')) return said(JSON.stringify(home.list.map(widget)));
			if (line.startsWith('shell am start')) home.page = 'Shelf';
			if (line.startsWith('shell input tap')) home.page = 'keyboard.Reglages';
			if (line === 'shell dumpsys activity activities') return `mResumedActivity: ${home.page}\n`;
			if (line.includes('KEYCODE_POWER')) home.locked = true;
			if (line.startsWith('shell locksettings clear')) home.locked = false;
			if (line.includes('uimode')) home.night = line.split(' ').at(-1);
			return phone.answer(line);
		}
	});
	home.app = world.Phone.APP;
	const { console: told, process } = world.run('show-widgets.cjs', {
		fakes: {
			'./make-widgets.cjs': { widgets: () => ALL },
			'./type-on-systems.cjs': world.run('type-on-systems.cjs', { main: false }).exports
		}
	});
	const read = (name) => fs.readFileSync(world.out('widgets', name), 'utf8');
	const has = (name) => fs.existsSync(world.out('widgets', name));
	return { ...world, home, read, has, out: told.out, red: process.exitCode === 1 };
}

test('every widget is on a screen in its smallest and its largest size, by day and by night', (t) => {
	const { out, red, read, has, phone, home, Phone } = shown(t);
	assert.equal(red, false, out.join('\n'));
	const names = ['light-small', 'light-large', 'dark-small', 'dark-large'];
	assert.deepEqual(
		out.slice(1),
		[...names, 'touched', 'button', 'locked'].map((name) => `ok   34-${name}  `)
	);
	for (const name of names) {
		assert.ok(has(`34-${name}-1.png`) && has(`34-${name}-2.png`), 'two screens of two');
		assert.deepEqual(Object.keys(JSON.parse(read(`34-${name}.json`))).sort(), [
			'goal',
			'mine',
			'note'
		]);
	}
	const shows = phone.asked.map((line) => /what show=(.+)$/.exec(line)?.[1]).filter(Boolean);
	assert.equal(shows[0], 'goal:74:74,mine:162:162,note:162:162', 'the smallest of each');
	assert.equal(shows[1], 'note:162:162', 'what the first screen had no room for');
	assert.equal(shows[2], 'goal:338:162,note:338:162,mine:338:338', 'the largest of each');
	assert.ok(
		phone.asked.includes(`shell appwidget grantbind --package ${Phone.APP}.probe --user 0`)
	);
	assert.ok(phone.asked.includes('shell input tap 81 81'), 'the middle of the goal');
	assert.ok(phone.asked.includes('shell input tap 20 30'), 'the button of the composed one');
	assert.deepEqual([home.night, home.locked], ['no', false], 'the phone is left as it was');
});

test('an Android before the night command shows the day alone', (t) => {
	const { out, red, phone } = shown(t, { api: 26 });
	assert.equal(red, false, out.join('\n'));
	assert.ok(!out.some((line) => line.includes('dark')));
	assert.ok(!phone.asked.some((line) => line.includes('uimode')));
});

test('a widget without a picture or without a word is red, and named', (t) => {
	const empty = shown(t, {
		held: (one) => (one.name === 'goal' ? { ...one, drawn: false } : one)
	});
	assert.equal(empty.red, true);
	assert.equal(empty.out[1], 'RED  34-light-small  goal shows nothing');
	assert.equal(empty.out[5], 'RED  34-touched  goal shows nothing');
	assert.ok(empty.has('34-light-small-1.png'), 'its picture is kept');
	const mute = shown(t, { held: (one) => (one.name === 'mine' ? { ...one, says: '' } : one) });
	assert.equal(mute.out[2], 'RED  34-light-large  mine shows nothing');
});

test('a locked phone that still tells the note is red, and is unlocked all the same', (t) => {
	const { out, red, home } = shown(t, {
		held: (one, { note }) => (one.name === 'note' ? { ...one, says: note } : one)
	});
	assert.equal(red, true);
	assert.equal(out.at(-1), 'RED  34-locked  the locked phone shows the note');
	assert.equal(home.locked, false);
	const never = shown(t, { held: (one) => ({ ...one, says: 'nothing yet' }) });
	assert.equal(never.out.at(-1), 'RED  34-locked  the note is not there');
});

test('a touch that opens nothing, a screen without room and a crash are red', (t) => {
	const deaf = shown(t, {
		fault: (line) => (line.startsWith('shell input tap') ? '' : undefined)
	});
	assert.equal(deaf.out[5], 'RED  34-touched  The settings never came');
	const narrow = shown(t, {
		fault: (line) =>
			line.includes('what show=') ? 'Broadcast completed: result=1, data="0"' : undefined
	});
	assert.match(narrow.out[1], /^RED {2}34-light-small {2}no room for goal:74:74$/);
	assert.ok(narrow.has('34-light-small-red.png'));
	const crashed = shown(t, {
		fault: (line, { app }) => (line.startsWith('logcat') ? `ANR in ${app}` : undefined)
	});
	assert.equal(crashed.red, true);
	assert.equal(crashed.out.at(-1), `RED  1 crash(es): ANR in ${crashed.Phone.APP}`);
});
