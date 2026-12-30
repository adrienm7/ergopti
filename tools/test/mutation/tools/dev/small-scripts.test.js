// tools/test/mutation/tools/dev/small-scripts.test.js

/**
 * ==============================================================================
 * MODULE: Small Developer Scripts Tests
 * DESCRIPTION:
 * The watcher removal, branch writer, deprecation warning, site context, demo
 * sequence cap and pre-commit regeneration, with fake host modules: exact
 * commands, files, messages and refusals.
 * ==============================================================================
 */

import assert from 'node:assert/strict';
import path from 'node:path';
import test from 'node:test';

import repoPaths from '../../../../lib/repo-paths.cjs';
import {
	REPO,
	load,
	tool,
	exitCode,
	fakeFs,
	fakeProcess,
	fakeConsole
} from '../lib/load-source.js';

const PM2 = path.join(REPO, 'node_modules', '.bin', 'pm2');

/** Runs the watcher removal with a pm2 that fails on the given verb. */
function uninstall(failing) {
	const calls = [];
	const console_ = fakeConsole();
	load(tool('dev', 'ahk/uninstall-ahk-watcher.js'), {
		console: console_,
		fakes: {
			child_process: {
				execFileSync: (...call) => {
					calls.push(call);
					if (call[1][0] === failing) throw new Error('no');
				}
			}
		}
	});
	return { calls, lines: console_.lines };
}

test('the watcher is deleted then the list saved', () => {
	const run = uninstall(null);
	assert.deepEqual(run.calls, [
		[PM2, ['delete', 'ergopti-ahk-watcher'], { stdio: 'inherit' }],
		[PM2, ['save'], { stdio: 'inherit' }]
	]);
	assert.deepEqual(run.lines, [['log', '✅ Watcher "ergopti-ahk-watcher" stopped and removed.']]);
});

test('a watcher that is not running is reported, without a save', () => {
	const run = uninstall('delete');
	assert.equal(run.calls.length, 1);
	assert.deepEqual(run.lines, [['log', 'ℹ️  No watcher "ergopti-ahk-watcher" was running.']]);
});

test('the branch writer writes the context in the assets folder and at the root', () => {
	const fs = fakeFs();
	const git = [];
	const console_ = fakeConsole();
	const process_ = fakeProcess({ env: { MARK: '1' } });
	load(tool('dev', 'site/write-branch.js'), {
		console: console_,
		process: process_,
		fakes: {
			fs,
			child_process: {
				execFileSync: (...call) => {
					git.push(call);
					return 'out';
				}
			},
			'./site-context.cjs': {
				SITE_ASSETS: 'out/assets',
				resolveSiteContext: (env, run) => {
					assert.equal(env, process_.env);
					assert.equal(run(['a', 'b']), 'out');
					return { branch: 'topic' };
				}
			}
		}
	});
	assert.deepEqual(git, [
		['git', ['a', 'b'], { encoding: 'utf8', stdio: ['ignore', 'pipe', 'pipe'] }]
	]);
	const text = '{\n  "branch": "topic"\n}\n';
	assert.deepEqual(fs.log, [
		['mkdir', '/work/out/assets', { recursive: true }],
		['write', '/work/out/assets/version.json', text, 'utf8'],
		['write', '/work/version.json', text, 'utf8']
	]);
	assert.deepEqual(console_.out, [
		'Wrote /work/out/assets/version.json branch= topic',
		'Wrote /work/version.json branch= topic'
	]);
});

/** Runs the deprecation warning for one id. */
function deprecated(id) {
	const console_ = fakeConsole();
	const register = {
		deprecations: [
			{ id: 'x', kind: 'file', name: 'wrong-kind' },
			{ id: 'other', kind: 'npm-script', name: 'wrong-id' },
			{ id: 'x', kind: 'npm-script', name: 'old', since: '1.0', removal: '2.0', replacement: 'new' }
		]
	};
	const fs = fakeFs({ '/root/manifest/deprecations.json': JSON.stringify(register) });
	const code = exitCode(() =>
		load(tool('dev', 'deprecated-script.cjs'), {
			console: console_,
			process: fakeProcess({ argv: ['node', 'f', id] }),
			fakes: { fs, '../lib/repo-paths.cjs': { REPO_ROOT: '/root' } }
		})
	);
	return { code, lines: console_.lines, reads: fs.reads };
}

