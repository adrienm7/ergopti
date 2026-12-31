// tools/test/mutation/tools/audit/structure-apply-step.test.js

/**
 * ==============================================================================
 * MODULE: Structure Step Applier, The Command
 * DESCRIPTION:
 * Runs apply-step.cjs ({tools}/audit/structure) on a planted Git repository with a
 * scripted plan: what the dry run prints, what --apply moves, rewrites, removes and
 * stages, and every state in which it refuses and leaves the tree as it was.
 *
 * ROOT CAUSE ENCODED:
 * The command moves and rewrites thousands of tracked files at once, and only its
 * helpers were tested. A guard that quotes a reader was looked up under a folder
 * that no longer exists, so no quoted text followed the rewrite of its reader.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import childProcess from 'node:child_process';
import fs from 'node:fs';
import os from 'node:os';
import path from 'node:path';
import test from 'node:test';

import Plan from '../../../../audit/structure/plan.cjs';
import repoPaths from '../../../../lib/repo-paths.cjs';
import { TREES_REL } from '../../../../lib/paths.cjs';
import isolatedGit from '../../../lib/isolated-git-env.cjs';
import { exitCode, fakeConsole, fakeProcess, load, tool } from '../lib/load-source.js';

isolatedGit.isolateProcessGitEnv();

const SCRIPT = tool('audit', 'structure', 'apply-step.cjs');
const GUARD = tool('test', 'guard.cjs');
const GO = { ERGOPTI_STRUCTURE_PHASE: '2' };
const AUTHOR = ['-c', 'user.name=Test', '-c', 'user.email=test@example.org'];
const at = (rel) => `${TREES_REL}/${rel}`;
/** A reader as a payload guard names it: from the folder that holds the app. */
const asReader = (rel) =>
	path.posix.relative(path.posix.dirname(repoPaths.rel(repoPaths.APP_ID)), at(rel));

const A_LATER = 'linux/new/engine/a.lua';
const MOVES = [
	['linux/old/a.lua', A_LATER],
	['linux/old/gone.lua', null],
	['windows/old/x.ahk', 'windows/new/deep/x.ahk']
];
const FILES = {
	[at('linux/old/a.lua')]: `-- ${at('linux/old/a.lua')}\nlocal up = "../b.lua"\n`,
	[at('linux/old/gone.lua')]: 'return {}\n',
	[at('linux/b.lua')]: 'return 1\n',
	[at('windows/old/x.ahk')]:
		'#Include ..\\lib.ahk\n#Include missing.ahk\n#Include %A_LineFile%/../../lib.ahk\n' +
		'#Include *i ..\\build\\list.ahk\n#Include *i ../build/list.ahk\n',
	'.gitignore': 'build/\n',
	[at('windows/lib.ahk')]: '; lib\n',
	'notes.md': `see ${at('linux/old/a.lua')} and ${at('linux/old/gone.lua')}\n`,
	[GUARD]: ['', 'repo:']
		.map((kind) => (kind ? kind + at(A_LATER) : asReader(A_LATER)))
		.map((reader) => `{ reader: '${reader}', needles: ['up = "../b.lua"'] }\n`)
		.join('')
};

const row = (file, old, target, more = {}) => ({
	file,
	old,
	new: '',
	kind: 'path',
	resolution: { form: 'repo', oldRepo: old, newRepo: target },
	...more
});
const A_OLD = at('linux/old/a.lua');
const A_NEW = at(A_LATER);
const REFERENCES = [
	row(A_OLD, A_OLD, A_NEW),
	row(A_OLD, '../b.lua', at('linux/b.lua'), {
		resolution: { newRepo: at('linux/b.lua'), lead: '' }
	}),
	row('notes.md', A_OLD, A_NEW),
	row('notes.md', at('linux/old/gone.lua'), '', { new: '(retired)' })
];

/** A committed repository, with the script's own folder where the script expects it. */
function planted(t, files = FILES) {
	const root = fs.mkdtempSync(path.join(os.tmpdir(), 'structure-apply-'));
	t.after(() => fs.rmSync(root, { recursive: true, force: true }));
	const git = (...args) =>
		childProcess.execFileSync('git', [...AUTHOR, ...args], { cwd: root, encoding: 'utf8' });
	const write = (rel, text) => {
		fs.mkdirSync(path.dirname(path.join(root, rel)), { recursive: true });
		fs.writeFileSync(path.join(root, rel), text);
	};
	for (const [rel, text] of Object.entries(files)) write(rel, text);
	git('init', '-q');
	git('add', '-A');
	git('commit', '-q', '-m', 'base');
	return {
		root,
		git,
		write,
		read: (rel) => fs.readFileSync(path.join(root, rel), 'utf8'),
		has: (rel) => fs.existsSync(path.join(root, rel)),
		status: () => git('status', '--porcelain', '--no-renames').split('\n').filter(Boolean).sort()
	};
}

