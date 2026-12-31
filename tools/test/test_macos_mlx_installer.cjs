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
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { folderName } = require('./lib/app-dirs.cjs');
const { quote, runScenarios } = require('./lib/macos_script_host.cjs');
const { installerOn } = require('./lib/macos_uv_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The MLX installer is a macOS shell script; not run on Windows.');
	process.exit(0);
}

const FRESH = [
	'VENV_SYNC_RAN',
	'VENV_CREATING',
	'VENV_CREATED',
	'DEPS_SYNCING',
	'DEPS_SYNCED',
	'IMPORT_CHECKING'
];
const PACKAGES = ['mlx_lm', 'huggingface_hub', 'jinja2', 'safetensors', 'truststore'];
const MANAGED = 'cpython-3.11-macos-aarch64-none';
const VERSION = '9.9.9';
const RELAY = 'http://relay.example:3128';
const APPLICATION = { ERGOPTI_CONFIG_DIR: '/Applications/some' };
const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** The installer with its project and, unless told otherwise, a uv. */
function prepare(host, { uv = true } = {}) {
	const mac = installerOn(host, 'ensure-mlx-deps.sh', ['uv-release.sh']);
	const folder = path.dirname(mac.file);
	host.write(path.join(mac.driver, 'pyproject.toml'), '[project]\n');
	host.write(path.join(mac.driver, 'uv.lock'), 'version = 1\n');
	const served = host.folder('served');
	host.double(
		'curl',
		`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
file=${quote(served)}/$(basename "$2")
[ -e "$file" ] || { echo 'curl: (22) 404' >&2; exit 22; }
cp "$file" "$out"`
	);
	const own = path.join(host.home, '.local/bin/uv');
	if (uv) mac.uv(own);
	const venv = path.join(mac.driver, '.venv');
	const python = (target) => path.join(target, 'bin/python');
	return {
		...mac,
		folder,
		served,
		own,
		venv,
		python: mac.python,
		markers: (run) => run.stdout.split('\n').slice(0, -1),
		beside: (target) =>
			fs
				.readdirSync(path.dirname(target))
				.filter((name) => name.startsWith(`${path.basename(target)}.`)),
		worked: () => host.calls('uv').filter(([command]) => !command.startsWith('--')),
		left: () => fs.readdirSync(host.temporary),
		/** Pins a wheel and serves it; `inside` is the program it holds. */
		pin(inside = `uv-${VERSION}.data/scripts/uv`, built = 'arm64') {
			const program = mac.uv(mac.at('uv-program'), built);
			// The archive may not say that its program can be started.
			fs.chmodSync(program, 0o644);
			const made = host.run(host.python, [
				'-c',
				'import sys, zipfile\nwith zipfile.ZipFile(sys.argv[1], "w") as wheel: wheel.write(sys.argv[2], sys.argv[3])',
				path.join(served, 'uv.whl'),
				program,
				inside
			]);
			assert.equal(made.status, 0, made.stderr);
			host.write(
				path.join(folder, 'uv-release.sh'),
				`UV_RELEASE_VERSION=${VERSION}
UV_WHEEL_ARM64_URL=https://files.example/uv.whl
UV_WHEEL_ARM64_SHA256=${digest(fs.readFileSync(path.join(served, 'uv.whl')))}
`
			);
		},
		/** An environment of a former run, valid unless told otherwise. */
		installed({ target = venv, fingerprint = mac.fingerprint(mac.driver) } = {}) {
			mac.python(python(target));
			host.write(path.join(target, 'pyvenv.cfg'), 'home = /fixture\n');
			host.write(path.join(target, '.last_sync_hash'), fingerprint);
			host.write(path.join(target, 'mine.txt'), 'former');
			for (const name of PACKAGES)
				host.folder(path.relative(host.root, target), 'lib/python3.12/site-packages', name);
		}
	};
}

/** Requires the environment of a former run to be whole, alone and in place. */
function keepsFormer(mac) {
	assert.equal(fs.readFileSync(path.join(mac.venv, 'mine.txt'), 'utf8'), 'former');
	assert.deepEqual(mac.beside(mac.venv), []);
}

/**
 * What a download does that is still writing when its owner is told to stop: it
 * notes whether its folder is there to the end.
 */
