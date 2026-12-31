// tools/test/shipped_shell/ai_bootstrap.test.cjs

/**
 * ==============================================================================
 * MODULE: AI Bootstrap Scripts
 * DESCRIPTION:
 * The first steps of the macOS AI servers on a Mac without a Python: uv-release.sh
 * and managed-python-release.sh name what is trusted, native_python_bootstrap.sh
 * installs it, and ensure-ollama-deps.sh refuses to download anything.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plantAi, sha256 } = require('./lib/ai_world.cjs');
const { plantMac, python, stages } = require('./lib/bootstrap_world.cjs');

linuxOnly('AI Bootstrap Scripts');

const cases = openCases('ai bootstrap scripts');
const { check, plant, finish } = cases;
const plantBare = (program) => plantMac(cases, program);

function releases() {
	check('the two releases name one uv, and an archive with its digest for each processor', () => {
		for (const [processor, wheel, triple] of [
			['arm64', 'ARM64', 'aarch64'],
			['x86_64', 'X86_64', 'x86_64']
		]) {
			const at = plantAi(cases);
			const names = [
				...['UV_RELEASE_VERSION', `UV_WHEEL_${wheel}_URL`, `UV_WHEEL_${wheel}_SHA256`],
				...['MANAGED_PYTHON_UV_RELEASE', 'MANAGED_PYTHON_REQUEST', 'MANAGED_PYTHON_URL'],
				...[
					'MANAGED_PYTHON_SHA256',
					'MANAGED_PYTHON_CACHE_BASENAME',
					'MANAGED_PYTHON_DOWNLOADS_BASENAME'
				]
			];
			const run = at.source(
				['uv-release.sh', 'managed-python-release.sh'],
				names.map((name) => `echo "$${name}"`).join('\n'),
				{ ERGOPTI_NATIVE_ARCH: processor }
			);
			assert.deepEqual([run.status, run.stderr], [0, '']);
			const [version, uv, uvDigest, same, request, url, digest, cached, list] =
				run.stdout.split('\n');
			assert.equal(version, same);
			assert.match(
				uv,
				new RegExp(
					`^https://files\\.pythonhosted\\.org/.*/uv-${version}-py3-none-macosx_.*_${processor}\\.whl$`
				)
			);
			assert.match(request, new RegExp(`^cpython-3\\.11\\.\\d+-macos-${triple}-none$`));
			assert.match(
				url,
				new RegExp(
					`^https://github\\.com/astral-sh/python-build-standalone/.*-${triple}-apple-darwin-`
				)
			);
			assert.ok(cached.startsWith(`${digest.slice(0, 9)}-cpython-3.11.`));
			for (const value of [uvDigest, digest]) assert.match(value, /^[0-9a-f]{64}$/);
			assert.equal(list, 'managed-python-downloads.json');
		}
	});
	check(
		'the processor is asked of the system when nobody names it, and another one is refused',
		() => {
			const at = plantAi(cases);
			at.stub('uname', 'echo x86_64');
			const run = at.source(['managed-python-release.sh'], 'echo "$MANAGED_PYTHON_REQUEST"');
			assert.match(run.stdout, /-x86_64-none\n$/);
			const refused = at.source([], '. "$SCRIPT_DIR/managed-python-release.sh"; exit $?', {
				ERGOPTI_NATIVE_ARCH: 'riscv'
			});
			assert.equal(refused.status, 78);
			assert.equal(
				at.run('managed-python-release.sh', [], { ERGOPTI_NATIVE_ARCH: 'riscv' }).status,
				78
			);
		}
	);
	check('a release without the hosts is refused', () => {
		const at = plantAi(cases);
		fs.rmSync(path.join(at.base, 'bundle', 'common', 'core', 'text'), { recursive: true });
		const run = at.source([], '. "$SCRIPT_DIR/managed-python-release.sh"; exit $?');
		assert.equal(run.status, 78);
	});
}

const refused = (name, status, arrange, look = () => {}) =>
	check(name, () => {
		const at = plantBare();
		const options = arrange(at) || {};
		const run = at.bootstrap(options.env, options);
		assert.deepEqual([run.status, run.stdout], [status, 'none'], run.stderr);
		assert.deepEqual(fs.readdirSync(at.temporary), []);
		look(at, run);
	});
