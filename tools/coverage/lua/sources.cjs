// tools/coverage/lua/sources.cjs

/**
 * ==============================================================================
 * MODULE: Measured Lua Sources
 * DESCRIPTION:
 * Says which Lua files the coverage measures, and which lines and functions of
 * each a test can run.
 *
 * FEATURES & RATIONALE:
 * 1. A module's file is copied into the drivers that mount it (paths.json):
 *    every copy counts for the one file people edit.
 * 2. Each interpreter compiles its own driver: Lua 5.4 the macOS one, LuaJIT
 *    the Linux one, so the lines come from the compiler whose hook records them.
 * 3. An instruction no path reaches is not code a test forgot: Lua 5.4 ends
 *    every function with a return, even after an explicit one.
 * ==============================================================================
 */

'use strict';

const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { mountFiles } = require('../../build/mounts/build-module-mounts.cjs');
const { trackedUnder } = require('../../lib/drivers/driver-files.cjs');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');

const DRIVERS = ['macos', 'linux'];
const TREES = {
	macos: `${rel('ergoptia.macos')}/`,
	linux: `${rel('ergoptia.linux')}/`,
	common: `${rel('ergoptia.shared')}/`
};
const NOT_MEASURED = /\/(?:tests|vendor)\//;
const LISTING_BYTES = 1024 * 1024 * 1024;

const COMPARISONS = /^(?:EQ|LT|LE|EQK|EQI|LTI|LEI|GTI|GEI|TEST|TESTSET)$/;
const ENDS = /^(?:RETURN|RETURN0|RETURN1|TAILCALL)$/;
const JUMPS = /^(?:JMP|TFORPREP)$/;

/**
 * The files to measure, by the file people edit.
 * @returns {{file: string, copies: {path: string, drivers: string[]}[]}[]} Each file with the
 *   places the drivers run it from.
 */
function measuredSources() {
	const sourceOf = new Map(mountFiles().map(({ mount, source }) => [mount, source]));
	const byFile = new Map();
	for (const [tree, prefix] of Object.entries(TREES))
		for (const copy of trackedUnder([prefix])) {
			if (!copy.endsWith('.lua') || NOT_MEASURED.test(copy)) continue;
			const file = sourceOf.get(copy) || copy;
			if (!byFile.has(file)) byFile.set(file, []);
			byFile.get(file).push({ path: copy, drivers: tree === 'common' ? DRIVERS : [tree] });
		}
	return [...byFile]
		.map(([file, copies]) => {
			// A check may run the file people edit instead of a driver's copy.
			const drivers = DRIVERS.filter((driver) =>
				copies.some((copy) => copy.drivers.includes(driver))
			);
			const itself = copies.some((copy) => copy.path === file) ? [] : [{ path: file, drivers }];
			return { file, copies: [...copies, ...itself] };
		})
		.sort((a, b) => (a.file < b.file ? -1 : 1));
}

/** Runs a listing command, or fails with what it said. */
function listing(command, args) {
	const result = spawnSync(command, args, {
		cwd: REPO_ROOT,
		encoding: 'utf8',
		maxBuffer: LISTING_BYTES
	});
	if (result.error) throw new Error(`${command} could not start: ${result.error.message}`);
	if (result.status !== 0) throw new Error(`${command} failed: ${result.stderr}`);
	return result.stdout;
}

/** The lines control reaches in one function luac listed. */
function reachableLines(instructions) {
	const lines = new Set();
	const seen = new Set();
	const pending = [1];
	while (pending.length > 0) {
		const at = pending.pop();
		const instruction = instructions[at - 1];
		if (!instruction || seen.has(at)) continue;
		seen.add(at);
		const { name, line, target } = instruction;
		// Lua 5.4 prepares a variable argument list before it watches the first line.
		if (name !== 'VARARGPREP') lines.add(line);
		// The jump after a comparison runs with it and fires no line of its own.
		if (COMPARISONS.test(name)) pending.push(at + 2, instructions[at].target);
		else if (JUMPS.test(name)) pending.push(target);
		else if (name === 'LFALSESKIP') pending.push(at + 2);
		else if (!ENDS.test(name)) {
			pending.push(at + 1);
			if (target) pending.push(target);
		}
	}
	return lines;
}

/**
 * Reads what `luac -l` prints.
 * @param {string} text Its output for one or more files.
 * @returns {Map<string, {first: number, last: number, lines: Set<number>}[]>} Functions by file.
 */
function readLuacListing(text) {
	const files = new Map();
	for (const block of text.split(/\n(?=(?:main|function) <)/)) {
		const head = /^\s*(?:main|function) <(.*):(\d+),(\d+)> \(/.exec(block);
		if (!head) continue;
		const instructions = [];
		for (const row of block.matchAll(/^\t\d+\t\[(\d+)\]\t(\S+)[^\n;]*(?:; (?:exit )?to (\d+)$)?/gm))
			instructions.push({
				line: Number(row[1]),
				name: row[2],
				target: row[3] ? Number(row[3]) : null
			});
		if (!files.has(head[1])) files.set(head[1], []);
		files.get(head[1]).push({
			first: Number(head[2]),
			last: Number(head[3]),
			lines: reachableLines(instructions)
		});
	}
	return files;
}

/** Reads what luajit_code.lua prints. */
function readLuajitListing(text) {
	const files = new Map();
	let functions = null;
	for (const row of text.split('\n').filter(Boolean)) {
		if (row.startsWith('F ')) {
			functions = [];
			files.set(row.slice(2), functions);
			continue;
		}
		const [first, last, lines] = row.split('\t');
		functions.push({
			first: Number(first),
			last: Number(last),
			lines: new Set(lines.split(',').map(Number))
		});
	}
	return files;
}

/**
 * The functions of some files as a driver's interpreter compiles them.
 * @param {string} driver macos or linux.
 * @param {string[]} files Repository-relative paths.
 * @returns {Map<string, {first: number, last: number, lines: Set<number>}[]>}
 */
function codeOf(driver, files) {
	if (files.length === 0) return new Map();
	if (driver === 'macos') return readLuacListing(listing('luac', ['-l', '-p', '--', ...files]));
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-lua-code-'));
	try {
		const list = path.join(folder, 'files.txt');
		fs.writeFileSync(list, `${files.join('\n')}\n`);
		return readLuajitListing(listing('luajit', [path.join(__dirname, 'luajit_code.lua'), list]));
	} finally {
		fs.rmSync(folder, { recursive: true, force: true });
	}
}

module.exports = { DRIVERS, codeOf, measuredSources };
