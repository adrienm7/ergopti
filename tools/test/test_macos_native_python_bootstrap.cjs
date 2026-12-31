// tools/test/test_macos_native_python_bootstrap.cjs

/**
 * ==============================================================================
 * MODULE: The Native Python And The Installers That Start From It
 * DESCRIPTION:
 * Runs the shipped ensure-ollama-native-deps.sh and ensure-managed-pyobjc.sh
 * with the real network policy and the real Python bootstrap they source. Only
 * what answers them is made here: the files served, a uv inside its wheel and
 * the native commands.
 *
 * ROOT CAUSE ENCODED: each part was tested behind a stand-in for the next one,
 * and the stand-in of the download checked the digest « as the real one does ».
 * The real one did so only in the native worker: with a relay in the environment
 * or a proxy chosen in the settings, curl fetched the file and nothing looked at
 * it (bootstrap-curl-digest). A uv that did not match its pin was then started.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawn } = require('node:child_process');
const { bashExecutable } = require('../lib/host/git-bash.cjs');
const { folderName } = require('./lib/app-dirs.cjs');
const { quote, runScenarios } = require('./lib/macos_script_host.cjs');
const { installerOn } = require('./lib/macos_uv_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The native Python bootstrap is a macOS shell script; not run on Windows.');
	process.exit(0);
}

const OLLAMA = 'ensure-ollama-native-deps.sh';
const PYOBJC = 'ensure-managed-pyobjc.sh';
const VERSION = '9.9.9';
const RELAY = 'http://relay.example:3128';
const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const APPLICATION = folderName('macos');

/** The uv of the fixture's wheel: it installs a Python where it is told. */
const uvProgram = (host, mark) => `#!/bin/sh
# ${mark}
root=${quote(host.root)}
{ line=uv; for word in "$@"; do line="$line|$word"; done; printf '%s\\n' "$line" >> ${quote(host.log)}; }
[ ! -e "$root/uv-$1-$2-fails" ] || { echo "$2 refused" >&2; exit 23; }
installed="$UV_PYTHON_INSTALL_DIR/cpython-3.11/bin/python3.11"
case "$1 $2" in
	'python install')
		env | grep '^UV_' | sort > "$root/uv-install.env"
		cat "$UV_PYTHON_CACHE_DIR"/* | head -c 14 > "$root/archive-seen"
		mkdir -p "$(dirname "$installed")"
		cp "$root/native-python" "$installed"
		;;
	'python find')
		if [ -e "$root/found-elsewhere" ]; then cat "$root/found-elsewhere"; else echo "$installed"; fi
		;;
	'pip install') ;;
	*) exit 97 ;;
esac
`;

/** Starts a command in a group of its own and signals it once a file is there. */
async function signalled(host, file, waited, signal, environment) {
	const child = spawn(bashExecutable(), [file], {
		cwd: host.root,
		detached: true,
		env: { HOME: host.home, TMPDIR: host.temporary, PATH: '/usr/bin:/bin', ...environment },
		stdio: 'ignore'
	});
	const ended = new Promise((resolve, reject) => {
		child.on('error', reject);
		child.on('exit', (status, by) => resolve(by || status));
	});
	const watch = setInterval(() => {
		if (!fs.existsSync(waited)) return;
		clearInterval(watch);
		process.kill(-child.pid, signal);
	}, 20);
	return ended.finally(() => clearInterval(watch));
}

