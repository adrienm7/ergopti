// tools/test/lib/ios-source-checks.cjs

/**
 * ==============================================================================
 * MODULE: iOS Keyboard Source Checks
 * DESCRIPTION:
 * Holds, without a Mac, two rules of the sources of the keyboard: it asks nothing
 * of the application before it is in its window, where iOS would read what it
 * freed and end it, and it says the figures of its speed in a build made for it.
 *
 * FEATURES & RATIONALE:
 * 1. They run in test-ios-app.cjs, beside the other checks of the iOS job.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');

const read = (...parts) => fs.readFileSync(repoPaths.abs('ergoptia.ios', ...parts), 'utf8');

/** What the keyboard asks of the application, which iOS answers only once the keyboard is in its window. */
const ASKED = ['textDocumentProxy', 'needsInputModeSwitchKey', 'hasFullAccess'];

/** The lines that ask the application without having looked whether it is there. */
function unguardedLines(files) {
	const asks = new RegExp(`\\b(?:${ASKED.join('|')})\\b`);
	return Object.entries(files).flatMap(([name, text]) =>
		text
			.split('\n')
			.filter(
				(line) => asks.test(line.replace(/\/\/.*/, '')) && !/\bisConnected (?:\?|&&) /.test(line)
			)
			.map((line) => `${name}: ${line.trim()}`)
	);
}

/** Nothing is asked of the application before it is connected, wherever the call comes from. */
function checkConnection() {
	const folder = repoPaths.abs('ergoptia.ios', 'src', 'keyboard');
	const files = Object.fromEntries(
		fs.readdirSync(folder).map((name) => [name, read('src', 'keyboard', name)])
	);
	assert.deepEqual(unguardedLines(files), [], 'read proxy, isAllowed or needsGlobe instead');
	const controller = files['KeyboardViewController.swift'];
	for (const name of ASKED)
		assert.equal(controller.split(name).length, 2, `${name} has one reader`);
	// Connected at one place, which waits for the window or for the end of the appearance.
	assert.equal(controller.split('(isCalled, isConnected) = (false, true)').length, 2);
	assert.doesNotMatch(controller, /isConnected = true/);
	const starts = controller.split('\n').filter((line) => /\bbegin\(\)/.test(line));
	assert.deepEqual(
		starts.map((line) => line.trim()),
		[
			'private func begin() {',
			'if isCalled { begin() }',
			'if isCalled, view.window != nil { begin() } else { followGlobe() }'
		]
	);
	const planted = {
		'A.swift': '\t\tmodel.setNeedsGlobe(needsInputModeSwitchKey)\n// textDocumentProxy, said only',
		'B.swift': 'private var isAllowed: Bool { isConnected && hasFullAccess }'
	};
	assert.deepEqual(unguardedLines(planted), [
		'A.swift: model.setNeedsGlobe(needsInputModeSwitchKey)'
	]);
}

/** The keyboard says what those figures read, and the package people receive says nothing. */
function checkMeasured() {
	const [opening, pace, memory] = [
		['src', 'keyboard', 'Opening.swift'],
		['src', 'shared', 'Pace.swift'],
		['src', 'keyboard', 'Memory.swift']
	].map((parts) => read(...parts));
	assert.match(opening, /"opening \\\(which, privacy: \.public\) over \\\(ground, .*\)\) ms"/);
	assert.match(pace, /"pace of .* ms, at most .* ms, .* times"/);
	assert.match(memory, /"memory .* KB, at most .* KB"/);
	assert.match(
		read('src', 'keyboard', 'KeyboardViewController.swift'),
		/log\("two seconds later"\)/
	);
	for (const swift of [opening, pace, memory]) {
		const free = swift.replace(/^\t*#if DEBUG \|\| MEASURED\n[^]*?^\t*#endif$/gm, '');
		assert.doesNotMatch(free, /Store\.log/, 'only a build made for it writes in the log');
	}
	assert.match(read('tools', 'run-simulator.mjs'), /CONDITIONS=\$\(inherited\) MEASURED/);
	// What the typing leaves is kept before its fault is thrown: it is all that says why no keyboard came.
	const typing = read('tools', 'run-simulator.mjs').split("'figures-typing',")[1];
	const thrown = typing.indexOf('throw fault');
	for (const kept of [
		"keyboardLog('figures-typed'",
		'pictures(',
		"diagnose('figures'",
		'figures.json'
	]) {
		const at = typing.indexOf(kept);
		assert.ok(at >= 0 && at < thrown, `${kept} is kept when the typing fails`);
	}
	const diagnosed = /^function diagnose\([^]*?^}$/m.exec(read('tools', 'run-simulator.mjs'))[0];
	for (const kept of ['crashes(name)', '`${name}-keyboard`', '`${name}-lost-${i + 1}.log`'])
		assert.ok(diagnosed.includes(kept), `${kept} is kept of a keyboard that did not come`);
	for (const given of [['project.yml'], ['tools', 'make-ipa.mjs'], ['tools', 'make-project.mjs']])
		assert.doesNotMatch(read(...given), /MEASURED/, given.join('/'));
}

module.exports = { checkConnection, checkMeasured };
