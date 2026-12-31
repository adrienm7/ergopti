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
const { execFileSync } = require('node:child_process');
const fs = require('node:fs');
const path = require('node:path');
const YAML = require('yaml');
const repoPaths = require('../../lib/repo-paths.cjs');
const { beganAt, earlyOf, lostOf, openingsOf, verdictOf } = require('../../lib/ios-openings.cjs');
const { memoryOf } = require('../../lib/ios-memory.cjs');
const { faultsOf, hasNotBegun } = require('../../lib/ios-xcode.cjs');
const { busiestOf, idleOf, quiet, quietOf } = require('../../lib/quiet-mac.cjs');
const { added, tableOf } = require('../../coverage/phones/screens.cjs');
const { heldOf, importsOf, strangers, unknownOf } = require('../../lib/ios-names.cjs');
const {
	BUILD,
	BUNDLES,
	FIGURES,
	PARTS,
	SCREENS,
	readPart,
	readRun,
	screenTestsOf,
	shareOf,
	testsOf
} = require('../../lib/ios-parts.cjs');

/** What the application and its keyboard write in the log, and how a verdict begins. */
const line = (time, said, program = 'Keyboard[36780:193ae]') =>
	`2026-12-30 14:${time} Df ${program} [app.keyboard:keyboard] ${said}`;
const field = (time) => line(time, 'a field waits for a keyboard', 'App[41:c2]');
const start = 'memory at start: 36784 KB, at most 40480 KB';
const ready = 'opening again over color: 1669 ms';
const shown = 'shown on 402.000000 points, 322.000000 high';
const at = (time) => `opening at 2026-12-30 14:${time}`;

/** Each opening is told with how far it went: the first ones as run 52765549495 wrote them. */
function checkOpenings() {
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
	assert.deepEqual(openings.map(verdictOf), [
		`${at('34:33.389')}, asked after 0.0 s, ready after 1.5 s, never shown: iOS kept its own keyboard`,
		`${at('36:32.437')}, asked after 0.0 s, ready after 1.6 s, shown after 4.6 s, it came`,
		`${at('40:00.000')}, iOS never asked for ours`,
		`${at('41:00.000')}, asked after 2.0 s, ready after 3.5 s, never shown: iOS kept its own keyboard`,
		`${at('42:00.000')}, asked after 1.0 s, never ready: it ended, or still works`,
		`${at('43:00.000')}, shown after 0.3 s, it came`
	]);
	assert.equal(lostOf(openings).length, 4);
}

/** A keyboard called back after it was hidden is another opening, as the end of run 52839650263 wrote it. */
function checkHidden() {
	const app = (time, said) => line(time, said, 'App[41:c2]');
	const came = 'a keyboard came, 339 high';
	const hidden = 'memory hidden: 48726 KB, at most 58022 KB';
	const back = openingsOf(
		[
			field('59:14.946'),
			app('59:15.533', 'a keyboard came, 75 high'),
			line('59:15.722', start),
			line('59:15.901', shown),
			app('59:15.953', 'a keyboard came, 397 high'),
			line('59:35.100', hidden),
			app('59:35.403', 'the keyboard left'),
			app('59:40.786', came),
			app('59:40.793', came),
			line('59:40.827', shown),
			app('59:41.283', 'a keyboard came, 414 high'),
			line('59:55.100', hidden),
			app('59:55.283', 'the keyboard left'),
			app('59:57.404', came),
			app('59:57.409', came)
		].join('\n')
	);
	assert.deepEqual(back.map(verdictOf), [
		`${at('59:14.946')}, asked after 0.8 s, shown after 1.0 s, it came`,
		`${at('59:40.786')}, shown after 0.0 s, it came`,
		`${at('59:57.404')}, hidden before, not shown again though iOS said that a keyboard came`
	]);
	assert.deepEqual(lostOf(back), [back[2]]);
	// Called and not shown, our own code is what stopped.
	const stuck = openingsOf(
		[
			app('59:55.283', 'the keyboard left'),
			app('59:57.404', came),
			line('59:57.500', 'memory called: 48726 KB, at most 58022 KB')
		].join('\n')
	);
	assert.deepEqual(stuck.map(verdictOf), [
		`${at('59:57.404')}, called by iOS, never shown: it stopped in what it does before it appears`
	]);
	assert.equal(beganAt(back[2]), Date.parse('2026-12-30T14:59:57.404Z'));
}

