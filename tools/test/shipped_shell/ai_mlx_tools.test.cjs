// tools/test/shipped_shell/ai_mlx_tools.test.cjs

/**
 * ==============================================================================
 * MODULE: MLX Installer Tools
 * DESCRIPTION:
 * The uv and the Python ensure-mlx-deps.sh works with: where it looks for them,
 * in which order, what it brings when they are missing, and how it downloads
 * through the launcher of the application.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { sha256 } = require('./lib/ai_world.cjs');
const { MARKERS, REQUEST, error, info, lines } = require('./lib/mlx_output.cjs');
const { PACKAGES, plantVenv } = require('./lib/venv_world.cjs');
const { DISPLAY } = require('./lib/product_names.cjs');

linuxOnly('MLX Installer Tools');

const cases = openCases('mlx installer tools');
const { check, plant, finish } = cases;
const plantMlx = (options) => plantVenv(cases, options);

/** uv, when nobody installed it. */
function uvPlaces() {
	const PLACES = [
		['the PATH', (at) => path.join(at.tools, 'uv')],
		['the folder of the application', (at) => path.join(at.owned, 'bin', 'uv')],
		['the folder of its installer', (at) => path.join(at.home, '.local', 'bin', 'uv')],
		['the folder of Cargo', (at) => path.join(at.home, '.cargo', 'bin', 'uv')]
	];
	const used = (at) => {
		at.hook('uv', `[ "$1" != venv ] || printf '%s' "$0" > '${at.base}/used'`);
		const run = at.start();
		assert.equal(run.status, 0, run.stderr);
		return [fs.readFileSync(path.join(at.base, 'used'), 'utf8'), run];
	};
	for (const [name, place] of PLACES)
		check(`uv is taken from ${name}`, () => {
			const at = plantMlx({ uv: false });
			plant(place(at), at.wheel, 0o755);
			assert.equal(used(at)[0], place(at));
		});
	check('the uv of Homebrew comes before the folder of the application', () => {
		const at = plantMlx();
		const brew = path.join(at.base, 'brew', 'uv');
		plant(brew, at.wheel, 0o755);
		assert.equal(used(at)[0], brew);
	});
	check('the uv of the application comes before that of the user', () => {
		const at = plantMlx();
		plant(PLACES[3][1](at), at.wheel, 0o755);
		at.env.PATH = '/usr/bin:/bin';
		// The folders of the user are on the PATH of the installer: they answer first there.
		assert.equal(used(at)[0], PLACES[3][1](at));
	});
	check('an uv of another processor is passed over, and said', () => {
		const at = plantMlx();
		const intel = path.join(at.base, 'local', 'uv');
		plant(intel, at.wheel, 0o755);
		at.stub(
			'file',
			`[ "$1" = -bL ] || exit 1; case "$2" in '${intel}') echo "Mach-O x86_64" ;; *) echo "Mach-O arm64" ;; esac`
		);
		const [place, run] = used(at);
		assert.equal(place, at.uv);
		assert.ok(
			run.stderr.includes(info(`Skipping ${intel}: it is built for another processor than arm64.`))
		);
	});
	for (const [name, answer] of [
		['a script', 'echo "Bourne-Again shell script"'],
		['a file nobody can describe', 'echo "Mach-O x86_64"; exit 1']
	])
		check(`${name} is not taken for a program of another processor`, () => {
			const at = plantMlx();
			at.stub('file', answer);
			assert.equal(used(at)[0], at.uv);
		});
	check('without uv the pinned one is installed first', () => {
		const at = plantMlx({ uv: false });
		const run = at.start();
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, lines(['UV_INSTALLING', 'UV_INSTALLED', ...MARKERS]));
		const version = at.pin('uv-release.sh', 'UV_RELEASE_VERSION');
		assert.ok(run.stderr.includes(info(`Installation de uv ${version} depuis PyPI…`)));
		assert.deepEqual(at.addresses(), [at.pin('uv-release.sh', 'UV_WHEEL_ARM64_URL')]);
		assert.equal(fs.readFileSync(at.uv, 'utf8'), at.wheel);
		assert.equal(fs.statSync(at.uv).mode & 0o777, 0o755);
		assert.deepEqual(fs.readdirSync(at.temporary), []);
		const [unzip] = at.calls('unzip');
		assert.deepEqual(
			[...unzip.slice(0, 2), unzip[3]],
			['-q', '-o', `uv-${version}.data/scripts/uv`]
		);
	});
	check('in a checkout it goes to the folder of the user', () => {
		const at = plantMlx({ uv: false, bundle: false });
		assert.equal(at.start().status, 0);
		assert.equal(fs.readFileSync(at.uv, 'utf8'), at.wheel);
	});
}

