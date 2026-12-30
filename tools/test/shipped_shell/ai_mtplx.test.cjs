// tools/test/shipped_shell/ai_mtplx.test.cjs

/**
 * ==============================================================================
 * MODULE: MTPLX Installer
 * DESCRIPTION:
 * ensure-mtplx-deps.sh builds the MTPLX environment beside the one in use and
 * swaps them only once the new one imports MTPLX: whatever fails before, the
 * environment of the user is the one it had.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { plantVenv } = require('./lib/venv_world.cjs');

linuxOnly('MTPLX Installer');

const cases = openCases('mtplx installer');
const { check, plant, finish } = cases;
const plantMtplx = (options) => plantVenv(cases, { mtplx: true, ...options });
const PROBE = 'import mtplx; import mtplx.cli; import mlx; import mlx_lm; import truststore';
const REQUEST = 'cpython-3.11-macos-aarch64-none';
const MARKERS = [
	...[
		'VENV_SYNC_RAN',
		'VENV_CREATING',
		'DEPS_SYNCING',
		'DEPS_SYNCED',
		'IMPORT_CHECKING',
		'VENV_READY'
	]
];
const lines = (names) => names.map((name) => `${name}\n`).join('');
const error = (text) => `[MTPLX-DEPS] ❌ ${text}\n`;
const info = (text) => `[MTPLX-DEPS] ${text}\n`;

function firstInstallations() {
	for (const bundle of [true, false])
		check(
			`a first installation ${bundle ? 'by the application' : 'in a checkout'} publishes the environment`,
			() => {
				const at = plantMtplx({ bundle });
				const run = at.start();
				assert.equal(run.status, 0, run.stderr);
				assert.equal(run.stdout, lines(MARKERS));
				assert.ok(run.stderr.endsWith(info(`✅ MTPLX virtualenv ready: ${at.venv}`)));
				const [venv, sync, ...more] = at.worked();
				assert.deepEqual(more, []);
				const staged = venv[1];
				assert.match(staged, new RegExp(`^${at.venv}\\.bootstrap\\.\\d+$`));
				assert.ok(run.stderr.includes(info(`Creating the candidate MTPLX virtualenv: ${staged}`)));
				assert.deepEqual(venv, ['venv', staged, '--python', REQUEST]);
				assert.deepEqual(sync, [
					...['sync', '--project', at.project, '--python', `${staged}/bin/python`],
					...(bundle ? ['--frozen'] : []),
					...['--verbose', '--no-progress']
				]);
				assert.deepEqual(at.probed(), [['-c', PROBE]]);
				assert.equal(
					fs.readFileSync(path.join(at.venv, '.last_sync_hash'), 'utf8'),
					at.fingerprint()
				);
				assert.deepEqual(at.leftovers(), []);
				assert.deepEqual(at.calls('xattr'), [['-dr', 'com.apple.quarantine', staged]]);
				assert.equal(at.calls('sync').length, MARKERS.length);
			}
		);
	check('uv works in the folder of the application, with its limits', () => {
		const at = plantMtplx();
		at.hook(
			'uv',
			`[ "$1" != sync ] || env | grep -E '^(UV_|VIRTUAL_ENV|PYTHONUNBUFFERED|HF_HUB)' | sort > '${at.base}/environment'`
		);
		assert.equal(at.start().status, 0);
		const staged = at.worked()[0][1];
		assert.equal(
			fs.readFileSync(path.join(at.base, 'environment'), 'utf8'),
			[
				...['HF_HUB_DISABLE_XET=1', 'PYTHONUNBUFFERED=1', `UV_CACHE_DIR=${at.owned}/cache`],
				...['UV_CONCURRENT_DOWNLOADS=2', 'UV_HTTP_TIMEOUT=120', `UV_INSTALL_DIR=${at.owned}/bin`],
				...['UV_NO_MODIFY_PATH=1', `UV_PROJECT_ENVIRONMENT=${staged}`],
				...[`UV_PYTHON_BIN_DIR=${at.owned}/python-bin`, `UV_PYTHON_INSTALL_DIR=${at.owned}/python`],
				...['UV_SYSTEM_CERTS=1', `VIRTUAL_ENV=${staged}`, '']
			].join('\n')
		);
	});
	check('an old uv is told to trust the system by its former name', () => {
		const at = plantMtplx();
		at.hook(
			'uv',
			`[ "$1" != --help ] || exit 0; [ "$1" != venv ] || printf '%s' "$UV_NATIVE_TLS" > '${at.base}/tls'`
		);
		assert.equal(at.start().status, 0);
		assert.equal(fs.readFileSync(path.join(at.base, 'tls'), 'utf8'), '1');
	});
	check('the same environment is used again without a word', () => {
		const at = plantMtplx();
		at.installed();
		const run = at.start();
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
		assert.deepEqual([at.worked(), at.probed()], [[], [['-c', PROBE]]]);
		assert.ok(at.isEarlier());
	});
}

function laterInstallations() {
	const rebuilt = (name, arrange, said = '') =>
		check(`${name} is replaced whole`, () => {
			const at = plantMtplx();
			at.installed();
			arrange(at);
			const run = at.start();
			assert.deepEqual([run.status, run.stdout], [0, lines(MARKERS)], run.stderr);
			assert.ok(run.stderr.startsWith(said), run.stderr);
			assert.ok(!at.isEarlier());
			assert.deepEqual(at.leftovers(), []);
			assert.equal(
				fs.readFileSync(path.join(at.venv, '.last_sync_hash'), 'utf8'),
				at.fingerprint(
					fs.readFileSync(path.join(at.project, 'pyproject.toml')),
					fs.readFileSync(path.join(at.project, 'uv.lock'))
				)
			);
		});
	rebuilt('an environment of another project', (at) =>
		fs.appendFileSync(path.join(at.project, 'pyproject.toml'), 'x')
	);
	rebuilt('an environment of another resolution', (at) =>
		fs.appendFileSync(path.join(at.project, 'uv.lock'), 'x')
	);
	rebuilt('an environment without its mark', (at) =>
		fs.rmSync(path.join(at.venv, '.last_sync_hash'))
	);
	rebuilt('an environment without its Python', (at) =>
		fs.rmSync(path.join(at.venv, 'bin', 'python'))
	);
	rebuilt('an environment of another processor', (at) =>
		at.stub(
			'file',
			'case "$2" in */mtplx-venv/*) echo "Mach-O x86_64" ;; *) echo "Mach-O arm64" ;; esac'
		)
	);
	rebuilt(
		'an environment that does not import',
		(at) => at.hook('python', 'echo first; echo "no module" >&2; exit 1', 1),
		''
	);
	check('an environment that does not import is told with its reason', () => {
		const at = plantMtplx();
		at.installed();
		at.hook('python', 'echo first; echo "no module" >&2; exit 1', 1);
		assert.ok(
			at
				.start()
				.stderr.startsWith(
					`first\nno module\n${error(`MTPLX does not import with ${at.venv}/bin/python: no module`)}${info('The installed MTPLX venv does not import — rebuilding it.')}`
				)
		);
	});
	check('a resolution changed by the installation is the one that is marked', () => {
		const at = plantMtplx({ bundle: false });
		at.hook('uv', `[ "$1" != sync ] || printf 'new\\n' > '${at.project}/uv.lock'`);
		assert.equal(at.start().status, 0);
		assert.equal(
			fs.readFileSync(path.join(at.venv, '.last_sync_hash'), 'utf8'),
			at.fingerprint('project\n', 'new\n')
		);
	});
	check('the network lookup is given the origins of uv, and does without', () => {
		const at = plantMtplx();
		fs.rmSync(path.join(at.base, 'bundle', 'common', 'core', 'network'), { recursive: true });
		const run = at.start();
		assert.equal(run.status, 0);
		assert.ok(
			run.stderr.includes(
				info('The shared origin inventory of the package installer is unreadable.')
			)
		);
		assert.ok(!plantMtplx().start().stderr.includes('inventory'));
	});
}

/** Which uv, and which Python. */
function uvPlaces() {
	const PLACES = [
		['the folder of the application', (at) => path.join(at.owned, 'bin', 'uv')],
		['the folder of its installer', (at) => path.join(at.home, '.local', 'bin', 'uv')],
		['the folder of Cargo', (at) => path.join(at.home, '.cargo', 'bin', 'uv')],
		['the PATH', (at) => path.join(at.tools, 'uv')]
	];
	const used = (at) => {
		at.hook('uv', `[ "$1" != venv ] || printf '%s' "$0" > '${at.base}/used'`);
		assert.equal(at.start().status, 0);
		return fs.readFileSync(path.join(at.base, 'used'), 'utf8');
	};
	for (const [index, [name, place]] of PLACES.entries())
		check(`uv is taken from ${name}, before the places after it`, () => {
			const at = plantMtplx({ uv: false });
			for (const [, other] of PLACES.slice(index)) plant(other(at), at.wheel, 0o755);
			assert.equal(used(at), place(at));
		});
	for (const [name, spoil] of [
		[
			'of another processor',
			(at, file) =>
				at.stub(
					'file',
					`case "$2" in '${file}') echo "Mach-O x86_64" ;; *) echo "Mach-O arm64" ;; esac`
				)
		],
		['that may not run', (_at, file) => fs.chmodSync(file, 0o644)]
	])
		check(`an uv ${name} is passed over`, () => {
			const at = plantMtplx();
			plant(PLACES[1][1](at), at.wheel, 0o755);
			spoil(at, at.uv);
			assert.equal(used(at), PLACES[1][1](at));
		});
	for (const [name, answer] of [
		['a script', 'echo "Bourne-Again shell script"'],
		['a file nobody can describe', 'echo "Mach-O x86_64"; exit 1']
	])
		check(`${name} is not taken for a program of another processor`, () => {
			const at = plantMtplx();
			at.stub('file', answer);
			assert.equal(used(at), at.uv);
			assert.deepEqual(at.calls('file')[0], ['-bL', at.uv]);
		});
	check('without uv the MLX runtime is asked for first', () => {
		const at = plantMtplx({ uv: false });
		const run = at.start();
		assert.deepEqual(
			[run.status, run.stdout, run.stderr],
			[
				3,
				'UV_MISSING\n',
				error('uv is not installed: install the MLX runtime first, which installs it.')
			]
		);
	});
	check('the first native Python that fits builds the environment', () => {
		const at = plantMtplx();
		const python = (name, body = 'exit 0') => {
			const file = path.join(at.base, 'pythons', name);
			plant(file, `#!/bin/bash\n${body}\n`, 0o755);
			return file;
		};
		const list = [
			path.join(at.base, 'absent'),
			python('intel'),
			python('old', 'echo noise; echo noise >&2; exit 1'),
			python('fits with space'),
			python('later')
		];
		assert.equal(at.start({ ERGOPTI_NATIVE_PYTHONS: list.join(':') }).status, 0);
		assert.deepEqual(at.worked()[0].slice(2), ['--python', list[3]]);
		const none = plantMtplx();
		assert.equal(none.start({ ERGOPTI_NATIVE_PYTHONS: list[0] }).status, 0);
		assert.deepEqual(none.worked()[0].slice(2), ['--python', REQUEST]);
	});
}

