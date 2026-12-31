// tools/test/mutation/tools/build/android-compare-keyboards.test.js

/**
 * ==============================================================================
 * MODULE: Android Keyboards Compared Tests
 * DESCRIPTION:
 * Runs compare-keyboards.cjs ({ergoptia.android}/tools) on a scripted phone whose
 * keyboards do each thing well or badly: what is counted, and when ours is red.
 *
 * ROOT CAUSE ENCODED:
 * Our keyboard is only judged against that of Android on the same phone. When no
 * keyboard was seen at all, both failed alike, and that must not read as « equal ».
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import { OTHER, scriptedPhone } from './lib/scripted-phone.js';

const TOOL = 'compare-keyboards.cjs';
const UPRIGHT = [40, 100];
/** Where the field is pressed, upright then on its side: in its middle, above any keyboard. */
const PRESSED = { false: '20 28', true: '50 11' };

/** The picture of a screen, the way it is turned: many colors at its foot when a keyboard is there, one without. */
function screen({ shown, side }) {
	const [width, height] = side ? UPRIGHT.toReversed() : UPRIGHT;
	const raw = Buffer.alloc(16 + width * height * 4);
	raw.writeUInt32LE(width, 0);
	raw.writeUInt32LE(height, 4);
	if (shown) for (let i = 0; i < width * height; i++) raw.writeUInt32LE(i % width, 16 + i * 4);
	return raw;
}

const windows = (shown) =>
	`WINDOW MANAGER\n  Window #1 Window{a1 u0 InputMethod}:\n    isOnScreen=true\n    isVisible=${shown}\n`;

/** A comparison; `loses` says whether a keyboard goes away after a command, `fault` answers first. */
function compared(t, { api = 34, loses = () => false, fault = () => undefined } = {}) {
	const world = scriptedPhone(t, {
		api,
		fault: (line, phone) => {
			const own = fault(line, phone);
			if (own !== undefined) return own;
			if (line === 'shell dumpsys window windows') return windows(phone.shown);
			if (line === 'exec-out screencap') return screen(phone);
			// A field that is pressed asks for whichever keyboard is chosen.
			if (line.startsWith('shell input tap')) {
				assert.equal(line, `shell input tap ${PRESSED[phone.side]}`);
				phone.shown = phone.page !== 'Home' && !loses(line, phone);
			}
			if (/rotation.* 1$/.test(line) && loses(line, phone)) phone.shown = false;
			return undefined;
		}
	});
	const systems = world.run('type-on-systems.cjs', { main: false }).exports;
	/** One step of the comparison: a keyboard, or the judgment of those tried. */
	const step = (what) =>
		world.run(TOOL, { argv: [what], fakes: { './type-on-systems.cjs': systems } });
	/** Each step in its turn, as the workflow runs them; what they said, and how the last one ended. */
	const ran = () => {
		const steps = [...WHO, 'judge'].map(step);
		return { process: steps.at(-1).process, out: steps.flatMap(({ console }) => console.out) };
	};
	const read = (name) => fs.readFileSync(world.out('compared', name), 'utf8');
	const kept = (who) => JSON.parse(read(`${who}.json`));
	return { ...world, step, ran, read, kept };
}

const WHO = ['android', 'ours', 'bare'];
const DEEDS = [
	'leaves the Home screen free, on its side',
	'opens again, on its side',
	'stays with a page that turns',
	'stays with a page made anew',
	'opens upright',
	'opens anew'
];
const all = Object.fromEntries(DEEDS.map((deed) => [deed, { good: 8, tried: 8 }]));