function uvFailures() {
	const refused = (name, arrange, said, tries = 6, left = 0) =>
		check(name, () => {
			const at = plantMlx({ uv: false });
			at.installed('old');
			const env = arrange(at);
			const run = at.start(env);
			assert.deepEqual([run.status, run.stdout], [1, 'UV_INSTALLING\n'], run.stderr);
			assert.ok(run.stderr.includes(said), run.stderr);
			assert.equal(at.addresses().length, tries);
			assert.ok(at.isEarlier());
			assert.ok(!fs.existsSync(at.uv));
			assert.equal(fs.readdirSync(at.temporary).length, left);
		});
	const FAILED = error(
		'Téléchargement / installation de uv impossible. Vérifiez votre connexion réseau (ou un éventuel pare-feu).'
	);
	refused(
		'another processor is refused',
		() => ({ ERGOPTI_NATIVE_ARCH: 'x86_64' }),
		error('MLX needs Apple silicon; this Mac runs x86_64.'),
		0
	);
	refused('an uv that does not come is told', (at) => at.stub('curl', 'exit 22'), FAILED);
	refused(
		'an uv with another digest is refused',
		(at) => at.serve(at.pin('uv-release.sh', 'UV_WHEEL_ARM64_URL'), 'other'),
		error(`The uv 0.13.17 wheel does not match its pinned SHA-256 (got ${sha256('other')}).`)
	);
	refused(
		'an uv that does not open is told',
		(at) => at.stub('unzip', 'exit 3'),
		error('The uv 0.13.17 wheel could not be unpacked.')
	);
	refused(
		'an uv whose digest cannot be read is refused',
		(at) => at.stub('shasum', 'exit 1'),
		'does not match its pinned SHA-256 (got ).'
	);
	// Nothing proves such a folder is still the one that was made: it is left, and named.
	refused(
		'a work folder nobody can identify stops',
		(at) => at.stub('stat', 'exit 1'),
		'Refusing to remove an unverified MLX bootstrap workspace: ',
		0,
		6
	);
	check('an uv installed nowhere is told', () => {
		const at = plantMlx({ uv: false });
		at.stub('mv', 'case "$3" in */uv) mkdir -p "$3"; exit 0 ;; esac; exec mv "$@"');
		at.stub('chmod', 'exit 0');
		at.hook('chmod', 'rmdir "$2"; exit 0');
		const run = at.start();
		assert.equal(run.status, 1);
		assert.ok(
			run.stderr.endsWith(
				error(
					"uv installé mais introuvable (~/.local/bin ou le dossier d'Ergopti). Installation bloquée — exit."
				)
			),
			run.stderr
		);
	});
	check('an uv that does not run is told with its own words', () => {
		const at = plantMlx();
		at.hook('uv', '[ "$1" != --version ] || { echo "Bad CPU type" >&2; exit 1; }');
		const run = at.start();
		assert.equal(run.status, 1);
		assert.equal(
			run.stderr.split('\n').slice(-3).join('\n'),
			`Bad CPU type\n${error(`Le binaire uv (${at.uv}) ne s'exécute pas correctement.`)}`
		);
	});
}

function uvInterruptions() {
	for (const [name, status] of [
		['INT', 130],
		['TERM', 143],
		['HUP', 129]
	])
		check(`a stop by ${name} during the download removes its folder`, () => {
			const at = plantMlx({ uv: false });
			at.hook('curl', `kill -${name} "$PPID"; exit 0`);
			at.hook('sleep', `kill -9 "$PPID"; exit 0`);
			const { stderr } = at.start();
			assert.ok(stderr.includes(`failed (code ${status})`), stderr);
			assert.deepEqual(fs.readdirSync(at.temporary), []);
			assert.equal(at.addresses().length, 1);
		});
}