function pythonQuestions() {
	check('the question to a Python is its version', () => {
		const at = plantMtplx();
		const file = path.join(at.base, 'python3');
		plant(file, `#!/bin/bash\n[ "$1" = -c ] && printf '%s' "$2" > '${at.base}/asked'\n`, 0o755);
		at.start({ ERGOPTI_NATIVE_PYTHONS: file });
		assert.equal(
			fs.readFileSync(path.join(at.base, 'asked'), 'utf8'),
			'import sys; sys.exit(0 if (3, 11) <= sys.version_info[:2] <= (3, 14) else 1)'
		);
	});
}

const stopped = (name, arrange, status, said, options) =>
	check(name, () => {
		const at = plantMtplx(options);
		at.installed('old');
		const env = arrange(at);
		const run = at.start(env);
		assert.equal(run.status, status, run.stderr);
		assert.ok(run.stderr.endsWith(typeof said === 'function' ? said(at) : said), run.stderr);
		assert.ok(at.isEarlier(), 'the earlier environment is there');
		assert.deepEqual(at.leftovers(), []);
	});

/** Whatever fails, the environment of the user stays. */
function stepFailures() {
	stopped(
		'another processor is refused',
		() => ({ ERGOPTI_NATIVE_ARCH: 'x86_64' }),
		5,
		error('MTPLX needs Apple silicon; this Mac runs x86_64.')
	);
	stopped(
		'the processor is asked of the system',
		(at) => at.stub('uname', 'echo i386'),
		5,
		error('MTPLX needs Apple silicon; this Mac runs i386.')
	);
	for (const file of ['pyproject.toml', 'uv.lock'])
		stopped(
			`a project without ${file} is refused`,
			(at) => fs.rmSync(path.join(at.project, file)),
			1,
			(at) => error(`${at.project}/${file} is missing — the MTPLX project is incomplete.`)
		);
	stopped(
		'without its network policy nothing starts',
		(at) => fs.rmSync(path.join(at.engine, 'network-retry.sh')),
		1,
		(at) =>
			`[MTPLX-DEPS] ERROR: Required bootstrap source is missing at ${at.engine}/network-retry.sh.\n`
	);
	for (const call of [1, 2])
		stopped(
			`a project that cannot be read (file ${call}) is refused`,
			(at) => at.hook('shasum', 'exit 1', call),
			1,
			error('Cannot fingerprint the MTPLX pyproject.toml and uv.lock.')
		);
	stopped(
		'a project that cannot be read again is not published',
		(at) => at.hook('shasum', 'exit 1', 3),
		1,
		error('Cannot recompute the MTPLX pyproject.toml and uv.lock fingerprint.')
	);
	stopped(
		'a network that is refused stops before anything is made',
		(at) => at.stub('scutil', 'exit 1'),
		78,
		error('The system network configuration is unavailable. No download was started.')
	);
	const always = (word) => (at) => at.hook('uv', `[ "$1" != ${word} ] || exit 9`);
	stopped(
		'an environment that cannot be made is told',
		always('venv'),
		1,
		error('uv venv failed; the uv error above names the cause.')
	);
	stopped(
		'packages that do not come are told',
		always('sync'),
		1,
		error('uv sync failed; the uv error above names the cause.')
	);
	check('both are tried again', () => {
		const at = plantMtplx();
		at.hook(
			'uv',
			`[ "$1" != sync ] || { printf . >> '${at.base}/tries'; [ "$(stat -c %s '${at.base}/tries')" -ge 3 ] || exit 9; }`
		);
		at.hook('sleep', '[ "$1" != 5 ] || exit 0');
		assert.equal(at.start().status, 0);
		assert.equal(at.worked().filter(([word]) => word === 'sync').length, 3);
	});
	stopped(
		'an environment that does not import is not published',
		(at) => at.hook('python', 'echo "no module"; exit 1'),
		4,
		(at) => error(`MTPLX does not import with ${at.worked()[0][1]}/bin/python: no module`)
	);
}

