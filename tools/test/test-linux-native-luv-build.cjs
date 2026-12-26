// tools/test/test-linux-native-luv-build.cjs

/**
 * ==============================================================================
 * MODULE: Linux Native Luv Build
 * DESCRIPTION:
 * Runs install/build_native_luv.sh with every program it calls stubbed: no
 * clone, compiler or module load happens. Each case reads back which steps ran
 * and whether a module was published.
 *
 * FEATURES & RATIONALE:
 * 1. A module reaches the stage only after the pinned revision was verified and
 *    the built file passed the LuaJIT probe.
 * 2. A refused recipe touches nothing: no program is called.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { bashExecutable, bashPath } = require('../lib/git-bash.cjs');
const { appPath } = require('../lib/paths.cjs');
const { reportNotExecuted } = require('./lib/host-capabilities.cjs');

if (process.platform === 'win32') {
	reportNotExecuted('Linux native luv build', 'its stubs need POSIX paths');
	process.exit(0);
}

const BUILDER = appPath('linux', 'install', 'build_native_luv.sh');
const URL = 'https://github.com/luvit/luv.git';
const REVISION = 'a'.repeat(40);
const HANG_BOUND_MS = 30000;

const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'native-luv-'));
let planted = 0;
const failures = [];

/**
 * Records one failed case without stopping the others.
 * @param {string} name What a developer sees when it fails.
 * @param {Function} fn The assertions.
 */
function check(name, fn) {
	try {
		fn();
	} catch (error) {
		failures.push(`${name}: ${error.message}`);
	}
}

// Every stub records its name and arguments; a case overrides one through the
// variable it names.
const STUBS = {
	uname: 'echo "${TEST_KERNEL:-Linux}"',
	git: [
		'[ -z "${GIT_DIR:-}${GIT_WORK_TREE:-}${GIT_INDEX_FILE:-}${GIT_OBJECT_DIRECTORY:-}" ] || echo "inherited repository" >> "$CALLS"',
		'[ -z "${GIT_ALTERNATE_OBJECT_DIRECTORIES:-}" ] || echo "inherited repository" >> "$CALLS"',
		'case " $* " in',
		'*" init "*) mkdir -p "${@: -1}" ;;',
		'*" rev-parse "*) echo "$TEST_HEAD" ;;',
		'*" fsck "*) exit "${TEST_FSCK:-0}" ;;',
		'esac'
	].join('\n'),
	'pkg-config': 'echo "$TEST_INCLUDE"',
	cmake: [
		'[ "$1" != --build ] || { mkdir -p "$2"; eval "${TEST_BUILT:-echo module > \\"$2/luv.so\\"}"; }'
	].join('\n'),
	luajit: 'cat > /dev/null; exit "${TEST_PROBE:-0}"'
};

/**
 * Plants one stage and runs the builder in it.
 * @param {Object} [options] The case.
 * @param {string[]} [options.args] Builder arguments, built from the stage.
 * @param {Object<string,string>} [options.env] Stub controls.
 * @param {Function} [options.arrange] Prepares the case folder.
 * @returns {{status: number, stdout: string, stderr: string, calls: string[], stage: string, include: string}}
 */
function build({ args, env = {}, arrange } = {}) {
	const root = fs.realpathSync(fs.mkdtempSync(path.join(scratch, `${planted++}-`)));
	const stage = path.join(root, 'stage');
	const include = path.join(root, 'include');
	const bin = path.join(root, 'bin');
	const calls = path.join(root, 'calls');
	for (const folder of [stage, include, bin]) fs.mkdirSync(folder);
	fs.writeFileSync(path.join(include, 'lua.h'), 'header');
	for (const [name, body] of Object.entries(STUBS))
		fs.writeFileSync(
			path.join(bin, name),
			`#!/bin/bash\n[ "${name}" = uname ] || printf '%s\\n' "${name} $*" >> "$CALLS"\n${body}\n`,
			{ mode: 0o755 }
		);
	if (arrange) arrange({ root, stage, include });
	const result = spawnSync(
		bashExecutable(),
		[bashPath(BUILDER), ...(args ? args(stage) : [stage, URL, REVISION, '-DONE=1', '-DTWO=a b'])],
		{
			cwd: root,
			encoding: 'utf8',
			timeout: HANG_BOUND_MS,
			env: {
				PATH: `${bin}:${process.env.PATH}`,
				LANG: 'C',
				CALLS: calls,
				TEST_HEAD: REVISION,
				TEST_INCLUDE: include,
				...env
			}
		}
	);
	assert.ifError(result.error);
	return {
		status: result.status,
		stdout: result.stdout,
		stderr: result.stderr,
		calls: fs.existsSync(calls) ? fs.readFileSync(calls, 'utf8').split('\n').filter(Boolean) : [],
		stage,
		include
	};
}

