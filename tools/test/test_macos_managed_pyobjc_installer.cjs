// tools/test/test_macos_managed_pyobjc_installer.cjs

/**
 * ==============================================================================
 * MODULE: The PyObjC Installer Over The Real Download
 * DESCRIPTION:
 * Runs the shipped ensure-managed-pyobjc.sh with the real network policy and the
 * real Python bootstrap, over wheels, a manifest and a uv made here.
 *
 * ROOT CAUSE ENCODED (bootstrap-curl-digest): test-managed-pyobjc.cjs gives the
 * installer a download that compares digests, « as the real one does ». Through a
 * relay the real one did not, and an altered wheel was installed.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const {
	digest,
	preparePyobjc,
	PYTHON_STAGES,
	stagesOf
} = require('./lib/macos_native_python_host.cjs');
const { quote, runScenarios } = require('./lib/macos_script_host.cjs');

if (process.platform === 'win32') {
	console.log('[SKIP] The PyObjC installer is a macOS shell script; not run on Windows.');
	process.exit(0);
}

runScenarios('PyObjC installer', [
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
				...PYTHON_STAGES,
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
	]
]);