function swapFailures() {
	stopped(
		'an earlier environment that cannot be set aside stays',
		(at) => at.stub('mv', `[ "$1" != '${at.venv}' ] || exit 1; exec mv "$@"`),
		1,
		error('Cannot set the existing MTPLX venv aside.')
	);
	stopped(
		'a new environment that cannot be published gives the earlier one back',
		(at) => at.stub('mv', `case "$1" in *.bootstrap.*) exit 1 ;; esac; exec mv "$@"`),
		1,
		error('The MTPLX venv could not be published.')
	);
	check('a quarantine that cannot be lifted is no obstacle', () => {
		const at = plantMtplx();
		at.stub('xattr', 'echo noise >&2; exit 1');
		const run = at.start();
		assert.equal(run.status, 0);
		assert.equal(
			run.stderr.split('noise').length,
			plantMtplx().start().stderr.split('noise').length
		);
	});
	for (const [name, status] of [
		['INT', 130],
		['TERM', 143],
		['HUP', 129]
	]) {
		stopped(
			`a stop by ${name} removes what was begun`,
			(at) => at.hook('uv', `[ "$1" != venv ] || { mkdir -p "$2"; kill -${name} "$PPID"; }`),
			status,
			''
		);
		stopped(
			`a stop by ${name} between the two moves gives the earlier one back`,
			(at) =>
				at.stub(
					'mv',
					`case "$1" in *.bootstrap.*) kill -${name} "$PPID"; exit 0 ;; esac; exec mv "$@"`
				),
			status,
			''
		);
	}
	check('an earlier environment still there after the swap is only cleaned', () => {
		const at = plantMtplx();
		at.installed('old');
		at.stub(
			'rm',
			`case "$2" in *.rollback.*) [ -e '${at.base}/once' ] || { : > '${at.base}/once'; kill -TERM "$PPID"; exit 0; } ;; esac; exec rm "$@"`
		);
		assert.equal(at.start().status, 143);
		assert.ok(!at.isEarlier(), 'the new one is published');
		assert.deepEqual(at.leftovers(), []);
	});
}

try {
	firstInstallations();
	laterInstallations();
	uvPlaces();
	pythonQuestions();
	stepFailures();
	swapFailures();
} finally {
	finish();
}