const nothing = (at) => assert.deepEqual([at.addresses(), at.files()], [[], {}]);
const uv = (at) => at.pin('uv-release.sh', 'UV_WHEEL_ARM64_URL');

function pinnedPythons() {
	check('a bare Mac gets the pinned uv, then the pinned Python, in its own folder', () => {
		const at = plantBare();
		const run = at.bootstrap();
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, at.python);
		assert.deepEqual(stages(run.stderr, 'NATIVE-BOOTSTRAP'), [
			...['uv_download', 'uv_extract', 'python_download', 'python_install', 'python_find']
		]);
		assert.deepEqual(at.addresses(), [
			at.pin('uv-release.sh', 'UV_WHEEL_ARM64_URL'),
			at
				.pin('managed-python-release.sh', 'MANAGED_PYTHON_URL')
				.replace('${ERGOPTI_HOST_GITHUB}', 'github.com')
		]);
		assert.equal(fs.statSync(at.root).mode & 0o777, 0o700);
		assert.equal(fs.readFileSync(path.join(at.root, 'bin', 'uv'), 'utf8'), at.wheel);
		assert.equal(fs.statSync(path.join(at.root, 'bin', 'uv')).mode & 0o777, 0o755);
		assert.equal(fs.readFileSync(path.join(at.root, 'uv.whl'), 'utf8'), at.wheel);
		const request = at.pin('managed-python-release.sh', 'MANAGED_PYTHON_REQUEST');
		assert.deepEqual(at.calls('uv'), [
			[
				...[
					'python',
					'install',
					request,
					'--offline',
					'--no-config',
					'--python-downloads-json-url'
				],
				path.join(at.engine, 'managed-python-downloads.json')
			],
			['python', 'find', request, '--offline']
		]);
		assert.equal(
			fs.readFileSync(path.join(at.env.STORE, 'cached'), 'utf8').trim().split('\n')[0],
			at.pin('managed-python-release.sh', 'MANAGED_PYTHON_CACHE_BASENAME')
		);
		assert.deepEqual(fs.readdirSync(at.temporary), []);
		assert.ok(run.stderr.includes('noise\n'), 'what uv says is not taken for the answer');
	});
	check('uv works in that folder alone, and leaves the profiles of the shell', () => {
		const at = plantBare();
		at.hook('uv', `env | grep '^UV_' | sort > '${at.base}/environment'`);
		assert.equal(at.bootstrap().status, 0);
		assert.equal(
			fs.readFileSync(path.join(at.base, 'environment'), 'utf8'),
			[
				`UV_CACHE_DIR=${at.root}/cache`,
				`UV_INSTALL_DIR=${at.root}/bin`,
				'UV_NO_MODIFY_PATH=1',
				`UV_PYTHON_BIN_DIR=${at.root}/python-bin`,
				'UV_PYTHON_DOWNLOADS=manual',
				`UV_PYTHON_INSTALL_DIR=${at.root}/python`,
				'UV_SYSTEM_CERTS=1',
				''
			].join('\n')
		);
	});
	check('an Intel Mac gets its own', () => {
		const at = plantBare();
		assert.equal(at.bootstrap({ ERGOPTI_NATIVE_ARCH: 'x86_64' }).status, 0);
		assert.equal(at.addresses()[0], at.pin('uv-release.sh', 'UV_WHEEL_X86_64_URL'));
		assert.match(at.calls('uv')[0][2], /x86_64/);
	});
}