/** Runs the command; `plan` replaces the step list, the references or the map. */
function run(repo, args, { env = {}, plan = {}, markers = [], child = childProcess } = {}) {
	const steps = plan.steps || [{ id: 'S07', key: 'core/new', moves: MOVES }];
	const map = new Map(plan.map || steps.flatMap((step) => step.moves));
	const console = fakeConsole();
	const asked = [];
	const process = fakeProcess({ argv: ['node', SCRIPT, ...args], env });
	const stopped = exitCode(() =>
		load(SCRIPT, {
			main: true,
			console,
			process,
			globals: { __dirname: path.join(repo.root, path.dirname(SCRIPT)) },
			fakes: {
				fs,
				child_process: child,
				'../../lib/repo-paths.cjs': { ...repoPaths, REPO_ROOT: repo.root },
				'./edits.cjs': { PLATFORM_MARKERS: markers },
				'./plan.cjs': {
					...Plan,
					moveMap: (targets) => ({ map: targets ? new Map(plan.again || []) : map }),
					steps: () => steps,
					references: (asking) => {
						asked.push(asking);
						return (plan.references || REFERENCES).map((r) => ({ ...r }));
					}
				}
			}
		})
	);
	return { code: process.exitCode ?? stopped, asked, out: console.out, err: console.err };
}

test('without a step the command lists the steps, and an unknown one is refused', (t) => {
	const repo = planted(t);
	for (const args of [[], ['--list']])
		assert.deepEqual(run(repo, args).out, ['S07\tcore/new\t3 move(s)']);
	assert.throws(() => run(repo, ['core/none']), { message: 'no step named core/none; run --list' });
});

test('a dry run prints each move and rewrite and changes nothing', (t) => {
	const repo = planted(t);
	const { out, asked } = run(repo, ['S07'], {
		plan: { map: [...MOVES, ['macos/later.lua', 'macos/core/later.lua']] }
	});
	assert.deepEqual(out, [
		'S07 core/new: 2 move(s), 1 retirement(s), 4 reference(s) in 2 file(s)',
		`  git mv ${A_OLD} ${A_NEW}`,
		`  git mv ${at('windows/old/x.ahk')} ${at('windows/new/deep/x.ahk')}`,
		`  git rm ${at('linux/old/gone.lua')}  (absence declared in common/core/features.json)`,
		`  ${A_OLD}: ${A_OLD} -> ${A_NEW}`,
		`  ${A_OLD}: ../b.lua -> ../../b.lua`,
		`  notes.md: ${A_OLD} -> ${A_NEW}`,
		`  notes.md: ${at('linux/old/gone.lua')} -> (retired)`,
		'dry run: nothing changed. Add --apply with ERGOPTI_STRUCTURE_PHASE=2 to apply.'
	]);
	assert.equal(asked[0].get('macos/later.lua'), 'macos/later.lua', 'a later step stays in place');
	assert.deepEqual(repo.status(), []);
});

test('--apply needs the go of the second phase', (t) => {
	const repo = planted(t);
	assert.throws(() => run(repo, ['S07', '--apply']), /refusing --apply: phase 2/);
	assert.deepEqual(repo.status(), []);
});

