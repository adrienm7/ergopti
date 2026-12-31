// tools/test/lib/ios-screen-checks.cjs

/**
 * ==============================================================================
 * MODULE: iOS Screen Checks
 * DESCRIPTION:
 * Holds, without a Mac, what the files with a screen say and use: their names, the
 * tests that show them, the lines those ran, the date of a touch and the backups.
 *
 * FEATURES & RATIONALE:
 * 1. They run in test-ios-app.cjs, beside the other checks of the iOS job.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const YAML = require('yaml');
const repoPaths = require('../../lib/repo-paths.cjs');
const { added, tableOf } = require('../../coverage/phones/screens.cjs');
const { CHOOSES, backupFaults } = require('../../lib/ios-backups.cjs');
const {
	heldOf,
	importsOf,
	strangers,
	unknownOf,
	versionOf,
	checkSwift
} = require('../../lib/ios-names.cjs');
const { BUNDLES, screenTestsOf, testsOf } = require('../../lib/ios-parts.cjs');

const read = (...parts) => fs.readFileSync(repoPaths.abs('ergoptia.ios', ...parts), 'utf8');

/** Every test that shows a screen is built in a bundle Xcode is asked for, and named as it writes it. */
function checkScreens() {
	const { targets, schemes } = YAML.parse(
		fs.readFileSync(repoPaths.abs('ergoptia.ios', 'project.yml'), 'utf8')
	);
	for (const [bundle, folder] of Object.entries(BUNDLES)) {
		const { type, sources } = targets[bundle];
		assert.equal(type, 'bundle.unit-test');
		assert.ok(sources.some((source) => source.path.endsWith(`/tests/screens/${folder}`)));
		assert.ok(schemes.Screens.test.targets.includes(bundle), `${bundle} is run`);
		assert.deepEqual(schemes.Screens.build.targets[bundle], ['test'], `${bundle} is built`);
		assert.ok(!(bundle in schemes.App.build.targets), `${bundle} stops no test of the keyboard`);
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

/** Linux names what the screens use and nothing declares: a page had lost its « kind ». */
function checkNames() {
	const said = [
		"/w/LearnedView.swift:177:7: error: cannot find 'kind' in scope",
		"/w/LearnedView.swift:177:7: error: cannot find 'kind' in scope",
		"/w/LearnedView.swift:9:18: error: cannot find type 'View' in scope; did you mean 'Vim'?",
		"/w/TipsBar.swift:12:1: error: value of type 'TipsBar' has no member 'bounds'",
		"/w/TipsBar.swift:159:63: error: type 'Look' has no member 'name'",
		'			if kind == .words {'
	].join('\n');
	const unknown = unknownOf(said);
	assert.deepEqual(unknown, [
		{ place: 'LearnedView.swift:177', name: 'kind' },
		{ place: 'LearnedView.swift:9', name: 'View' },
		{ place: 'TipsBar.swift:12', name: '.bounds' },
		{ place: 'TipsBar.swift:159', name: '.name' }
	]);
	assert.deepEqual(strangers(unknown, new Set(['View', '.bounds'])), [
		'LearnedView.swift:177: kind',
		'TipsBar.swift:159: .name'
	]);
	const sources = [
		'import UIKit\n@testable import Core\n@State private var text = ""',
		'import UIKit\n\t@FocusState(a) var isOn: Bool\nvar other = 1'
	];
	assert.deepEqual(importsOf(sources), ['Core', 'UIKit']);
	assert.throws(
		() => checkSwift("<unknown>:0: error: unknown argument: '-solver-scope-threshold=20000'"),
		/unknown argument: '-solver.*accepted: 6\.2\.4, .* https:\/\/www\.swift\.org\//
	);
	checkSwift(said);
	assert.equal(versionOf(), '6', 'as Xcode builds it');
	assert.deepEqual(heldOf(sources), ['$text', '_text', '$isOn', '_isOn']);
	const listed = fs
		.readFileSync(repoPaths.abs('ergoptia.ios', 'tests', 'apple-names.txt'), 'utf8')
		.trimEnd()
		.split('\n');
	assert.deepEqual(listed, [...new Set(listed)].toSorted(), 'each name once, in order');
	const swift = fs.readFileSync(repoPaths.abs('tools', 'coverage', 'phones', 'swift.cjs'), 'utf8');
	assert.match(
		swift,
		/const \{ suite, modules \} = productsOf\(built\);\n\tawait checkNames\(modules\);/
	);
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

/** iOS backs up what was asked of each folder, or the run on the simulators fails. */
function checkBackups() {
	const said = (folder, is, asked = is) =>
		`Keyboard: [app:keyboard] backup.${folder}.${is}.${asked}`;
	const whole = [
		...[said('own', true), said('group', true), said('apart', false), 'a line of iOS'],
		...[said('own', false), said('group', false), said('apart', false)]
	];
	const faults = (...lines) => backupFaults(lines.join('\n'));
	assert.deepEqual(faults(...whole), []);
	assert.equal(faults('').length, 5, 'a silent log proves nothing');
	assert.deepEqual(faults(...whole.slice(0, 5), whole[6]), ['group: never asked false']);
	assert.deepEqual(faults(...whole, said('apart', true, false)), [
		'apart: taken is true, asked false'
	]);
	// A part of the tests that makes no choice proves none, and still refuses a wrong answer.
	assert.deepEqual(backupFaults('', ['testOther']), []);
	assert.deepEqual(backupFaults(said('own', false, true), ['testOther']), [
		'own: taken is false, asked true'
	]);
	assert.ok(read('tests', 'ui', 'KeyboardUITests.swift').includes(`func ${CHOOSES}()`), CHOOSES);
	assert.match(
		read('src', 'shared', 'Store.swift'),
		/#if DEBUG\n[^#]*"backup\.\\\(folder\.rawValue, privacy: \.public\)\.\\\(taken, [^)]*\)\.\\\(asked, /
	);
	assert.match(
		read('src', 'core', 'SystemBackup.swift'),
		/case own\n[^}]*case group\n[^}]*case apart\n/
	);
}

module.exports = Object.freeze({
	checkBackups,
	checkLines,
	checkNames,
	checkScreens,
	checkTouchTimes
});