function untrustedPythons() {
	check('a verified uv is not downloaded again, a changed one is', () => {
		const at = plantBare();
		assert.equal(at.bootstrap().status, 0);
		const uv = path.join(at.root, 'bin', 'uv');
		const before = fs.statSync(uv).ino;
		const again = at.bootstrap();
		assert.equal(again.status, 0);
		assert.deepEqual(stages(again.stderr, 'NATIVE-BOOTSTRAP').slice(0, 2), [
			'uv_extract',
			'python_download'
		]);
		assert.equal(fs.statSync(uv).ino, before);
		fs.appendFileSync(uv, 'more\n');
		assert.equal(at.bootstrap().status, 0);
		assert.equal(
			fs.readFileSync(uv, 'utf8'),
			at.wheel,
			'the program comes from the verified archive'
		);
		fs.appendFileSync(path.join(at.root, 'uv.whl'), 'more\n');
		assert.equal(at.bootstrap().status, 0);
		assert.equal(at.addresses().filter((url) => url.endsWith('.whl')).length, 2);
	});
	check('a linked archive is not trusted, and is not written through', () => {
		const at = plantBare();
		assert.equal(at.bootstrap().status, 0);
		const wheel = path.join(at.root, 'uv.whl');
		fs.renameSync(wheel, path.join(at.base, 'wheel'));
		fs.symlinkSync(path.join(at.base, 'wheel'), wheel);
		assert.equal(at.bootstrap().status, 78);
		assert.ok(fs.lstatSync(wheel).isSymbolicLink());
	});
	check('a linked uv is not run', () => {
		const at = plantBare();
		assert.equal(at.bootstrap().status, 0);
		const uv = path.join(at.root, 'bin', 'uv');
		fs.renameSync(uv, path.join(at.base, 'uv'));
		fs.symlinkSync(path.join(at.base, 'uv'), uv);
		assert.equal(at.bootstrap().status, 78);
		assert.equal(at.calls('uv').length, 2);
	});
	refused(
		'another folder is refused',
		78,
		(at) => ({ root: path.join(at.home, 'other') }),
		nothing
	);
	refused(
		'another processor is refused',
		78,
		() => ({ env: { ERGOPTI_NATIVE_ARCH: 'riscv' } }),
		nothing
	);
	refused(
		'a bundle without the release of Python is refused',
		78,
		(at) => fs.rmSync(path.join(at.engine, 'managed-python-release.sh')),
		nothing
	);
	refused(
		'a release of Python made for another uv is refused',
		78,
		(at) =>
			at.change(
				'managed-python-release.sh',
				at.pin('managed-python-release.sh', 'MANAGED_PYTHON_UV_RELEASE'),
				'0.0.1'
			),
		nothing
	);
	refused(
		'a release that cannot be read is refused',
		78,
		(at) => at.change('managed-python-release.sh', '#!/bin/bash', 'return 3'),
		nothing
	);
}

function failedPythons() {
	refused(
		'a linked folder is refused',
		78,
		(at) => {
			fs.mkdirSync(path.dirname(at.root), { recursive: true });
			fs.mkdirSync(path.join(at.base, 'elsewhere'));
			fs.symlinkSync(path.join(at.base, 'elsewhere'), at.root);
		},
		(at) => assert.deepEqual(fs.readdirSync(path.join(at.base, 'elsewhere')), [])
	);
	for (const inside of ['bin', 'cache', 'python', 'python-bin'])
		refused(
			`a linked ${inside} folder is refused`,
			78,
			(at) => {
				fs.mkdirSync(at.root, { recursive: true });
				fs.mkdirSync(path.join(at.base, 'elsewhere'));
				fs.symlinkSync(path.join(at.base, 'elsewhere'), path.join(at.root, inside));
			},
			(at) => assert.deepEqual(at.addresses(), [])
		);
	refused('a folder that cannot be made is told', 1, (at) => plant(path.dirname(at.root)));
	refused(
		'a folder whose rights cannot be set is told',
		1,
		(at) => {
			at.stub('chmod', '[ "$1" != 700 ] || exit 1; exec chmod "$@"');
		},
		(at) => assert.deepEqual(at.addresses(), [])
	);
	refused('a temporary folder that cannot be made is told', 1, () => ({
		env: { TMPDIR: '/absent-folder' }
	}));
	refused(
		'a second bootstrap at once is refused',
		78,
		() => ({ before: 'NATIVE_BOOTSTRAP_WORK=/other' }),
		(at) => assert.deepEqual(at.addresses(), [])
	);
	for (const [name, url, last] of [
		['uv', uv, 'uv_download'],
		['Python', python, 'python_download']
	])
		refused(
			`an archive of ${name} that does not come is told`,
			1,
			(at) => fs.rmSync(path.join(at.env.STORE, sha256(url(at)).slice(0, 20))),
			(_at, run) => assert.equal(stages(run.stderr, 'NATIVE-BOOTSTRAP').at(-1), last)
		);
	refused('an archive that does not open is told', 1, (at) => at.stub('unzip', 'cat "$2"; exit 9'));
	refused('an archive that cannot be kept is told', 1, (at) =>
		at.stub('mv', 'case "$2" in */uv.whl) exit 1 ;; esac; exec mv "$@"')
	);
	refused(
		'an uv that cannot be put in place is told',
		1,
		(at) => at.stub('mv', 'case "$2" in */uv) exit 1 ;; esac; exec mv "$@"'),
		(at) => assert.deepEqual(at.calls('uv'), [])
	);
	refused(
		'an uv that cannot be made a program is told',
		1,
		(at) => at.stub('chmod', '[ "$1" != 755 ] || exit 1; exec chmod "$@"'),
		(at) => assert.deepEqual(at.calls('uv'), [])
	);
	refused(
		'an uv that cannot be read again is told',
		1,
		(at) => at.hook('shasum', 'case "$3" in */uv) exit 1 ;; esac'),
		(at) => assert.deepEqual(at.calls('uv'), [])
	);
	refused('an installation that fails keeps its status', 7, (at) => at.hook('uv', 'exit 7', 1));
	refused('a Python that is not found is told', 1, (at) =>
		at.hook('uv', `echo '${at.python}'; exit 7`, 2)
	);
}

