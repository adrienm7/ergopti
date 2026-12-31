// tools/ci/scope/unit-scope.cjs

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
 *    group added there needs no edit here. Linux also has one row per archive
 *    distribution, which runs every group on that distribution's interpreter.
 * 4. Integration, E2E, Build and Install and launch run whole or not at all
 *    (part-plan.cjs): the Lua integration group's files leave the Unit rows.
 * 5. A row a newer run left red, or no run proves, runs whole beside rows that
 *    run listed files: the scope names those rows apart.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const Features = require('../../test/lib/change-features.cjs');
const { runnerPath } = require('../../lib/drivers/driver-tests.cjs');

const REPO_ROOT = require('../../lib/repo-paths.cjs').REPO_ROOT;
const APP = Features.APP_ROOT;
const FULL = 'full';
const SCOPED = 'scoped';
// The Lua group the Integration stage runs; no Unit row holds it.
const LUA_INTEGRATION_GROUP = 'integration';
// The install lots whose distribution also runs the suite on its own LuaJIT.
const ARCHIVE_LOT = 'archive-install-';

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
 * The Unit row of one listed test file, or null for a Lua integration test.
 * @param {string} lane windows, macos or linux.
 * @param {string} listed The file as a --files list spells it (listedPath).
 * @param {object[]} groups The lane's groups (driverGroups).
 * @returns {string|null}
 */
function rowOfListed(lane, listed, groups) {
	if (lane === 'windows') {
		const relative = listed.toLowerCase();
		const group = groups.find((candidate) => candidate.pattern.test(relative));
		if (!group) throw new Error('No test category declares ' + relative + '.');
		return group.name;
	}
	const group = groups.find(
		(candidate) =>
			candidate.prefixes.length === 0 ||
			candidate.prefixes.some((prefix) => listed.startsWith(prefix))
	);
	return group.name === LUA_INTEGRATION_GROUP ? null : group.name;
}

/** The Unit row of one runnable test file, named from the root of the repository. */
function rowOf(lane, file, groups) {
	return rowOfListed(lane, listedPath(lane, file), groups);
}

/**
 * The listed files one row runs. A runner keeps its group before it reads the list, and
 * the Lua ones refuse a file of another group; a distribution runs every group.
 * @param {string} lane
 * @param {string} row
 * @param {string[]} files Listed test files.
 * @param {object[]} [groups]
 * @returns {string[]}
 */
