// tools/test/test_macos_mlx_downloads.cjs

/**
 * ==============================================================================
 * MODULE: What The MLX Installer Brings
 * DESCRIPTION:
 * Runs the shipped ensure-mlx-deps.sh on a Mac that lacks uv, Python or both, and
 * brings them by each route: PyPI, uv itself, the launcher of the application.
 *
 * ROOT CAUSE ENCODED: every other check of this script finds a uv in place. What it
 * downloads is a program it then starts, so a file that is not the pinned one, a
 * fetch that is stopped and a folder that changed hands are refused here.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
	APPLICATION,
	digest,
	endsLate,
	FRESH,
	MANAGED,
	nativeLauncher,
	prepare,
	RELAY,
	VERSION
} = require('./lib/macos_mlx_host.cjs');
const { quote, runScenarios } = require('./lib/macos_script_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The MLX installer is a macOS shell script; not run on Windows.');
	process.exit(0);
}

/** A Mac without Python: the pinned archive is served, and what names it can be spoiled. */
function withoutPython(host) {
	const mac = prepare(host);
	const native = nativeLauncher(host, mac);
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
	missing();
	pin();
	const environment = path.join(mac.support, 'mlx-venv');
	return { archive, downloads, environment, mac, missing, native, pin };
}

runScenarios('MLX download', [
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
		'with a native Python of the application uv is told to download none',
		(host) => {
			const mac = prepare(host);
			const python = mac.python('pythons/good', { built: 'arm64' });
			const run = mac.install({ ERGOPTI_NATIVE_PYTHONS: python });
			assert.equal(run.status, 0, run.stderr);
			assert.ok(run.stderr.includes(`Using the native Python ${python}: no interpreter download.`));
			assert.equal(mac.handed('sync').UV_PYTHON_DOWNLOADS, 'never');
			assert.equal(mac.handed('sync').UV_PYTHON_PREFERENCE, 'only-system');
		}
	],
	[
		'under the application every download goes through the native launcher',
		(host) => {
			const mac = prepare(host);
			const native = nativeLauncher(host, mac);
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
			const { archive, downloads, environment, mac, missing, native } = withoutPython(host);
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
			fs.rmSync(environment, { recursive: true });
			missing();
			const elsewhere = mac.install({ ...native, TMPDIR: undefined });
			assert.equal(elsewhere.status, 0, 'the system folder serves too');
		}
	],
	[
		'what will not change is not fetched again, and nothing half made is used',
		(host) => {
			const { downloads, environment, mac, missing, native, pin } = withoutPython(host);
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
			const native = nativeLauncher(host, mac);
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
