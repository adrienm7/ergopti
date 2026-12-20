// tools/ci/unit-scope.cjs

/**
 * ==============================================================================
 * MODULE: Unit Test Scope
 * DESCRIPTION:
 * Decides, for one native lane of a narrowed CI run, whether its Unit stage
 * runs the complete suite or only the test files of the features a change
 * touches, and which Unit rows hold those files. The change impact planner
 * calls it once per lane; the lanes receive the result as an input and the
 * persisted plan keeps its summary for the verdicts.
 *
 * FEATURES & RATIONALE:
 * 1. The test selection is verify-change's (driverTestScope): the tests of
 *    each touched feature on every OS, each changed test, and the tests that
 *    load a feature's own helpers. There is no second file map.
 * 2. Safety rails: only a change made entirely of feature sources and runnable
 *    tests narrows. A tool, docs or site file a lane reads, a test harness or
 *    support file, a source no feature owns, shared infrastructure, or a
 *    selection that finds no test keeps the complete suite.
 * 3. Rows come from each runner's own grouping (TEST_MODULE_GROUPS of the AHK
 *    framework, module_groups.lua of each Lua driver), read from source, so a
 *    group added there needs no edit here.
 * 4. Integration, E2E, Build and Install and launch never narrow: the Lua
 *    integration group's files leave the Unit rows and run in their stage.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Features = require('../test/lib/change-features.cjs');

const REPO_ROOT = require('../lib/repo-paths.cjs').REPO_ROOT;
const APP = Features.APP_ROOT;
const FULL = 'full';
const SCOPED = 'scoped';
// The Lua group the Integration stage runs; no Unit row holds it.
const LUA_INTEGRATION_GROUP = 'integration';

// ==================================================
// ==================================================
// ======= 1/ Unit rows of each runner ==============
// ==================================================
// ==================================================

/**
 * The AHK test categories, in TEST_MODULE_GROUPS order: name and pattern over
 * the registering file's path below windows/tests/, lower case.
 * @param {string} text test_framework.ahk source.
 * @returns {{name: string, pattern: RegExp}[]}
 */
function parseAhkGroups(text) {
	const block = text.match(/^global TEST_MODULE_GROUPS := \[\n([\s\S]*?)\n\]$/m);
	if (!block) throw new Error('test_framework.ahk declares no TEST_MODULE_GROUPS.');
	const groups = [];
	for (const match of block[1].matchAll(/^\t\["([a-z][a-z0-9-]*)", "([^"]+)"\]/gm))
		groups.push({ name: match[1], pattern: new RegExp(match[2]) });
	if (groups.length === 0) throw new Error('TEST_MODULE_GROUPS lists no category.');
	return groups;
}

/**
 * The Lua module groups, in module_groups.lua order: name and the path
 * prefixes below the driver root; the last group, with none, takes the rest.
 * @param {string} text module_groups.lua source.
 * @returns {{name: string, prefixes: string[]}[]}
 */
function parseLuaGroups(text) {
	const block = text.match(/^M\.GROUPS = \{\n([\s\S]*?)\n\}$/m);
	if (!block) throw new Error('module_groups.lua declares no M.GROUPS.');
	const groups = [];
	for (const match of block[1].matchAll(
		/\{ name = "([a-z_][a-z0-9_]*)", prefixes = \{([^}]*)\} \}/g
	))
		groups.push({
			name: match[1],
			prefixes: [...match[2].matchAll(/"([^"]+)"/g)].map((prefix) => prefix[1])
		});
	if (groups.length === 0 || groups.at(-1).prefixes.length !== 0)
		throw new Error('module_groups.lua must end with a catch-all group.');
	return groups;
}

/** Reads a driver's grouping from its source. */
function driverGroups(lane) {
	const read = (...parts) => fs.readFileSync(path.join(REPO_ROOT, APP, lane, ...parts), 'utf8');
	return lane === 'windows'
		? parseAhkGroups(read('tests', 'test_framework.ahk'))
		: parseLuaGroups(read('tests', 'support', 'module_groups.lua'));
}