/** An installer with its pins, its files served, and nothing installed yet. */
function prepare(host, script) {
	const mac = installerOn(host, script, ['native_python_bootstrap.sh']);
	const folder = path.dirname(mac.file);
	const served = host.folder('served');
	const pack = (mark) => {
		host.write('uv-program', uvProgram(host, mark));
		const made = host.run(host.python, [
			'-c',
			'import sys, zipfile\nwith zipfile.ZipFile(sys.argv[1], "w") as wheel: wheel.write(sys.argv[2], sys.argv[3])',
			mac.at('packed.whl'),
			mac.at('uv-program'),
			`uv-${VERSION}.data/scripts/uv`
		]);
		assert.equal(made.status, 0, made.stderr);
		return fs.readFileSync(mac.at('packed.whl'));
	};
	const wheel = pack('genuine');
	const archive = Buffer.from('python archive');
	const pins = (bytes) =>
		host.write(
			path.join(folder, 'uv-release.sh'),
			`UV_RELEASE_VERSION=${VERSION}
UV_WHEEL_ARM64_URL=https://files.example/uv-arm64.whl
UV_WHEEL_ARM64_SHA256=${digest(bytes)}
UV_WHEEL_X86_64_URL=https://files.example/uv-x86_64.whl
UV_WHEEL_X86_64_SHA256=${digest(Buffer.concat([bytes, Buffer.from('intel')]))}
`
		);
	pins(wheel);
	const release = (uv = VERSION) =>
		host.write(
			path.join(folder, 'managed-python-release.sh'),
			`MANAGED_PYTHON_UV_RELEASE=${uv}
MANAGED_PYTHON_REQUEST=cpython-3.11.0-macos-aarch64-none
MANAGED_PYTHON_URL=https://files.example/python.tar.gz
MANAGED_PYTHON_SHA256=${digest(archive)}
MANAGED_PYTHON_CACHE_BASENAME=cached-python.tar.gz
MANAGED_PYTHON_DOWNLOADS_BASENAME=managed-python-downloads.json
`
		);
	release();
	fs.writeFileSync(path.join(served, 'uv-arm64.whl'), wheel);
	fs.writeFileSync(
		path.join(served, 'uv-x86_64.whl'),
		Buffer.concat([wheel, Buffer.from('intel')])
	);
	fs.writeFileSync(path.join(served, 'python.tar.gz'), archive);
	// curl -LsSf <limits…> -o <file> <address>
	host.double(
		'curl',
		`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
[ ! -e ${quote(mac.at('waits'))} ] || { printf partial > "$out"; : > ${quote(mac.at('is-waiting'))}; exec /bin/sleep 60; }
file=${quote(served)}/$(basename "$2")
[ -e "$file" ] || { echo 'curl: (22) 404' >&2; exit 22; }
cp "$file" "$out"`
	);
	for (const name of ['curl', 'shasum'])
		host.write(`foreign/${name}`, '#!/bin/sh\nexit 99\n', 0o755);
	host.write(
		'native-python',
		`#!/bin/sh\nprintf 'python|%s\\n' "$1" >> ${quote(host.log)}\nexec ${quote(host.python)} "$@"\n`,
		0o755
	);
	const prefix = path.join(
		host.home,
		'Library/Application Support',
		APPLICATION,
		'native-bootstrap'
	);
	return {
		...mac,
		folder,
		served,
		wheel,
		archive,
		pack,
		pins,
		release,
		prefix,
		uvPath: path.join(prefix, 'bin/uv'),
		interpreter: path.join(prefix, 'python/cpython-3.11/bin/python3.11'),
		/** Runs it through a relay of the environment: the way that ends in curl. */
		install: (extra) =>
			host.run(bashExecutable(), [mac.file], {
				HTTPS_PROXY: RELAY,
				// A command of the caller's PATH must never stand in for the system's.
				PATH: `${host.folder('foreign')}:/usr/bin:/bin`,
				ERGOPTI_BOOTSTRAP_TIMEOUT_MS: '1800999',
				...extra
			}),
		/** The names curl was asked for. */
		fetched: () => host.calls('curl').map((call) => path.basename(call.at(-1))),
		/** What the run left in the temporary folder. */
		left: () => fs.readdirSync(host.temporary)
	};
}

/** The Ollama installer, with a runtime program that notes its arguments. */
function prepareOllama(host) {
	const mac = prepare(host, OLLAMA);
	host.write(
		path.join(mac.folder, 'ollama/managed_ollama_runtime.py'),
		`import os, signal, sys
open(${JSON.stringify(mac.at('runtime.log'))}, 'w').write('\\n'.join(sys.argv[1:]))
if os.path.exists(${JSON.stringify(mac.at('runtime-fails'))}):
    code = int(open(${JSON.stringify(mac.at('runtime-fails'))}).read())
    if code < 0: os.kill(os.getpid(), -code)
    sys.exit(code)
`
	);
	return mac;
}

/** The PyObjC installer, with two wheels and the modules they give. */
function preparePyobjc(host) {
	const mac = prepare(host, PYOBJC);
	const asked = host.run(host.python, ['-c', 'import sys; print("cp%d%d" % sys.version_info[:2])']);
	const tag = asked.stdout.trim();
	const wheels = ['alpha', 'beta'].map((name) => {
		const bytes = Buffer.from(`wheel ${name}`);
		const file = `${name}-1.0-${tag}-${tag}-macosx_10_9_universal2.whl`;
		fs.writeFileSync(path.join(mac.served, file), bytes);
		const url = `https://files.pythonhosted.org/packages/${file}`;
		return { file_name: file, url, sha256: digest(bytes), size: bytes.length };
	});
	const manifest = path.join(mac.folder, 'managed-pyobjc.json');
	const declare = (changes = {}) =>
		host.write(
			manifest,
			JSON.stringify({
				schema_version: 1,
				python_tag: tag,
				import_check: ['json', 're'],
				wheels,
				...changes
			})
		);
	declare();
	return { ...mac, wheels, manifest, declare, link: path.join(mac.prefix, 'app-cloner/python3') };
}

