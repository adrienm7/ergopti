// tools/test/test_macos_mtplx_installer.cjs

/**
 * ==============================================================================
 * MODULE: The Whole MTPLX Installer
 * DESCRIPTION:
 * Runs the shipped ensure-mtplx-deps.sh from its first line to its last, over a
 * project, a uv and a processor made here.
 *
 * ROOT CAUSE ENCODED: the tests of its Lua owner give it a script of their own,
 * so nothing executed this one. It replaces the environment a user already
 * works with: an installation that fails, stops or cannot be imported has to
 * leave that environment as it was, and nothing beside it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { environmentScenarios, keepsFormer } = require('./lib/macos_environment_scenarios.cjs');
const { runScenarios } = require('./lib/macos_script_host.cjs');
const { installerOn } = require('./lib/macos_uv_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The MTPLX installer is a macOS shell script; not run on Windows.');
	process.exit(0);
}

const FRESH = [
	'VENV_SYNC_RAN',
	'VENV_CREATING',
	'DEPS_SYNCING',
	'DEPS_SYNCED',
	'IMPORT_CHECKING',
	'VENV_READY'
];
const IMPORTS = 'import mtplx; import mtplx.cli; import mlx; import mlx_lm; import truststore';
const MANAGED = 'cpython-3.11-macos-aarch64-none';

/** The installer with its project and, unless told otherwise, a uv. */
function prepare(host, { uv = true } = {}) {
	const mac = installerOn(host, 'ensure-mtplx-deps.sh');
	const project = path.join(mac.driver, 'ai/engine/runtimes/mtplx_python');
	host.write(path.join(project, 'pyproject.toml'), '[project]\n');
	host.write(path.join(project, 'uv.lock'), 'version = 1\n');
	if (uv) mac.uv(path.join(host.home, '.local/bin/uv'));
	const venv = path.join(mac.driver, '.venv-mtplx');
	return {
		...mac,
		project,
		venv,
		/** The markers of a run, one per line of its output. */
		markers: (run) => run.stdout.split('\n').slice(0, -1),
		/** What lies beside an environment and carries its name. */
		beside: (folder) =>
			fs
				.readdirSync(path.dirname(folder))
				.filter((name) => name.startsWith(`${path.basename(folder)}.`)),
		/** The uv commands that change something. */
		worked: () => host.calls('uv').filter(([command]) => !command.startsWith('--')),
		/** An environment of a former run that has to be built again. */
		outdated() {
			this.installed(undefined, 'older:fingerprint');
		},
		/** An environment of a former run, still valid unless told otherwise. */
		installed(folder = venv, fingerprint = mac.fingerprint(project)) {
			mac.python(path.join(folder, 'bin/python'));
			host.write(path.join(folder, '.last_sync_hash'), fingerprint);
			host.write(path.join(folder, 'mine.txt'), 'former');
		}
	};
}