/**
 * The Unit row of one runnable test file, or null for a Lua integration test.
 * @param {string} lane windows, macos or linux.
 * @param {string} file Repo-relative runnable test.
 * @param {object[]} groups The lane's groups (driverGroups).
 * @returns {string|null}
 */
function rowOf(lane, file, groups) {
	if (lane === 'windows') {
		const relative = file.slice((APP + '/windows/tests/').length).toLowerCase();
		const group = groups.find((candidate) => candidate.pattern.test(relative));
		if (!group) throw new Error('No test category declares ' + relative + '.');
		return group.name;
	}
	const relative = file.slice((APP + '/' + lane + '/').length);
	const group = groups.find(
		(candidate) =>
			candidate.prefixes.length === 0 ||
			candidate.prefixes.some((prefix) => relative.startsWith(prefix))
	);
	return group.name === LUA_INTEGRATION_GROUP ? null : group.name;
}

/**
 * The every-row list of a lane's Unit stage: every AHK category, or every Lua
 * group but the integration one.
 * @param {string} lane
 * @param {object[]} [groups]
 * @returns {string[]}
 */
function allRows(lane, groups = driverGroups(lane)) {
	return groups.map((group) => group.name).filter((name) => name !== LUA_INTEGRATION_GROUP);
}

// ==================================================
// ==================================================
// ======= 2/ The scope of one lane =================
// ==================================================
// ==================================================

/**
 * The path below a runner's base folder that its --files list spells: below
 * windows/tests/ for AutoHotkey, below the driver root for Lua.
 * @param {string} lane
 * @param {string} file Repo-relative test file.
 * @returns {string}
 */
function listedPath(lane, file) {
	const base = APP + '/' + lane + (lane === 'windows' ? '/tests/' : '/');
	if (!file.startsWith(base)) throw new Error(file + ' is not below ' + base);
	return file.slice(base.length);
}

/**
 * Decides one lane's Unit scope.
 * @param {string} lane windows, macos or linux.
 * @param {{full: boolean, files: object[]}} plan planImpact of the lane's changes.
 * @param {(files: string[]) => {tests: Map<string, Set<string>>, unscoped: Map<string, string[]>}} select
 *   The test selection (verify-change's driverTestScope).
 * @param {object[]} [groups] The lane's groups.
 * @returns {{mode: string, reason: string, rows: string[], files: string[]}}
 */
