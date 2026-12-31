// tools/test/mutation/tools/audit/shared-core-inventory.test.js

/**
 * ==============================================================================
 * MODULE: Shared Core Inventory Tests
 * DESCRIPTION:
 * Runs shared-core-inventory.cjs ({tools}/audit) on a small tracked tree: which
 * code it counts for each system, which systems no test guards, and which texts
 * are written twice.
 *
 * ROOT CAUSE ENCODED:
 * The plan of the shared core decides what to move from these figures. A mount
 * counted beside its package, or a test counted as code, sends work to a behavior
 * that is written once.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import { execFileSync } from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import isolatedGit from '../../../lib/isolated-git-env.cjs';
import { REPO, fakeProcess, load, tool } from '../lib/load-source.js';

isolatedGit.isolateProcessGitEnv();

const SCRIPT = tool('audit', 'shared-core-inventory.cjs');
const CATALOGUE = path.join(REPO, tool('audit', 'shared-core', 'behaviors.json'));
// Folders of the planted tree, unlike the real ones.
const APP = 'programs/app';
const SUM = 'libraries/sum';
const GONE = 'libraries/gone';
const PLANS = 'notes/plans';
const FOLDERS = {
	'ergoptia.android': `${APP}/src/android`,
	'docs.plans': PLANS,
	...{ packages: 'libraries', tools: 'scripts' }
};
const SAID = 'The keyboard could not open its file';
const TREE = {
	[`${APP}/src/android/Sum.java`]: `class Sum {\n\n\tString wrong = "${SAID}";\n}\n`,
	[`${APP}/src/android/tests/SumTest.java`]: 'read("sums/vectors.json");\nmore\n',
	[`${APP}/src/android/readme.md`]: 'no code\n',
	[`${APP}/src/linux/sum.lua`]: `local wrong = "${SAID}"\nreturn wrong\n`,
	[`${SUM}/src/sum.lua`]: `local wrong = "${SAID}"\nreturn wrong\n`,
	[`${SUM}/src/sum.js`]: 'one("shorter text");\nother("a_name_of_code_no_reader_sees");\n',
	[`${SUM}/src/skipped.js`]: 'left out by « match »\n',
	[`${SUM}/tests/sums/vectors.json`]: '[]\n',
	[`${SUM}/tests/other/vectors.json`]: '[]\n',
	[`${SUM}/tests/own_cases.json`]: '[]\n',
	'scripts/check.cjs': "require('own_cases.json');\n"
};
const DEFAULTS = {
	shared_defaults: 7,
	literal_reads: [1, 2],
	mismatches: [1],
	constant_reads: [],
	conflicting_ids: [{ id: 'sound', defaults: ['on', 'off'] }]
};
const BEHAVIOR = {
	...{ id: 'sums', title: 'Sums | of numbers' },
	implementations: [
		{ system: 'android', paths: [`${APP}/src/android`] },
		{ system: 'linux', paths: [`${SUM}/src/sum.lua`] },
		{ system: 'web', paths: [`${SUM}/src`], match: 'sum\\.js$' }
	],
	vectors: [`${SUM}/tests/sums/vectors.json`]
};

/** Plants the tree, tracked by Git. */
function plant(t) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'inventory-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	for (const [file, text] of Object.entries(TREE)) {
		fs.mkdirSync(path.dirname(path.join(root, file)), { recursive: true });
		fs.writeFileSync(path.join(root, file), text);
	}
	execFileSync('git', ['init', '-q'], { cwd: root });
	execFileSync('git', ['add', '--all'], { cwd: root });
	return root;
}

/** Runs the command on the tree with a catalogue. */
function run(root, behaviors, args = [], defaults = DEFAULTS) {
	const formatted = [];
	const loaded = load(SCRIPT, {
		process: fakeProcess({ argv: ['node', SCRIPT, ...args] }),
		fakes: {
			child_process: { execFileSync },
			fs: {
				...fs,
				readFileSync: (file, encoding) =>
					file === CATALOGUE ? JSON.stringify({ behaviors }) : fs.readFileSync(file, encoding)
			},
			'../lib/repo-paths.cjs': {
				REPO_ROOT: root,
				expand: (text) => text,
				rel: (id) => FOLDERS[id]
			},
			'../lib/phone-setting-defaults.cjs': { scan: (from) => ({ ...defaults, from }) },
			'../lint/format.cjs': { prettierWrite: (...given) => formatted.push(given) }
		}
	});
	return { formatted, out: loaded.console.out, written: loaded.process.written.join('') };
}

test('each system is counted by its own code, once, and guarded by its own tests', (t) => {
	const root = plant(t);
	const {
		behaviors,
		mounts,
		phone_setting_defaults: defaults
	} = JSON.parse(run(root, [BEHAVIOR], ['--json']).written);
	assert.deepEqual(behaviors, [
		{
			...{ id: 'sums', title: 'Sums | of numbers', lines: 7 },
			languages: ['Java', 'JavaScript', 'Lua'],
			implementations: [
				// Its test and its page of text are no code of the behavior.
				{ system: 'android', languages: { Java: { files: 1, lines: 3 } } },
				{ system: 'linux', languages: { Lua: { files: 1, lines: 2 } } },
				{ system: 'web', languages: { JavaScript: { files: 1, lines: 2 } } }
			],
			vectors: [{ vector: BEHAVIOR.vectors[0], languages: ['Java'], loaders: 1 }],
			unguarded_systems: ['linux', 'web']
		}
	]);
	const copy = path.join(root, `${APP}/src/linux/sum.lua`);
	assert.deepEqual(mounts, { files: 1, bytes: fs.statSync(copy).size });
	assert.equal(defaults.from, root);
});