/** The Python that builds the environment. */
function pythons() {
	const python = (at, name, body = 'exit 0') => {
		const file = path.join(at.base, 'pythons', name);
		plant(file, `#!/bin/bash\n${body}\n`, 0o755);
		return file;
	};
	check('the first native Python that fits is used, and nothing is downloaded', () => {
		const at = plantMlx();
		fs.rmSync(path.join(at.env.STORE, 'python-there'));
		const list = [
			path.join(at.base, 'absent'),
			python(at, 'intel'),
			python(at, 'old', 'echo noise; echo noise >&2; exit 1'),
			python(at, 'fits with space'),
			python(at, 'later')
		];
		at.hook(
			'uv',
			`[ "$1" != venv ] || printf '%s' "$UV_PYTHON_PREFERENCE $UV_PYTHON_DOWNLOADS" > '${at.base}/preference'`
		);
		const run = at.start({ ERGOPTI_NATIVE_PYTHONS: list.join(':') });
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, lines(MARKERS));
		assert.ok(
			run.stderr.includes(info(`Using the native Python ${list[3]}: no interpreter download.`))
		);
		assert.deepEqual(at.worked()[0].slice(2), ['--python', list[3]]);
		assert.equal(fs.readFileSync(path.join(at.base, 'preference'), 'utf8'), 'only-system never');
	});
	check('the question to a Python is its version', () => {
		const at = plantMlx();
		const file = python(at, 'one', `[ "$1" = -c ] && printf '%s' "$2" > '${at.base}/asked'`);
		at.start({ ERGOPTI_NATIVE_PYTHONS: file });
		assert.equal(
			fs.readFileSync(path.join(at.base, 'asked'), 'utf8'),
			'import sys; sys.exit(0 if (3, 11) <= sys.version_info[:2] <= (3, 14) else 1)'
		);
	});
	check('without one uv brings its own', () => {
		const at = plantMlx();
		fs.rmSync(path.join(at.env.STORE, 'python-there'));
		const run = at.start({ ERGOPTI_NATIVE_PYTHONS: '/absent' });
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, lines(['PYTHON_INSTALLING', 'PYTHON_INSTALLED', ...MARKERS]));
		assert.ok(
			run.stderr.includes(info('Téléchargement de Python 3.11 via uv (interpréteur managé)…'))
		);
		assert.deepEqual(at.worked().slice(0, 2), [
			['python', 'find', REQUEST],
			['python', 'install', REQUEST]
		]);
	});
	check('an uv Python that does not come is told', () => {
		const at = plantMlx();
		at.installed('old');
		fs.rmSync(path.join(at.env.STORE, 'python-there'));
		at.hook('uv', '[ "$2" != install ] || exit 9');
		const run = at.start();
		assert.deepEqual([run.status, run.stdout], [1, 'PYTHON_INSTALLING\n']);
		assert.ok(
			run.stderr.endsWith(
				error('Échec du téléchargement de Python 3.11 via uv. Vérifiez votre connexion réseau.')
			)
		);
		assert.ok(at.isEarlier());
	});
}

/** An application that downloads as asked, on a Mac without a Python. */
function plantLauncher({ python = false } = {}) {
	const at = plantMlx();
	const launcher = path.join(at.base, `${DISPLAY}.app`, 'Contents', 'MacOS', DISPLAY);
	plant(
		launcher,
		at.played(
			'launcher',
			[
				'request=$(cat)',
				'url=$(sed -E \'s/.*"url":"([^"]*).*/\\1/\' <<< "$request")',
				'destination=$(sed -E \'s/.*"output":"([^"]*).*/\\1/\' <<< "$request")',
				'cat "$STORE/$(printf %s "$url" | sha256sum | cut -c 1-20)" > "$destination"; echo noise'
			].join('\n')
		),
		0o755
	);
	const { dev, ino } = fs.statSync(launcher);
	Object.assign(at.env, {
		ERGOPTI_LAUNCHER_EXECUTABLE: launcher,
		ERGOPTI_LAUNCHER_DEVICE: String(dev),
		ERGOPTI_LAUNCHER_INODE: String(ino)
	});
	plant(path.join(at.engine, 'managed_bootstrap_http.py'));
	if (python) {
		at.helper = path.join(at.base, 'helper');
		fs.writeFileSync(
			at.helper,
			at.played(
				'helper-python',
				`case "$*" in *python-install*) : > "$STORE/python-there" ;; esac; echo noise`
			),
			{ mode: 0o755 }
		);
		at.env.ERGOPTI_BOOTSTRAP_PYTHON = at.helper;
	}
	// The packages come through the Python of the new environment.
	at.hook(
		'python',
		`case "$*" in *managed_bootstrap_http.py*) for name in ${PACKAGES.join(' ')}; do mkdir -p "\${0%/bin/python}/lib/python3.12/site-packages/$name"; done; echo noise; exit 0 ;; esac`
	);
	return at;
}
const http = (at) => path.join(at.engine, 'managed_bootstrap_http.py');
const refused = (name, arrange, status = 1) =>
	check(name, () => {
		const at = plantLauncher();
		at.installed('old');
		fs.rmSync(path.join(at.env.STORE, 'python-there'));
		arrange(at);
		const run = at.start();
		assert.deepEqual([run.status, run.stdout], [status, 'PYTHON_INSTALLING\n'], run.stderr);
		assert.ok(
			run.stderr.endsWith(
				error('Échec du téléchargement de Python 3.11 via uv. Vérifiez votre connexion réseau.')
			)
		);
		assert.ok(at.isEarlier());
		assert.deepEqual(fs.readdirSync(at.temporary), []);
	});
const release = 'managed-python-release.sh';

