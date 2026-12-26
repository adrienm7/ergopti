// tools/test/mutation/tools/diagnostics/lib/harness.cjs

/**
 * ==============================================================================
 * MODULE: Diagnostics Mutation Harness
 * DESCRIPTION: Shared fakes for the diagnostics behavioural tests: fresh
 * module loading with stubbed dependencies, owned temporary directories, a fake
 * git and serial XCTest transcripts. Nothing here reaches git or the network.
 * ==============================================================================
 */
'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const childProcess = require('node:child_process');
const { rel, abs } = require('#paths');
const products = require('#products');

// The Swift module still carries the application's former name.
const MODULE = products.manifest.products.app.former.find((entry) => !entry.folder_only).file_stem;
const BUNDLE = `${MODULE}PackageTests.xctest`;
const LAUNCHER = rel('ergoptia.macos', 'launcher');
const SWIFT_TESTS = `${LAUNCHER}/Tests/${MODULE}Tests`;
const SWIFT_SOURCES = `${LAUNCHER}/Sources/${MODULE}`;

// Installed before any source loads, as the sources destructure execFileSync.
// Without an installed fake every command is refused: no test runs a real one.
let commandFake = null;
childProcess.execFileSync = (command, args, options) => {
	if (!commandFake) throw new Error('no fake command installed for ' + command);
	return commandFake(command, args, options);
};

const TOOLS = abs('tools');
/** Each diagnostic's folder, by its name: they are sorted by subject. */
const folders = new Map(
	fs
		.readdirSync(abs('tools', 'diagnostics'), { recursive: true, withFileTypes: true })
		.filter((entry) => entry.isFile())
		.map((entry) => [entry.name, entry.parentPath])
);
const diagnostics = (name) => path.join(folders.get(name), name);
const QUALIFICATION = abs('tools.ci', 'release/dev-release-qualification.cjs');

/** Replaces one resolved module in the require cache with a fake. */
function stubModule(file, exports) {
	const resolved = require.resolve(file);
	require.cache[resolved] = { id: resolved, filename: resolved, loaded: true, exports };
}

/** Loads diagnostics modules anew, so patched child_process members are captured. */
function fresh(name) {
	const prefix = path.join(TOOLS, 'diagnostics') + path.sep;
	for (const key of Object.keys(require.cache))
		if (key.startsWith(prefix)) delete require.cache[key];
	return require(diagnostics(name));
}

/** Creates a temporary directory removed when the test ends. */
function tmp(t) {
	const directory = fs.realpathSync(fs.mkdtempSync(path.join(os.tmpdir(), 'diag-')));
	t.after(() => fs.rmSync(directory, { recursive: true, force: true }));
	return directory;
}

/** Writes a file, creating its parents, and returns its absolute path. */
function write(directory, relative, content) {
	const file = path.join(directory, relative);
	fs.mkdirSync(path.dirname(file), { recursive: true });
	fs.writeFileSync(file, content);
	return file;
}

/** Sets process members or environment variables for one test only. */
function patch(t, object, values) {
	const saved = Object.keys(values).map((key) => [
		key,
		Object.getOwnPropertyDescriptor(object, key)
	]);
	for (const [key, value] of Object.entries(values)) {
		if (object === process.env) {
			if (value === undefined) delete process.env[key];
			else process.env[key] = value;
		} else Object.defineProperty(object, key, { value, configurable: true, writable: true });
	}
	t.after(() => {
		for (const [key, descriptor] of saved) {
			if (descriptor) Object.defineProperty(object, key, descriptor);
			else delete object[key];
		}
	});
}

/** Captures console.log and console.error lines during one test. */
function consoleLines(t) {
	const lines = { log: [], error: [] };
	t.mock.method(console, 'log', (...args) => lines.log.push(args.join(' ')));
	t.mock.method(console, 'error', (...args) => lines.error.push(args.join(' ')));
	return lines;
}

/**
 * Installs a fake git behind child_process.execFileSync for one test.
 * @returns {{calls: object[], state: object}} Recorded calls and editable answers.
 */
function fakeGit(t, state) {
	const calls = [];
	commandFake = (command, args, options) => {
		calls.push({ command, args, options });
		if (command !== 'git') throw new Error('unexpected command ' + command);
		const answer = state.answer(args);
		if (answer instanceof Error) throw answer;
		return answer;
	};
	t.after(() => {
		commandFake = null;
	});
	return { calls, state };
}