test('a deprecated script warns with its replacement and lets the command run', () => {
	const run = deprecated('x');
	assert.equal(run.code, -1);
	assert.deepEqual(run.reads, [['/root/manifest/deprecations.json', 'utf8']]);
	assert.deepEqual(run.lines, [
		['error', 'warning: npm run old is deprecated since 1.0 and goes in 2.0; use new.']
	]);
});

test('an id the register lacks exits 1 before any warning', () => {
	const run = deprecated('nope');
	assert.equal(run.code, 1);
	assert.deepEqual(run.lines, [
		['error', 'deprecated-script: no npm-script deprecation « nope » in manifest/deprecations.json']
	]);
});

test('no letter starts more sequences than it was typed', () => {
	const { sequenceTotal } = load(tool('dev', 'lib', 'demo-sequences.cjs')).exports;
	const letters = { a: { c: 10 }, b: { c: 100 } };
	// sum 8, a starts 6 (2 + 4), b starts 2: a allows floor(10 * 8 / 6) = 13.
	const weights = { ab: 2, ac: 4, ba: 2 };
	assert.equal(sequenceTotal(weights, letters, 1000), 13);
	assert.equal(sequenceTotal(weights, letters, 14), 13);
	assert.equal(sequenceTotal(weights, letters, 12), 12);
	// b is the tighter letter: floor(3 * 8 / 2) = 12.
	assert.equal(sequenceTotal(weights, { a: { c: 10 }, b: { c: 3 } }, 1000), 12);
});

const SHA = 'a'.repeat(40);
const context = () => load(tool('dev', 'site/site-context.cjs')).exports;
const refusal = (message) => ({ message: `Site build context refused: ${message}` });

test('the site lots map each human name to its target and base path', () => {
	const site = context();
	const lots = {
		'Stable site': { target: 'main', base_path: '' },
		'Development site': { target: 'dev', base_path: '/dev' }
	};
	assert.deepEqual(site.siteLots(), lots);
	const copy = site.siteLots();
	copy['Stable site'].target = 'changed';
	assert.deepEqual(site.siteLots(), lots);
	assert.equal(site.siteLot('main'), 'Stable site');
	assert.equal(site.siteLot('dev'), 'Development site');
	assert.throws(() => site.siteLot('prod'), refusal('the target must be main or dev.'));
	assert.equal(site.SITE_ASSETS, repoPaths.rel('site.assets'));
});

test('a lot is selected only with its complete authored metadata', () => {
	const site = context();
	const metadata = JSON.stringify(site.siteLots());
	const row = site.selectSiteLot('Development site', metadata);
	assert.deepEqual(row, { target: 'dev', base_path: '/dev' });
	row.target = 'changed';
	assert.equal(site.selectSiteLot('Development site', metadata).target, 'dev');
	assert.throws(
		() => site.selectSiteLot('Development site', '{}'),
		refusal('the complete site lot metadata must match its authored source.')
	);
	for (const lot of ['Other', 'toString', ['Stable site']])
		assert.throws(() => site.selectSiteLot(lot, metadata), refusal('unknown site lot.'));
});

test('a target and its base path must agree', () => {
	const site = context();
	assert.deepEqual(site.resolveSiteTarget('dev', '/dev'), { branch: 'dev', base_path: '/dev' });
	assert.deepEqual(site.resolveSiteTarget('main', ''), { branch: 'main', base_path: '' });
	assert.throws(
		() => site.resolveSiteTarget('dev', ''),
		refusal('the target and BASE_PATH must agree explicitly.')
	);
});

test('a local build takes the attached branch only', () => {
	const site = context();
	const calls = [];
	const git = (out) => (args) => {
		calls.push(args);
		return out;
	};
	assert.deepEqual(site.resolveSiteContext({}, git(' topic/x\n')), { branch: 'topic/x' });
	assert.deepEqual(calls, [['symbolic-ref', '--quiet', '--short', 'HEAD']]);
	for (const bad of ['\n', 'HEAD\n', 'a b', 'a\u0001b', 'a\u007fb', 'a\tb'])
		assert.throws(
			() => site.resolveSiteContext({ GITHUB_ACTIONS: 'false' }, git(bad)),
			refusal('an attached branch is required for ordinary local use.')
		);
	assert.throws(
		() => site.resolveSiteContext({ GITHUB_ACTIONS: 'true' }, git('dev')),
		refusal('GitHub builds require an explicit site target.')
	);
});

