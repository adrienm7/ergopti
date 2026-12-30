// tools/test/mutation/tools/structure/apply-command.test.js

/**
 * ==============================================================================
 * MODULE: One Step Applied To A Tree
 * DESCRIPTION:
 * What a user of the applier gets, on a small tree of two drivers: the list of
 * the steps, a dry run that says everything and changes nothing, then the moves
 * with every reference that named them, staged and nothing more.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import fs from 'node:fs';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import { NOTES, at, plantDrivers } from '../lib/structure-drivers.cjs';
import { STRUCTURE } from '../lib/structure-tree.cjs';

const { rel } = repoPaths;

const lines = (run) => run.stdout.split('\n').filter(Boolean);

test('the steps are listed with their size, with or without the option', (t) => {
	const repo = plantDrivers(t);
	const list = ['S01\t_shared\t2 move(s)', 'S02\tcore\t1 move(s)', 'S03\tcore/logger\t4 move(s)'];
	assert.deepEqual(lines(repo.apply([])), list);
	assert.deepEqual(lines(repo.apply(['--list'])), list);
	assert.deepEqual(lines(repo.apply(['core/logger', '--list'])), list);
});

const MOVES = [
	[at('linux/infra/log_sink.lua'), at('linux/core/logger/log_sink.lua')],
	[at('linux/infra/logger.lua'), at('linux/core/logger/logger.lua')],
	[at('windows/infra/log_sink.ahk'), at('windows/core/logger/log_sink.ahk')],
	[at('windows/infra/logger.ahk'), at('windows/core/logger/logger.ahk')]
];
const REWRITES = [
	[at('linux/infra/log_sink.lua'), 'infra.logger', 'core.logger.logger'],
	[at('linux/main.lua'), 'infra.logger', 'core.logger.logger'],
	[at('linux/main.lua'), 'infra.log_sink', 'core.logger.log_sink'],
	[at('windows/Main.ahk'), 'infra/logger.ahk', 'core/logger/logger.ahk'],
	[at('windows/Main.ahk'), 'infra/log_sink.ahk', 'core/logger/log_sink.ahk'],
	[at('windows/infra/logger.ahk'), '../vendor/lib.ahk', '../../vendor/lib.ahk'],
	[at('windows/infra/logger.ahk'), ...Array(2).fill('%A_LineFile%\\..\\log_sink.ahk')],
	[NOTES, at('linux/infra/logger.lua'), at('linux/core/logger/logger.lua')]
];

test('a dry run names each move and each rewrite, and changes nothing', (t) => {
	const repo = plantDrivers(t);
	for (const name of ['core/logger', 'S03']) {
		const run = repo.apply([name], '');
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(lines(run), [
			'S03 core/logger: 4 move(s), 0 retirement(s), 8 reference(s) in 5 file(s)',
			...MOVES.map(([from, to]) => `  git mv ${from} ${to}`),
			...REWRITES.map(([file, old, fresh]) => `  ${file}: ${old} -> ${fresh}`),
			'dry run: nothing changed. Add --apply with ERGOPTI_STRUCTURE_PHASE=2 to apply.'
		]);
	}
	assert.equal(repo.git('status', '--porcelain'), '');
});

test('a step moves its files with what names them, and stages exactly that', (t) => {
	const repo = plantDrivers(t);
	repo.write('stray.txt', 'mine\n');
	const run = repo.apply(['core/logger', '--apply', '--moves-out=.git/moves']);
	assert.equal(run.status, 0, run.stderr);
	assert.equal(
		lines(run).at(-1),
		`applied and staged; run the step gates of ${rel('docs', 'design', 'structure-plan.md')} before committing.`
	);
	for (const [from, to] of MOVES) assert.ok(!repo.has(from) && repo.has(to), to);
	assert.equal(
		repo.read(at('linux/main.lua')),
		'require("core.logger.logger")\nrequire("core.logger.log_sink")\n'
	);
	assert.equal(
		repo.read(at('linux/core/logger/log_sink.lua')),
		'local L = require("core.logger.logger")\n'
	);
	assert.equal(
		repo.read(at('windows/Main.ahk')),
		'#Include core/logger/logger.ahk\n#Include core/logger/log_sink.ahk\n'
	);
	assert.deepEqual(repo.read(at('windows/core/logger/logger.ahk')).split('\n'), [
		'#Include ../../vendor/lib.ahk',
		'#Include *i ../../build/made.ahk',
		'#Include %A_LineFile%\\..\\log_sink.ahk',
		'#Include <Std>',
		'#Include nowhere.ahk',
		''
	]);
	assert.equal(repo.read(NOTES), `See ${at('linux/core/logger/logger.lua')}.\n`);
	assert.equal(repo.read('.git/moves'), `${JSON.stringify(MOVES, null, '\t')}\n`);
	// Everything of the step is staged, the stray file is not.
	assert.equal(repo.git('diff', '--name-only'), '');
	assert.equal(repo.git('ls-files', '--others', '--exclude-standard'), 'stray.txt\n');
	// The emptied folder is gone, the one that keeps a file stays.
	assert.ok(!repo.has(at('windows/infra')) && repo.has(at('linux/infra/crypto.lua')));
	repo.commit('step');
	assert.deepEqual(lines(repo.apply(['--list'])), [
		'S01\t_shared\t2 move(s)',
		'S02\tcore\t1 move(s)'
	]);
});

test('a folder left empty goes with the folders above it, one with an ignored file stays', (t) => {
	const deep = at('linux/modules/llm/deep/er/x.lua');
	const more = { [deep]: 'return 1\n', [at('linux/modules/llm/deep/er/y.lua')]: 'return 2\n' };
	const repo = plantDrivers(t, more);
	repo.write(at('windows/infra/build/kept'), 'x\n');
	for (const step of ['ai', 'core/logger']) {
		const run = repo.apply([step, '--apply']);
		assert.equal(run.status, 0, run.stderr);
		repo.commit(step);
	}
	assert.ok(!repo.has(deep));
	assert.ok(!repo.has(at('linux/modules')));
	assert.ok(repo.has(at('windows/infra/build/kept')));
	assert.ok(repo.has(at('linux')));
});

test('a folder that only held its description is retired with it', (t) => {
	const readme = at('linux/modules/old/README.md');
	const repo = plantDrivers(t, { [readme]: 'old\n' });
	assert.deepEqual(lines(repo.apply(['modules'])).slice(0, 2), [
		'S04 modules: 0 move(s), 1 retirement(s), 0 reference(s) in 0 file(s)',
		`  git rm ${readme}  (absence declared in _shared/core/features.json)`
	]);
	assert.equal(repo.apply(['modules', '--apply']).status, 0);
	assert.equal(repo.git('status', '--porcelain'), `D  ${readme}\n`);
	assert.ok(!repo.has(at('linux/modules')));
});

test('a step that fills a platform domain describes it on the drivers without it', (t) => {
	const moved = at('linux/desktop_focus/gnome/metadata.json');
	const repo = plantDrivers(t, { [moved]: '{}\n', [at('linux/desktop_focus/gnome/b.js')]: 'x\n' });
	const run = repo.apply(['platform', '--apply']);
	assert.equal(run.status, 0, run.stderr);
	for (const driver of ['macos', 'windows']) {
		const marker = `${driver}/platform/desktop_focus/README.md`;
		assert.equal(repo.read(at(marker)), repo.read(`${STRUCTURE}/markers/${marker}`));
		assert.match(repo.git('status', '--porcelain'), new RegExp(`^A  ${at(marker)}$`, 'm'));
	}
	const others = repo.apply(['core/logger', '--apply']);
	assert.equal(others.status, 0, others.stderr);
	assert.ok(!repo.has(at('linux/platform/native')), 'another step writes none of its own');
});

test('the includes of a moved script are measured again from its new folder', (t) => {
	const repo = plantDrivers(t, { [at('windows/infra/b.ahk')]: 'b\n' });
	const include = (text) =>
		repo.call('rewriteOwnIncludes', [
			text,
			at('windows/infra/a.ahk'),
			at('windows/core/logger/a.ahk'),
			{ map: [[at('windows/infra/b.ahk'), at('windows/core/x/b.ahk')]] }
		]);
	const rewritten = {
		'#Include ../vendor/lib.ahk ; why': '#Include ../../vendor/lib.ahk ; why',
		'  #Include  ..\\vendor\\lib.ahk': '  #Include  ..\\..\\vendor\\lib.ahk',
		'#Include *i ../vendor/lib.ahk': '#Include *i ../../vendor/lib.ahk',
		'#Include b.ahk': '#Include ../x/b.ahk',
		'#Include .\\b.ahk': '#Include ..\\x\\b.ahk',
		'#Include %A_LineFile%\\..\\b.ahk': '#Include %A_LineFile%\\..\\../x/b.ahk',
		// A build output keeps naming the build folder of its driver.
		'#Include *i ../build/made.ahk': '#Include *i ../../build/made.ahk',
		'#Include *i %A_LineFile%\\..\\..\\build\\made.ahk':
			'#Include *i %A_LineFile%\\..\\..\\..\\build\\made.ahk'
	};
	const kept = [
		'#Include ../build/made.ahk',
		'#Include *i ../gone/made.ahk',
		'#Include *i ../../linux/build/made.ahk',
		'#Include <Std>',
		'#Include %A_ScriptDir%\\b.ahk',
		'x #Include b.ahk'
	];
	const all = [...Object.keys(rewritten), ...kept];
	assert.deepEqual(include(all.join('\n')).split('\n'), [...Object.values(rewritten), ...kept]);
});

test('an answer Git cannot give stops the step instead of passing for « not ignored »', (t) => {
	const repo = plantDrivers(t);
	const args = [
		'#Include *i ../build/x.ahk',
		at('windows/a/a.ahk'),
		at('windows/b/a.ahk'),
		{ map: [] }
	];
	assert.throws(
		() => repo.call('rewriteOwnIncludes', args, { PATH: '' }),
		/git check-ignore failed for .*windows\/build\/x\.ahk/
	);
});

test('the emptied folders are looked for below the drivers alone', (t) => {
	const repo = plantDrivers(t);
	for (const folder of ['linux/a/b', 'linux/c'])
		fs.mkdirSync(repo.at(at(folder)), { recursive: true });
	fs.mkdirSync(repo.at('outside/empty'), { recursive: true });
	repo.call('pruneEmptyFolders', [
		[at('linux/a/b/x.lua'), at('linux/gone/y.lua'), 'outside/empty/x']
	]);
	assert.ok(!repo.has(at('linux/a')) && repo.has(at('linux/c')) && repo.has('outside/empty'));
});

test('a guard that quotes a rewritten reader quotes its new text', (t) => {
	const guard = rel('tools.test', 'test-payload.cjs');
	const entry = (reader, needle) => `{ reader: '${reader}', needles: ['${needle}'] }`;
	// A reader is written from the folder the bundle takes, or from the repository.
	const staged = (treePath) => at(treePath).replace(/^apps\//, '');
	const own = rel('tools.lint', 'read.sh');
	const repo = plantDrivers(t, {
		[own]: `cd ${at('linux')} && lua -e 'require("infra.logger")'\n`,
		[guard]: [
			entry(staged('linux/main.lua'), 'infra.log_sink'),
			entry(staged('linux/infra/log_sink.lua'), 'infra.logger'),
			entry(`repo:${own}`, 'infra.logger'),
			entry('elsewhere.lua', 'infra.logger')
		].join('\n'),
		[rel('tools.test', 'test-other.cjs')]: 'const needles = 1;\n'
	});
	const run = repo.apply(['core/logger', '--apply']);
	assert.equal(run.status, 0, run.stderr);
	assert.deepEqual(repo.read(guard).split('\n'), [
		entry(staged('linux/main.lua'), 'core.logger.log_sink'),
		entry(staged('linux/core/logger/log_sink.lua'), 'core.logger.logger'),
		entry(`repo:${own}`, 'core.logger.logger'),
		entry('elsewhere.lua', 'infra.logger')
	]);
	assert.equal(repo.git('diff', '--name-only'), '', 'the guard is staged too');
	assert.match(repo.git('status', '--porcelain'), new RegExp(`^M  ${guard}$`, 'm'));
});