/** Under the application every download goes through its own signed program. */
function launchers() {
	check('the packages and Python come through it, and uv never reaches the network', () => {
		const at = plantLauncher();
		fs.rmSync(path.join(at.env.STORE, 'python-there'));
		const run = at.start();
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, lines(['PYTHON_INSTALLING', 'PYTHON_INSTALLED', ...MARKERS]));
		const request = at.pin('managed-python-release.sh', 'MANAGED_PYTHON_REQUEST');
		const [find, install, found, venv, ...more] = at.worked();
		assert.deepEqual(more, []);
		assert.deepEqual(find, ['python', 'find', REQUEST]);
		assert.deepEqual(install, [
			...['python', 'install', request, '--offline', '--no-config', '--python-downloads-json-url'],
			path.join(at.engine, 'managed-python-downloads.json')
		]);
		assert.deepEqual(found, ['python', 'find', request, '--offline']);
		assert.deepEqual(venv.slice(2), ['--python', REQUEST, '--offline', '--no-python-downloads']);
		const staged = venv[1];
		assert.deepEqual(at.probed()[0], [
			...[http(at), '--timeout', '600', '--idle-timeout', '60', 'sync', '--uv', at.uv],
			...['--project', at.macos, '--python', `${staged}/bin/python`]
		]);
		assert.deepEqual(at.calls('launcher'), [['--managed-bootstrap-download', '600000']]);
		assert.deepEqual(
			[at.calls('curl'), at.calls('scutil').length],
			[[], 1],
			'the settings are read once, by the first step'
		);
		assert.deepEqual(fs.readdirSync(at.temporary), []);
	});
	check('a Python already there runs the downloads', () => {
		const at = plantLauncher({ python: true });
		fs.rmSync(path.join(at.env.STORE, 'python-there'));
		const run = at.start();
		assert.equal(run.status, 0, run.stderr);
		assert.deepEqual(at.calls('helper-python'), [
			[
				...[http(at), '--timeout', '600', '--idle-timeout', '60'],
				...['python-install', '--uv', at.uv, '--request', REQUEST]
			]
		]);
		assert.equal(run.stdout.includes('noise'), false);
	});
	for (const [name, arrange] of [
		['a relay the user chose', (at) => ({ HTTPS_PROXY: 'http://relay.invalid:1', ...at.none })],
		['a bundle without the helper', (at) => fs.rmSync(http(at))],
		['another application', () => ({ ERGOPTI_LAUNCHER_INODE: '1' })]
	])
		check(`${name} leaves the downloads to uv`, () => {
			const at = plantLauncher();
			const run = at.start(arrange(at));
			assert.equal(run.status, 0, run.stderr);
			assert.equal(at.worked().at(-1)[0], 'sync');
			assert.ok(!at.worked().at(-2).includes('--offline'));
		});
	refused('a bundle without the release of Python is refused', (at) =>
		fs.rmSync(path.join(at.engine, release))
	);
	refused('a release that cannot be read is refused', (at) =>
		at.change(release, '#!/bin/bash', 'return 3')
	);
	refused('a release made for another uv is refused', (at) =>
		at.change(release, at.pin(release, 'MANAGED_PYTHON_UV_RELEASE'), '0.0.1')
	);
	refused('a release of another Python is refused', (at) =>
		at.change(release, 'cpython-3.11.', 'cpython-3.12.')
	);
	refused('a release without its list is refused', (at) =>
		fs.rmSync(path.join(at.engine, 'managed-python-downloads.json'))
	);
	refused('a Python that does not come is told', (at) => at.hook('launcher', 'exit 5'));
	refused('a Python that uv refuses is told', (at) =>
		at.hook('uv', '[ "$2" != install ] || exit 9')
	);
	refused('a Python uv does not find is told', (at) =>
		at.hook('uv', '[ "$4" != --offline ] || { echo "$PYTHON_PROGRAM"; exit 9; }')
	);
}

function launcherFailures() {
	refused('a Python that may not run is told', (at) =>
		at.hook('uv', '[ "$4" != --offline ] || { echo /absent; exit 0; }')
	);
	refused('a Python of another processor is told', (at) =>
		at.hook(
			'uv',
			`[ "$4" != --offline ] || { cp "$PYTHON_PROGRAM" '${at.base}/intel'; echo '${at.base}/intel'; exit 0; }`
		)
	);
	refused('a work folder nobody can identify stops', (at) => {
		at.hook('stat', 'case "$3" in */ergopti-native-python.*) rmdir "$3"; exit 1 ;; esac');
	});
	check('packages that do not come through it are told', () => {
		const at = plantLauncher();
		at.hook('python', 'exit 7');
		const run = at.start();
		assert.equal(run.status, 1);
		assert.ok(run.stderr.endsWith(error('uv sync failed; the uv error above names the cause.')));
	});
}

try {
	uvPlaces();
	uvFailures();
	uvInterruptions();
	pythons();
	launchers();
	launcherFailures();
} finally {
	finish();
}
