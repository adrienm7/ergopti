// tools/test/lib/ios-names-checks.cjs

/**
 * ==============================================================================
 * MODULE: iOS Names Checks
 * DESCRIPTION:
 * Holds what Linux says of the files with a screen, which it cannot compile: a name
 * nothing declares, a part the core shows to nobody, an error nobody handles.
 *
 * FEATURES & RATIONALE:
 * 1. They run in test-ios-app.cjs, beside the other checks of the iOS job, on what
 *    Swift wrote once: no Swift is needed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const repoPaths = require('../../lib/repo-paths.cjs');
const {
	heldOf,
	importsOf,
	programsOf,
	strangers,
	unknownOf,
	wrongOf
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
	const internal =
		"'KeyboardDataError' initializer is inaccessible due to 'internal' protection level";
	const untried = "call can throw, but it is not marked with 'try' and the error is not handled";
	assert.deepEqual(
		wrongOf(
			[
				said,
				`/w/WidgetFiles.swift:13:44: error: ${internal}`,
				`/w/WidgetFiles.swift:13:44: error: ${internal}`,
				`/w/WidgetFiles.swift:84:78: error: ${untried}`,
				"/w/HomeView.swift:66:21: error: 'LayoutsView' initializer is inaccessible due to 'private' protection level"
			].join('\n')
		),
		[`WidgetFiles.swift:13: ${internal}`, `WidgetFiles.swift:84: ${untried}`]
	);
	const sources = [
		'import UIKit\n@testable import Core\n@State private var text = ""',
		'import UIKit\n\t@FocusState(a) var isOn: Bool\nvar other = 1'
	];
	assert.deepEqual(importsOf(sources), ['Core', 'UIKit']);
	assert.deepEqual(heldOf(sources), ['$text', '_text', '.$text', '$isOn', '_isOn', '.$isOn']);
	const programs = programsOf(
		fs.readFileSync(repoPaths.abs('ergoptia.ios', 'project.yml'), 'utf8')
	);
	const [app, keyboard, widgets] = programs.map(({ files }) =>
		files.map((file) => path.basename(file))
	);
	assert.equal(programs.length, 3, 'the tests of the project are no program');
	assert.ok(app.includes('HomeView.swift') && app.includes('Store.swift'));
	assert.ok(keyboard.includes('KeyboardViewController.swift') && keyboard.includes('Store.swift'));
	// Store would bring the words and the whole keyboard to a program that has little memory.
	assert.ok(widgets.includes('Statistics.swift') && !widgets.includes('Store.swift'));
	assert.deepEqual(
		programs.map(({ conditions }) => conditions),
		[[], [], ['WIDGETS']]
	);
	const listed = fs
		.readFileSync(repoPaths.abs('ergoptia.ios', 'tests', 'apple-names.txt'), 'utf8')
		.trimEnd()
		.split('\n');
	assert.deepEqual(listed, [...new Set(listed)].toSorted(), 'each name once, in order');
	const swift = fs.readFileSync(repoPaths.abs('tools', 'coverage', 'phones', 'swift.cjs'), 'utf8');
	assert.match(swift, /await checkNames\(path\.join\(built, 'Modules'\)\);/);
}

module.exports = Object.freeze({ checkNames });
