// tools/test/lib/ios-screen-checks.cjs

/**
 * ==============================================================================
 * MODULE: iOS Screen Checks
 * DESCRIPTION:
 * Holds, without a Mac, what the files with a screen say and use: their names.
 *
 * FEATURES & RATIONALE:
 * 1. They run in test-ios-app.cjs, beside the other checks of the iOS job.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const repoPaths = require('../../lib/repo-paths.cjs');
const {
	extendedOf,
	heldOf,
	importsOf,
	silentOf,
	strangers,
	triesOf,
	unknownOf
} = require('../../lib/ios-names.cjs');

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
	assert.deepEqual(heldOf(sources), [
		...['$text', '.$text', '_text', '._text'],
		...['$isOn', '.$isOn', '_isOn', '._isOn']
	]);
	// Without a stand-in for Color, Swift read nothing of what a file adds to it; AppModel is our own.
	assert.deepEqual(
		extendedOf(
			['extension Color {\n}\nprivate extension AppModel {\n}'],
			new Set(['Color', 'Text'])
		),
		['Color']
	);
	// Swift told neither « ZStack » nor « Menu »: only the sources say which one is still used.
	assert.deepEqual(
		silentOf(['Menu', 'View', 'ZStack'], new Set(['View']), ['ZStack { drawMenu() }']),
		{ unused: ['Menu'], unread: ['ZStack'] }
	);
	// Swift 6.0.3 stopped at the option it does not know, and no name was read.
	assert.deepEqual(triesOf('  -solver-memory-threshold <value>'), []);
	assert.deepEqual(triesOf('  -solver-scope-threshold=<value>'), ['-solver-scope-threshold=20000']);
	const listed = fs
		.readFileSync(repoPaths.abs('ergoptia.ios', 'tests', 'apple-names.txt'), 'utf8')
		.trimEnd()
		.split('\n');
	assert.deepEqual(listed, [...new Set(listed)].toSorted(), 'each name once, in order');
	const swift = fs.readFileSync(repoPaths.abs('tools', 'coverage', 'phones', 'swift.cjs'), 'utf8');
	assert.match(swift, /await checkNames\(path\.join\(built, 'Modules'\)\);/);
}

module.exports = Object.freeze({ checkNames });
