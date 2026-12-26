// tools/test/test-lib-literal-ratchet.cjs

/**
 * ==============================================================================
 * MODULE: Literal Ratchet Engine Test
 * DESCRIPTION:
 * Runs a planted ratchet through every command on planted files and baselines: a
 * rise, a fall, a scoped change, a first baseline and a shrink.
 *
 * ROOT CAUSE ENCODED:
 * Every ratchet of the repository is this engine. A rise it does not see, or a
 * baseline it lets grow, disarms them all at once.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const gitPaths = require('../lib/host/git-paths.cjs');
const repoPaths = require('../lib/repo-paths.cjs');

const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-ratchet-'));
const REPO = repoPaths.REPO_ROOT;
let tracked = [];
const realGitPaths = gitPaths.gitPaths;
gitPaths.gitPaths = (root, args) => {
	assert.deepEqual([root, args], [REPO, ['ls-files', '-z']]);
	return tracked;
};
const ratchet = require('../lib/quality/literal-ratchet.cjs');
gitPaths.gitPaths = realGitPaths;
const rel = (name) => path.relative(REPO, path.join(folder, name)).split(path.sep).join('/');
const plant = (name, text) => {
	fs.mkdirSync(path.dirname(path.join(folder, name)), { recursive: true });
	fs.writeFileSync(path.join(folder, name), text);
	return rel(name);
};
const saved = {
	argv: process.argv,
	scope: process.env.VERIFY_CHANGE_SCOPE,
	log: console.log,
	error: console.error
};
delete process.env.VERIFY_CHANGE_SCOPE;
try {
	// ============================
	// ======= 1/ Its parts =======
	// ============================

	for (const [glob, matching, others] of [
		['a/*.js', ['a/b.js', 'a/.js'], ['a/b/c.js', 'a/bxjs', 'xa/b.js', 'a/b.jsx']],
		['a/**/b', ['a/b', 'a/x/b', 'a/x/y/b'], ['a/xb', 'a/b/c']],
		['a/**', ['a/', 'a/b', 'a/b/c'], ['a', 'b/a/c']],
		['**/x.ts', ['x.ts', 'a/b/x.ts'], ['ax.ts']],
		['a**bc', ['a/x/bc', 'abc'], ['ac', 'a/x/c']],
		['a?c', ['abc'], ['ac', 'a/c', 'abbc']],
		['(a)+[b]{1}^$|\\', ['(a)+[b]{1}^$|\\'], ['aab']]
	]) {
		const pattern = ratchet.globToRegExp(glob);
		for (const file of matching) assert.match(file, pattern, glob);
		for (const file of others) assert.doesNotMatch(file, pattern, glob);
	}

	tracked = [
		'z.js',
		'b/skip/x.js',
		'a.PNG',
		'b.KLC',
		'c.heic',
		'a.js',
		'no-extension',
		'b/one.js',
		...ratchet.BASELINES
	];
	const options = { exemptGlobs: ['b/skip/**'], exemptFiles: ['b/one.js'] };
	assert.deepEqual(ratchet.scannedFiles(options), ['a.js', 'no-extension', 'z.js']);
	assert.deepEqual(ratchet.scannedFiles(options, new Set(['z.js', 'b/one.js', 'new'])), ['z.js']);
	const { BASELINES } = ratchet;
	assert.ok(BASELINES.length > 1);
	for (const file of BASELINES) assert.ok(fs.statSync(path.join(REPO, file)).isFile(), file);
	tracked = [`${repoPaths.rel('tools.lint')}/x.js`];
	assert.deepEqual(ratchet.scannedFiles({ exemptGlobs: ['{tools.lint}/**'], exemptFiles: [] }), []);
	assert.deepEqual(
		ratchet.scannedFiles({ exemptGlobs: [], exemptFiles: ['{tools.lint}/x.js'] }),
		[]
	);

	assert.equal(ratchet.readText(plant('text.txt', 'é\n')), 'é\n');
	assert.equal(ratchet.readText(plant('nul.txt', `${'a'.repeat(8191)}\0`)), null);
	assert.equal(ratchet.readText(plant('first.txt', '\0a')), null);
	assert.equal(ratchet.readText(plant('late.txt', `${'a'.repeat(8192)}\0`)).length, 8193);
	assert.equal(ratchet.readText(rel('absent')), null);
	assert.equal(ratchet.readText(rel('.')), null);
	const realRead = fs.readFileSync;
	fs.readFileSync = () => {
		throw Object.assign(new Error('denied'), { code: 'EACCES' });
	};
	try {
		assert.throws(() => ratchet.readText('x'), /denied/, 'an unreadable file is not an empty one');
	} finally {
		fs.readFileSync = realRead;
	}
	const letters = (_file, text) => {
		const counts = {};
		for (const letter of text.match(/[xy]/g) || []) counts[letter] = (counts[letter] || 0) + 1;
		return counts;
	};
	assert.deepEqual(
		ratchet.countAll([plant('n.txt', 'xxy'), rel('absent'), plant('m.txt', 'none')], letters),
		{ [rel('n.txt')]: { x: 2, y: 1 } }
	);

	const current = {
		up: { x: 2 },
		same: { x: 1 },
		down: { x: 1, y: 0 },
		fresh: { y: 1 },
		b: { x: 9 }
	};
	const baseline = {
		up: { x: 1 },
		same: { x: 1 },
		down: { x: 3, y: 2 },
		gone: { x: 1 },
		b: { x: 1 }
	};
	assert.deepEqual(ratchet.compare(current, baseline), {
		rises: ['b: x 1 -> 9', 'fresh: y 0 -> 1', 'up: x 1 -> 2'],
		falls: ['down: x 3 -> 1', 'down: y 2 -> 0', 'gone: x 1 -> 0']
	});
	assert.deepEqual(ratchet.compare({}, { b: { x: 1 }, a: { x: 1 } }).falls, [
		'a: x 1 -> 0',
		'b: x 1 -> 0'
	]);
	assert.deepEqual(ratchet.compare({}, {}), { rises: [], falls: [] });
	assert.deepEqual(ratchet.shrink(current, baseline), {
		up: { x: 1 },
		same: { x: 1 },
		down: { x: 1 },
		b: { x: 1 }
	});
	assert.deepEqual(ratchet.totals(baseline), { files: 5, total: 9, x: 7, y: 2 });
	assert.deepEqual(ratchet.totals({}), { files: 0, total: 0 });

	// ================================
	// ======= 2/ Its commands ========
	// ================================

	const baselineFile = path.join(folder, 'baseline.json');
	let selfTests = 0;
	const planted = {
		name: 'planted',
		baselineRel: rel('baseline.json'),
		comment: 'why',
		exemptGlobs: [],
		exemptFiles: [],
		count: letters,
		selfTest: () => selfTests++
	};
	const run = (args, change = {}) => {
		const out = [];
		const print = (...parts) =>
			out.push(
				parts.map((part) => (typeof part === 'string' ? part : JSON.stringify(part))).join(' ')
			);
		process.argv = ['node', 'x', ...args];
		console.log = print;
		console.error = print;
		const before = selfTests;
		try {
			ratchet.runCli({ ...planted, ...change });
		} finally {
			console.log = saved.log;
			console.error = saved.error;
		}
		assert.equal(selfTests, before + 1, 'each command proves the gate can fail');
		const code = process.exitCode || 0;
		process.exitCode = 0;
		return { code, text: out.join('\n') };
	};
	const one = plant('one.txt', 'y xx');
	const two = plant('two.txt', 'x');
	tracked = [two, one];
	const stored = () => JSON.parse(fs.readFileSync(baselineFile, 'utf8'));
	const write = (files) => fs.writeFileSync(baselineFile, JSON.stringify({ files }));

	assert.deepEqual(run(['--self-test']), {
		code: 0,
		text: 'planted: self-test passed (planted literals fail the gate).'
	});
	assert.throws(
		() =>
			run([], {
				selfTest: () => {
					selfTests++;
					throw new Error('blind');
				}
			}),
		/blind/
	);
	assert.throws(() => run([]), /ENOENT/, 'a missing baseline is no empty one');
	const written = run(['--init']);
	assert.equal(written.code, 0);
	assert.equal(
		written.text,
		`planted: wrote ${rel('baseline.json')} {"files":2,"total":4,"y":1,"x":3}`
	);
	const counts = [
		[one, { x: 2, y: 1 }],
		[two, { x: 1 }]
	];
	assert.deepEqual(stored(), {
		_comment: 'why',
		totals: { files: 2, total: 4, x: 3, y: 1 },
		files: Object.fromEntries(counts)
	});
	assert.deepEqual(Object.keys(stored().files), [one, two], 'the files are sorted');
	assert.deepEqual(Object.keys(stored().files[one]), ['x', 'y']);
	const firstText = fs.readFileSync(baselineFile, 'utf8');
	assert.ok(firstText.endsWith('}\n') && firstText.includes('\n\t"totals"'));
	assert.throws(() => run(['--init']), /exists; use --shrink/);
	assert.deepEqual(run([]), {
		code: 0,
		text: 'planted: ok {"files":2,"total":4,"y":1,"x":3}'
	});

	plant('two.txt', 'x yy');
	let result = run([]);
	assert.equal(result.code, 1);
	assert.ok(
		result.text.includes('1 new count(s); derive them') &&
			result.text.includes(`\n  ${two}: y 0 -> 2`)
	);
	assert.ok(run([], { riseHint: 'write it so' }).text.includes('write it so'));
	result = run(['--totals']);
	assert.equal(result.code, 1);
	assert.ok(result.text.includes('totals rose for total, y'));
	result = run(['--report']);
	assert.equal(result.code, 0);
	assert.ok(result.text.startsWith('{\n  "baseline": {\n    "files"'), 'a person can read it');
	assert.deepEqual(JSON.parse(result.text), {
		baseline: { files: 2, total: 4, x: 3, y: 1 },
		current: { files: 2, total: 6, x: 3, y: 3 }
	});
	result = run(['--shrink']);
	assert.equal(result.code, 1, 'a shrink never admits a rise');
	assert.deepEqual(stored().files, Object.fromEntries(counts));

	plant('two.txt', 'none');
	result = run([]);
	assert.equal(result.code, 1);
	assert.ok(
		result.text.includes('1 count(s) fell') && result.text.includes(`\n  ${two}: x 1 -> 0`)
	);
	assert.ok(result.text.includes(`${path.basename(__filename)} --shrink`));
	assert.equal(run(['--totals']).code, 0, 'a copy whose files moved holds no more');
	result = run(['--shrink']);
	assert.deepEqual([result.code, result.text.includes('shrank 1 count(s)')], [0, true]);
	assert.deepEqual(stored().files, { [one]: counts[0][1] });
	assert.equal(run([]).code, 0);

	// Moved into two files, the same count is no rise in total.
	write({ [two]: { x: 1 }, [one]: { x: 5, y: 1 } });
	result = run(['--totals']);
	assert.deepEqual([result.code, result.text.startsWith('planted: totals ok')], [0, true]);
	plant('two.txt', 'x');
	write({ [one]: { x: 3, y: 1 } });
	assert.equal(run(['--totals']).code, 0, 'more files hold no more');
	write({ [two]: { x: 1 }, [one]: { x: 5, y: 1 } });
	run(['--shrink']);
	assert.deepEqual(Object.keys(stored().files), [one, two]);
	plant('two.txt', 'none');

	// A kind the baseline never saw starts at zero, and nothing is no rise.
	write({ [one]: { x: 2 } });
	assert.match(run(['--totals']).text, /totals rose for total, y/);
	write({});
	assert.equal(run(['--totals'], { count: () => ({ x: 0 }) }).code, 0);

	// A scoped check reads and compares the changed files only.
	const scope = path.join(folder, 'scope');
	fs.writeFileSync(scope, `${two}\0`);
	process.env.VERIFY_CHANGE_SCOPE = scope;
	write({ [one]: { x: 99 } });
	result = run([]);
	assert.equal(result.code, 0);
	assert.ok(result.text.startsWith('planted: scoped to the 1 changed file(s).'));
	plant('two.txt', 'x');
	assert.equal(run([]).code, 1, 'a changed file is still compared');
	write({ [two]: { x: 5 } });
	assert.match(run([]).text, /1 count\(s\) fell/);
	for (const flag of ['--report', '--totals', '--shrink'])
		assert.ok(!run([flag]).text.includes('scoped'), `${flag} describes the whole tree`);
	fs.rmSync(baselineFile);
	assert.ok(!run(['--init']).text.includes('scoped'));
	assert.equal(stored().totals.files, 2);
	for (const text of ['', two]) {
		fs.writeFileSync(scope, text);
		assert.throws(() => run([]), /not a NUL-terminated path list/);
	}

	// A long report is cut, and its count is not.
	delete process.env.VERIFY_CHANGE_SCOPE;
	const kinds = Object.fromEntries(Array.from({ length: 205 }, (_, index) => [`k${index}`, 1]));
	tracked = [one];
	write({});
	result = run([], { count: () => kinds });
	assert.ok(result.text.includes('205 new count(s)'));
	assert.equal(result.text.split('\n').length, 201);
	write({ [one]: kinds });
	result = run([], { count: () => ({}) });
	assert.ok(result.text.includes('205 count(s) fell'));
	assert.equal(result.text.split('\n').length, 51);
} finally {
	process.argv = saved.argv;
	if (saved.scope === undefined) delete process.env.VERIFY_CHANGE_SCOPE;
	else process.env.VERIFY_CHANGE_SCOPE = saved.scope;
	fs.rmSync(folder, { recursive: true, force: true });
}
console.log(
	'[OK] literal ratchet: a rise and an unwritten fall fail, and a baseline only shrinks.'
);