const STAGES = ['uv_download', 'uv_extract', 'python_download', 'python_install', 'python_find'];
/** The stages a run went through, in order. */
const stagesOf = (run) => [...run.stderr.matchAll(/^\[[\w-]+\] stage: (.*)$/gm)].map((m) => m[1]);

runScenarios('native Python', [
	[
		'(bootstrap-curl-digest) a uv that is not the pinned one is never started',
		(host) => {
			const mac = prepareOllama(host);
			fs.writeFileSync(path.join(mac.served, 'uv-arm64.whl'), mac.pack('forged'));
			for (const extra of [
				{},
				{ HTTPS_PROXY: undefined, ERGOPTI_PROXY_OVERRIDE: RELAY },
				{
					HTTPS_PROXY: undefined,
					ERGOPTI_PROXY_OVERRIDE: 'direct',
					ERGOPTI_LAUNCHER_EXECUTABLE: '/some'
				}
			]) {
				host.forget();
				const run = mac.install(extra);
				assert.notEqual(run.status, 0, `${JSON.stringify(extra)}: ${run.stderr}`);
				assert.deepEqual(host.calls('uv'), [], 'the forged uv did not run');
				assert.equal(fs.existsSync(mac.uvPath), false);
				assert.equal(fs.existsSync(path.join(mac.prefix, 'uv.whl')), false);
				assert.deepEqual(mac.left(), []);
				assert.match(run.stderr, /does not match its pinned SHA-256/);
			}
		}
	],
	[
		'a first installation fetches the pinned files, then hands its own Python to the runtime',
		(host) => {
			const mac = prepareOllama(host);
			const inherited = host.write('foreign/python', '#!/bin/sh\nexit 0\n', 0o755);
			const run = mac.install({ ERGOPTI_BOOTSTRAP_PYTHON: inherited });
			assert.equal(run.status, 0, run.stderr);
			assert.equal(run.stdout, 'OLLAMA_INSTALLING\nOLLAMA_VERIFIED\nOLLAMA_INSTALLED\n');
			assert.deepEqual(stagesOf(run), ['python_bootstrap', ...STAGES, 'runtime_install']);
			assert.deepEqual(mac.fetched(), ['uv-arm64.whl', 'python.tar.gz']);
			assert.deepEqual(host.calls('uv'), [
				[
					'python',
					'install',
					'cpython-3.11.0-macos-aarch64-none',
					'--offline',
					'--no-config',
					'--python-downloads-json-url',
					path.join(mac.folder, 'managed-python-downloads.json')
				],
				['python', 'find', 'cpython-3.11.0-macos-aarch64-none', '--offline']
			]);
			assert.equal(fs.readFileSync(mac.at('archive-seen'), 'utf8'), String(mac.archive));
			const given = fs.readFileSync(mac.at('uv-install.env'), 'utf8').trim().split('\n');
			assert.deepEqual(
				given.filter((line) => !line.startsWith('UV_PYTHON_CACHE_DIR=')),
				[
					`UV_CACHE_DIR=${mac.prefix}/cache`,
					`UV_INSTALL_DIR=${mac.prefix}/bin`,
					'UV_NO_MODIFY_PATH=1',
					`UV_PYTHON_BIN_DIR=${mac.prefix}/python-bin`,
					'UV_PYTHON_DOWNLOADS=manual',
					`UV_PYTHON_INSTALL_DIR=${mac.prefix}/python`,
					'UV_SYSTEM_CERTS=1'
				]
			);
			assert.equal(
				fs.readFileSync(mac.at('runtime.log'), 'utf8').replaceAll('\n', ' '),
				'install --timeout 1800 --idle-timeout 60 --connect-timeout 30 --minimum-bytes-per-second 1024'
			);
			assert.deepEqual(host.calls('python'), [
				[path.join(mac.folder, 'ollama/managed_ollama_runtime.py')]
			]);
			assert.equal(fs.statSync(mac.prefix).mode & 0o777, 0o700, 'the runtime is private');
			assert.deepEqual(fs.readdirSync(mac.prefix).sort(), [
				'bin',
				'cache',
				'python',
				'python-bin',
				'uv.whl'
			]);
			assert.deepEqual(mac.left(), []);
			assert.doesNotMatch(run.stderr, /command not found|ERROR|No such file/);
			assert.equal(mac.install({ TMPDIR: undefined }).status, 0, 'the system folder serves too');
		}
	],
	[
		'a kept wheel is used again only while it is the pinned one, and so is the uv it holds',
		(host) => {
			const mac = prepareOllama(host);
			assert.equal(mac.install().status, 0);
			const inode = () => fs.statSync(mac.uvPath).ino;
			const first = inode();
			host.forget();
			const again = mac.install();
			assert.equal(again.status, 0, again.stderr);
			assert.deepEqual(mac.fetched(), ['python.tar.gz'], 'the wheel is not fetched again');
			assert.deepEqual(stagesOf(again).slice(1, -1), STAGES.slice(1));
			assert.equal(inode(), first, 'nor is the program replaced');
			fs.writeFileSync(mac.uvPath, '#!/bin/sh\necho forged\n');
			assert.equal(mac.install().status, 0);
			assert.match(fs.readFileSync(mac.uvPath, 'utf8'), /# genuine/, 'an altered uv is restored');
			fs.writeFileSync(path.join(mac.prefix, 'uv.whl'), 'altered');
			host.forget();
			assert.equal(mac.install().status, 0);
			assert.deepEqual(mac.fetched(), ['uv-arm64.whl', 'python.tar.gz']);
			assert.deepEqual(fs.readFileSync(path.join(mac.prefix, 'uv.whl')), mac.wheel);
		}
	],
	[
		'a link in place of a file or a folder of the runtime is refused, never followed',
		(host) => {
			const mac = prepareOllama(host);
			assert.equal(mac.install().status, 0);
			const outside = host.folder('outside');
			const cases = [mac.uvPath, path.join(mac.prefix, 'uv.whl')].concat(
				['bin', 'cache', 'python', 'python-bin'].map((name) => path.join(mac.prefix, name)),
				mac.prefix
			);
			for (const target of cases) {
				const kept = path.join(host.root, 'kept');
				const folder = fs.statSync(target).isDirectory();
				fs.renameSync(target, kept);
				// Even the genuine file is not taken through a link.
				const aim = folder ? outside : host.write('outside.bin', fs.readFileSync(kept));
				fs.symlinkSync(aim, target);
				host.forget();
				const run = mac.install();
				assert.equal(run.status, 78, `${path.basename(target)}: ${run.stderr}`);
				assert.deepEqual(host.calls('uv'), []);
				assert.equal(fs.readlinkSync(target), aim);
				assert.deepEqual(fs.readdirSync(outside), []);
				if (!folder) assert.deepEqual(fs.readFileSync(aim), fs.readFileSync(kept));
				assert.deepEqual(mac.left(), []);
				fs.rmSync(target);
				fs.renameSync(kept, target);
			}
			// A file where a folder belongs.
			fs.rmSync(path.join(mac.prefix, 'cache'), { recursive: true });
			host.write(path.join(mac.prefix, 'cache'), 'mine');
			assert.equal(mac.install().status, 1);
			assert.equal(fs.readFileSync(path.join(mac.prefix, 'cache'), 'utf8'), 'mine');
		}
	],
	[
		'each processor gets its own uv, and an unknown one nothing',
		(host) => {
			const mac = prepareOllama(host);
			assert.equal(mac.install({ ERGOPTI_NATIVE_ARCH: 'x86_64' }).status, 0);
			assert.equal(mac.fetched()[0], 'uv-x86_64.whl');
			host.double('uname', 'echo ppc');
			for (const extra of [{}, { ERGOPTI_NATIVE_ARCH: 'i386' }]) {
				host.forget();
				const run = mac.install(extra);
				assert.equal(run.status, 78);
				assert.deepEqual(mac.fetched(), []);
				assert.match(run.stderr, /ERROR: stage python_bootstrap ended with exit 78\.$/m);
			}
		}
	],
	[
		'pins that are missing or meant for another uv stop everything',
		(host) => {
			const mac = prepareOllama(host);
			mac.release('8.8.8');
			assert.equal(mac.install().status, 78);
			host.write(path.join(mac.folder, 'managed-python-release.sh'), 'return 78\n');
			assert.equal(mac.install().status, 78);
			fs.rmSync(path.join(mac.folder, 'managed-python-release.sh'));
			const without = mac.install();
			assert.equal(without.status, 78);
			assert.doesNotMatch(without.stderr, /No such file/, 'it was looked for first');
			assert.deepEqual(mac.fetched(), []);
			assert.equal(fs.existsSync(mac.prefix), false, 'nothing was created');
		}
	],
	[
		'a step that fails names itself, keeps its status and leaves no download behind',
		(host) => {
			const mac = prepareOllama(host);
			const fails = (stage, status, spoil, repair) => {
				spoil();
				const run = mac.install();
				assert.equal(run.status, status, `${stage}: ${run.stderr}`);
				assert.ok(
					run.stderr.endsWith(`[OLLAMA-DEPS] ERROR: stage ${stage} ended with exit ${status}.\n`),
					run.stderr
				);
				assert.equal(run.stdout, 'OLLAMA_INSTALLING\n', 'nothing is announced as installed');
				assert.deepEqual(mac.left(), []);
				repair();
			};
			const served = (name) => path.join(mac.served, name);
			const missing = (name, bytes) => [
				() => fs.rmSync(served(name)),
				() => fs.writeFileSync(served(name), bytes)
			];
			fails('uv_download', 1, ...missing('uv-arm64.whl', mac.wheel));
			const empty = Buffer.from('PK\u0005\u0006'.padEnd(22, '\0'), 'latin1');
			fails(
				'uv_extract',
				1,
				() => {
					fs.writeFileSync(served('uv-arm64.whl'), empty);
					mac.pins(empty);
				},
				() => {
					fs.writeFileSync(served('uv-arm64.whl'), mac.wheel);
					mac.pins(mac.wheel);
				}
			);
			fails('python_download', 1, ...missing('python.tar.gz', mac.archive));
			const mark = (name, content = '') => [
				() => host.write(name, content),
				() => fs.rmSync(mac.at(name))
			];
			fails('python_install', 23, ...mark('uv-python-install-fails'));
			fails('python_find', 1, ...mark('uv-python-find-fails'));
			fails('python_find', 78, ...mark('found-elsewhere', '/usr/bin/python3\n'));
			fails('python_find', 78, ...mark('found-elsewhere', `${mac.prefix}/python/none\n`));
			fails('runtime_install', 5, ...mark('runtime-fails', '5'));
			assert.equal(mac.install().status, 0, 'the next run succeeds');
			host.write('runtime-fails', '-9');
			const killed = mac.install();
			assert.equal(killed.status, 137);
			assert.match(
				killed.stderr,
				/stage runtime_install ended with exit 137 \(signal SIGKILL\)\.$/m
			);
			for (const status of ['128', '255']) {
				host.write('runtime-fails', status);
				const run = mac.install();
				assert.ok(run.stderr.endsWith(`ended with exit ${status}.\n`), 'no signal has that number');
			}
			fs.rmSync(mac.at('runtime-fails'));
			const unbounded = mac.install({ ERGOPTI_BOOTSTRAP_TIMEOUT_MS: undefined });
			assert.notEqual(unbounded.status, 0);
			assert.match(unbounded.stderr, /native bootstrap owner budget is missing/);
		}
	],
	[
		'a refused network is explained, not reported as a missing command',
		(host) => {
			const mac = prepareOllama(host);
			host.write('scutil-refuses', '');
			const run = mac.install({ HTTPS_PROXY: undefined });
			assert.equal(run.status, 1);
			assert.match(
				run.stderr,
				/^\[NATIVE-BOOTSTRAP\] ERROR: The system network configuration is unavailable\. No download was started\.$/m
			);
			assert.doesNotMatch(run.stderr, /command not found/);
			assert.deepEqual(mac.fetched(), []);
			const said = mac.install({ HTTPS_PROXY: undefined, ERGOPTI_PROXY_OVERRIDE: RELAY });
			assert.equal(said.status, 0, said.stderr);
			assert.match(
				said.stderr,
				/^\[NATIVE-BOOTSTRAP\] Downloads use the relay the proxy override/m
			);
		}
	],
	[
		'stopped during a download, the installer ends by that signal and removes the partial file',
		async (host) => {
			const mac = prepareOllama(host);
			for (const signal of ['SIGINT', 'SIGHUP', 'SIGTERM']) {
				host.write('waits', '');
				fs.rmSync(mac.at('is-waiting'), { force: true });
				const ended = await signalled(host, mac.file, mac.at('is-waiting'), signal, {
					HTTPS_PROXY: RELAY
				});
				assert.equal(ended, signal);
				assert.deepEqual(mac.left(), []);
			}
		}
	],
	[
		'PyObjC: the pinned wheels are installed offline in the native Python, then named by one link',
		(host) => {
			const mac = preparePyobjc(host);
			const run = mac.install({ ERGOPTI_BOOTSTRAP_PYTHON: '/usr/bin/false' });
			assert.equal(run.status, 0, run.stderr);
			assert.equal(run.stdout, `PYOBJC_READY\t${mac.link}\n`);
			assert.equal(fs.readlinkSync(mac.link), mac.interpreter);
			assert.deepEqual(stagesOf(run), [
				'python_bootstrap',
				...STAGES,
				'manifest',
				...mac.wheels.map((wheel) => `download_${wheel.file_name}`),
				'install',
				'import_check',
				'stable_link'
			]);
			assert.doesNotMatch(run.stderr, /ERROR/);
			assert.equal(mac.install({ TMPDIR: undefined }).status, 0);
			const install = host.calls('uv').at(-1);
			assert.deepEqual(install.slice(0, -2), [
				'pip',
				'install',
				'--python',
				mac.interpreter,
				'--break-system-packages',
				'--no-deps',
				'--no-index',
				'--offline',
				'--no-config',
				'--reinstall'
			]);
			assert.deepEqual(
				install.slice(-2).map((file) => path.basename(file)),
				mac.wheels.map((wheel) => wheel.file_name)
			);
			assert.deepEqual(mac.left(), []);
		}
	],
	[
		'(bootstrap-curl-digest) PyObjC: a wheel that is not the pinned one is never installed',
		(host) => {
			const mac = preparePyobjc(host);
			const { file_name: name } = mac.wheels[1];
			fs.writeFileSync(path.join(mac.served, name), 'wheel evil');
			const run = mac.install();
			assert.equal(run.status, 1, run.stderr);
			assert.deepEqual(
				host.calls('uv').filter(([command]) => command === 'pip'),
				[],
				'uv installs nothing'
			);
			assert.ok(run.stderr.includes(`${name} served does not match its pinned SHA-256`));
			assert.ok(run.stderr.endsWith(`stage download_${name} ended with exit 1.\n`), run.stderr);
			assert.equal(run.stdout, '');
			assert.deepEqual(mac.left(), []);
		}
	],
	[
		'PyObjC: a manifest that is missing, linked, wrong or empty is refused',
		(host) => {
			const mac = preparePyobjc(host);
			fs.renameSync(mac.manifest, `${mac.manifest}.away`);
			assert.equal(mac.install().status, 78);
			fs.symlinkSync(`${mac.manifest}.away`, mac.manifest);
			assert.equal(mac.install().status, 78);
			assert.deepEqual(mac.fetched(), [], 'refused before the first download');
			fs.rmSync(mac.manifest);
			for (const changes of [
				{ schema_version: 2 },
				{ python_tag: 'cp27' },
				{ import_check: ['os; evil'] },
				{ wheels: [] },
				{ import_check: [] },
				{ wheels: [], import_check: [] },
				{ wheels: [{ ...mac.wheels[0], size: 0 }] }
			]) {
				mac.declare(changes);
				const run = mac.install();
				assert.equal(run.status, 78, JSON.stringify(changes));
				assert.match(run.stderr, /^\[PYOBJC\] ERROR: stage \S+ ended with exit 78\.$/m);
				assert.equal(
					host.calls('uv').some(([command]) => command === 'pip'),
					false
				);
				assert.deepEqual(mac.left(), []);
			}
		}
	],
	[
		'PyObjC: an installation or an import that fails keeps the link of the former run',
		(host) => {
			const mac = preparePyobjc(host);
			fs.mkdirSync(path.dirname(mac.link), { recursive: true });
			fs.symlinkSync('/former/python3', mac.link);
			host.write('uv-pip-install-fails', '');
			const refused = mac.install();
			assert.equal(refused.status, 23);
			assert.match(refused.stderr, /stage install ended with exit 23\.$/m);
			fs.rmSync(mac.at('uv-pip-install-fails'));
			mac.declare({ import_check: ['json', 'no_such_module_here'] });
			const broken = mac.install();
			assert.equal(broken.status, 1);
			assert.match(broken.stderr, /stage import_check ended with exit 1\.$/m);
			assert.equal(fs.readlinkSync(mac.link), '/former/python3');
			mac.declare();
			assert.equal(mac.install().status, 0);
			assert.equal(fs.readlinkSync(mac.link), mac.interpreter, 'then it follows the new Python');
			assert.deepEqual(fs.readdirSync(path.dirname(mac.link)), ['python3']);
		}
	],
	[
		'PyObjC: a link in place of the folder of the link is refused',
		(host) => {
			const mac = preparePyobjc(host);
			const outside = host.folder('outside');
			host.folder(path.relative(host.root, mac.prefix));
			fs.symlinkSync(outside, path.dirname(mac.link));
			const run = mac.install();
			assert.equal(run.status, 78, run.stderr);
			assert.match(run.stderr, /stage stable_link ended with exit 78\.$/m);
			assert.deepEqual(fs.readdirSync(outside), []);
		}
	],
	[
		'both installers read their sources from the folder the native owner names for its snapshot',
		(host) => {
			for (const prepared of [prepareOllama, preparePyobjc]) {
				const mac = prepared(host);
				const snapshot = host.write('snapshot/script.sh', fs.readFileSync(mac.file));
				const named = {
					ERGOPTI_BOOTSTRAP_SNAPSHOT: snapshot,
					ERGOPTI_BOOTSTRAP_SCRIPT_DIR: mac.folder
				};
				const run = (extra) =>
					host.run(bashExecutable(), [snapshot], {
						HTTPS_PROXY: RELAY,
						ERGOPTI_BOOTSTRAP_TIMEOUT_MS: '1000',
						PATH: '/usr/bin:/bin',
						...extra
					});
				const good = run(named);
				assert.equal(good.status, 0, good.stderr);
				for (const extra of [
					{},
					{ ...named, ERGOPTI_BOOTSTRAP_SCRIPT_DIR: undefined },
					{ ...named, ERGOPTI_BOOTSTRAP_SNAPSHOT: '/another/script.sh' }
				])
					assert.notEqual(run(extra).status, 0, 'its own folder holds no source');
				const direct = mac.install({ ...named, ERGOPTI_BOOTSTRAP_SCRIPT_DIR: '/nowhere' });
				assert.equal(direct.status, 0, 'the shipped file reads its own folder');
			}
		}
	],
	[
		'without a home folder, or without anyone to tell, nothing is fetched',
		(host) => {
			for (const prepared of [prepareOllama, preparePyobjc]) {
				const mac = prepared(host);
				const homeless = mac.install({ HOME: undefined });
				assert.notEqual(homeless.status, 0);
				assert.match(homeless.stderr, /HOME: unbound variable/);
			}
			const mac = prepareOllama(host);
			const closed = host.run(
				bashExecutable(),
				['-c', 'exec "$0" "$1" >&-', '/bin/bash', mac.file],
				{
					HTTPS_PROXY: RELAY
				}
			);
			assert.equal(closed.status, 1);
			assert.match(closed.stderr, /ERROR: stage start ended with exit 1\.$/m);
			assert.deepEqual(mac.fetched(), []);
		}
	],
	[
		'under the application both installers download through its launcher, never a given Python',
		(host) => {
			const foreign = host.write(
				'foreign/python',
				`#!/bin/sh\necho 'foreign|' >> ${quote(host.log)}\n`,
				0o755
			);
			for (const prepared of [prepareOllama, preparePyobjc]) {
				const mac = prepared(host);
				const launcher = host.write(
					`${APPLICATION}.app/Contents/MacOS/${APPLICATION}`,
					`#!/bin/sh
printf 'launcher|%s\\n' "$1" >> ${quote(host.log)}
exec ${quote(host.python)} -c 'import json, shutil, sys
order = json.load(sys.stdin)
shutil.copyfile(sys.argv[1] + "/" + order["url"].split("/")[-1], order["output"])' ${quote(mac.served)}
`,
					0o755
				);
				const { dev, ino } = fs.statSync(launcher);
				host.write(path.join(mac.folder, 'managed_bootstrap_http.py'), '');
				host.forget();
				const run = mac.install({
					HTTPS_PROXY: undefined,
					ERGOPTI_BOOTSTRAP_PYTHON: foreign,
					ERGOPTI_LAUNCHER_EXECUTABLE: launcher,
					ERGOPTI_LAUNCHER_DEVICE: String(dev),
					ERGOPTI_LAUNCHER_INODE: String(ino)
				});
				assert.deepEqual(host.calls('foreign'), []);
				assert.deepEqual(mac.fetched(), []);
				assert.deepEqual(host.calls('launcher')[0], ['--managed-bootstrap-download']);
				if (prepared === prepareOllama) assert.equal(run.status, 0, run.stderr);
				// The wheels go through the helper, with the Python just installed.
				else
					assert.equal(
						host.calls('python').filter(([file]) => file.endsWith('managed_bootstrap_http.py'))
							.length,
						mac.wheels.length
					);
				fs.rmSync(mac.prefix, { recursive: true });
			}
		}
	],
	[
		'PyObjC: a work folder somebody replaced is not removed, nor followed',
		(host) => {
			const mac = preparePyobjc(host);
			const outside = host.folder('outside');
			host.write('outside/theirs', 'theirs');
			const { file_name: name } = mac.wheels[0];
			host.double(
				'curl',
				`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
case "$2" in
	*/${name}) mv "$(dirname "$out")" ${quote(mac.at('moved'))}; ln -s ${quote(outside)} "$(dirname "$out")"; exit 22 ;;
esac
cp ${quote(mac.served)}/"$(basename "$2")" "$out"`
			);
			assert.equal(mac.install().status, 22);
			const [link] = mac.left();
			assert.equal(fs.readlinkSync(path.join(host.temporary, link)), outside);
			assert.deepEqual(fs.readdirSync(outside), ['theirs']);
			// Nor is a file that took its name.
			host.double(
				'curl',
				`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
case "$2" in
	*/${name}) mv "$(dirname "$out")" ${quote(mac.at('moved-too'))}; echo theirs > "$(dirname "$out")"; exit 22 ;;
esac
cp ${quote(mac.served)}/"$(basename "$2")" "$out"`
			);
			fs.renameSync(path.join(host.temporary, link), mac.at('link'));
			assert.equal(mac.install().status, 22);
			assert.equal(fs.readFileSync(path.join(host.temporary, mac.left()[0]), 'utf8'), 'theirs\n');
		}
	],
	[
		'PyObjC: a link that cannot be replaced is an error, not a ready installation',
		(host) => {
			const mac = preparePyobjc(host);
			const folder = host.folder('a-folder');
			fs.mkdirSync(path.dirname(mac.link), { recursive: true });
			// mv puts a file into the folder a link names, and succeeds.
			fs.symlinkSync(folder, mac.link);
			const run = mac.install();
			assert.equal(run.status, 78);
			assert.equal(run.stdout, '');
		}
	],
	[
		'each step of the bootstrap that fails gives its status to a caller that goes on',
		(host) => {
			const mac = prepareOllama(host);
			const refuse = Object.fromEntries(
				['chmod', 'mv', 'mktemp', 'shasum'].map((name) => {
					if (name !== 'shasum') return [name, host.refusing(name)];
					const real = fs.readFileSync(path.join(host.bin, name), 'utf8');
					return [
						name,
						(pattern) =>
							host.write(
								path.join(host.bin, name),
								real.replace('\n', `\ncase "$*" in ${pattern || '""'}) exit 1 ;; esac\n`),
								0o755
							)
					];
				})
			);
			const call = (lines, root = mac.prefix) =>
				host.run(
					bashExecutable(),
					[
						'-c',
						`set -eu
SCRIPT_DIR=$1
. "$1/network-retry.sh"
. "$1/native_python_bootstrap.sh"
bootstrap() { native_bootstrap_python "$root" && echo ready || echo "refused $?"; }
root=$2
${lines}`,
						'caller',
						mac.folder,
						root
					],
					{ HTTPS_PROXY: RELAY }
				);
			const elsewhere = path.join(host.root, 'elsewhere');
			assert.equal(call('bootstrap', elsewhere).stdout, 'refused 78\n');
			assert.equal(fs.existsSync(elsewhere), false);
			assert.equal(call('bootstrap\nbootstrap').stdout, 'ready\nready\n', 'and once more');
			const busy = call('NATIVE_BOOTSTRAP_WORK=/theirs\nbootstrap');
			assert.equal(busy.stdout, 'refused 78\n', 'one work folder at a time');
			const idle = call('native_bootstrap_release_work && echo released');
			assert.deepEqual([idle.stdout, idle.stderr], ['released\n', '']);
			const gone = call(
				'NATIVE_BOOTSTRAP_WORK=/nowhere/work\nnative_bootstrap_release_work && echo on'
			);
			assert.equal(gone.stdout, 'on\n');
			assert.match(
				gone.stderr,
				/WARNING: workspace \/nowhere\/work is no longer owned; left in place\./
			);
			const file = host.write('a-file', 'theirs');
			const taken = call(`NATIVE_BOOTSTRAP_WORK=${quote(file)}\nnative_bootstrap_release_work`);
			assert.match(taken.stderr, /is no longer owned; left in place\./);
			assert.equal(fs.readFileSync(file, 'utf8'), 'theirs');
			const early = call('native_bootstrap_interrupted TERM');
			assert.equal(early.signal, 'SIGTERM');
			assert.match(early.stderr, /stage unknown interrupted by SIGTERM; releasing its workspace\./);
			// (bootstrap-bash-3) The bash of macOS has no BASHPID.
			const former = call('unset BASHPID\nnative_bootstrap_interrupted TERM');
			assert.equal(former.signal, 'SIGTERM', former.stderr);
			const own = call("trap 'echo mine; exit 3' TERM\nbootstrap\nkill -TERM $$");
			assert.deepEqual([own.stdout, own.status], ['ready\nmine\n', 3], 'its own handler is back');
			assert.doesNotMatch(own.stderr, /interrupted by/, 'the bootstrap is over');
			for (const [name, pattern, stage] of [
				['mktemp', '*', undefined],
				['chmod', '700*', undefined],
				['chmod', '755*', 'uv_extract'],
				['shasum', '*/uv', 'uv_extract'],
				['mv', '*/uv.whl', 'uv_download'],
				['mv', '*/bin/uv', 'uv_extract']
			]) {
				fs.rmSync(mac.prefix, { recursive: true, force: true });
				refuse[name](pattern);
				const run = call('bootstrap');
				assert.equal(run.stdout, 'refused 1\n', `${name} ${pattern}: ${run.stderr}`);
				assert.equal(stagesOf(run).at(-1), stage, 'nothing follows the step that failed');
				assert.deepEqual(mac.left(), []);
				refuse[name]('');
			}
			fs.rmSync(mac.prefix, { recursive: true, force: true });
			host.write(mac.prefix, 'a file');
			assert.equal(call('bootstrap').stdout, 'refused 1\n');
			host.write(path.join(mac.folder, 'managed-python-release.sh'), 'return 78\n');
			assert.equal(call('bootstrap').stdout, 'refused 78\n');
		}
	]
]);