/** NUL terminated list, as `git ls-files -z` prints it. */
const zlist = (files) => files.map((file) => file + '\0').join('');

/**
 * Answers the git commands of the source receipts.
 * @param {object} state head, tracked, others (all optional) and refuse(args).
 */
function gitAnswers(state) {
	const under = (file, roots) => roots.some((root) => file === root || file.startsWith(root + '/'));
	return (args) => {
		if (state.refuse && state.refuse(args)) return new Error('git refused');
		if (args[0] === 'rev-parse') return state.head + '\n';
		if (args[0] === 'diff') return '';
		if (args[0] === 'ls-files') {
			const roots = args.slice(args.indexOf('--') + 1);
			if (args.includes('--error-unmatch')) {
				for (const root of roots)
					if (!state.tracked.includes(root)) return new Error('untracked ' + root);
				return '';
			}
			const list = args.includes('--others') ? state.others || [] : state.tracked;
			return zlist(list.filter((file) => under(file, roots)));
		}
		return new Error('unknown git ' + args.join(' '));
	};
}

const SUITE_LINE = (name, state) => `Test Suite '${name}' ${state} at 2026-12-24 10:00:00.000.`;
const COUNT_LINE = (count) =>
	`\t Executed ${count} test${count === 1 ? '' : 's'}, with 0 failures (0 unexpected) in 1.000 (1.001) seconds`;
const caseName = (suite, method) => `-[${MODULE}Tests.${suite} ${method}]`;

/**
 * Builds the serial transcript of one successful selected (or full) XCTest run.
 * @param {object} methods Suite name to method names.
 * @returns {string[]} Lines, ready to be edited then joined.
 */
function run(methods, { root = 'Selected tests', seconds = '0.001', bundle = true } = {}) {
	const total = Object.values(methods).reduce((sum, list) => sum + list.length, 0);
	const lines = [SUITE_LINE(root, 'started')];
	if (bundle) lines.push(SUITE_LINE(BUNDLE, 'started'));
	for (const [suite, list] of Object.entries(methods)) {
		lines.push(SUITE_LINE(suite, 'started'));
		for (const method of list)
			lines.push(
				`Test Case '${caseName(suite, method)}' started.`,
				`Test Case '${caseName(suite, method)}' passed (${seconds} seconds).`
			);
		lines.push(SUITE_LINE(suite, 'passed'), COUNT_LINE(list.length));
	}
	if (bundle) lines.push(SUITE_LINE(BUNDLE, 'passed'), COUNT_LINE(total));
	lines.push(SUITE_LINE(root, 'passed'), COUNT_LINE(total));
	return lines;
}

const text = (lines) => lines.join('\n') + '\n';

/** Every single-line deletion, duplication and swap of a transcript. */
function corruptions(lines) {
	const out = [];
	lines.forEach((line, index) => {
		out.push([`drop ${index} ${line}`, lines.filter((_, i) => i !== index)]);
		out.push([`repeat ${index} ${line}`, lines.flatMap((l, i) => (i === index ? [l, l] : [l]))]);
		if (index + 1 < lines.length && lines[index + 1] !== line) {
			const swapped = [...lines];
			swapped[index] = lines[index + 1];
			swapped[index + 1] = line;
			out.push([`swap ${index} ${line}`, swapped]);
		}
	});
	return out;
}

/** Runs a diagnostics script as its own process with the inherited environment. */
function cli(name, args, { preload = [], env = {}, cwd } = {}) {
	return childProcess.spawnSync(
		process.execPath,
		[...preload.flatMap((file) => ['-r', file]), diagnostics(name), ...args],
		{ encoding: 'utf8', env: { ...process.env, ...env }, cwd }
	);
}

module.exports = {
	MODULE,
	BUNDLE,
	LAUNCHER,
	SWIFT_TESTS,
	SWIFT_SOURCES,
	TOOLS,
	QUALIFICATION,
	diagnostics,
	stubModule,
	fresh,
	tmp,
	write,
	patch,
	consoleLines,
	fakeGit,
	gitAnswers,
	SUITE_LINE,
	COUNT_LINE,
	caseName,
	run,
	text,
	corruptions,
	cli
};