test('--apply moves, rewrites, removes, writes the markers and stages exactly that', (t) => {
	const repo = planted(t);
	const marker = 'macos/platform/README.md';
	repo.write(`${path.dirname(SCRIPT)}/markers/${marker}`, 'why this folder is absent\n');
	repo.git('add', '-A');
	repo.git('commit', '-q', '-m', 'marker');
	repo.write('mine.txt', 'not of the step\n');
	const movesOut = path.join(repo.root, '.git', 'moves.json');
	const { out } = run(repo, ['core/new', '--apply', `--moves-out=${movesOut}`], {
		env: GO,
		markers: [
			{ moves: 'linux/old/a.lua', file: marker },
			{ moves: 'linux/not/in/this/step.lua', file: 'macos/other/README.md' }
		]
	});
	assert.equal(repo.read(A_NEW), `-- ${A_NEW}\nlocal up = "../../b.lua"\n`);
	assert.equal(
		repo.read(at('windows/new/deep/x.ahk')),
		'#Include ..\\..\\lib.ahk\n#Include missing.ahk\n#Include %A_LineFile%/../../../lib.ahk\n' +
			'#Include *i ..\\..\\build\\list.ahk\n#Include *i ../../build/list.ahk\n'
	);
	assert.equal(repo.read('notes.md'), `see ${A_NEW} and ${at('linux/old/gone.lua')}\n`);
	assert.equal(repo.read(at(marker)), 'why this folder is absent\n');
	assert.ok(!repo.has(at('linux/old')) && !repo.has(at('windows/old')), 'the empty folders left');
	assert.equal(repo.read(GUARD), FILES[GUARD].replaceAll('../b.lua', '../../b.lua'));
	assert.deepEqual(JSON.parse(fs.readFileSync(movesOut, 'utf8')), [
		[A_OLD, A_NEW],
		[at('windows/old/x.ahk'), at('windows/new/deep/x.ahk')]
	]);
	assert.deepEqual(
		repo.status(),
		[
			`D  ${A_OLD}`,
			`D  ${at('linux/old/gone.lua')}`,
			`D  ${at('windows/old/x.ahk')}`,
			`A  ${A_NEW}`,
			`A  ${at('windows/new/deep/x.ahk')}`,
			`A  ${at(marker)}`,
			`M  ${GUARD}`,
			'M  notes.md',
			'?? mine.txt'
		].sort()
	);
	assert.ok(out.includes(`  review by hand: notes.md names retired ${at('linux/old/gone.lua')}`));
	assert.match(out.at(-1), /^applied and staged/);
});

test('a folder that still holds a file stays, and so does a guard of another reader', (t) => {
	const repo = planted(t, { ...FILES, [at('linux/old/kept.txt')]: 'kept\n' });
	run(repo, ['S07', '--apply'], { env: GO, plan: { references: [] } });
	assert.equal(repo.read(GUARD), FILES[GUARD]);
	assert.deepEqual(fs.readdirSync(path.join(repo.root, at('linux/old'))), ['kept.txt']);
	assert.equal(repo.read(A_NEW), FILES[A_OLD], 'nothing named it, so its text is the same');
});

test('--apply refuses a local change, a collision and a refused reference before it writes', (t) => {
	const repo = planted(t);
	const apply = (plan) => () => run(repo, ['S07', '--apply'], { env: GO, plan });
	const refused = row('notes.md', 'old', '', { kind: 'dir-split', new: Plan.SPLIT });
	assert.throws(apply({ references: [refused] }), {
		message: `refusing --apply: 1 refused reference(s), nothing changed:\n  notes.md: old ${Plan.SPLIT}`
	});
	// Two roots that answered one name before the step are not of the step.
	const known = ['linux/lib/z.lua', 'common/lua/lib/z.lua'].map((name) => [name, name]);
	const twin = [...MOVES, ['common/lua/new/engine/a.lua', 'common/new/engine/a.lua'], ...known];
	assert.throws(apply({ map: twin }), /resolve the Lua module collisions above first/);
	const collisions = run(repo, ['S07'], { plan: { map: twin } }).out.filter((line) =>
		line.includes('collision')
	);
	assert.equal(collisions.length, 1);
	assert.match(
		collisions[0],
		/^ {2}collision: new\.engine\.a would be answered by linux\/new\/engine\/a\.lua /
	);
	assert.deepEqual(repo.status(), []);
	repo.write('notes.md', 'mine\n');
	assert.throws(apply(), /commit or set aside the local changes above first/);
	assert.match(run(repo, ['S07']).out[1], /1 touched path\(s\) have local changes:\n +M notes\.md/);
	assert.deepEqual(repo.status(), [' M notes.md']);
});

test('a marker without a source, or over an existing file, stops the step', (t) => {
	const file = 'macos/platform/README.md';
	const markers = [{ moves: 'linux/old/a.lua', file }];
	const apply = (repo) => () => run(repo, ['S07', '--apply'], { env: GO, markers });
	assert.throws(apply(planted(t)), /platform marker source missing: /);
	const repo = planted(t, { ...FILES, [at(file)]: 'authored\n' });
	repo.write(`${path.dirname(SCRIPT)}/markers/${file}`, 'marker\n');
	assert.throws(apply(repo), { message: `platform marker would overwrite ${at(file)}` });
	assert.equal(repo.read(at(file)), 'authored\n');
});