runScenarios('MTPLX installer', [
	[
		'a checkout gets its environment beside the driver, from the locked project',
		(host) => {
			const mac = prepare(host);
			const run = mac.install();
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(mac.markers(run), FRESH);
			assert.equal(host.calls('sync').length, FRESH.length, 'each marker is flushed on its own');
			assert.equal(
				fs.readFileSync(path.join(mac.venv, '.last_sync_hash'), 'utf8'),
				mac.fingerprint(mac.project)
			);
			assert.deepEqual(mac.beside(mac.venv), []);
			const [[, candidate], sync] = mac.worked();
			assert.match(candidate, /\/\.venv-mtplx\.bootstrap\.\d+$/);
			assert.deepEqual(mac.worked()[0], ['venv', candidate, '--python', MANAGED]);
			assert.deepEqual(sync, [
				'sync',
				'--project',
				mac.project,
				'--python',
				`${candidate}/bin/python`,
				'--verbose',
				'--no-progress'
			]);
			assert.deepEqual(mac.imports(), [IMPORTS], 'the candidate is asked before it is published');
			assert.deepEqual(mac.started().at(-1), `${candidate}/bin/python`);
			assert.deepEqual(host.calls('xattr'), [['-dr', 'com.apple.quarantine', candidate]]);
			assert.deepEqual(mac.handed('sync'), {
				HF_HUB_DISABLE_XET: '1',
				NO_PROXY: 'localhost,127.0.0.1,::1',
				PYTHONUNBUFFERED: '1',
				UV_CONCURRENT_DOWNLOADS: '2',
				UV_HTTP_TIMEOUT: '120',
				UV_NO_MODIFY_PATH: '1',
				UV_PROJECT_ENVIRONMENT: candidate,
				UV_SYSTEM_CERTS: '1',
				VIRTUAL_ENV: candidate
			});
			assert.equal(mac.handed('--help').UV_SYSTEM_CERTS, '1', 'every child has the settings');
			assert.match(run.stderr, /✅ MTPLX virtualenv ready: .*\/\.venv-mtplx$/m);
			assert.match(run.stderr, /Creating the candidate MTPLX virtualenv: .*\.bootstrap\./);
		}
	],
	[
		'the application keeps its environment and uv files in its own folder, the lock frozen',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.uv(path.join(mac.support, 'mlx-uv/bin/uv'));
			const run = mac.install({ ERGOPTI_CONFIG_DIR: '/Applications/some' });
			assert.equal(run.status, 0, run.stderr);
			const venv = path.join(mac.support, 'mtplx-venv');
			assert.ok(fs.existsSync(path.join(venv, '.last_sync_hash')));
			assert.equal(fs.existsSync(mac.venv), false, 'the bundle is read-only');
			assert.ok(mac.worked()[1].includes('--frozen'));
			const { UV_INSTALL_DIR, UV_CACHE_DIR, UV_PYTHON_INSTALL_DIR, UV_PYTHON_BIN_DIR } =
				mac.handed('sync');
			assert.deepEqual(
				[UV_INSTALL_DIR, UV_CACHE_DIR, UV_PYTHON_INSTALL_DIR, UV_PYTHON_BIN_DIR],
				['bin', 'cache', 'python', 'python-bin'].map((name) =>
					path.join(mac.support, 'mlx-uv', name)
				)
			);
		}
	],
	[
		'a first run of the application, whose folder does not exist yet, creates it',
		(host) => {
			const mac = prepare(host);
			const run = mac.install({ ERGOPTI_CONFIG_DIR: '/Applications/some' });
			assert.equal(run.status, 0, run.stderr);
			assert.ok(fs.existsSync(path.join(mac.support, 'mtplx-venv/bin/python')));
		}
	],
	[
		'an environment that is up to date and imports is left alone, in silence',
		(host) => {
			const mac = prepare(host);
			mac.installed();
			const run = mac.install();
			assert.equal(run.status, 0, run.stderr);
			assert.equal(run.stdout, '');
			assert.equal(run.stderr, '');
			assert.deepEqual(mac.worked(), []);
			assert.deepEqual(mac.started().at(-1), path.join(mac.venv, 'bin/python'));
			keepsFormer(mac);
		}
	],
	[
		'an environment that is out of date, unmarked, broken or foreign is built again',
		(host) => {
			const python = (mac) => path.join(mac.venv, 'bin/python');
			const cases = [
				[(mac) => mac.installed(undefined, 'older:fingerprint'), 0],
				[(mac) => fs.rmSync(path.join(mac.venv, '.last_sync_hash')), 0],
				[(mac) => fs.chmodSync(python(mac), 0o644), 0],
				[(mac) => mac.python(python(mac), { built: 'x86_64' }), 0],
				[(mac) => mac.python(python(mac), { answer: 1 }), 1]
			];
			for (const [spoil, starts] of cases) {
				const mac = prepare(host);
				mac.installed();
				spoil(mac);
				fs.rmSync(mac.at('started.log'), { force: true });
				const run = mac.install();
				assert.equal(run.status, 0, run.stderr);
				assert.deepEqual(mac.markers(run), FRESH, String(spoil));
				assert.equal(fs.existsSync(path.join(mac.venv, 'mine.txt')), false, 'it is replaced');
				assert.deepEqual(mac.beside(mac.venv), []);
				assert.equal(mac.started().filter((name) => name === python(mac)).length, starts);
				const said = /The installed MTPLX venv does not import — rebuilding it\./.test(run.stderr);
				assert.equal(said, starts === 1);
			}
		}
	],
	[
		'an environment that does not import is not published, and says why',
		(host) => {
			const mac = prepare(host);
			mac.installed(undefined, 'older:fingerprint');
			host.write('import-refused', '');
			const run = mac.install();
			assert.equal(run.status, 4);
			assert.deepEqual(mac.markers(run), FRESH.slice(0, -1));
			assert.match(run.stderr, /^Traceback \(most recent call last\):$/m);
			assert.match(
				run.stderr,
				/❌ MTPLX does not import with .*\.bootstrap\.\d+\/bin\/python: ModuleNotFoundError: No module named 'mlx'$/m
			);
			keepsFormer(mac);
		}
	],
	[
		'a download that fails is tried again, and one that never works changes nothing',
		(host) => {
			const mac = prepare(host);
			mac.installed(undefined, 'older:fingerprint');
			for (const [command, words] of [
				['venv', /❌ uv venv failed; the uv error above names the cause\./],
				['sync', /❌ uv sync failed; the uv error above names the cause\./]
			]) {
				host.write(`uv-${command}-fails`, '99');
				host.forget();
				const run = mac.install();
				assert.equal(run.status, 1);
				assert.match(run.stderr, words);
				assert.match(run.stderr, /^error: connection reset$/m, 'the error of uv is shown');
				assert.equal(mac.worked().filter(([name]) => name === command).length, 6);
				keepsFormer(mac);
				fs.rmSync(mac.at(`uv-${command}-fails`));
			}
			host.write('uv-venv-fails', '1');
			host.write('uv-sync-fails', '2');
			const run = mac.install();
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(mac.markers(run), FRESH);
		}
	],
	[
		'without a uv for this processor it asks for the MLX runtime first',
		(host) => {
			const mac = prepare(host, { uv: false });
			const missing = mac.install();
			assert.equal(missing.status, 3);
			assert.equal(missing.stdout, 'UV_MISSING\n');
			assert.match(missing.stderr, /install the MLX runtime first/);
			mac.uv(path.join(host.home, '.local/bin/uv'), 'x86_64');
			host.write('home/.cargo/bin/uv', 'not a program');
			assert.equal(mac.install().status, 3);
			assert.deepEqual(mac.started(), [], 'an Intel uv is never started');
			for (const target of ['home/.cargo/bin/uv', 'bin/uv']) {
				const uv = mac.uv(target, 'arm64');
				assert.equal(mac.install().status, 0);
				assert.ok(mac.started().includes(uv), `${target} is found`);
				fs.rmSync(uv);
				fs.rmSync(mac.venv, { recursive: true });
				fs.rmSync(mac.at('started.log'));
			}
		}
	],
	[
		'the uv of the application comes before any other',
		(host) => {
			const mac = prepare(host);
			const own = mac.uv(path.join(mac.support, 'mlx-uv/bin/uv'));
			assert.equal(mac.install({ ERGOPTI_CONFIG_DIR: '/some' }).status, 0);
			const uvs = mac.started().filter((name) => name.endsWith('/uv'));
			assert.deepEqual([...new Set(uvs)], [own]);
		}
	],
	[
		'only a uv that lacks the system certificates option gets the former variable',
		(host) => {
			const mac = prepare(host);
			host.write('uv-is-old', '');
			assert.equal(mac.install().status, 0);
			assert.equal(mac.handed('sync').UV_NATIVE_TLS, '1');
		}
	],
	[
		'an Intel Mac is refused before anything else',
		(host) => {
			const mac = prepare(host);
			const asked = mac.install({ ERGOPTI_NATIVE_ARCH: 'x86_64' });
			assert.equal(asked.status, 5);
			assert.match(asked.stderr, /MTPLX needs Apple silicon; this Mac runs x86_64\./);
			host.double('uname', 'echo i386');
			assert.equal(mac.install().status, 5, 'run by hand, the machine answers');
			assert.equal(mac.install({ ERGOPTI_NATIVE_ARCH: 'arm64' }).status, 0);
			assert.equal(asked.stdout, '');
		}
	],
	[
		'an incomplete project or bundle is named',
		(host) => {
			const mac = prepare(host);
			for (const name of ['pyproject.toml', 'uv.lock']) {
				const file = path.join(mac.project, name);
				const text = fs.readFileSync(file);
				fs.rmSync(file);
				const run = mac.install();
				assert.equal(run.status, 1);
				assert.ok(run.stderr.includes(`${file} is missing — the MTPLX project is incomplete.`));
				fs.writeFileSync(file, text);
			}
			for (const name of ['', '*/pyproject.toml', '*/uv.lock']) {
				host.write('shasum-fails', name);
				const unread = mac.install();
				assert.equal(unread.status, 1, name);
				assert.match(unread.stderr, /Cannot fingerprint the MTPLX pyproject\.toml and uv\.lock\./);
			}
			const policy = path.join(path.dirname(mac.file), 'network-retry.sh');
			fs.rmSync(policy);
			const alone = mac.install();
			assert.equal(alone.status, 1);
			assert.equal(
				alone.stderr,
				`[MTPLX-DEPS] ERROR: Required bootstrap source is missing at ${policy}.\n`
			);
			assert.deepEqual(mac.worked(), []);
		}
	],
	[
		'a network the installer may not use stops it before uv works',
		(host) => {
			const mac = prepare(host);
			mac.installed(undefined, 'older:fingerprint');
			host.write('scutil-refuses', '');
			const run = mac.install();
			assert.equal(run.status, 78);
			assert.equal(run.stdout, '');
			assert.deepEqual(mac.worked(), []);
			keepsFormer(mac);
			fs.rmSync(mac.at('scutil-refuses'));
			host.write(
				'proxy',
				'<dictionary> {\n  HTTPSEnable : 1\n  HTTPSPort : 3129\n  HTTPSProxy : relay.example\n}\n'
			);
			assert.equal(mac.install().status, 0);
			assert.equal(mac.handed('sync').HTTPS_PROXY, 'http://relay.example:3129');
		}
	],
	[
		'the fingerprint is that of the lock the installation ended with',
		(host) => {
			const mac = prepare(host);
			host.write('uv-resolves', '');
			assert.equal(mac.install().status, 0);
			assert.match(fs.readFileSync(path.join(mac.project, 'uv.lock'), 'utf8'), /# resolved/);
			assert.equal(
				fs.readFileSync(path.join(mac.venv, '.last_sync_hash'), 'utf8'),
				mac.fingerprint(mac.project)
			);
		}
	],
	[
		'an environment that cannot be fingerprinted, set aside or published leaves the former one',
		(host) => {
			const mac = prepare(host);
			mac.installed(undefined, 'older:fingerprint');
			// Each refusal comes at one step alone: after the import check, or at one move.
			fs.writeFileSync(
				mac.at('environment-python'),
				`#!/bin/sh\n[ ! -e '${mac.at('spoils')}' ] || : > '${mac.at('shasum-fails')}'\n`,
				{ mode: 0o755 }
			);
			host.write('spoils', '');
			const unread = mac.install();
			assert.equal(unread.status, 1);
			assert.match(unread.stderr, /Cannot recompute the MTPLX pyproject\.toml and uv\.lock/);
			keepsFormer(mac);
			fs.rmSync(mac.at('spoils'));
			fs.rmSync(mac.at('shasum-fails'));
			for (const [move, words] of [
				['*/.venv-mtplx */.rollback.*', /Cannot set the existing MTPLX venv aside\./],
				['*.bootstrap.* */.venv-mtplx', /The MTPLX venv could not be published\./]
			]) {
				const [from, to] = move.split(' ');
				host.double(
					'mv',
					`case "$1" in ${from}) case "$2" in ${to.replace('/.rollback', '.rollback')}) exit 1 ;; esac ;; esac\nexec /bin/mv "$@"`
				);
				const run = mac.install();
				assert.equal(run.status, 1, `${move}: ${run.stderr}`);
				assert.match(run.stderr, words);
				keepsFormer(mac);
			}
		}
	],
	[
		'a quarantine that cannot be lifted is left to the import check',
		(host) => {
			const mac = prepare(host);
			host.write('xattr-refuses', '');
			assert.equal(mac.install().status, 0);
		}
	],
	...environmentScenarios(prepare)
]);
