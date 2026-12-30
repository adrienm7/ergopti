// tools/test/lib/ios-simulator-checks.cjs

/**
 * ==============================================================================
 * MODULE: iOS Simulator Suite Checks
 * DESCRIPTION:
 * Holds, without a Mac, what the simulator job says of a keyboard that did not
 * come, and that its parts run every UI test.
 *
 * FEATURES & RATIONALE:
 * 1. They run in test-ios-app.cjs, beside the other checks of the iOS job.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const YAML = require('yaml');
const repoPaths = require('../../lib/repo-paths.cjs');
const { earlyOf, lostOf, openingsOf, verdictOf } = require('../../lib/ios-openings.cjs');
const { added, tableOf } = require('../../coverage/phones/screens.cjs');
const { PARTS, readPart, shareOf, testsOf } = require('../../lib/ios-parts.cjs');

/** Each opening is told with how far it went: the first ones as run 52765549495 wrote them. */
function checkOpenings() {
	const line = (time, said, program = 'Keyboard[36780:193ae]') =>
		`2026-12-30 14:${time} Df ${program} [app.keyboard:keyboard] ${said}`;
	const field = (time) => line(time, 'a field waits for a keyboard', 'App[41:c2]');
	const start = 'memory at start: 36784 KB, at most 40480 KB';
	const ready = 'opening again over color: 1669 ms';
	const shown = 'shown on 402.000000 points, 322.000000 high';
	const openings = openingsOf(
		[
			'Timestamp               Ty Process[PID:TID]',
			line('34:33.389', start),
			line('34:34.870', ready),
			line('36:32.437', start),
			line('36:34.076', ready),
			line('36:36.995', shown),
			field('40:00.000'),
			field('41:00.000'),
			line('41:02.000', start),
			line('41:03.500', ready),
			field('42:00.000'),
			line('42:01.000', start),
			field('43:00.000'),
			line('43:00.250', shown)
		].join('\n')
	);
	const at = (time) => `opening at 2026-12-30 14:${time}`;
	assert.deepEqual(openings.map(verdictOf), [
		`${at('34:33.389')}, asked after 0.0 s, ready after 1.5 s, never shown: iOS had given up waiting`,
		`${at('36:32.437')}, asked after 0.0 s, ready after 1.6 s, shown after 4.6 s, it came`,
		`${at('40:00.000')}, iOS never asked for ours`,
		`${at('41:00.000')}, asked after 2.0 s, ready after 3.5 s, never shown: iOS had given up waiting`,
		`${at('42:00.000')}, asked after 1.0 s, never ready: it ended, or still works`,
		`${at('43:00.000')}, shown after 0.3 s, it came`
	]);
	assert.equal(lostOf(openings).length, 4);
	// The first one is as the run before wrote it: the emojis were read between the views and the drawing.
	const emojis = '1908 emojis of 1923 read in 34 ms';
	const hotstrings = 'read after the drawing in 9 ms: hotstrings 9';
	const early = (...said) => earlyOf(said.map((text) => line('10:01.305', text)).join('\n'));
	assert.deepEqual(early(start, 'built in 225 ms', emojis, ready, shown), [emojis]);
	assert.deepEqual(early(start, hotstrings, ready), [hotstrings]);
	assert.deepEqual(early(start, ready, shown, hotstrings, emojis, start, ready), []);
	// Both programs write what is read above, and the package people receive writes nothing of the application.
	const read = (...parts) =>
		fs.readFileSync(repoPaths.abs('ergoptia.ios', 'src', ...parts), 'utf8');
	const controller = read('keyboard', 'KeyboardViewController.swift');
	for (const said of ['log("at start")', 'notice("shown on ', 'opening.log(over:'])
		assert.ok(controller.includes(said), `the keyboard says ${said}`);
	const watch = read('app', 'KeyboardWatch.swift');
	assert.ok(watch.includes('notice("a field waits for a keyboard")'));
	assert.doesNotMatch(
		watch.replace(/^\t*#if DEBUG \|\| MEASURED\n[^]*?^\t*#endif$/gm, ''),
		/log\./
	);
	assert.match(read('app', 'KeyboardApp.swift'), /\tKeyboardWatch\.begin\(\)/);
}

/** The parts the workflow runs hold every UI test, once on each device, and the figures. */
function checkParts() {
	const { matrix, ...strategy } = YAML.parse(
		fs.readFileSync(repoPaths.abs('github.workflows', 'ios-keyboard.yml'), 'utf8')
	).jobs.simulator.strategy;
	assert.deepEqual(strategy, { 'fail-fast': false }, 'a red part stops no other');
	const [intel, apple] = [...matrix.part.matchAll(/'(\[[^']*\])'/g)].map(([, list]) =>
		JSON.parse(list)
	);
	assert.deepEqual({ apple, intel }, PARTS);
	const source = fs.readFileSync(
		repoPaths.abs('ergoptia.ios', 'tests', 'ui', 'KeyboardUITests.swift'),
		'utf8'
	);
	assert.match(source, /openings = slower > 1 \? 3 : 1$/m, 'Apple silicon opens a field once');
	const tests = testsOf(source);
	assert.equal(tests.length, source.match(/\bfunc test/g).length, 'each test is read');
	for (const names of [apple, intel]) {
		const parts = names.map(readPart);
		assert.equal(parts.filter(({ device }) => !device).length, 1, 'the figures are taken once');
		for (const device of ['iphone', 'ipad']) {
			const shares = parts.filter((part) => part.device === device).map((p) => shareOf(tests, p));
			assert.deepEqual(shares.flat().toSorted(), tests.toSorted(), `${device}: each test, once`);
			assert.ok(Math.max(...shares.map((s) => s.length)) - shares.at(-1).length <= 1);
		}
	}
	for (const name of ['', 'watch', 'iphone-0-of-3', 'iphone-4-of-3', 'iphone-1', 'figures-1-of-2'])
		assert.throws(() => readPart(name), /^Error: no part « /, name);
}

