// tools/mutation/node-checks.cjs

/**
 * ==============================================================================
 * MODULE: Checks of the Node Mutation Lane
 * DESCRIPTION:
 * The checks that can judge a mutant of a Node script: every check the feature
 * suites run with Node here, and the test files not registered yet.
 *
 * FEATURES & RATIONALE:
 * 1. A thousand checks exist and most never come near a given script, so only
 *    those whose files name it, directly or through the files they name, are
 *    measured. A name is enough: a check that starts a script as a child
 *    process names it without requiring it.
 * 2. A test written a minute ago judges before its registration is committed.
 * 3. A check registered with a pattern is run file by file.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { rel } = require('../lib/repo-paths.cjs');
const { loadInventory } = require('../test/lib/js-feature-inventory.cjs');
const { expectedSeconds } = require('../test/lib/unit-durations.cjs');

const SCRIPT = /\.[cm]?js$/;
const PATTERN = /[*?{[]/;
const EXTENSION = /\.[cm]?js\b/g;
const NAME_LENGTH = 100;
const COMMENT_LINE = /^\s*(?:\*|\/\/|\/\*).*$/gm;
const TEST_NAME = /^(?:test-.*|.*\.test)\.[cm]?js$/;
const NODE_COMMANDS = ['node', '$NODE_EXECUTABLE'];

/** The name of a script without its folder and extension. */
const stem = (file) => path.posix.basename(file).replace(SCRIPT, '');

/**
 * The commands a registered one is run as: itself, or one for each file its patterns name.
 * No script has the name of a pattern, and a mutant is quicker to judge by one file than by all.
 */
function startedApart(args, files) {
	if (!args.some((argument) => SCRIPT.test(argument) && PATTERN.test(argument))) return [args];
	const flags = args.filter((argument) => !SCRIPT.test(argument));
	return args
		.filter((argument) => SCRIPT.test(argument))
		.flatMap((pattern) => files.filter((file) => path.posix.matchesGlob(file, pattern)))
		.map((file) => [...flags, file]);
}

/**
 * Lists the checks run with Node on this platform.
 * @param {string} root Repository root.
 * @param {string[]} files Every file of the tree.
 * @returns {{name: string, args: string[], script: string, exclusive: boolean, seconds: number}[]}
 */
function nodeChecks(root, files) {
	const checks = new Map();
	const add = ({ args, exclusive = false, seconds }) => {
		const script = args.find((argument) => SCRIPT.test(argument));
		const name = args.join(' ');
		if (script && !checks.has(name)) checks.set(name, { name, args, script, exclusive, seconds });
	};
	for (const { id, cmd, args, platforms, exclusive } of loadInventory(root).checks)
		if (NODE_COMMANDS.includes(cmd) && (!platforms || platforms.includes(process.platform))) {
			const started = startedApart(args, files);
			const seconds = expectedSeconds('js', id) / started.length;
			for (const each of started) add({ args: each, exclusive: Boolean(exclusive), seconds });
		}
	const known = new Set([...checks.values()].map(({ script }) => script));
	const folders = [rel('tools.test'), rel('tools', 'optitest')];
	// A lot keeps its tests in a subfolder, behind one registered check that starts them all.
	const mayTest = (file) =>
		folders.some((folder) => file.startsWith(`${folder}/`)) && !file.includes('/fixtures/');
	for (const file of files)
		if (mayTest(file) && TEST_NAME.test(path.posix.basename(file)))
			if (!known.has(file)) add({ args: [file], seconds: 0 });
	return [...checks.values()];
}

/** The script names a text holds, read back from each extension: linear on a minified line. */
function namedScripts(text) {
	const names = new Set();
	for (const { index } of text.matchAll(EXTENSION)) {
		const [name] = /[\w.-]*$/.exec(text.slice(Math.max(0, index - NAME_LENGTH), index));
		if (name) names.add(name);
	}
	return names;
}

/** The scripts of the tree by the script names their text holds. */
function namingScripts(root, files) {
	const naming = new Map();
	for (const file of files.filter((name) => SCRIPT.test(name))) {
		const text = fs.readFileSync(path.join(root, file), 'utf8').replace(COMMENT_LINE, '');
		for (const name of namedScripts(text)) {
			if (!naming.has(name)) naming.set(name, []);
			naming.get(name).push(file);
		}
	}
	return naming;
}

/**
 * Finds the scripts that name a file, directly or through other scripts.
 * @param {string} root Repository root.
 * @param {string[]} files Every file of the tree.
 * @returns {(file: string) => Set<string>} The scripts reaching a file, itself included.
 */
function reachingScripts(root, files) {
	const naming = namingScripts(root, files);
	return (file) => {
		const reached = new Set([file]);
		for (const current of reached)
			for (const next of naming.get(stem(current)) || []) reached.add(next);
		return reached;
	};
}

module.exports = { nodeChecks, reachingScripts };
