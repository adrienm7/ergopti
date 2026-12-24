// tools/mutation/ahk-lane.cjs

/**
 * ==============================================================================
 * MODULE: AutoHotkey Mutation Lane
 * DESCRIPTION:
 * Runs the Windows driver's unit tests against one mutant, under Wine.
 *
 * FEATURES & RATIONALE:
 * 1. AutoHotkey has no line hook, so the tests of a mutant are the unit test
 *    files naming the function around it, else those naming one of its file.
 * 2. A test counts only when it passes without any mutant on this host, so a
 *    test Wine cannot pass never kills one.
 * 3. A mutant whose suite prints no plan did not load: it is discarded.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../lib/repo-paths.cjs');
const wine = require('../test/lib/wine-host.cjs');
const { allFiles, runFiles } = require('../test/run-ahk-wine-suite.cjs');

const DEADLINE_MS = 90000;
// A common name is in hundreds of files, and each costs time for every mutant.
const MOST_FILES = 12;
const digest = (value) => createHash('sha256').update(value).digest('hex').slice(0, 16);

/** The names a source file defines at its first levels: functions, methods and classes. */
function definitions(source) {
	const found = [];
	source.split('\n').forEach((text, index) => {
		const match =
			/^\s*(?:static[ \t]+)?([A-Za-z_]\w*)\([^)]*\)\s*(?:\{|=>)/.exec(text) ||
			/^\s*class\s+([A-Za-z_]\w*)/i.exec(text);
		if (match && !/^(?:if|while|for|switch|catch|return|loop)$/i.test(match[1]))
			found.push({ name: match[1], line: index + 1 });
	});
	return found;
}

/** Prepares the lane: opens one desktop per worker. */
async function openAhkLane({ tests, roots }) {
	const root = rel('ergoptia.windows');
	const suite = path.posix.join(root, 'tests');
	const session = wine.openSession(roots.length);
	const chosen = allFiles(path.join(REPO_ROOT, root))
		.filter((file) => file.startsWith('unit/'))
		.map((file) => path.posix.join(suite, file))
		.filter(tests);
	if (chosen.length === 0) throw new Error('the windows lane selects no unit test file');
	const texts = new Map(
		chosen.map((file) => [file, fs.readFileSync(path.join(REPO_ROOT, file), 'utf8')])
	);
	const hashes = new Map([...texts].map(([file, text]) => [file, digest(text)]));
	const naming = new Map();
	const testsNaming = (word) => {
		if (!naming.has(word)) {
			const expression = new RegExp(`(?<![\\w])${word}(?![\\w])`, 'i');
			naming.set(
				word,
				[...texts].filter(([, text]) => expression.test(text)).map(([file]) => file)
			);
		}
		return naming.get(word);
	};
	const defined = new Map();
	const green = new Map();
	const launch = async (worker, files) => {
		const result = await runFiles(
			session,
			session.desktops[worker],
			path.join(roots[worker], suite),
			files.map((file) => path.posix.relative(suite, file)),
			null,
			Date.now() + DEADLINE_MS
		);
		return result;
	};
	const passed = (result) =>
		new Set(result.tests.filter((test) => test.status === 'pass').map((test) => test.test));

	return {
		hashOf: (file) => hashes.get(file),
		loads: (list) => list.map(() => true),
		select(paths, mutant) {
			const [file] = paths;
			if (!defined.has(file))
				defined.set(file, definitions(fs.readFileSync(path.join(REPO_ROOT, file), 'utf8')));
			const names = defined.get(file);
			const around = names.filter(({ line }) => line <= mutant.line).at(-1);
			const near = around ? testsNaming(around.name) : [];
			if (near.length > 0) return near.slice(0, MOST_FILES);
			return [...new Set(names.flatMap(({ name }) => testsNaming(name)))].slice(0, MOST_FILES);
		},
		/** Measures, before any mutant, which tests of a selection pass here. */
		async baseline(worker, testFiles) {
			const key = testFiles.join('\n');
			if (!green.has(key)) green.set(key, launch(worker, testFiles).then(passed));
			return green.get(key);
		},
		async judge(worker, testFiles, expected) {
			const result = await launch(worker, testFiles);
			if (result.stopped) return { state: 'timeout', tests: testFiles };
			if (result.tests.length === 0) return { state: 'invalid', tests: testFiles };
			const now = passed(result);
			const lost = [...expected].some((name) => !now.has(name));
			return { state: lost ? 'killed' : 'survived', tests: testFiles };
		},
		dispose: () => session.dispose()
	};
}

module.exports = { openAhkLane };