const endsLate = (host, folder, signal) =>
	`folder=${folder}; kill -${signal} $PPID; /bin/sleep 0.4; [ -d "$folder" ] && echo 'late|whole' >> ${quote(host.log)} || echo 'late|gone' >> ${quote(host.log)}`;

/**
 * The launcher of the application, which downloads natively: it reads its order
 * on stdin and serves the file of that name.
 */
function launcherOn(host, mac) {
	const name = folderName('macos');
	const launcher = host.write(
		`${name}.app/Contents/MacOS/${name}`,
		`#!/bin/sh
printf 'launcher|%s|%s\\n' "$1" "$2" >> ${quote(host.log)}
[ ! -e ${quote(mac.at('launcher-refuses'))} ] || exit 1
if [ -e ${quote(mac.at('launcher-signals'))} ]; then ${endsLate(host, '$(dirname "$(/usr/bin/sed \'s/.*"output":"\\([^"]*\\)".*/\\1/\')")', `$(cat ${quote(mac.at('launcher-signals'))})`)}; exit 1; fi
[ ! -e ${quote(mac.at('launcher-interrupts'))} ] || kill -INT $PPID
exec ${quote(host.python)} -c '
import json, shutil, sys
order = json.load(sys.stdin)
open(sys.argv[2], "w").write(json.dumps(order))
shutil.copyfile(sys.argv[1] + "/" + order["url"].split("/")[-1], order["output"])
' ${quote(mac.served)} ${quote(mac.at('order.json'))}
`,
		0o755
	);
	host.write(path.join(mac.folder, 'managed_bootstrap_http.py'), '');
	const { dev, ino } = fs.statSync(launcher);
	return {
		...APPLICATION,
		ERGOPTI_LAUNCHER_EXECUTABLE: launcher,
		ERGOPTI_LAUNCHER_DEVICE: String(dev),
		ERGOPTI_LAUNCHER_INODE: String(ino)
	};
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
		'a Mac without uv gets the pinned one, once it is the pinned one',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.pin();
			const relay = { HTTPS_PROXY: RELAY };
			const run = mac.install(relay);
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(mac.markers(run), ['UV_INSTALLING', 'UV_INSTALLED', ...FRESH]);
			assert.equal(fs.statSync(mac.own).mode & 0o777, 0o755);
			assert.match(run.stderr, /Installation de uv 9\.9\.9 depuis PyPI…/);
			assert.deepEqual(mac.left(), []);
			fs.rmSync(mac.own);
			fs.rmSync(mac.venv, { recursive: true });
			assert.equal(mac.install({ ...relay, ...APPLICATION }).status, 0);
			assert.ok(fs.existsSync(path.join(mac.support, 'mlx-uv/bin/uv')));
			assert.equal(fs.existsSync(mac.own), false, 'nothing outside its own folder');
		}
	],
	[
		'a uv that cannot be fetched, unpacked or run is said, and nothing is installed',
		(host) => {
			const mac = prepare(host, { uv: false });
			const relay = { HTTPS_PROXY: RELAY };
			const refuses = (words) => {
				host.forget();
				const run = mac.install(relay);
				assert.equal(run.status, 1, run.stderr);
				for (const sentence of [words].flat()) assert.match(run.stderr, sentence);
				assert.deepEqual(mac.markers(run), ['UV_INSTALLING']);
				assert.deepEqual(mac.left(), []);
				return host.calls('curl').length;
			};
			const impossible = /Téléchargement \/ installation de uv impossible/;
			mac.pin();
			fs.renameSync(path.join(mac.served, 'uv.whl'), path.join(mac.served, 'away'));
			assert.equal(refuses(impossible), 6, 'six tries');
			assert.equal(fs.existsSync(mac.own), false);
			fs.writeFileSync(path.join(mac.served, 'uv.whl'), 'forged');
			refuses(/does not match its pinned SHA-256/);
			assert.equal(fs.existsSync(mac.own), false);
			mac.pin('another/file');
			refuses([/The uv 9\.9\.9 wheel could not be unpacked\./, impossible]);
			mac.pin(undefined, 'x86_64');
			assert.equal(refuses(/uv installé mais introuvable/), 1);
			const intel = mac.install({ ...relay, ERGOPTI_NATIVE_ARCH: 'x86_64' });
			assert.equal(intel.status, 0, 'a uv of the machine itself is used');
			fs.rmSync(mac.own);
			fs.rmSync(mac.venv, { recursive: true });
			host.double('uname', 'echo x86_64');
			host.forget();
			assert.equal(refuses(/MLX needs Apple silicon; this Mac runs x86_64\./), 0);
			assert.deepEqual(mac.worked(), []);
		}
	],
	[
		'a folder uv cannot be written into is an error of the installation',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.pin();
			host.write('home/.local/bin', 'a file');
			const run = mac.install({ HTTPS_PROXY: RELAY });
			assert.equal(run.status, 1);
			assert.match(run.stderr, /Téléchargement \/ installation de uv impossible/);
			assert.deepEqual(mac.left(), []);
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
		'an interpreter uv does not have yet is brought by uv, with several tries',
		(host) => {
			const mac = prepare(host);
			host.write('uv-python-find-fails', '1');
			host.write('uv-python-install-fails', '2');
			const run = mac.install();
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(mac.markers(run), ['PYTHON_INSTALLING', 'PYTHON_INSTALLED', ...FRESH]);
			assert.deepEqual(
				mac.worked().slice(0, 4),
				[['python', 'find', MANAGED]].concat(Array(3).fill(['python', 'install', MANAGED]))
			);
			assert.match(run.stderr, /Téléchargement de Python 3\.11 via uv/);
			host.write('uv-python-find-fails', '1');
			host.write('uv-python-install-fails', '99');
			fs.rmSync(mac.venv, { recursive: true });
			const refused = mac.install();
			assert.equal(refused.status, 1);
			assert.match(refused.stderr, /Échec du téléchargement de Python 3\.11 via uv\./);
			host.write('uv-python-find-fails', '1');
			host.write('scutil-refuses', '');
			const closed = mac.install();
			assert.equal(closed.status, 78, 'a refused network stops before uv downloads');
			assert.equal(closed.stdout, '');
		}
	],
	[
		'a native Python the application found is used, the first that fits',
		(host) => {
			const mac = prepare(host);
			const intel = mac.python('pythons/intel', { built: 'x86_64' });
			const old = mac.python('pythons/old', { answer: 1 });
			const good = mac.python('pythons/good', { built: 'arm64' });
			const other = mac.python('pythons/other');
			const closed = host.write('pythons/closed', 'nothing');
			const list = [closed, intel, old, good, other].join(':');
			const run = mac.install({ ERGOPTI_NATIVE_PYTHONS: list });
			assert.equal(run.status, 0, run.stderr);
			assert.equal(mac.worked()[0].at(-1), good);
			assert.equal(mac.started().includes(intel), false);
			assert.equal(mac.started().includes(other), false);
			assert.ok(run.stderr.includes(`Using the native Python ${good}: no interpreter download.`));
			assert.equal(mac.handed('sync').UV_PYTHON_DOWNLOADS, 'never');
			assert.equal(mac.handed('sync').UV_PYTHON_PREFERENCE, 'only-system');
			fs.rmSync(mac.venv, { recursive: true });
			host.forget();
			assert.equal(mac.install({ ERGOPTI_NATIVE_PYTHONS: `${intel}:${old}` }).status, 0);
			assert.equal(mac.worked()[1].at(-1), MANAGED);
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
		'an installation that is stopped puts everything back and keeps the signal in its status',
		async (host) => {
			const mac = prepare(host);
			mac.installed({ fingerprint: 'older' });
			for (const [signal, status] of [
				['SIGTERM', 143],
				['SIGHUP', 129],
				['SIGINT', 130]
			]) {
				fs.rmSync(mac.at('uv-is-waiting'), { force: true });
				assert.equal(await mac.interrupt(signal), status);
				keepsFormer(mac);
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
		'under the application every download goes through the native launcher',
		(host) => {
			const mac = prepare(host);
			const native = launcherOn(host, mac);
			const tool = path.join(mac.folder, 'managed_bootstrap_http.py');
			const helper = mac.python('helper-python');
			fs.writeFileSync(
				helper,
				`#!/bin/sh\nline=helper; for word in "$@"; do line="$line|$word"; done; printf '%s\\n' "$line" >> '${host.log}'\n[ ! -e '${mac.at('helper-fails')}' ]\n`
			);
			host.write('uv-python-find-fails', '1');
			host.write('scutil-refuses', '');
			const run = mac.install({ ...native, ERGOPTI_BOOTSTRAP_PYTHON: helper });
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(mac.markers(run), ['PYTHON_INSTALLING', 'PYTHON_INSTALLED', ...FRESH]);
			assert.equal(mac.handed('venv').UV_SYSTEM_CERTS, '1');
			assert.equal(mac.handed('venv').NO_PROXY, 'localhost,127.0.0.1,::1');
			const limits = ['--timeout', '600', '--idle-timeout', '60'];
			assert.deepEqual(host.calls('helper'), [
				[tool, ...limits, 'python-install', '--uv', mac.own, '--request', MANAGED]
			]);
			const [, candidate] = mac.worked().at(-1);
			assert.deepEqual(mac.worked().at(-1), [
				'venv',
				candidate,
				'--python',
				MANAGED,
				'--offline',
				'--no-python-downloads'
			]);
			assert.deepEqual(host.calls('offline'), [
				[
					tool,
					...limits,
					'sync',
					'--uv',
					mac.own,
					'--project',
					mac.driver,
					'--python',
					`${candidate}/bin/python`
				]
			]);
			assert.ok(host.calls('scutil').length <= 1, 'no opaque admission is asked');
			host.write('offline-fails', '');
			fs.rmSync(path.join(mac.support, 'mlx-venv'), { recursive: true });
			const refused = mac.install({ ...native, ERGOPTI_BOOTSTRAP_PYTHON: helper });
			assert.equal(refused.status, 1);
			assert.match(refused.stderr, /uv sync failed/);
			// A relay of the environment keeps the ordinary uv.
			fs.rmSync(mac.at('offline-fails'));
			host.forget();
			assert.equal(
				mac.install({ ...native, HTTPS_PROXY: RELAY, ERGOPTI_BOOTSTRAP_PYTHON: helper }).status,
				0
			);
			assert.equal(mac.worked().at(-1)[0], 'sync');
			assert.deepEqual(host.calls('offline'), []);
			// With a Python at hand the launcher itself is not needed; without one it is.
			host.forget();
			const unknown = { ...native, ERGOPTI_LAUNCHER_INODE: '1' };
			fs.rmSync(mac.at('scutil-refuses'));
			fs.rmSync(path.join(mac.support, 'mlx-venv'), { recursive: true });
			assert.equal(mac.install({ ...unknown, ERGOPTI_BOOTSTRAP_PYTHON: helper }).status, 0);
			assert.equal(host.calls('offline').length, 1);
			host.forget();
			fs.rmSync(path.join(mac.support, 'mlx-venv'), { recursive: true });
			assert.equal(mac.install(unknown).status, 0);
			assert.deepEqual(host.calls('offline'), []);
			assert.equal(mac.worked().at(-1)[0], 'sync');
			// So does an application without the helper.
			fs.rmSync(tool);
			fs.rmSync(path.join(mac.support, 'mlx-venv'), { recursive: true });
			assert.equal(mac.install({ ...native, ERGOPTI_BOOTSTRAP_PYTHON: helper }).status, 0);
			assert.deepEqual(host.calls('offline'), []);
		}
	],
	[
		'a Mac without any Python gets the pinned one through the launcher',
		(host) => {
			const mac = prepare(host);
			const native = launcherOn(host, mac);
			const archive = 'the pinned archive';
			fs.writeFileSync(path.join(mac.served, 'python.tar.gz'), archive);
			const pin = ({ uv = VERSION, request = 'cpython-3.11.0-macos-aarch64-none' } = {}) =>
				host.write(
					path.join(mac.folder, 'managed-python-release.sh'),
					`MANAGED_PYTHON_UV_RELEASE=${uv}
MANAGED_PYTHON_REQUEST=${request}
MANAGED_PYTHON_URL=https://files.example/python.tar.gz
MANAGED_PYTHON_SHA256=${digest(archive)}
MANAGED_PYTHON_CACHE_BASENAME=cached.tar.gz
MANAGED_PYTHON_DOWNLOADS_BASENAME=downloads.json
`
				);
			mac.pin();
			const downloads = host.write(path.join(mac.folder, 'downloads.json'), '{}');
			const found = mac.python('found-python', { built: 'arm64' });
			host.write('uv-finds', `${found}\n`);
			const missing = () => host.write('uv-python-find-fails', '1');
			pin();
			missing();
			const run = mac.install(native);
			assert.equal(run.status, 0, run.stderr);
			assert.deepEqual(host.calls('launcher'), [['--managed-bootstrap-download', '600000']]);
			const order = JSON.parse(fs.readFileSync(mac.at('order.json'), 'utf8'));
			assert.equal(order.url, 'https://files.example/python.tar.gz');
			assert.equal(order.sha256, digest(archive));
			assert.equal(path.basename(order.output), 'cached.tar.gz');
			const request = 'cpython-3.11.0-macos-aarch64-none';
			assert.deepEqual(mac.worked().slice(1, 3), [
				[
					'python',
					'install',
					request,
					'--offline',
					'--no-config',
					'--python-downloads-json-url',
					downloads
				],
				['python', 'find', request, '--offline']
			]);
			assert.deepEqual(mac.left(), []);
			const environment = path.join(mac.support, 'mlx-venv');
			fs.rmSync(environment, { recursive: true });
			missing();
			const elsewhere = mac.install({ ...native, TMPDIR: undefined });
			assert.equal(elsewhere.status, 0, 'the system folder serves too');
			const refuses = (spoil, tries, emptied = true) => {
				fs.rmSync(environment, { recursive: true, force: true });
				missing();
				spoil();
				host.forget();
				const refused = mac.install(native);
				assert.equal(refused.status, 1, `${spoil}: ${refused.stderr}`);
				assert.match(refused.stderr, /Échec du téléchargement de Python 3\.11 via uv\./);
				assert.doesNotMatch(refused.stderr, /release\.sh: No such file/);
				assert.deepEqual(mac.markers(refused), ['PYTHON_INSTALLING']);
				if (emptied) assert.deepEqual(mac.left(), []);
				for (const name of mac.left())
					fs.rmSync(path.join(host.temporary, name), { recursive: true });
				assert.equal(host.calls('sleep').length, tries - 1, `${spoil}`);
			};
			// What will not change is not tried again.
			refuses(() => pin({ uv: '8.8.8' }), 1);
			refuses(() => pin({ request: 'cpython-3.12.0-macos-aarch64-none' }), 1);
			refuses(() => pin({ request: 'cpython-3.11.0-macos-x86_64-none' }), 1);
			refuses(
				() => host.write(path.join(mac.folder, 'managed-python-release.sh'), 'return 78\n'),
				1
			);
			refuses(() => fs.rmSync(path.join(mac.folder, 'managed-python-release.sh')), 1);
			refuses(() => (pin(), fs.rmSync(downloads)), 1);
			// What may change is.
			refuses(() => (fs.writeFileSync(downloads, '{}'), host.write('launcher-refuses', '')), 6);
			fs.rmSync(mac.at('launcher-refuses'));
			refuses(() => host.write('launcher-interrupts', ''), 6);
			fs.rmSync(mac.at('launcher-interrupts'));
			for (const signal of ['TERM', 'HUP']) {
				refuses(() => host.write('launcher-signals', signal), 6);
				assert.deepEqual(host.calls('late'), Array(6).fill(['whole']), signal);
			}
			fs.rmSync(mac.at('launcher-signals'));
			host.write('stat-refuses', '*/ergopti-native-python.*');
			refuses(() => {}, 6, false);
			assert.deepEqual(host.calls('launcher'), [], 'a folder nothing can identify stays empty');
			fs.rmSync(mac.at('stat-refuses'));
			const refuse = host.refusing('mktemp');
			refuses(() => refuse('*native-python*'), 6);
			assert.equal(
				host.calls('stat').some((call) => call.at(-1) === ''),
				false
			);
			refuse('');
			refuses(() => host.write('uv-python-find-fails', '99'), 6);
			refuses(() => host.write('uv-finds', '/nowhere/python\n'), 6);
			refuses(() => host.write('uv-finds', `${mac.python('intel', { built: 'x86_64' })}\n`), 6);
		}
	],
	[
		'the folder uv is fetched into is its own, or nothing is fetched',
		(host) => {
			const mac = prepare(host, { uv: false });
			const relay = { HTTPS_PROXY: RELAY };
			const impossible = /Téléchargement \/ installation de uv impossible/;
			mac.pin();
			host.write('stat-refuses', '*/ergopti-uv.*');
			const unknown = mac.install(relay);
			assert.equal(unknown.status, 1);
			assert.match(unknown.stderr, impossible);
			assert.match(unknown.stderr, /Refusing to remove an unverified MLX bootstrap workspace: /);
			assert.deepEqual(host.calls('curl'), []);
			fs.rmSync(mac.at('stat-refuses'));
			const refuse = host.refusing('mktemp');
			refuse('*ergopti-uv*');
			host.forget();
			const none = mac.install(relay);
			assert.equal(none.status, 1);
			assert.match(none.stderr, impossible);
			assert.equal(
				host.calls('stat').some((call) => call.at(-1) === ''),
				false,
				'no folder, nothing to identify'
			);
			assert.equal(host.calls('sleep').length, 5);
			refuse('');
			host.double('rm', `case "$*" in *ergopti-uv.*) exit 1 ;; esac\nexec /bin/rm "$@"`);
			const stuck = mac.install(relay);
			assert.equal(stuck.status, 1, 'a download left behind is an error');
			assert.match(stuck.stderr, /Could not remove the owned MLX bootstrap workspace: /);
			assert.match(stuck.stderr, impossible);
			fs.rmSync(path.join(host.bin, 'rm'));
			fs.rmSync(mac.own);
			fs.rmSync(mac.venv, { recursive: true, force: true });
			const elsewhere = mac.install({ ...relay, TMPDIR: undefined });
			assert.equal(elsewhere.status, 0, 'the system folder serves too');
		}
	],
	[
		'a launcher that brings another file than the pinned uv is caught',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.pin();
			const native = launcherOn(host, mac);
			fs.writeFileSync(path.join(mac.served, 'uv.whl'), 'forged');
			const run = mac.install(native);
			assert.equal(run.status, 1);
			assert.match(
				run.stderr,
				/The uv 9\.9\.9 wheel does not match its pinned SHA-256 \(got [0-9a-f]{64}\)\./
			);
			assert.match(run.stderr, /Téléchargement \/ installation de uv impossible/);
			assert.equal(host.calls('launcher').length, 6);
			assert.deepEqual(mac.left(), []);
		}
	],
	[
		'an origin list that cannot be read is said, and does not stop a direct network',
		(host) => {
			const mac = prepare(host);
			fs.rmSync(mac.at('common/core/network/data/route_origins.json'));
			const run = mac.install();
			assert.equal(run.status, 0, run.stderr);
			assert.match(
				run.stderr,
				/The shared origin inventory of the package installer is unreadable\./
			);
		}
	],
	[
		'without a home folder, or one it can write into, it stops before uv works',
		(host) => {
			const mac = prepare(host);
			const homeless = mac.install({ HOME: undefined });
			assert.notEqual(homeless.status, 0);
			assert.match(homeless.stderr, /HOME: unbound variable/);
			host.write(mac.support, 'a file');
			const closed = mac.install({ ERGOPTI_CONFIG_DIR: '/Applications/some' });
			assert.notEqual(closed.status, 0);
			assert.equal(closed.stdout, '');
			assert.deepEqual(mac.worked(), []);
		}
	],
	[
		'a program whose processor cannot be read is left to the command that starts it',
		(host) => {
			const mac = prepare(host);
			host.write('file-refuses', '');
			const run = mac.install();
			assert.equal(run.status, 0, run.stderr);
		}
	],
	[
		'a former environment that is busy when it is removed does not end inside the new one',
		(host) => {
			const mac = prepare(host);
			mac.installed({ fingerprint: 'older' });
			mac.busyOnce();
			mac.install();
			assert.deepEqual(mac.beside(mac.venv), []);
			assert.deepEqual(
				fs.readdirSync(mac.venv).filter((name) => name.includes('rollback')),
				[]
			);
			assert.equal(fs.existsSync(path.join(mac.venv, 'mine.txt')), false);
		}
	],
	[
		'a former environment that cannot be put back is kept under its other name',
		(host) => {
			const mac = prepare(host);
			mac.installed({ fingerprint: 'older' });
			const refuse = host.refusing('mv');
			// A move of either candidate or former one back to the name in use.
			refuse('*.[br]*.[0-9]* *');
			const run = mac.install();
			assert.equal(run.status, 1);
			const [kept, ...others] = mac.beside(mac.venv);
			assert.deepEqual(others, [], 'the candidate is removed');
			assert.match(kept, /\.rollback\.\d+$/);
			assert.equal(
				fs.readFileSync(path.join(path.dirname(mac.venv), kept, 'mine.txt'), 'utf8'),
				'former'
			);
		}
	],
	[
		'a uv fetched into a folder that changed meanwhile is not a finished installation',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.pin();
			host.double(
				'curl',
				`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
cp ${quote(mac.served)}/uv.whl "$out"
folder=$(dirname "$out")
mv "$folder" "$folder.made" && cp -r "$folder.made" "$folder"`
			);
			const run = mac.install({ HTTPS_PROXY: RELAY });
			assert.equal(run.status, 1);
			assert.match(run.stderr, /Refusing to remove an unverified MLX bootstrap workspace: /);
			assert.match(run.stderr, /Téléchargement \/ installation de uv impossible/);
			assert.equal(mac.left().length, 12, 'neither folder of the six tries is removed');
		}
	],
	[
		'a fetch of uv that is interrupted is no success, even when its file came',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.pin();
			host.double(
				'curl',
				`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
cp ${quote(mac.served)}/uv.whl "$out"
kill -INT $PPID`
			);
			const run = mac.install({ HTTPS_PROXY: RELAY });
			assert.equal(run.status, 1, run.stderr);
			assert.match(run.stderr, /attempt 1\/6 failed \(code 130\)/);
			assert.equal(fs.existsSync(mac.own), false);
			assert.deepEqual(mac.left(), []);
		}
	],
	[
		'interrupted while it cleans up, it finishes and keeps the status of what failed',
		(host) => {
			const mac = prepare(host);
			host.write('uv-sync-fails', '99');
			mac.interruptedBy('*.bootstrap.*');
			const run = mac.install();
			assert.equal(run.status, 1, run.stderr);
			assert.deepEqual(mac.beside(mac.venv), []);
		}
	],
	[
		'a fetch that is stopped keeps its folder until the download has ended',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.pin();
			for (const signal of ['TERM', 'HUP']) {
				host.double(
					'curl',
					`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
${endsLate(host, '$(dirname "$out")', signal)}`
				);
				host.forget();
				assert.equal(mac.install({ HTTPS_PROXY: RELAY }).status, 1);
				assert.deepEqual(host.calls('late'), Array(6).fill(['whole']), signal);
				assert.deepEqual(mac.left(), []);
			}
			host.double('curl', 'exit 22');
			mac.interruptedBy('*ergopti-uv.*');
			const run = mac.install({ HTTPS_PROXY: RELAY });
			assert.match(run.stderr, /attempt 1\/6 failed \(code 1\)/, 'the cleanup keeps the status');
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
	[
		'what took the name and the number of the folder uv was fetched into stays',
		(host) => {
			const mac = prepare(host, { uv: false });
			mac.pin();
			host.write('stat-reuses', '');
			for (const [index, change] of ['echo theirs > "$folder"', 'ln -s / "$folder"'].entries()) {
				host.double(
					'curl',
					`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
folder=$(dirname "$out")
rmdir "$folder" && ${change}
exit 22`
				);
				const run = mac.install({ HTTPS_PROXY: RELAY });
				assert.equal(run.status, 1);
				assert.match(run.stderr, /Refusing to remove an unverified MLX bootstrap workspace: /);
				assert.equal(mac.left().length, 6, change);
				fs.renameSync(host.temporary, path.join(host.root, `kept-${index}`));
				host.folder('tmp');
			}
		}
	]
]);
