// tools/audit/structure/run-phase2.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Step Runner
 * DESCRIPTION:
 * Applies the steps of {docs}/design/structure-plan.md in order, one commit per
 * step, so the day of phase 2 is one mechanical command. Each step:
 *   1. the derived pins of the tree before the step (repin.cjs --derive-out),
 *      then apply-step.cjs <step> --apply, in a fresh process: the tools
 *      themselves name moved paths, so a step may rewrite the rules the next
 *      one reads;
 *   2. the mechanical follow-ups no rewrite can do: banner widths
 *      (lint-conventions --fix-banners), the formatter (format.cjs --write),
 *      the content pins of the changed files (repin.cjs), the generated
 *      outputs (npm run gen, then npm run codegen) and the folder-bounds
 *      baseline;
 *   3. the step's gates: the strict format and convention lint, then every
 *      --gate command given, run from the repository root;
 *   4. one commit, `refactor(structure): move <step> into its feature folder`.
 * A step that fails a gate stops the run with the tree as the step left it,
 * staged and uncommitted, for the person reading its receipt.
 *
 * SAFETY:
 * Needs ERGOPTI_STRUCTURE_PHASE=2 (the coordinator's go) and a clean tree:
 * every staged path is one this run wrote. It never pushes.
 *
 * USAGE:
 *   ERGOPTI_STRUCTURE_PHASE=2 node <this file>
 *     [--from <step>] [--to <step>] [--gate "<command>"]... [--receipt <file>]
 *     [--no-commit]
 *   <step> is a step key (common, core/logger, gestures, …) as --list prints.
 * ==============================================================================
 */

'use strict';

const { REPO_ROOT: ROOT, expand: repoPath } = require('../../lib/repo-paths.cjs');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync, execFileSync } = require('node:child_process');
const Repin = require('./repin.cjs');
const { pathBatches } = require('./apply-step.cjs');

const APPLY = path.join('tools', 'audit', 'structure', 'apply-step.cjs');
const REPIN = path.join('tools', 'audit', 'structure', 'repin.cjs');
const MAX_SETTLE_ROUNDS = 3;

/**
 * True when `cmd` needs a shell to start: on Windows npm is a .cmd shim, and
 * Node refuses to spawn one without a shell (status null, read as a failure).
 */
function needsShell(cmd, platform = process.platform) {
	return platform === 'win32' && cmd === 'npm';
}

/** Runs a command from the repository root; returns its status and output tail. */
function run(cmd, args, options = {}) {
	const started = Date.now();
	const result = spawnSync(cmd, args, {
		cwd: ROOT,
		encoding: 'utf8',
		maxBuffer: 256 * 1024 * 1024,
		shell: options.shell || needsShell(cmd),
		env: { ...process.env, ...(options.env || {}) }
	});
	const output = `${result.stdout || ''}${result.stderr || ''}`;
	return {
		command: options.shell ? cmd : [cmd, ...args].join(' '),
		status: result.status === null ? -1 : result.status,
		seconds: Math.round((Date.now() - started) / 100) / 10,
		tail: output.split('\n').slice(-40).join('\n'),
		...(options.full ? { output } : {})
	};
}

function git(...args) {
	return execFileSync('git', args, { cwd: ROOT, encoding: 'utf8', maxBuffer: 256 * 1024 * 1024 });
}

/** Stages `paths` in batches a Windows command line can hold. */
function stagePaths(paths) {
	for (const batch of pathBatches(paths)) git('add', '--', ...batch);
}

/** The step keys of today's index, in order. */
function stepKeys() {
	const out = run(process.execPath, [APPLY, '--list']);
	if (out.status !== 0) throw new Error(`apply-step --list failed:\n${out.tail}`);
	return out.tail
		.split('\n')
		.filter(Boolean)
		.map((line) => line.split('\t')[1]);
}

/** Paths changed in the work tree and not staged, plus new untracked files. */
function unstagedPaths() {
	const changed = git('diff', '--name-only', '-z').split('\0').filter(Boolean);
	const added = git('ls-files', '--others', '--exclude-standard', '-z').split('\0').filter(Boolean);
	return { changed, added };
}