/** A line one part ran is run, whatever the others did; the core and other folders are not counted here. */
function checkLines() {
	const source = (file, ...lines) =>
		[
			`SF:/Users/any/work/apps/ios/src/${file}`,
			...lines.map((x) => `DA:${x}`),
			'end_of_record'
		].join('\n');
	const files = added([
		[
			source('keyboard/Bar.swift', '3,0', '4,0', '7,0', '9,1'),
			source('core/Typist.swift', '1,0')
		].join('\n'),
		[
			source('keyboard/Bar.swift', '3,0', '4,0', '7,2', '9,0'),
			source('app/Home.swift', '1,5')
		].join('\n')
	]);
	assert.deepEqual(tableOf(files).split('\n').slice(2, -1), [
		'| **All** | 2 | 5 | 60 % | |',
		'| keyboard/Bar.swift | 2 | 4 | 50 % | 3-4 |',
		'| app/Home.swift | 0 | 1 | 100 % |  |'
	]);
	assert.throws(() => added([source('core/Typist.swift', '1,0')]), /no screen/);
	const read = (file) =>
		fs.readFileSync(repoPaths.abs('ergoptia.ios', 'src', 'keyboard', file), 'utf8');
	assert.equal(read('KeyboardViewController.swift').match(/RunLines\.keep\(\)/g).length, 2);
	const kept = read('RunLines.swift').replace(/^\t+#if COVERED\n[^]*?^\t+#endif$/gm, '');
	assert.doesNotMatch(kept, /profile_|setFile/, 'only the measured build writes a file');
}

/**
 * A press is as long as the finger stayed, whenever a busy phone handles it: iOS dates each touch. The clock is read for
 * what no finger does, and for what the drawing shows.
 */
function checkTouchTimes() {
	const read = (...parts) =>
		fs.readFileSync(repoPaths.abs('ergoptia.ios', 'src', ...parts), 'utf8');
	const clock = 'ProcessInfo.processInfo.systemUptime';
	const fingers = read('shared', 'BigFingers.swift');
	assert.ok(!fingers.includes(clock), 'the big keys read the date of the touch');
	assert.match(fingers, /time: touch\.timestamp/);
	assert.match(fingers, /\.lifted = touch\.timestamp/);
	const view = read('shared', 'KeyboardView.swift');
	assert.equal(view.match(/^\t+moment = touch\.timestamp$/gm).length, 3, 'falls, moves and lifts');
	assert.doesNotMatch(view, /at: ProcessInfo[^)\n]*, in:|time: ProcessInfo|time: touched/);
	const controller = read('keyboard', 'KeyboardViewController.swift');
	// A button of the bar is no key: nothing dates it.
	assert.equal(controller.split(`time: ${clock}`).length - 1, 1, 'a key is dated by its touch');
	assert.equal(controller.match(/time: view\.moment\)/g).length, 4);
}

module.exports = Object.freeze({ checkLines, checkOpenings, checkParts, checkTouchTimes });
