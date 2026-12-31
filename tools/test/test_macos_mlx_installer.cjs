// tools/test/test_macos_mlx_installer.cjs

/**
 * ==============================================================================
 * MODULE: The MLX Installer Beyond Its Happy Path
 * DESCRIPTION:
 * Runs the shipped ensure-mlx-deps.sh over a project, a uv, a downloader and a
 * launcher made here.
 *
 * ROOT CAUSE ENCODED: test_bootstrap_script.lua runs this script where a uv is
 * already there and answers (publication, repair of a foreign folder, Rosetta,
 * relay). Nothing ran it where uv or Python has to be brought, where the native
 * launcher downloads for it, or where a step fails after the former environment
 * was set aside: the cases where a user can lose a working installation.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { environmentScenarios, keepsFormer } = require('./lib/macos_environment_scenarios.cjs');
const { APPLICATION, FRESH, MANAGED, PACKAGES, prepare } = require('./lib/macos_mlx_host.cjs');
const { runScenarios } = require('./lib/macos_script_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The MLX installer is a macOS shell script; not run on Windows.');
	process.exit(0);
}

runScenarios('MLX installer', [
	[
		'a checkout is synced from its project, and its lock may follow it',
		(host) => {
			const mac = prepare(host);
			host.write('uv-resolves', '');
			const run = mac.install();
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(mac.markers(run), FRESH);
			assert.equal(host.calls('sync').length, FRESH.length, 'each marker is flushed on its own');
			const [, [, candidate], sync] = mac.worked();
			assert.deepEqual(mac.worked()[0], ['python', 'find', MANAGED]);
			assert.match(candidate, /\/macos\/\.venv\.bootstrap\.\d+$/);
			assert.deepEqual(mac.worked()[1], ['venv', candidate, '--python', MANAGED]);
			assert.deepEqual(sync, [
				'sync',
				'--project',
				mac.driver,
				'--python',
				`${candidate}/bin/python`,
				'--verbose',
				'--no-progress'
			]);
			assert.deepEqual(mac.handed('sync'), {
				HF_HUB_DISABLE_XET: '1',
				NO_PROXY: 'localhost,127.0.0.1,::1',
				PYTHONUNBUFFERED: '1',
				UV_CONCURRENT_DOWNLOADS: '2',
				UV_HTTP_TIMEOUT: '120',
				UV_NO_MODIFY_PATH: '1',
				UV_PROJECT_ENVIRONMENT: candidate,
				UV_PYTHON_PREFERENCE: 'only-managed',
				UV_SYSTEM_CERTS: '1',
				VIRTUAL_ENV: candidate
			});
			assert.equal(
				fs.readFileSync(path.join(mac.venv, '.last_sync_hash'), 'utf8'),
				mac.fingerprint(mac.driver),
				'the fingerprint is that of the lock the run ended with'
			);
			assert.equal(mac.ranIn('sync'), mac.driver);
			assert.deepEqual(host.calls('xattr'), [['-dr', 'com.apple.quarantine', candidate]]);
			assert.deepEqual(mac.beside(mac.venv), []);
			assert.deepEqual(
				run.stderr.split('\n').filter((line) => line.startsWith('[MLX')),
				[
					`[MLX-DEPS] Création du virtualenv candidat : ${candidate}`,
					'[MLX-DEPS] Synchronisation des dépendances depuis pyproject.toml…',
					`[MLX-DEPS] ✅ Virtualenv prêt : ${mac.venv}`
				]
			);
		}
	],
	[
		'the application keeps everything in its own folder, the lock frozen',
		(host) => {
			const mac = prepare(host);
			host.folder(path.relative(host.root, mac.support), 'mlx-uv/python');
			const run = mac.install(APPLICATION);
			assert.equal(run.status, 0, run.stderr);
			assert.ok(mac.worked().at(-1).includes('--frozen'));
			const given = mac.handed('sync');
			for (const [name, folder] of Object.entries({
				UV_INSTALL_DIR: 'bin',
				UV_CACHE_DIR: 'cache',
				UV_PYTHON_INSTALL_DIR: 'python',
				UV_PYTHON_BIN_DIR: 'python-bin'
			}))
				assert.equal(given[name], path.join(mac.support, 'mlx-uv', folder));
			assert.equal(fs.existsSync(mac.venv), false, 'the bundle is read-only');
			assert.match(run.stderr, /Mode bundle détecté — venv redirigé vers .*\/mlx-venv$/m);
			assert.equal(host.calls('xattr').at(-1).at(-1), path.join(mac.support, 'mlx-uv/python'));
			host.write('xattr-refuses', '');
			fs.rmSync(path.join(mac.support, 'mlx-venv'), { recursive: true });
			assert.equal(mac.install(APPLICATION).status, 0, 'a kept quarantine is not fatal');
		}
	],
	[
		'uv is looked for in the application, then in the folders of its own installer',
		(host) => {
			const mac = prepare(host, { uv: false });
			const cases = [
				['brew/uv', {}],
				[path.join(mac.support, 'mlx-uv/bin/uv'), APPLICATION],
				[mac.own, {}],
				['home/.cargo/bin/uv', {}]
			];
			host.write('home/.local/bin/uvx', '');
			for (const [target, extra] of cases) {
				const uv = mac.uv(target);
				const run = mac.install(extra);
				assert.equal(run.status, 0, run.stderr);
				assert.deepEqual([...new Set(mac.started().filter((name) => name.endsWith('uv')))], [uv]);
				fs.rmSync(uv);
				fs.rmSync(mac.at('started.log'));
				fs.rmSync(mac.venv, { recursive: true, force: true });
			}
		}
	],
	[
		'a uv that does not run shows its own error, and a former one gets the former variable',
		(host) => {
			const mac = prepare(host);
			host.write('uv---version-fails', '9');
			const run = mac.install();
			assert.equal(run.status, 1);
			assert.match(run.stderr, /^error: connection reset$/m);
			assert.match(run.stderr, /Le binaire uv \(.*\/uv\) ne s'exécute pas correctement\./);
			assert.deepEqual(mac.worked(), []);
			fs.rmSync(mac.at('uv---version-fails'));
			assert.equal(mac.install().status, 0);
			assert.equal(mac.handed('sync').UV_NATIVE_TLS, undefined);
			fs.rmSync(mac.venv, { recursive: true });
			host.write('uv-is-old', '');
			assert.equal(mac.install().status, 0);
			assert.equal(mac.handed('sync').UV_NATIVE_TLS, '1');
		}
	],
	[
		'an incomplete bundle or project is named before anything is done',
		(host) => {
			const mac = prepare(host);
			for (const [name, words] of [
				['uv.lock', 'uv.lock is missing at'],
				['pyproject.toml', 'pyproject.toml introuvable à'],
				['ai/engine/uv-release.sh', 'ERROR: Required bootstrap source is missing at'],
				['ai/engine/network-retry.sh', 'ERROR: Required bootstrap source is missing at']
			]) {
				const file = path.join(mac.driver, name);
				fs.renameSync(file, `${file}.away`);
				const run = mac.install();
				assert.equal(run.status, 1);
				assert.ok(run.stderr.includes(`${words} ${file}`), run.stderr);
				fs.renameSync(`${file}.away`, file);
			}
			for (const name of ['', '*/pyproject.toml', '*/uv.lock']) {
				host.write('shasum-fails', name);
				const unread = mac.install();
				assert.equal(unread.status, 1, name);
				assert.match(unread.stderr, /Cannot fingerprint pyproject\.toml and uv\.lock\./);
			}
			assert.deepEqual(
				mac.worked().filter(([name]) => name !== 'python'),
				[]
			);
		}
	],
	[
		'the snapshot the native owner runs reads its sources from the folder it names',
		(host) => {
			const mac = prepare(host);
			const snapshot = host.write('snapshot/script.sh', fs.readFileSync(mac.file));
			const run = (extra) => host.run(bashExecutable(), [snapshot], extra);
			const named = {
				ERGOPTI_BOOTSTRAP_SNAPSHOT: snapshot,
				ERGOPTI_BOOTSTRAP_SCRIPT_DIR: mac.folder
			};
			assert.equal(run(named).status, 0);
			assert.equal(run({ ...named, ERGOPTI_BOOTSTRAP_SCRIPT_DIR: 'macos/ai/engine' }).status, 78);
			assert.equal(run({ ...named, ERGOPTI_BOOTSTRAP_SCRIPT_DIR: undefined }).status, 78);
			assert.equal(run({ ...named, ERGOPTI_BOOTSTRAP_SNAPSHOT: '/another' }).status, 1);
			assert.equal(run({}).status, 1, 'its own folder holds no source');
		}
	],
	[
		'an installed environment is reused only when it is whole, whatever its Python version',
		(host) => {
			const mac = prepare(host);
			mac.installed();
			host.write(path.join(mac.venv, 'lib/python3.13/site-packages'), 'not a folder');
			const run = mac.install();
			assert.equal(run.status, 0, run.stderr);
			assert.equal(run.stdout + run.stderr, '', 'in silence');
			keepsFormer(mac);
			for (const name of PACKAGES) {
				mac.installed();
				const site = path.join(mac.venv, 'lib/python3.12/site-packages', name);
				fs.rmSync(site, { recursive: true });
				const again = mac.install();
				assert.equal(again.status, 0, again.stderr);
				assert.match(again.stderr, /site-packages incomplete — re-syncing dependencies\./);
				assert.deepEqual(mac.markers(again), FRESH, name);
				fs.rmSync(mac.venv, { recursive: true });
			}
			for (const spoil of [
				() => fs.chmodSync(path.join(mac.venv, 'bin/python'), 0o644),
				() => fs.chmodSync(path.join(mac.venv, '.last_sync_hash'), 0o000),
				() => fs.rmSync(path.join(mac.venv, 'lib'), { recursive: true }),
				() => fs.rmSync(path.join(mac.venv, '.last_sync_hash')),
				() => host.write(path.join(mac.venv, '.last_sync_hash'), 'older')
			]) {
				mac.installed();
				spoil();
				const again = mac.install();
				assert.deepEqual(mac.markers(again), FRESH, String(spoil));
				assert.doesNotMatch(again.stderr, /does not import/, 'it is not even asked');
				assert.equal(fs.existsSync(path.join(mac.venv, 'mine.txt')), false);
				assert.deepEqual(mac.beside(mac.venv), []);
				fs.rmSync(mac.venv, { recursive: true });
			}
		}
	],
	[
		'a step that fails leaves the former environment and nothing beside it',
		(host) => {
			const mac = prepare(host);
			mac.installed({ fingerprint: 'older' });
			const fails = (status, words, markers) => {
				const run = mac.install();
				assert.equal(run.status, status, run.stderr);
				assert.match(run.stderr, words);
				assert.deepEqual(mac.markers(run), FRESH.slice(0, markers));
				keepsFormer(mac);
			};
			host.write('uv-venv-fails', '1');
			fails(1, /Impossible de créer le virtualenv candidat via 'uv venv'\./, 2);
			host.write('uv-sync-fails', '99');
			fails(1, /uv sync failed; the uv error above names the cause\./, 4);
			assert.equal(mac.worked().filter(([name]) => name === 'sync').length, 6);
			fs.rmSync(mac.at('uv-sync-fails'));
			host.write('import-refused', '');
			fails(4, /^Traceback \(most recent call last\):$/m, 6);
			fails(
				4,
				/❌ MLX packages do not import with .*: ModuleNotFoundError: No module named 'mlx'$/m,
				6
			);
			fs.rmSync(mac.at('import-refused'));
			host.write('scutil-refuses', '');
			fails(78, /The system network configuration is unavailable\./, 0);
			fs.rmSync(mac.at('scutil-refuses'));
			const answers = fs.readFileSync(mac.at('environment-python'));
			fs.writeFileSync(
				mac.at('environment-python'),
				`#!/bin/sh\n: > '${mac.at('shasum-fails')}'\n`
			);
			fails(1, /Cannot recompute the pyproject\.toml and uv\.lock fingerprint\./, 6);
			fs.rmSync(mac.at('shasum-fails'));
			fs.writeFileSync(mac.at('environment-python'), answers);
			for (const [from, to, words] of [
				['*/.venv', '*.rollback.*', /Impossible de préserver le virtualenv MLX existant\./],
				['*.bootstrap.*', '*/.venv', /Publication atomique du virtualenv MLX refusée\./]
			]) {
				host.double(
					'mv',
					`case "$1" in ${from}) case "$2" in ${to}) exit 1 ;; esac ;; esac\nexec /bin/mv "$@"`
				);
				fails(1, words, 6);
			}
		}
	],
	[
		'a leftover that carries the number of this run is left alone and refused',
		(host) => {
			const mac = prepare(host);
			for (const kind of ['bootstrap', 'rollback']) {
				// The shell that makes the folder becomes the installer: one number.
				const run = host.run(bashExecutable(), [
					'-c',
					`mkdir -p "$1.${kind}.$$/theirs" && exec bash "$2"`,
					'same',
					mac.venv,
					mac.file
				]);
				assert.equal(run.status, 1, run.stderr);
				assert.match(run.stderr, /Un ancien espace de staging MLX existe encore/);
				const [name] = mac.beside(mac.venv);
				assert.ok(fs.existsSync(path.join(mac.driver, name, 'theirs')), 'it is not removed');
				fs.rmSync(path.join(mac.driver, name), { recursive: true });
			}
		}
	],
	[
		'a repair that cannot go to its end does not start',
		(host) => {
			const mac = prepare(host);
			const repair = { ERGOPTI_MLX_REPAIR: '1' };
			mac.installed();
			host.write('scutil-refuses', '');
			const closed = mac.install(repair);
			assert.equal(closed.status, 78);
			keepsFormer(mac);
			fs.rmSync(mac.at('scutil-refuses'));
			host.double(
				'rm',
				`case "$*" in *.venv) echo "rm: it is in use" >&2; exit 1 ;; esac\nexec /bin/rm "$@"`
			);
			const busy = mac.install(repair);
			assert.equal(busy.status, 6);
			assert.ok(busy.stderr.includes(`Cannot remove '${mac.venv}': rm: it is in use`), busy.stderr);
			assert.match(busy.stderr, /^rm: it is in use$/m, 'the whole error is shown');
			assert.deepEqual(mac.markers(busy), ['VENV_SYNC_RAN', 'VENV_REMOVING']);
			fs.rmSync(path.join(host.bin, 'rm'));
			fs.rmSync(mac.venv, { recursive: true });
			host.write(mac.venv, 'a file');
			const file = mac.install(repair);
			assert.equal(file.status, 5);
			assert.match(file.stderr, /Refusing to remove '.*\/\.venv': it is not a folder\./);
			assert.equal(fs.readFileSync(mac.venv, 'utf8'), 'a file');
			fs.rmSync(mac.venv);
			host.write(path.join(mac.venv, 'notes.txt'), 'theirs');
			const foreign = mac.install(repair);
			assert.equal(foreign.status, 5);
			assert.match(foreign.stderr, /Refusing to remove '.*': it holds no Python environment\./);
			fs.chmodSync(mac.venv, 0o300);
			const hidden = mac.install(repair);
			fs.chmodSync(mac.venv, 0o700);
			assert.equal(hidden.status, 5);
			assert.match(hidden.stderr, /Cannot inspect MLX repair candidate contents\./);
			assert.equal(fs.readFileSync(path.join(mac.venv, 'notes.txt'), 'utf8'), 'theirs');
		}
	],
	[
		'a repair accepts nothing, an empty folder or a broken environment, and rebuilds',
		(host) => {
			const mac = prepare(host);
			for (const make of [
				function nothing() {},
				// Only the leftover of an interrupted run.
				() => host.write(`${mac.venv}.bootstrap.12345/pyvenv.cfg`, ''),
				() => host.folder('macos/.venv'),
				() => {
					host.folder('macos/.venv/bin');
					fs.symlinkSync('/nowhere/python3', path.join(mac.venv, 'bin/python'));
				},
				() => mac.python(path.join(mac.venv, 'bin/python'))
			]) {
				make();
				const run = mac.install({ ERGOPTI_MLX_REPAIR: '1' });
				assert.equal(run.status, 0, `${make}: ${run.stderr}`);
				const [first, ...others] = FRESH;
				assert.deepEqual(mac.markers(run), [first, 'VENV_REMOVING', ...others]);
				assert.ok(mac.worked().at(-1).includes('--refresh'));
				assert.deepEqual(mac.beside(mac.venv), []);
				const removed = /Removing .* before rebuilding the MLX venv\./.test(run.stderr);
				assert.equal(removed, make.name !== 'nothing', 'what is removed is said');
				fs.rmSync(mac.venv, { recursive: true });
			}
			host.forget();
			assert.equal(mac.install({ ERGOPTI_MLX_REPAIR: '0' }).status, 0);
			assert.equal(mac.worked().at(-1).includes('--refresh'), false);
		}
	],
	[
		'a folder whose name looks like a kind of program changes nothing',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.uv('brew/uv');
			const run = mac.install({ ...APPLICATION, HOME: host.folder('Mach-O home') });
			assert.equal(run.status, 0, run.stderr);
			assert.doesNotMatch(run.stderr, /another processor/);
		}
	],
	...environmentScenarios(prepare)
]);