test('a folder of vectors holds each of its files, told apart by its own folder', (t) => {
	const { vectors: _, ...rest } = BEHAVIOR;
	const behavior = { ...rest, vectors_folder: `${SUM}/tests` };
	const { behaviors } = JSON.parse(run(plant(t), [behavior], ['--json']).written);
	const read = behaviors[0].vectors.map(({ vector, languages }) => [vector, languages]);
	assert.deepEqual(Object.fromEntries(read), {
		[`${SUM}/tests/other/vectors.json`]: [],
		[`${SUM}/tests/own_cases.json`]: ['JavaScript'],
		[`${SUM}/tests/sums/vectors.json`]: ['Java']
	});
	assert.deepEqual(behaviors[0].unguarded_systems, ['linux']);
});

test('only a text a person reads, written in two sources, is written twice', (t) => {
	const { repeated_texts: texts } = JSON.parse(run(plant(t), [BEHAVIOR], ['--json']).written);
	assert.deepEqual(texts, {
		repeated: 1,
		across_languages: 1,
		by_language_pair: { 'Java + Lua': 1 },
		examples: [
			{
				text: SAID,
				files: [`${SUM}/src/sum.lua`, `${APP}/src/android/Sum.java`],
				languages: ['Java', 'Lua']
			}
		]
	});
});

test('the languages that share the most texts come first', (t) => {
	const root = plant(t);
	const others = ['Nothing is saved yet.', 'Everything is saved now.'];
	const words = others.map((text) => `one("${text}");\n`).join('');
	for (const file of ['one.js', 'two.py']) fs.writeFileSync(path.join(root, SUM, file), words);
	execFileSync('git', ['add', '--all'], { cwd: root });
	const { repeated_texts: texts } = JSON.parse(run(root, [BEHAVIOR], ['--json']).written);
	assert.deepEqual(Object.entries(texts.by_language_pair), [
		['JavaScript + Python', 2],
		['Java + Lua', 1]
	]);
	assert.deepEqual(
		texts.examples.map(({ text }) => text),
		[...others, SAID]
	);
});

test('a catalogue that no longer names the tree is refused', (t) => {
	const root = plant(t);
	const wrong = (paths, vectors = []) => [
		{ ...BEHAVIOR, implementations: [{ system: 'linux', paths }], vectors }
	];
	assert.throws(() => run(root, wrong([`${APP}/src/linux/sum.lua`])), {
		message: `sums: ${APP}/src/linux/sum.lua is the mount of ${SUM}/src/sum.lua`
	});
	assert.throws(() => run(root, wrong([GONE])), { message: `sums: ${GONE} names no tracked file` });
	assert.throws(
		() => run(root, wrong([`${SUM}/src`], ['gone.json'])),
		/no tracked vector gone\.json/
	);
});

test('the summary is printed, and the report written where the plan is', (t) => {
	const root = plant(t);
	const summary = ['sums: 7 lines in Java, JavaScript, Lua; no vector on linux, web'];
	const report = path.join(root, `${PLANS}/shared-core/inventory.md`);
	assert.deepEqual(run(root, [BEHAVIOR]).out, summary);
	assert.ok(!fs.existsSync(report));
	const written = run(root, [BEHAVIOR], ['--write']);
	assert.deepEqual(written.out, summary);
	assert.deepEqual(written.formatted, [[[`${PLANS}/shared-core/inventory.md`], root]]);
	const text = fs.readFileSync(report, 'utf8');
	for (const line of [
		'| Sums \\| of numbers | 7 | Java, JavaScript, Lua | android: Java 3; linux: Lua 2; web: JavaScript 2 | 1 | Java | linux, web |',
		'Total: 7 lines over 1 behaviors.',
		'  `sound` (on / off).',
		'  Java + Lua 1.',
		`| ${SAID} | Java, Lua | 2 |`
	])
		assert.ok(text.split('\n').includes(line), `${line}\n${text}`);
});

test('a report says « none » where nothing guards, nothing is unguarded or nothing disagrees', (t) => {
	const root = plant(t);
	const [android] = BEHAVIOR.implementations;
	const report = (behavior) => {
		const { out } = run(root, [behavior], ['--write'], { ...DEFAULTS, conflicting_ids: [] });
		return {
			out,
			text: fs.readFileSync(path.join(root, `${PLANS}/shared-core/inventory.md`), 'utf8')
		};
	};
	const whole = report({ ...BEHAVIOR, implementations: [android] });
	assert.deepEqual(whole.out, ['sums: 3 lines in Java; no vector on none']);
	const row = '| Sums \\| of numbers | 3 | Java | android: Java 3 |';
	assert.ok(whole.text.includes(`\n${row} 1 | Java | none |\n`), whole.text);
	assert.ok(whole.text.includes('read with two different defaults:\n  none.\n'), whole.text);
	const bare = report({ ...BEHAVIOR, implementations: [android], vectors: [] });
	assert.deepEqual(bare.out, ['sums: 3 lines in Java; no vector on android']);
	assert.ok(bare.text.includes(`\n${row} 0 | none | android |\n`), bare.text);
});