/** A screen that turns has iOS say the same while ours stays, as run 52869361115 wrote it; the next field is another. */
function checkTurned() {
	const app = (time, said) => line(time, said, 'App[41:c2]');
	const turned = openingsOf(
		[
			field('18:31.696'),
			line('18:32.375', start),
			line('18:32.517', shown),
			app('18:35.903', 'the keyboard left'),
			app('18:36.096', 'a keyboard came, 343 high'),
			app('18:36.436', 'a keyboard came, 343 high'),
			field('18:40.000')
		].join('\n')
	);
	assert.deepEqual(turned.map(verdictOf), [
		`${at('18:31.696')}, asked after 0.7 s, shown after 0.8 s, it came`,
		`${at('18:36.096')}, ours was there all along: the screen turned`,
		`${at('18:40.000')}, iOS never asked for ours`
	]);
	assert.deepEqual(lostOf(turned), [turned[2]]);
}

/** A runner killed before its first test, as run 52884016559 wrote it, says why and may start again; a test never. */
function checkXcode() {
	const killed =
		'\tKeyboardUITests-Runner (56629) encountered an error (Early unexpected exit, operation never finished bootstrapping - no restart will be attempted. (Underlying Error: Test crashed with signal kill.))';
	const ended = { stdout: 'Resolve Package Graph\n\n', stderr: `Testing failed:\n${killed}\n` };
	assert.equal(faultsOf(ended, 60), `${killed}\nTesting failed:`);
	assert.equal(faultsOf({ stdout: 'a\nb\n\nc\n' }, 2), 'b\nc');
	const broken = { stdout: 'x.swift:1: error: no\nx failed\ny failed', stderr: '' };
	assert.equal(faultsOf(broken, 1), 'x.swift:1: error: no\nx failed');
	assert.ok(hasNotBegun(killed));
	assert.ok(hasNotBegun('The test runner failed to initialize for UI testing.'));
	assert.ok(
		!hasNotBegun(`Test Case '-[A b]' started.\n${killed}`),
		'a test that began has its verdict'
	);
	assert.ok(!hasNotBegun('** TEST EXECUTE FAILED **'));
}

/** What is stopped in a simulator is what no test needs alone, and the busiest programs say whose they are. */
function checkBusiest() {
	const services =
		'12\t0\tcom.apple.mediaanalysisd\n13\t0\tcom.apple.diagnosticd\n-\t0\tcom.apple.apsd';
	assert.deepEqual(idleOf(services), ['com.apple.mediaanalysisd']);
	const runtime = '/Library/Developer/CoreSimulator/Volumes/iOS/RuntimeRoot/usr/libexec';
	const list = ` %CPU    RSS COMM\n138.0 454472 ${runtime}/mediaanalysisd\n 73.2  80288 /usr/libexec/diagnosticd\n  1.0 1 /last`;
	assert.equal(
		busiestOf(list, 3),
		' %CPU    RSS COMM\n138.0 454472 mediaanalysisd, of the simulator\n 73.2  80288 diagnosticd'
	);
}

/** More than one engine after the tests is a keyboard that was closed: what holds it is kept, or why it is not known. */
function checkMemory() {
	const heap = (engines) =>
		`   1   1536  1536.0   KeyboardViewController  Swift   Keyboard\n   ${engines}    448   224.0   WordService   Swift   Keyboard`;
	const measured = (engines, trace) => {
		const [asked, kept, told] = [[], {}, []];
		const answers = {
			pgrep: '595\n',
			footprint: 'phys_footprint: 61 MB\nother',
			'-s': heap(engines),
			'-addresses': '0x105c: KeyboardViewController (1536 bytes)\nnothing else'
		};
		const run = (...args) => {
			asked.push(args.join(' '));
			if (args[1] === 'leaks') return trace();
			return answers[args.find((word) => word in answers)];
		};
		const count = memoryOf('tested', {
			run,
			keep: (name, text) => (kept[name] = text),
			say: (text) => told.push(text)
		});
		return { count, kept, asked, told };
	};
	const one = measured(1);
	assert.equal(one.count, 1);
	assert.deepEqual(Object.keys(one.kept), ['memory-tested', 'heap-tested']);
	assert.equal(one.told[0], 'memory tested: phys_footprint: 61 MB');
	const two = measured(2, () => 'held by iOS');
	assert.equal(two.count, 2);
	assert.equal(two.asked.at(-1), 'sudo leaks --traceTree=0x105c 595');
	assert.equal(two.kept['holders-tested'], 'held by iOS');
	// It ends with 1 when it finds any leak, and has said everything.
	const found = measured(2, () => {
		throw Object.assign(new Error('ended with 1'), { stdout: 'held by a timer' });
	});
	assert.equal(found.kept['holders-tested'], 'held by a timer');
	const silent = measured(2, () => {
		throw new Error('no such tool');
	});
	assert.deepEqual([silent.count, silent.kept['holders-tested']], [2, 'not known: no such tool']);
}