test('an explicit target is bound to the checked-out commit', () => {
	const site = context();
	const calls = [];
	const git = (args) => {
		calls.push(args);
		return `${SHA}\n`;
	};
	const env = { ERGOPTI_SITE_TARGET: 'dev', ERGOPTI_SITE_SOURCE_SHA: SHA, BASE_PATH: '/dev' };
	const expected = { branch: 'dev', base_path: '/dev', source_sha: SHA };
	assert.deepEqual(site.resolveSiteContext(env, git), expected);
	assert.deepEqual(calls, [['rev-parse', '--verify', 'HEAD^{commit}']]);
	assert.deepEqual(site.resolveSiteContext({ ...env, GITHUB_SHA: SHA }, git), expected);
	assert.deepEqual(
		site.resolveSiteContext({ ...env, GITHUB_ACTIONS: 'true', GITHUB_SHA: SHA }, git),
		expected
	);
	const differs = refusal('the declared source differs from GitHub context.');
	assert.throws(() => site.resolveSiteContext({ ...env, GITHUB_ACTIONS: 'true' }, git), differs);
	assert.throws(
		() => site.resolveSiteContext({ ...env, GITHUB_SHA: 'b'.repeat(40) }, git),
		differs
	);
	assert.throws(
		() => site.resolveSiteContext(env, () => 'b'.repeat(40)),
		refusal('the declared source differs from the checked-out commit.')
	);
});

test('a half-declared or malformed target is refused', () => {
	const site = context();
	const git = () => SHA;
	const missing = refusal('BASE_PATH must be explicit.');
	assert.throws(() => site.resolveSiteContext({ ERGOPTI_SITE_TARGET: 'dev' }, git), missing);
	assert.throws(() => site.resolveSiteContext({ ERGOPTI_SITE_SOURCE_SHA: SHA }, git), missing);
	const env = { ERGOPTI_SITE_TARGET: 'main', BASE_PATH: '' };
	for (const bad of [undefined, `${SHA}a`, `a${SHA}`, 'A'.repeat(40), [SHA]])
		assert.throws(
			() => site.resolveSiteContext({ ...env, ERGOPTI_SITE_SOURCE_SHA: bad }, git),
			refusal('invalid source SHA.')
		);
});

const LIB_SOURCE = repoPaths.rel('tools.lib', 'a');
const GENERATED = repoPaths.rel('tools.lib', 'generated');

/** A path id as a marker no real path can be. */
const fakeRel = (...parts) => `<${parts.join('+')}>`;

/** A fake world for the pre-commit regeneration. */
function regen({ staged = [], unstaged = [[]], generators, outputs = [], fail, main = true }) {
	const git = [];
	const ran = [];
	const console_ = fakeConsole();
	let diffs = 0;
	let code = -1;
	let exports;
	code = exitCode(() => {
		exports = load(tool('dev', 'regen-staged.cjs'), {
			main,
			console: console_,
			fakes: {
				child_process: {
					execFileSync: (command, args, options) => {
						git.push([command, args, options]);
						if (args[0] === 'add') return '';
						const list =
							args[1] === '--cached' ? staged : unstaged[Math.min(diffs++, unstaged.length - 1)];
						return list.map((p) => `${p}\0`).join('');
					}
				},
				'../build/generators/generators.cjs': { GENERATORS: generators, allOutputs: () => outputs },
				'../build/generators/run-generator.cjs': {
					runGenerator: (script) => {
						ran.push(script);
						if (fail && fail.script === script) throw fail.error;
					}
				},
				'../lib/repo-paths.cjs': { rel: fakeRel }
			}
		}).exports;
	});
	return { git, ran, code, lines: console_.lines, exports };
}

test('a generator runs for its own inputs, or for a source root', () => {
	const { mustRun } = regen({ main: false, generators: [] }).exports;
	const never = () => assert.fail('the outputs must not be asked');
	assert.equal(
		mustRun({ precommitSkip: 'no tool' }, [repoPaths.rel('tools.lib', 'x')], never),
		false
	);
	for (const source of [
		repoPaths.rel('ergoptia.shared', 'a'),
		`${fakeRel('corpus')}/a`,
		`${fakeRel('packages')}/a`,
		`${fakeRel('site_img', 'logo')}/a`,
		repoPaths.rel('tools.codegen', 'a'),
		repoPaths.rel('tools.build', 'a'),
		repoPaths.rel('tools.lib', 'a'),
		`${fakeRel('tools.test', 'features')}/a`
	])
		assert.equal(mustRun({}, ['other', source], never), true, source);
	for (const source of [
		`${fakeRel('corpus')}2/a`,
		`x/${repoPaths.rel('tools.lib', 'a')}`,
		repoPaths.rel('tools.test', 'a'),
		repoPaths.rel('docs', 'a')
	])
		assert.equal(mustRun({}, [source], never), false, source);
	const g = { precommitInputs: ['in/', 'two/'] };
	assert.equal(mustRun(g, ['x', 'two/a'], never), true);
	assert.equal(
		mustRun(g, [LIB_SOURCE], () => []),
		false
	);
	assert.equal(
		mustRun(g, ['a/in/b'], () => ['z', 'in/out']),
		true
	);
	assert.equal(
		mustRun(g, ['a/in/b'], () => ['b/in/out']),
		false
	);
});