function foreignPythons() {
	refused('a Python found elsewhere is not used', 78, (at) =>
		at.hook('uv', 'echo /usr/bin/python3; exit 0', 2)
	);
	refused('a Python that may not run is not used', 78, (at) =>
		at.hook('uv', `chmod 644 '${at.python}'`, 2)
	);
}

/** A stop by the user must leave no archive behind. */
function interruptions() {
	const SIGNALS = { INT: 130, TERM: 143, HUP: 129 };
	for (const [name, status] of Object.entries(SIGNALS))
		check(`a stop by ${name} removes the work, then ends as the caller wanted`, () => {
			const at = plantBare();
			at.hook('curl', `kill -${name} "$PPID"; sleep 1; exit 0`, 1);
			at.stub('sleep', 'exec sleep 0.1');
			const run = at.bootstrap({}, { before: `trap 'echo own ${name}; exit ${status}' ${name}` });
			assert.deepEqual([run.status, run.stdout], [status, `own ${name}\n`], run.stderr);
			assert.ok(
				run.stderr.includes(
					`[NATIVE-BOOTSTRAP] stage uv_download interrupted by SIG${name}; releasing its workspace.\n`
				)
			);
			assert.deepEqual(fs.readdirSync(at.temporary), []);
		});
	check('the caller finds its own stops again afterwards', () => {
		const at = plantBare();
		const run = at.bootstrap({}, { before: "trap 'echo own' TERM", after: 'trap -p INT TERM HUP' });
		assert.ok(run.stdout.startsWith("trap -- 'echo own' SIGTERM\n/"), run.stdout);
		const none = plantBare().bootstrap({}, { after: 'trap -p INT TERM HUP' });
		assert.ok(none.stdout.startsWith('/'));
	});
	check('a work folder that became something else is left, and named', () => {
		const at = plantBare();
		fs.mkdirSync(path.join(at.base, 'elsewhere'));
		at.hook(
			'uv',
			`for work in '${at.temporary}'/*; do rm -r "$work"; ln -s '${at.base}/elsewhere' "$work"; done`,
			2
		);
		const run = at.bootstrap();
		assert.equal(run.status, 0);
		assert.match(run.stderr, /WARNING: workspace \S.* is no longer owned; left in place\.\n$/);
		assert.equal(fs.readdirSync(at.temporary).length, 1);
	});
	check('a work folder that is gone is named too', () => {
		const at = plantBare();
		at.hook('uv', `rm -r '${at.temporary}'/*`, 2);
		assert.match(at.bootstrap().stderr, /is no longer owned; left in place/);
	});
}

try {
	releases();
	pinnedPythons();
	untrustedPythons();
	failedPythons();
	foreignPythons();
	interruptions();
} finally {
	finish();
}