/** What is read before the keys are drawn is told, and both programs write what these checks read. */
function checkEarly() {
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
	assert.match(controller, /super\.viewDidAppear\(animated\)\n\t*Opening\.tell\(\)/);
	for (const said of [
		'log("at start")',
		'log("called")',
		'log("hidden")',
		'notice("shown on ',
		'opening.log(over:'
	])
		assert.ok(controller.includes(said), `the keyboard says ${said}`);
	const watch = read('app', 'KeyboardWatch.swift');
	for (const said of ['a field waits for a keyboard', 'the keyboard left', 'a keyboard came, '])
		assert.ok(watch.includes(`notice("${said}`), `the application says ${said}`);
	assert.doesNotMatch(
		watch.replace(/^\t*#if DEBUG \|\| MEASURED\n[^]*?^\t*#endif$/gm, ''),
		/log\./
	);
	assert.match(read('app', 'KeyboardApp.swift'), /\tKeyboardWatch\.begin\(\)/);
}

/** The parts the workflow runs hold every UI test, once on each device, and the figures. */
function checkParts() {
	const { concurrency, jobs } = YAML.parse(
		fs.readFileSync(repoPaths.abs('github.workflows', 'ios-keyboard.yml'), 'utf8')
	);
	assert.equal(concurrency['cancel-in-progress'], false, 'a run asked by hand goes to its end');
	assert.match(concurrency.group, /inputs\.what && github\.ref \|\| github\.sha \}\}$/);
	const { matrix, ...strategy } = jobs.simulator.strategy;
	assert.deepEqual(strategy, { 'fail-fast': false }, 'a red part stops no other');
	const [figures, screens, intel, apple] = [...matrix.part.matchAll(/'(\[[^']*\])'/g)].map(
		([, list]) => JSON.parse(list)
	);
	assert.deepEqual({ apple, intel }, PARTS);
	assert.deepEqual(figures, [FIGURES], 'the figures can be asked for alone');
	assert.deepEqual(screens, [SCREENS], 'and so can the screens');
	const source = fs.readFileSync(
		repoPaths.abs('ergoptia.ios', 'tests', 'ui', 'KeyboardUITests.swift'),
		'utf8'
	);
	assert.match(source, /openings = slower > 1 \? 3 : 1$/m, 'Apple silicon opens a field once');
	// A question asked while iOS brings the keyboard makes iOS show its own.
	assert.equal(source.match(/\bfield\.tap\(\)/g).length, 1, 'a field is touched by bring alone');
	assert.match(source, /field\.tap\(\)\n\t*_ = XCTWaiter\(\)\.wait\(for: \[shown\]/);
	// iOS folds a keyboard away beside that of the Mac, and then never calls it (run 52904877795).
	assert.match(source, /func bring\([^\n]*\n\t*KeyboardUITests\.keepTheScreenKeyboard\(\)/);
	assert.match(source, /while !inBar\.exists, !more\.exists, !inKeys\.exists, Date\(\) < limit/);
	// A slider under the middle of the screen takes each swipe: the page stood still (run 52904894077).
	assert.ok(!source.includes('.swipeUp()'), 'a page is moved by its margin');
	assert.match(
		source,
		/line\.isHittable && \(!isBelow \|\| line\.frame\.midY < /,
		'nor under the search'
	);
	assert.match(source, /slides = slower > 1 \? 3 : 1$/m, 'Apple silicon drags a slider once');
	assert.equal(source.match(/\.adjust\(/g).length, 1, 'a slider is dragged by slide alone');
	const tests = testsOf(source);
	assert.equal(tests.length, source.match(/\bfunc test/g).length, 'each test is read');
	for (const names of [apple, intel]) {
		const parts = names.map(readPart);
		assert.deepEqual(
			parts.filter(({ device }) => !device).map(({ name }) => name),
			[SCREENS, FIGURES],
			'each once'
		);
		for (const device of ['iphone', 'ipad']) {
			const shares = parts.filter((part) => part.device === device).map((p) => shareOf(tests, p));
			assert.deepEqual(shares.flat().toSorted(), tests.toSorted(), `${device}: each test, once`);
			assert.ok(Math.max(...shares.map((s) => s.length)) - shares.at(-1).length <= 1);
		}
	}
	// Ten tests of the iPad had not ended after 90 minutes of a slow Intel Mac (run 52884016559).
	const slowest = intel.map(readPart).filter(({ device }) => device === 'ipad');
	for (const part of slowest)
		assert.ok(shareOf(tests, part).length <= 8, `${part.name} ends within the time of its job`);
	assert.deepEqual(readRun([BUILD]), { parts: [], builds: true });
	assert.deepEqual(readRun([FIGURES]), { parts: [readPart(FIGURES)], builds: false });
	assert.deepEqual(readRun([SCREENS]), { parts: [readPart(SCREENS)], builds: true });
	assert.deepEqual(readRun([]), { parts: apple.map(readPart), builds: true });
	assert.throws(() => readRun([BUILD, 'ipad']), /no part « build »/);
	for (const name of ['', 'watch', 'iphone-0-of-3', 'iphone-4-of-3', 'iphone-1', 'figures-1-of-2'])
		assert.throws(() => readPart(name), /^Error: no part « /, name);
}

/** Every test that shows a screen is built in a bundle Xcode is asked for, and named as it writes it. */
function checkScreens() {
	const { targets, schemes } = YAML.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.ios', 'project.yml'), 'utf8')
	);
	for (const [bundle, folder] of Object.entries(BUNDLES)) {
		const { type, sources } = targets[bundle];
		assert.equal(type, 'bundle.unit-test');
		assert.ok(sources.some((source) => source.path.endsWith(`/tests/screens/${folder}`)));
		assert.ok(schemes.App.test.targets.includes(bundle), `${bundle} is run`);
		assert.deepEqual(schemes.App.build.targets[bundle], ['test'], `${bundle} is built`);
	}
	const folder = repoPaths.abs('ergoptia.ios', 'tests', 'screens');
	const said = screenTestsOf(folder);
	assert.equal(new Set(said).size, said.length, 'each name says one test');
	for (const name of fs.readdirSync(folder, { recursive: true })) {
		if (!name.endsWith('.swift')) continue;
		const swift = fs.readFileSync(path.join(folder, name), 'utf8');
		const type = path.basename(name, '.swift');
		for (const test of testsOf(swift)) {
			assert.ok(said.includes(`${type} ${test}`), `${name}: ${test} is asked for`);
			assert.match(swift, new RegExp(`^final class ${type}: `, 'm'), 'Xcode names the class');
		}
	}
}

/** A push that reaches the app has a Mac build it, or no one knows that it still can be: run 52920559020. */
function checkBuild() {
	const { jobs } = YAML.parse(
		fs.readFileSync(repoPaths.abs('github.workflows', 'ios-keyboard.yml'), 'utf8')
	);
	const { build, scope } = jobs;
	assert.equal(scope.if, "github.event_name == 'push'");
	assert.equal(build.needs, 'scope');
	assert.equal(
		build.if,
		"${{ !cancelled() && (inputs.what == 'build' || needs.scope.outputs.ios == 'true') }}"
	);
	assert.ok(build.steps.some(({ run }) => run === `npm run test:ios-simulator -- ${BUILD}`));
	const compare = scope.steps.find(({ id }) => id === 'changed').run;
	assert.match(compare, /-z "\$BEFORE" HEAD \| node tools\/lib\/ios-app\.cjs reached \|/);
	const reached = (...files) =>
		execFileSync(process.execPath, [repoPaths.abs('tools.lib', 'ios-app.cjs'), 'reached'], {
			...{ encoding: 'utf8', input: files.map((file) => `${file}\0`).join('') }
		}).trim();
	const screen = repoPaths.rel('ergoptia.ios', 'src', 'app', 'HomeView.swift');
	assert.equal(reached('TODO.md', screen), 'ios=true');
	assert.equal(reached('TODO.md'), 'ios=false');
	assert.equal(reached(), 'ios=false');
}

/** Linux names what the screens use and nothing declares: a page had lost its « kind ». */
function checkNames() {
	const said = [
		"/w/LearnedView.swift:177:7: error: cannot find 'kind' in scope",
		"/w/LearnedView.swift:177:7: error: cannot find 'kind' in scope",
		"/w/LearnedView.swift:9:18: error: cannot find type 'View' in scope; did you mean 'Vim'?",
		"/w/LearnedView.swift:12:1: error: value of type 'A' has no member 'b'",
		'			if kind == .words {'
	].join('\n');
	const unknown = unknownOf(said);
	assert.deepEqual(unknown, [
		{ place: 'LearnedView.swift:177', name: 'kind' },
		{ place: 'LearnedView.swift:9', name: 'View' }
	]);
	assert.deepEqual(strangers(unknown, new Set(['View'])), ['LearnedView.swift:177: kind']);
	const sources = [
		'import UIKit\n@testable import Core\n@State private var text = ""',
		'import UIKit\n\t@FocusState(a) var isOn: Bool\nvar other = 1'
	];
	assert.deepEqual(importsOf(sources), ['Core', 'UIKit']);
	assert.deepEqual(heldOf(sources), ['$text', '_text', '$isOn', '_isOn']);
	const listed = fs
		.readFileSync(repoPaths.abs('ergoptia.ios', 'tests', 'apple-names.txt'), 'utf8')
		.trimEnd()
		.split('\n');
	assert.deepEqual(listed, [...new Set(listed)].toSorted(), 'each name once, in order');
	const swift = fs.readFileSync(repoPaths.abs('tools', 'coverage', 'phones', 'swift.cjs'), 'utf8');
	assert.match(swift, /await checkNames\(path\.join\(built, 'Modules'\)\);/);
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
	const fingers = read('shared', 'BigFingers.swift') + read('core', 'big', 'BigFingers.swift');
	assert.ok(!fingers.includes(clock), 'the big keys read the date of the touch');
	const view = read('shared', 'KeyboardView.swift');
	assert.match(view, /fingers\.land\(touch, [^\n]*, time: touch\.timestamp\)/);
	assert.equal(view.match(/^\t+moment = touch\.timestamp$/gm).length, 3, 'falls, moves and lifts');
	// Where a finger leaves counts: in run 52884016559 the end of a quick slide had no move of its own.
	assert.match(
		view,
		/if fingers\.lift\(touch, [^\n]*, time: touch\.timestamp\) \{ continue \}\n(?:\t+\/\/.*\n)*\t+track\(touch, event\)\n/
	);
	assert.doesNotMatch(view, /at: ProcessInfo[^)\n]*, in:|time: ProcessInfo|time: touched/);
	const controller = read('keyboard', 'KeyboardViewController.swift');
	// A button of the bar is no key: nothing dates it.
	assert.equal(controller.split(`time: ${clock}`).length - 1, 1, 'a key is dated by its touch');
	assert.equal(controller.match(/time: view\.moment\)/g).length, 5);
}

/** A Mac that never had a core to spare is not called calm: what run 52839650263 measured on it read as usual. */
async function checkQuiet() {
	const [every, longest, cores] = [30_000, 120_000, 3];
	const waits = async (...said) => {
		let waited = 0;
		const wait = async (time) => void (waited += time);
		const loads = await quiet({ longest, every, cores, load: () => said.shift() ?? 283, wait });
		return [waited, quietOf(loads, every, cores)];
	};
	assert.deepEqual(await waits(2.5), [0, 'calm after 0 s, load 2.5 for 3 cores']);
	assert.deepEqual(await waits(90, 40, 12, 3), [
		90_000,
		'calm after 90 s, load 90.0, 12.0, 3.0 for 3 cores'
	]);
	assert.deepEqual(await waits(), [
		120_000,
		'the Mac is still busy after 120 s, load 283.0, 283.0, 283.0 for 3 cores'
	]);
}

module.exports = Object.freeze({
	checkBuild,
	checkNames,
	checkEarly,
	checkHidden,
	checkTurned,
	checkXcode,
	checkBusiest,
	checkMemory,
	checkLines,
	checkOpenings,
	checkParts,
	checkQuiet,
	checkScreens,
	checkTouchTimes
});