test('a Git that fails is an error, never an empty answer', (t) => {
	const repo = planted(t);
	const unlisted = {
		...childProcess,
		execFileSync: (program, args, options) =>
			childProcess.execFileSync(program, args[0] === 'ls-files' ? ['no-command'] : args, options)
	};
	assert.throws(() => run(repo, ['S07', '--apply'], { env: GO, child: unlisted }), {
		message: /'no-command' is not a git command/
	});
	const unanswered = {
		...childProcess,
		spawnSync: (program, args, options) =>
			args[0] === 'check-ignore'
				? { status: 128, stdout: '', stderr: 'broken' }
				: childProcess.spawnSync(program, args, options)
	};
	const optional = '#Include *i ..\\build\\list.ahk\n';
	const other = planted(t, { ...FILES, [at('windows/old/x.ahk')]: optional });
	assert.throws(() => run(other, ['S07', '--apply'], { env: GO, child: unanswered }), {
		message: `git check-ignore failed for ${at('windows/build/list.ahk')}`
	});
});

test('--check-all is green when every step of the sequence can run', (t) => {
	const { code, out, err } = run(planted(t), ['--check-all'], {
		plan: {
			references: [
				...REFERENCES,
				row('notes.md', 'x', '', { kind: 'dir-kept' }),
				row('notes.md', 'y', '', { new: Plan.SPLIT, kind: 'dir' })
			]
		}
	});
	assert.deepEqual([code, err], [0, []]);
	assert.deepEqual(out, [
		'step\tfeature\tmoves\trenames\trewrites\treview\trefused',
		'S07\tcore/new\t3\t0\t3\t0\t0',
		'\n[OK] 1 steps, 6 references: the sequence runs without design work.'
	]);
});

test('--check-all runs when every reference belongs to a step', (t) => {
	const own = REFERENCES.filter(({ resolution }) => resolution.oldRepo);
	const { code, out, err } = run(planted(t), ['--check-all'], { plan: { references: own } });
	assert.deepEqual([code, err], [0, []]);
	assert.deepEqual(out.slice(1), [
		'S07\tcore/new\t3\t0\t3\t0\t0',
		'\n[OK] 1 steps, 3 references: the sequence runs without design work.'
	]);
});

test('--check-all counts both names of a staged rename as local changes', (t) => {
	const repo = planted(t);
	repo.git('mv', 'notes.md', 'a-new-name-for-the-notes.md');
	const { code, err } = run(repo, ['--check-all']);
	assert.equal(code, 1);
	assert.match(err[0], /1 touched file\(s\) have local changes: notes\.md$/m);
});

test('--check-all names every reason the sequence cannot run', (t) => {
	const repo = planted(t);
	repo.write('notes.md', 'mine\n');
	repo.write('mine.txt', 'not of a step\n');
	const split = (n, oldRepo) =>
		row('notes.md', `f${n}`, '', {
			kind: 'dir-split',
			new: Plan.SPLIT,
			resolution: { oldRepo }
		});
	const { code, err } = run(repo, ['--check-all'], {
		plan: {
			again: [
				['linux/new/engine/a.lua', 'linux/newer/a.lua'],
				['same.lua', 'same.lua']
			],
			references: [
				...Array.from({ length: 21 }, (_, n) => split(n, A_OLD)),
				split('unknown', 'elsewhere')
			]
		}
	});
	assert.equal(code, 1);
	const problems = err[0].split('\n  - ');
	assert.equal(problems.shift(), '\n[REFUSED] 24 problem(s):');
	assert.match(
		problems[0],
		/^1 path\(s\) .*e\.g\. linux\/new\/engine\/a\.lua -> linux\/newer\/a\.lua$/
	);
	assert.equal(problems[1], '1 touched file(s) have local changes: notes.md');
	assert.equal(problems[2], `S07 core/new: dir-split notes.md: f0 ${Plan.SPLIT}`);
	assert.ok(problems.includes('S07 core/new: 1 more refusal(s)'));
	assert.ok(problems.includes('no step: dir-split notes.md: funknown'));
});