function unitScope(lane, plan, select, groups = driverGroups(lane)) {
	const full = (reason) => ({ mode: FULL, reason, rows: allRows(lane, groups), files: [] });
	if (plan.full) return full('shared infrastructure or an unclassified path changed');
	for (const record of plan.files) {
		if (!record.lanes.includes(lane)) continue;
		if (record.kind !== 'driver' && record.kind !== 'shared')
			return full(record.file + ' is a ' + record.kind + ' file the lane reads');
		if (Features.isRunnableTest(record.file, lane)) continue;
		if (/\/tests\//.test(record.file) && record.features.length === 0)
			return full(record.file + ' is a test harness or support file');
		if (record.features.length === 0) return full(record.file + ' belongs to no feature');
	}
	const { tests, unscoped } = select(plan.files.map((record) => record.file));
	if (unscoped.get(lane).length > 0) return full(unscoped.get(lane)[0] + ' has no covering test');
	const selected = [...tests.get(lane)].sort();
	if (selected.length === 0) return full('no test covers the change');
	const rows = new Set();
	const files = [];
	for (const file of selected) {
		const row = rowOf(lane, file, groups);
		if (row === null) continue;
		rows.add(row);
		files.push(listedPath(lane, file));
	}
	return {
		mode: SCOPED,
		reason:
			files.length +
			' test file(s) of ' +
			(rows.size ? [...rows].join(', ') : 'no Unit row') +
			' cover the change',
		rows: allRows(lane, groups).filter((row) => rows.has(row)),
		files
	};
}

/**
 * The persisted summary of a scope: "full", or "scoped:" and its rows.
 * @param {{mode: string, rows: string[]}} scope
 * @returns {string}
 */
function summary(scope) {
	return scope.mode === FULL ? FULL : SCOPED + ':' + scope.rows.join(',');
}

/**
 * Reads a persisted summary back.
 * @param {string} value
 * @param {string[]} known The lane's every-row list.
 * @returns {{mode: string, rows: string[]}}
 */
function parseSummary(value, known) {
	if (value === FULL) return { mode: FULL, rows: known.slice() };
	const match = /^scoped:([a-z0-9_,-]*)$/.exec(value);
	if (!match) throw new Error('Invalid unit scope: ' + value);
	const rows = match[1] === '' ? [] : match[1].split(',');
	if (rows.some((row) => !known.includes(row)) || new Set(rows).size !== rows.length)
		throw new Error('Unit scope names an unknown or repeated row: ' + value);
	return { mode: SCOPED, rows };
}

/** The complete scope a lane gets when the run does not narrow. */
function fullScope(lane, reason) {
	return { mode: FULL, reason, rows: allRows(lane), files: [] };
}

/**
 * Reads the Unit scope a lane received as its workflow input.
 * @param {string} lane
 * @param {string} text The input's JSON.
 * @returns {{mode: string, rows: string[], files: string[]}}
 */
function readInput(lane, text) {
	const value = JSON.parse(text);
	const known = allRows(lane);
	if (!value || typeof value !== 'object' || Array.isArray(value))
		throw new Error('The Unit scope input is not an object.');
	if (JSON.stringify(Object.keys(value).sort()) !== '["files","mode","rows"]')
		throw new Error('The Unit scope input has unknown or missing keys.');
	parseSummary(value.mode === FULL ? FULL : SCOPED + ':' + value.rows.join(','), known);
	if (value.mode === FULL && (value.files.length || value.rows.join() !== known.join()))
		throw new Error('A full Unit scope lists every row and no file.');
	for (const file of value.files)
		if (
			typeof file !== 'string' ||
			!/^[A-Za-z0-9_][A-Za-z0-9_./-]*$/.test(file) ||
			file.includes('..')
		)
			throw new Error('The Unit scope input lists an invalid file: ' + file);
	return value;
}

/**
 * The decision of one Unit row: whether it runs, and the --files list it
 * passes when the scope is narrowed (written to listFile).
 * @param {string} lane
 * @param {string} row The row's group.
 * @param {string} text The lane's Unit scope input.
 * @param {string} listFile Where a scoped row's --files list goes.
 * @returns {{run: boolean, files: string, reason: string}}
 */
function rowDecision(lane, row, text, listFile) {
	const scope = readInput(lane, text);
	if (!allRows(lane).includes(row)) throw new Error('Unknown ' + lane + ' Unit row: ' + row);
	if (scope.mode === FULL)
		return { run: true, files: '', reason: 'the complete ' + row + ' group runs' };
	if (!scope.rows.includes(row))
		return {
			run: false,
			files: '',
			reason: 'the change impact plan left ' + row + ' out: none of its tests covers the change'
		};
	fs.writeFileSync(listFile, scope.files.join('\n') + '\n', 'utf8');
	return {
		run: true,
		files: listFile,
		reason: 'the change impact plan runs ' + scope.files.length + ' listed test file(s) in ' + row
	};
}

if (require.main === module) {
	try {
		const [command, lane, row, listFile] = process.argv.slice(2);
		if (command === 'rows' && ['windows', 'macos', 'linux'].includes(lane) && row === undefined)
			process.stdout.write(JSON.stringify(allRows(lane)) + '\n');
		else if (command === 'row' && ['windows', 'macos', 'linux'].includes(lane) && listFile) {
			const decision = rowDecision(lane, row, process.env.UNIT_SCOPE || '', listFile);
			console.error('::notice::Unit row ' + row + ': ' + decision.reason + '.');
			process.stdout.write('run=' + decision.run + '\nfiles=' + decision.files + '\n');
		} else
			throw new Error(
				`Usage: node ${path.relative(REPO_ROOT, __filename)} rows <lane> | row <lane> <row> <list-file>`
			);
	} catch (error) {
		console.error(error.message);
		process.exitCode = 1;
	}
}

module.exports = {
	FULL,
	SCOPED,
	parseAhkGroups,
	parseLuaGroups,
	driverGroups,
	rowOf,
	allRows,
	listedPath,
	unitScope,
	fullScope,
	summary,
	parseSummary,
	readInput,
	rowDecision
};