function filesOfRow(lane, row, files, groups = driverGroups(lane)) {
	if (!groups.some((group) => group.name === row)) return files;
	return files.filter((file) => rowOfListed(lane, file, groups) === row);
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

/**
 * The distribution rows of a lane's Unit stage, in the authored lot order.
 * @param {string} lane
 * @returns {string[]}
 */
function distroRows(lane) {
	if (lane !== 'linux') return [];
	const { loadPlan } = require('./linux-install-matrix.cjs');
	const { metadata } = loadPlan(REPO_ROOT);
	return [
		...new Set(
			Object.values(metadata)
				.filter((lot) => lot.id.startsWith(ARCHIVE_LOT))
				.map((lot) => lot.distro)
		)
	];
}

/** Every row of a lane's Unit stage: its groups, then its distributions. */
function everyRow(lane) {
	return [...allRows(lane), ...distroRows(lane)];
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
	const named = runnerPath(file);
	if (!named.startsWith(base)) throw new Error(file + ' is not below ' + base);
	return named.slice(base.length);
}

/**
 * Why a changed file needs the complete suite of a lane, or null when the tests
 * of its feature, or its own, cover it.
 * @param {string} lane
 * @param {object} record One planImpact file record.
 * @returns {string|null}
 */
function broadReason(lane, record) {
	if (record.kind === 'data') return null;
	if (record.kind !== 'driver' && record.kind !== 'shared')
		return record.file + ' is a ' + record.kind + ' file the lane reads';
	if (Features.isRunnableTest(record.file, lane) || record.features.length > 0) return null;
	return (
		record.file +
		(/\/tests\//.test(record.file)
			? ' is a test harness or support file'
			: ' belongs to no feature')
	);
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
	const shared = plan.files.find((record) => record.full);
	if (plan.full) return full(shared.file + ' (' + shared.reason + ')');
	const own = plan.files.filter((record) => record.lanes.includes(lane));
	const broad = own.map((record) => broadReason(lane, record)).find((reason) => reason !== null);
	if (broad) return full(broad);
	const { tests, unscoped } = select(own.map((record) => record.file));
	// Data no test of this lane reads is Common's to check, not a gap.
	const data = new Set(own.filter((record) => record.kind === 'data').map((record) => record.file));
	const uncovered = unscoped.get(lane).filter((file) => !data.has(file));
	if (uncovered.length > 0) return full(uncovered[0] + ' has no covering test');
	const selected = [...tests.get(lane)].sort();
	if (selected.length === 0 && data.size < own.length) return full('no test covers the change');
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
	return { mode: FULL, reason, rows: everyRow(lane), whole: [], files: [] };
}

/**
 * The scope of a lane whose rows were decided apart.
 * @param {string} lane
 * @param {string[]} whole Rows that run their complete group.
 * @param {string[]} scoped Rows that run the listed files alone.
 * @param {string[]} files
 * @returns {{mode: string, rows: string[], whole: string[], files: string[]}}
 */
function composed(lane, whole, scoped, files) {
	const every = everyRow(lane);
	if (whole.length === every.length) return { ...fullScope(lane), reason: undefined };
	const inOrder = (rows) => every.filter((row) => rows.includes(row));
	return { mode: SCOPED, rows: inOrder([...whole, ...scoped]), whole: inOrder(whole), files };
}

/** A listed test file reaches a runner's command line, so only a plain relative path may. */
function refuseForeignFile(file) {
	if (
		typeof file !== 'string' ||
		!/^[A-Za-z0-9_][A-Za-z0-9_./-]*$/.test(file) ||
		file.includes('..')
	)
		throw new Error('The Unit scope input lists an invalid file: ' + file);
}

/**
 * Reads the Unit scope a lane received as its workflow input.
 * @param {string} lane
 * @param {string} text The input's JSON.
 * @returns {{mode: string, rows: string[], files: string[]}}
 */
function readInput(lane, text) {
	const value = JSON.parse(text);
	const known = everyRow(lane);
	if (!value || typeof value !== 'object' || Array.isArray(value))
		throw new Error('The Unit scope input is not an object.');
	if (JSON.stringify(Object.keys(value).sort()) !== '["files","mode","rows","whole"]')
		throw new Error('The Unit scope input has unknown or missing keys.');
	if (value.mode !== FULL && value.mode !== SCOPED)
		throw new Error('The Unit scope input has an unknown mode: ' + value.mode);
	parseSummary(SCOPED + ':' + value.rows.join(','), known);
	if (
		value.mode === FULL &&
		(value.files.length || value.whole.length || value.rows.join() !== known.join())
	)
		throw new Error('A full Unit scope lists every row and no file.');
	if (value.whole.some((row) => !value.rows.includes(row)))
		throw new Error('The Unit scope runs a row whole that it leaves out.');
	value.files.forEach(refuseForeignFile);
	const groups = driverGroups(lane);
	const isRun = (file) =>
		value.rows.some((row) => filesOfRow(lane, row, [file], groups).length > 0);
	const lost = value.files.find((file) => !isRun(file));
	if (lost !== undefined)
		throw new Error('No Unit row of the scope runs the listed file ' + lost + '.');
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
	if (!everyRow(lane).includes(row)) throw new Error('Unknown ' + lane + ' Unit row: ' + row);
	if (scope.mode === FULL)
		return { run: true, files: '', reason: 'the complete ' + row + ' group runs' };
	if (!scope.rows.includes(row))
		return {
			run: false,
			files: '',
			reason: 'the change impact plan left ' + row + ' out: none of its tests covers the change'
		};
	if (scope.whole.includes(row))
		return { run: true, files: '', reason: 'the complete ' + row + ' group runs' };
	const files = filesOfRow(lane, row, scope.files);
	// Without a list the runner takes the complete group: the plan did not ask for it.
	if (files.length === 0) throw new Error('The Unit scope lists no file for the row ' + row + '.');
	fs.writeFileSync(listFile, files.join('\n') + '\n');
	return {
		run: true,
		files: listFile,
		reason: 'the change impact plan runs ' + files.length + ' listed test file(s) in ' + row
	};
}

if (require.main === module) {
	try {
		const [command, lane, row, listFile] = process.argv.slice(2);
		if (command === 'rows' && ['windows', 'macos', 'linux'].includes(lane) && row === undefined)
			process.stdout.write(JSON.stringify(everyRow(lane)) + '\n');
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
	filesOfRow,
	allRows,
	distroRows,
	everyRow,
	listedPath,
	unitScope,
	fullScope,
	composed,
	summary,
	parseSummary,
	readInput,
	rowDecision
};