test('a keyboard as good as that of Android passes, and the phone is left upright', (t) => {
	const { ran, read, kept, phone, Phone } = compared(t, {
		fault: (line) => {
			if (line === 'shell dumpsys input_method')
				return 'mInputShown=true\nnoise\nmStartInputHistory:\n  a field\n';
			return line === 'shell dumpsys window' ? 'imeControlTarget=x\nother\n' : undefined;
		}
	});
	const { process, out } = ran();
	assert.equal(process.exitCode, undefined);
	const bare = `${Phone.APP}.probe/probe.Plain`;
	// The barest keyboard only tells what Android itself does to a page made anew.
	const few = { [DEEDS[3]]: { good: 8, tried: 8 }, [DEEDS[5]]: { good: 8, tried: 8 } };
	assert.deepEqual(WHO.map(kept), [
		{ keyboard: OTHER, counts: all, whole: true },
		{ keyboard: Phone.SERVICE, counts: all, whole: true },
		{ keyboard: bare, counts: few, whole: true }
	]);
	assert.equal(out.filter((line) => line.endsWith(': 8 of 8')).length, 14);
	const believed = read('android-believed.txt').split('\n');
	assert.deepEqual(believed.slice(0, 6), [
		'== before the turn',
		...['imeControlTarget=x', 'mInputShown=true', 'mStartInputHistory:', '  a field', '']
	]);
	assert.deepEqual([phone.side, phone.page, phone.shown], [false, 'Field', false]);
	assert.ok(phone.asked.some((line) => line.includes('overlay enable-exclusive')));
});

test('a keyboard lost more often than that of Android is red, and says at what', (t) => {
	const { ran, kept, Phone } = compared(t, {
		loses: (line, { chosen, page }) =>
			chosen !== OTHER && page === 'Remade' && line.includes('rotation')
	});
	const { process, out } = ran();
	assert.equal(process.exitCode, 1);
	assert.deepEqual(out.at(-1), `RED  less often than the keyboard of Android: ${DEEDS[3]}`);
	const { counts: ours } = kept('ours');
	assert.deepEqual(ours[DEEDS[3]], { good: 0, tried: 8 });
	assert.deepEqual(ours[DEEDS[2]], { good: 8, tried: 8 });
});

test('a keyboard that never opened was not tried, which is no success', (t) => {
	const { ran, kept, Phone } = compared(t, {
		loses: (line, { chosen }) => line.includes('tap') && chosen !== OTHER
	});
	const never = [DEEDS[0], DEEDS[2], DEEDS[3]].join(', ');
	assert.throws(ran, { message: `${Phone.SERVICE} never tried: ${never}` });
	const { counts: ours } = kept('ours');
	assert.deepEqual(
		DEEDS.map((deed) => ours[deed]),
		[0, 8, 0, 0, 8, 8].map((tried) => ({ good: 0, tried }))
	);
});

test('a comparison that saw no keyboard, or has none to compare with, is an error', (t) => {
	const blind = compared(t, { loses: (line) => line.includes('tap') });
	assert.throws(blind.ran, {
		message: `${OTHER} does nothing well: the comparison sees no keyboard`
	});
	const alone = compared(t, {
		fault: (line, { keyboards }) => (line.includes('ime list') ? keyboards[1] : undefined)
	});
	assert.throws(alone.ran, /^Error: Android brings no other keyboard among /);
});

test('the windows of Android log what they decide where it can, and a refusal is no red', (t) => {
	const asks = 'shell cmd window logging enable-text';
	const old = compared(t, { api: 33 });
	assert.equal(old.ran().process.exitCode, undefined);
	assert.ok(!old.phone.asked.some((line) => line.startsWith(asks)));
	const refused = compared(t, {
		fault: (line) => (line.startsWith(asks) ? { stderr: 'unknown' } : undefined)
	});
	const { process, out } = refused.ran();
	assert.equal(process.exitCode, undefined);
	assert.match(out[0], /^Android 34 logs no more: adb .* failed \(1\): unknown$/);
});

test('a step nobody named, or a keyboard that was not tried, is an error', (t) => {
	const { step } = compared(t);
	assert.throws(() => step(undefined), { message: 'Say which: android, ours, bare, judge' });
	step('android');
	step('ours');
	assert.throws(() => step('judge'), { message: 'The keyboard « bare » was not wholly tried' });
});