test('nothing is regenerated without a relevant staged source', () => {
	const run = regen({
		staged: [repoPaths.rel('docs', 'a'), GENERATED],
		outputs: [GENERATED],
		generators: [{ script: 'g', precommitInputs: ['in/'] }, { script: 'h' }]
	});
	assert.deepEqual(run.ran, []);
	assert.deepEqual(run.lines, []);
	assert.deepEqual(run.git, [
		[
			'git',
			['diff', '--cached', '--name-only', '-z', '--diff-filter=ACMRD'],
			{ maxBuffer: 64 * 1024 * 1024, cwd: REPO, encoding: 'utf8' }
		]
	]);
});

test('loading it as a module runs nothing', () => {
	assert.deepEqual(regen({ main: false, staged: [LIB_SOURCE], generators: [{}] }).git, []);
});

test('unstaged generated files stop the commit before any generator', () => {
	const run = regen({
		staged: [LIB_SOURCE],
		unstaged: [['out/b', 'not/generated', 'out/c']],
		outputs: ['out/b', 'out/c'],
		generators: [{ script: 'g' }]
	});
	assert.equal(run.code, 1);
	assert.deepEqual(run.ran, []);
	assert.deepEqual(run.lines, [
		[
			'error',
			'[regen-staged] these generated files have unstaged changes; stage or discard them first:'
		],
		['error', '  out/b'],
		['error', '  out/c']
	]);
});

test('generators run in order, then their changed outputs are staged', () => {
	const run = regen({
		staged: ['in/a'],
		unstaged: [['hand/edit'], ['out/x', 'other'], ['out/x', 'other']],
		outputs: ['out/x'],
		generators: [
			{ script: 'first', precommitInputs: ['in/'] },
			{ script: 'skipped', precommitSkip: 'why' },
			{ script: 'chained', precommitInputs: ['out/'] },
			{ script: 'idle', precommitInputs: ['none/'] },
			{ script: 'rooted' }
		]
	});
	assert.equal(run.code, -1);
	assert.deepEqual(run.ran, ['first', 'chained']);
	for (const call of run.git.slice(1, -1))
		assert.deepEqual(call, [
			'git',
			['diff', '--name-only', '-z'],
			{ maxBuffer: 64 * 1024 * 1024, cwd: REPO, encoding: 'utf8' }
		]);
	assert.deepEqual(run.git[1].slice(0, 2), ['git', ['diff', '--name-only', '-z']]);
	assert.deepEqual(run.git.at(-1), ['git', ['add', '--', 'out/x'], { cwd: REPO }]);
	assert.deepEqual(run.lines, [
		['log', '[regen-staged] regenerated and staged:'],
		['log', '  out/x']
	]);
});

test('unchanged outputs stage nothing', () => {
	const run = regen({ staged: [LIB_SOURCE], generators: [{ script: 'g' }] });
	assert.deepEqual(run.ran, ['g']);
	assert.equal(run.git.filter((c) => c[1][0] === 'add').length, 0);
	assert.deepEqual(run.lines, []);
});

test('a failing generator stops the commit with its own output', () => {
	const run = regen({
		staged: [LIB_SOURCE],
		generators: [{ script: 'g' }, { script: 'h' }],
		fail: { script: 'g', error: { stdout: Buffer.from('OUT '), stderr: 'ERR' } }
	});
	assert.equal(run.code, 1);
	assert.deepEqual(run.ran, ['g']);
	assert.deepEqual(run.lines, [
		['error', '[regen-staged] g failed:'],
		['error', 'OUT ERR']
	]);
	const silent = regen({
		staged: [LIB_SOURCE],
		generators: [{ script: 'g' }],
		fail: { script: 'g', error: {} }
	});
	assert.deepEqual(silent.lines.at(-1), ['error', '']);
});