/** A complete build publishes the probed module. */
function publication() {
	check('a verified source is built, probed and published as an executable', () => {
		const inherited = Object.fromEntries(
			['DIR', 'WORK_TREE', 'INDEX_FILE', 'OBJECT_DIRECTORY', 'ALTERNATE_OBJECT_DIRECTORIES'].map(
				(name) => [`GIT_${name}`, '/another/checkout']
			)
		);
		const run = build({ env: inherited });
		assert.equal(run.status, 0, run.stderr);
		assert.match(run.stdout, /module/i);
		const module = path.join(run.stage, 'luv.so');
		assert.equal(fs.readFileSync(module, 'utf8'), 'module\n');
		assert.equal(fs.statSync(module).mode & 0o777, 0o755);
		const source = path.join(run.stage, 'source');
		const made = path.join(run.stage, 'build');
		assert.deepEqual(run.calls, [
			`git init -q ${source}`,
			`git -C ${source} fetch --depth=1 ${URL} ${REVISION}`,
			`git -C ${source} checkout --detach FETCH_HEAD`,
			`git -C ${source} rev-parse HEAD`,
			`git -C ${source} fsck --strict`,
			`git -C ${source} submodule update --init --depth=1 -- deps/libuv deps/lua-compat-5.3`,
			'pkg-config --variable=includedir luajit',
			`cmake -S ${source} -B ${made} -DCMAKE_POLICY_VERSION_MINIMUM=3.5 -DLUAJIT_INCLUDE_DIR=${run.include} -DONE=1 -DTWO=a b`,
			`cmake --build ${made} --parallel 2`,
			`luajit - ${made}/luv.so`
		]);
	});
	check('a recipe without build options is accepted', () => {
		const run = build({ args: (stage) => [stage, URL, REVISION, '-DONE=1'] });
		assert.equal(run.status, 0, run.stderr);
	});
}

/** A recipe that is not exactly what the installer publishes runs no program. */
function refusedRecipes() {
	const refused = (options, sentence) => {
		const run = build(options);
		assert.equal(run.status, 2, run.stderr);
		assert.deepEqual(run.calls, []);
		if (sentence) assert.match(run.stderr, sentence);
		assert.ok(!fs.existsSync(path.join(run.stage, 'luv.so')));
	};
	check('fewer than four arguments are refused with the reason', () => {
		refused({ args: (stage) => [stage, URL, REVISION] }, /recipe/i);
	});
	check('a stage that is not an existing absolute real folder is refused', () => {
		const rest = [URL, REVISION, '-DONE=1'];
		refused({ args: () => ['stage', ...rest] });
		refused({ args: (stage) => [`${stage}-absent`, ...rest] });
		refused({
			args: (stage) => [`${stage}-link`, ...rest],
			arrange: ({ stage }) => fs.symlinkSync(stage, `${stage}-link`)
		});
	});
	check('a machine that is not Linux is refused', () => {
		refused({ env: { TEST_KERNEL: 'Darwin' } });
	});
}

/** A step that fails stops the build before anything is published. */
function failedSteps() {
	const unpublished = (options, status) => {
		const run = build(options);
		if (status === undefined) assert.notEqual(run.status, 0);
		else assert.equal(run.status, status, run.stderr);
		assert.ok(!fs.existsSync(path.join(run.stage, 'luv.so')), 'a module was published');
		assert.equal(run.stdout, '');
		return run;
	};
	const ran = (run, program) => run.calls.some((line) => line.startsWith(`${program} `));
	check('a checkout of another revision stops the build', () => {
		unpublished({ env: { TEST_HEAD: 'b'.repeat(40) } });
	});
	check('a repository that fails its integrity check stops the build', () => {
		assert.ok(!ran(unpublished({ env: { TEST_FSCK: '3' } }), 'cmake'));
	});
	check('headers that are relative or missing stop before the compiler', () => {
		assert.ok(!ran(unpublished({ env: { TEST_INCLUDE: 'include' } }, 1), 'cmake'));
		const empty = unpublished(
			{ arrange: ({ include }) => fs.rmSync(path.join(include, 'lua.h')) },
			1
		);
		assert.ok(!ran(empty, 'cmake'));
	});
	check('a build that leaves no real module is neither probed nor published', () => {
		for (const built of [':', 'ln -s /dev/null "$2/luv.so"'])
			assert.ok(!ran(unpublished({ env: { TEST_BUILT: built } }, 1), 'luajit'));
	});
	check('a module the LuaJIT probe refuses is not published', () => {
		unpublished({ env: { TEST_PROBE: '1' } }, 1);
	});
}

try {
	publication();
	refusedRecipes();
	failedSteps();
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

if (failures.length) {
	console.error(`linux native luv build: ${failures.length} failure(s)`);
	for (const failure of failures) console.error(`  - ${failure}`);
	process.exitCode = 1;
} else {
	console.log('linux native luv build: ok');
}
