// tools/codegen/codegen-module-tests.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Tests of the Modules Codegen
 * DESCRIPTION:
 * Lists for run_all.ahk the AutoHotkey tests that modules of packages/ keep in
 * their own folder (driver-tests.cjs): AutoHotkey loads a file only
 * by a literal #Include, and the path of a module must not be written by hand. A
 * script that runs one of these tests on its own gets a file that loads it alone.
 *
 * USAGE:  node codegen-module-tests.cjs [--check]
 * ==============================================================================
 */

'use strict';

const path = require('node:path');
const { rel, REPO_ROOT } = require('#paths');
const { gitPaths } = require('../lib/host/git-paths.cjs');
const { writeOrCheck } = require('../lib/host/generated-file.cjs');
const { MODULE_TESTS, runnerPath } = require('../lib/drivers/driver-tests.cjs');

const SCRIPT = rel('tools', 'codegen/codegen-module-tests.cjs');
const TESTS = rel('ergoptia.windows', 'tests');
const OUTPUT = MODULE_TESTS;

/** The tests another script than run_all.ahk also loads, by the file that loads one. */
const ALONE = {
	'key_combinations_test.ahk': 'unit/keyboard/engine/key_combinations/test_key_combinations.ahk',
	'process_lease_test.ahk': 'unit/gestures/engine/test_system_actions_process_lease.ahk',
	'terminal_registration_fixtures.ahk':
		'unit/ai/nav_event_owner/terminal/terminal_registration_fixtures.ahk'
};

/** The source of a package no driver mounts, by the file below windows/tests/ that loads it. */
const UNMOUNTED = {
	'unit/core/text/shared_core_adapter.ahk': rel(
		'packages',
		'core/ergopti-core/src/windows/index.ahk'
	)
};

const isTest = ({ name }) => /\/test_[^/]+$/.test(name);

/**
 * The AutoHotkey files of the Windows tests the modules keep. The functions several
 * tests share sit in files of their own, which no test includes: all are loaded.
 * @returns {{file: string, name: string}[]} Tracked file and name below windows/tests/:
 *   the shared files, then the tests, by name.
 */
function moduleTests() {
	return gitPaths(REPO_ROOT, [
		'ls-files',
		'-z',
		'--cached',
		'--others',
		'--exclude-standard',
		'--',
		rel('packages')
	])
		.map((file) => ({ file, named: runnerPath(file) }))
		.filter(({ file, named }) => named !== file && file.endsWith('.ahk'))
		.map(({ file, named }) => ({ file, name: named.slice(TESTS.length + 1) }))
		.sort((left, right) => isTest(left) - isTest(right) || (left.name < right.name ? -1 : 1));
}

/**
 * The text of the file that loads one test.
 * @param {string} output The generated file.
 * @param {string} name The test, below windows/tests/.
 * @returns {string} AutoHotkey source with its byte order mark.
 */
function renderAlone(output, name) {
	const { file } = moduleTests().find((test) => test.name === name);
	return renderLoader(output, file, [
		'; MODULE: One Test A Module Keeps (Windows)',
		'; DESCRIPTION:',
		'; Loads one test kept beside its module, for a script that runs it on its own.'
	]);
}

/**
 * The text of the file that loads a source of a package.
 * @param {string} output The generated file.
 * @param {string} file The source.
 * @param {string[]} header What the file says of itself.
 * @returns {string} AutoHotkey source with its byte order mark.
 */
function renderLoader(output, file, header) {
	return [
		`\uFEFF; tests/${path.posix.relative(TESTS, output)}`,
		'; AUTO-GENERATED from the tests/windows/unit folders of the modules. DO NOT EDIT BY HAND.',
		`; Refresh with: node ${SCRIPT}`,
		'#Requires AutoHotkey v2.0',
		'',
		'; ==============================================================================',
		...header,
		'; ==============================================================================',
		'',
		`#Include %A_LineFile%\\..\\${path.posix.relative(path.posix.dirname(output), file).replaceAll('/', '\\')}`,
		''
	].join('\n');
}

/**
 * The generated file's text.
 * @returns {string} AutoHotkey source with its byte order mark.
 */
function render() {
	const tests = moduleTests();
	const includes = tests.map(
		({ file }) => `#Include ${path.posix.relative(path.posix.dirname(OUTPUT), file)}`
	);
	return [
		'\uFEFF; tests/support/module_tests.ahk',
		'; AUTO-GENERATED from the tests/windows/unit folders of the modules. DO NOT EDIT BY HAND.',
		`; Refresh with: node ${SCRIPT}`,
		'#Requires AutoHotkey v2.0',
		'',
		'; ==============================================================================',
		'; MODULE: Tests the Modules Keep (Windows)',
		'; DESCRIPTION:',
		'; Loads the tests kept beside their module, and names them for --files lists.',
		'; ==============================================================================',
		'',
		// A mutation test's file is not named test_*, and a shared one asked for alone holds none:
		// both are files a list may name, as they are in the driver's own folder.
		'; Whether a module keeps the file a --files entry names.',
		'IsModuleTest(Name) {',
		'\tstatic Names := Map()',
		// One statement per file: AutoHotkey bounds the length of a joined line.
		'\tif Names.Count == 0 {',
		...tests.map(({ name }) => `\t\tNames["${name}"] := true`),
		'\t}',
		'\treturn Names.Has(Name)',
		'}',
		'',
		...includes,
		''
	].join('\n');
}

if (require.main === module) {
	writeOrCheck({ output: OUTPUT, script: SCRIPT, render });
	for (const [name, test] of Object.entries(ALONE)) {
		const output = `${TESTS}/support/${name}`;
		writeOrCheck({ output, script: SCRIPT, render: () => renderAlone(output, test) });
	}
	const header = [
		'; MODULE: A Source No Driver Mounts (Windows)',
		'; DESCRIPTION:',
		'; Loads the source of a package for its tests, before any driver includes it.'
	];
	for (const [name, file] of Object.entries(UNMOUNTED)) {
		const output = `${TESTS}/${name}`;
		writeOrCheck({ output, script: SCRIPT, render: () => renderLoader(output, file, header) });
	}
}

module.exports = Object.freeze({ OUTPUT, render });