function parseArgs(argv) {
	const opts = { gates: [], from: null, to: null, receipt: null, commit: true };
	for (let i = 0; i < argv.length; i++) {
		const a = argv[i];
		if (a === '--from') opts.from = argv[++i];
		else if (a === '--to') opts.to = argv[++i];
		else if (a === '--gate') opts.gates.push(argv[++i]);
		else if (a === '--receipt') opts.receipt = argv[++i];
		else if (a === '--no-commit') opts.commit = false;
		else throw new Error(`unknown argument ${a}`);
	}
	return opts;
}

/** The generator scripts an `npm run gen` output reports as failed. */
function failedGenerators(output) {
	// eslint-disable-next-line no-control-regex
	const plain = output.replace(/\x1b\[[0-9;]*m/g, '');
	return [...plain.matchAll(/^\s*FAILED\s+(\S+)/gm)].map((m) => m[1]).sort();
}

/**
 * Runs every registered generator (npm run gen) on the step's tree. One that
 * already failed on the tree before the step (a host it refuses, such as a
 * Node version a qualified projection does not admit) is reported; one the
 * step broke stops it.
 * @param {string[]} before The generators that failed before the step.
 * @param {object} [io] The command, replaced in the runner's test.
 */
function runGenerators(key, receipt, before, io = {}) {
	const gen = io.gen || (() => run('npm', ['run', '--silent', 'gen'], { full: true }));
	const { output, ...result } = gen();
	const failed = failedGenerators(output);
	receipt.actions.push({ label: 'gen', ...result, failed });
	const broken = failed.filter((g) => !before.includes(g));
	if (result.status !== 0 && failed.length === 0)
		throw Object.assign(new Error(`${key}: npm run gen failed:\n${result.tail}`), { receipt });
	if (broken.length > 0)
		throw Object.assign(
			new Error(`${key}: the step broke generator(s) ${broken.join(', ')}:\n${result.tail}`),
			{ receipt }
		);
}

/** The domain build step an `npm run codegen` output says it aborted after. */
function abortedPipelineStep(output) {
	const m = /Pipeline aborted after failed step: (.+)$/m.exec(output || '');
	return m ? m[1].trim() : null;
}

/**
 * Runs the generators on the step's tree and stages what they wrote.
 * Generators whose inputs or outputs moved write their new bytes; a generator
 * that still writes an old path leaves an untracked file. The drift check of
 * a first run compares against HEAD, so a failed first run is repeated on the
 * staged tree, and a run that still fails stops the step.
 * A run that stops at the very pipeline step the tree before the step already
 * stopped at (hostAborted: the Linux bundle on a Windows host) counts as a
 * pass for the steps before it; that step is the CI lanes' to prove.
 * @param {object} [io] The commands, replaced in the runner's test.
 */
function settleCodegen(key, receipt, io = {}) {
	const plain = () => {
		const { output, ...result } = run('npm', ['run', '--silent', 'codegen'], { full: true });
		return { ...result, output };
	};
	const raw = io.codegen || plain;
	const hostAborted = io.hostAborted || receipt.baseCodegenAborted || null;
	const codegen = () => {
		const { output = '', ...result } = raw();
		const aborted = abortedPipelineStep(output);
		if (result.status !== 0 && hostAborted && aborted === hostAborted)
			return { ...result, status: 0, hostAborted: aborted };
		return result;
	};
	const unstaged = io.unstaged || unstagedPaths;
	const stage = io.stage || stagePaths;
	const fail = (message) => Object.assign(new Error(`${key}: ${message}`), { receipt });
	const first = codegen();
	receipt.actions.push({ label: 'codegen', ...first });
	const { changed, added } = unstaged();
	if (added.length > 0)
		throw fail(
			`the step left ${added.length} new untracked file(s), e.g. ${added.slice(0, 5).join(', ')}: ` +
				'a generator or a fixture still writes an old path'
		);
	if (changed.length > 0) stage(changed);
	receipt.followUps = changed;
	if (first.status === 0) return;
	const again = codegen();
	receipt.actions.push({ label: 'codegen (after staging)', ...again });
	const left = unstaged();
	if (left.changed.length > 0) stage(left.changed);
	if (again.status !== 0 || left.changed.length > 0 || left.added.length > 0)
		throw fail(`codegen does not settle:\n${again.tail}`);
}

/**
 * Applies one step and its follow-ups, runs its gates and commits it.
 * @returns {object} The step's receipt.
 */
function runStep(key, opts) {
	const receipt = { key, started: new Date().toISOString(), actions: [], gates: [] };
	const action = (label, cmd, args, options) => {
		const r = run(cmd, args, options);
		receipt.actions.push({ label, ...r });
		if (r.status !== 0)
			throw Object.assign(new Error(`${key}: ${label} failed:\n${r.tail}`), { receipt });
		return r;
	};
	// The generators that fail on the tree before the step, by the host alone.
	const baseGen = run('npm', ['run', '--silent', 'gen'], { full: true });
	receipt.baseGenerators = failedGenerators(baseGen.output);
	if (git('status', '--porcelain').trim() !== '')
		throw Object.assign(new Error(`${key}: npm run gen changes the tree before the step`), {
			receipt
		});
	// The domain build step the host alone stops at before the step, if any.
	const baseCodegen = run('npm', ['run', '--silent', 'codegen'], { full: true });
	receipt.baseCodegenAborted =
		baseCodegen.status === 0 ? null : abortedPipelineStep(baseCodegen.output);
	if (git('status', '--porcelain').trim() !== '')
		throw Object.assign(new Error(`${key}: npm run codegen changes the tree before the step`), {
			receipt
		});
	const movesFile = path.resolve(
		ROOT,
		git('rev-parse', '--git-path', 'ergopti-structure-moves.json').trim()
	);
	// The derived pins, computed by the tree before the step with its own tools.
	const derivedFile = path.resolve(
		ROOT,
		git('rev-parse', '--git-path', 'ergopti-structure-derived.json').trim()
	);
	// The requalified pins of every re-pin round, for the commit body.
	const requalifyFile = path.resolve(
		ROOT,
		git('rev-parse', '--git-path', 'ergopti-structure-requalify.json').trim()
	);
	fs.rmSync(requalifyFile, { force: true });
	const historyFile = path.resolve(
		ROOT,
		git('rev-parse', '--git-path', 'ergopti-structure-pin-history.json').trim()
	);
	fs.rmSync(historyFile, { force: true });
	const derived = run(process.execPath, [REPIN, '--derive-out', derivedFile]);
	if (derived.status !== 0)
		throw Object.assign(new Error(`${key}: derived pins:\n${derived.tail}`), { receipt });
	action('apply', process.execPath, [APPLY, key, '--apply', `--moves-out=${movesFile}`], {
		env: { ERGOPTI_STRUCTURE_PHASE: '2' }
	});
	receipt.summary = receipt.actions[0].tail.split('\n').find((l) => l.startsWith('S')) || '';
	// A rewritten path changes the width of a section title, and the
	// formatter re-wraps what a longer path pushed over the line.
	action('banners', process.execPath, [
		repoPath('{tools.lint}/lint-conventions.js'),
		'--fix-banners',
		'--warn-only'
	]);
	action('format', process.execPath, [repoPath('{tools.lint}/format.cjs'), '--write']);
	// The content pins of every file the step changed (repin.cjs), every leaf
	// generator, then the domain build with its drift check; again until the
	// pins hold, since a generator may copy a pin and a pin may name an output.
	for (let round = 1; ; round++) {
		const pinned = action('repin', process.execPath, [
			REPIN,
			'--moves',
			movesFile,
			'--derived-before',
			derivedFile,
			'--requalify-out',
			requalifyFile,
			'--history',
			historyFile
		]);
		const repinned = Number((pinned.tail.match(/\[repin\] (\d+) file/) || [])[1]);
		if (round > 1 && repinned === 0) break;
		if (round > MAX_SETTLE_ROUNDS)
			throw Object.assign(new Error(`${key}: pins and generators do not settle`), { receipt });
		runGenerators(key, receipt, receipt.baseGenerators);
		settleCodegen(key, receipt);
	}
	// The bounds only fall as the plan lands; a step lowers the ratchet.
	// A step may raise a bound on its way to the target tree; each rise is
	// named in the step's commit, never taken silently.
	const bounds = action(
		'folder bounds',
		process.execPath,
		[
			repoPath('{tools.test}/test-structure-folder-bounds.cjs'),
			'--update-baseline',
			'--allow-rise'
		],
		{ env: { ERGOPTI_STRUCTURE_PHASE: '2' } }
	);
	// The driver tree parity ratchet (I1) counts directories old and new trees
	// share; its recorded values move with the step the same way.
	const parity = action(
		'tree parity',
		process.execPath,
		[repoPath('{tools.test}/test-driver-tree-parity.cjs'), '--update-baseline', '--allow-rise'],
		{ env: { ERGOPTI_STRUCTURE_PHASE: '2' } }
	);
	// The shared literal inventory (Rule A) pairs the drivers' copies of one
	// function by name and body: a step that respells both alike can expose a
	// duplicate the tree already had, named in the commit like the bounds.
	const literals = action(
		'shared literals',
		process.execPath,
		[
			repoPath('{tools.test}/test-shared-literal-inventory.cjs'),
			'--update-baseline',
			'--allow-rise'
		],
		{ env: { ERGOPTI_STRUCTURE_PHASE: '2' } }
	);
	receipt.boundsRaised = [bounds.tail, parity.tail, literals.tail]
		.join('\n')
		.split('\n')
		.filter((l) => l.startsWith('[RISE] '))
		.map((l) => l.slice('[RISE] '.length));
	const after = unstagedPaths();
	if (after.changed.length > 0) stagePaths(after.changed);
	for (const [label, cmd, args] of [
		['format check', process.execPath, [repoPath('{tools.lint}/format.cjs'), '--check']],
		[
			'convention lint',
			process.execPath,
			[repoPath('{tools.lint}/lint-conventions.js'), '--fail-on-violations']
		]
	]) {
		const r = run(cmd, args);
		receipt.gates.push({ label, ...r });
	}
	for (const gate of opts.gates)
		receipt.gates.push({ label: gate, ...run(gate, [], { shell: true }) });
	const red = receipt.gates.filter((g) => g.status !== 0);
	if (red.length > 0)
		throw Object.assign(
			new Error(`${key}: ${red.length} gate(s) red: ${red.map((g) => g.label).join(', ')}`),
			{ receipt }
		);
	if (opts.commit) {
		const records = fs.existsSync(requalifyFile)
			? JSON.parse(fs.readFileSync(requalifyFile, 'utf8'))
			: [];
		receipt.requalified = records;
		const section = Repin.requalificationSection(records);
		const raised = receipt.boundsRaised.length
			? 'Bounds raised by this step (Rule B, falling again as later steps\n' +
				'fill the new feature folders):\n' +
				receipt.boundsRaised.map((r) => `- ${r}`).join('\n')
			: '';
		const message =
			`refactor(structure): move ${key} into its feature folder\n\n${receipt.summary}` +
			(raised ? `\n\n${raised}` : '') +
			(section ? `\n\n${section}` : '');
		action('commit', 'git', ['commit', '-q', '-m', message]);
		receipt.commit = git('rev-parse', 'HEAD').trim();
	}
	receipt.finished = new Date().toISOString();
	return receipt;
}

function main() {
	const opts = parseArgs(process.argv.slice(2));
	if (process.env.ERGOPTI_STRUCTURE_PHASE !== '2')
		throw new Error(
			"refusing: phase 2 of the structure plan needs ERGOPTI_STRUCTURE_PHASE=2 (the coordinator's go)"
		);
	if (git('status', '--porcelain').trim() !== '')
		throw new Error(
			'refusing: the tree has local changes; every staged path must be one this run wrote'
		);
	const keys = stepKeys();
	const first = opts.from ? keys.indexOf(opts.from) : 0;
	const last = opts.to ? keys.indexOf(opts.to) : keys.length - 1;
	if (first < 0 || last < 0)
		throw new Error(`unknown step: ${opts.from || opts.to}; run apply-step.cjs --list`);
	const receipts = [];
	const save = () => {
		if (opts.receipt) fs.writeFileSync(opts.receipt, JSON.stringify(receipts, null, '\t') + '\n');
	};
	for (const key of keys.slice(first, last + 1)) {
		// Each step is recomputed on the tree its predecessors left.
		if (!stepKeys().includes(key)) {
			receipts.push({ key, skipped: 'no moves left' });
			continue;
		}
		console.log(`[phase2] ${key} …`);
		try {
			const receipt = runStep(key, opts);
			receipts.push(receipt);
			console.log(`[phase2] ${key}: ${receipt.commit || 'applied'} — ${receipt.summary}`);
		} catch (error) {
			receipts.push({ key, error: error.message, ...(error.receipt || {}) });
			save();
			console.error(`[phase2] stopped at ${key}:\n${error.message}`);
			process.exit(1);
		}
		save();
	}
	console.log(`[phase2] ${receipts.length} step(s) done.`);
}

if (require.main === module) main();

module.exports = {
	abortedPipelineStep,
	needsShell,
	parseArgs,
	settleCodegen,
	runGenerators,
	failedGenerators
};
