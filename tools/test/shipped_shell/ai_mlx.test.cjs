// tools/test/shipped_shell/ai_mlx.test.cjs

/**
 * ==============================================================================
 * MODULE: MLX Installer
 * DESCRIPTION:
 * ensure-mlx-deps.sh on a Mac that has nothing, something, or something broken:
 * what it installs, what it uses again, and that an environment is replaced only
 * by one that imports MLX.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote } = require('./lib/ai_world.cjs');
const { MARKERS, REQUEST, error, info, lines } = require('./lib/mlx_output.cjs');
const { assertPublished, environment, venvCases } = require('./lib/venv_cases.cjs');
const { PACKAGES, plantVenv } = require('./lib/venv_world.cjs');

linuxOnly('MLX Installer');

const cases = openCases('mlx installer');
const { check, finish } = cases;
const plantMlx = (options) => plantVenv(cases, options);
const PROBE =
	'import mlx_lm; import huggingface_hub; import jinja2; import safetensors; import truststore';
const { interruptions, outdated, sources, stopped } = venvCases(check, plantMlx, info);

function firstInstallations() {
	for (const bundle of [true, false])
		check(
			`a first installation ${bundle ? 'by the application' : 'in a checkout'} publishes the environment`,
			() => {
				const at = plantMlx({ bundle });
				const run = at.start();
				assert.equal(run.status, 0, run.stderr);
				assert.equal(run.stdout, lines(MARKERS));
				assert.ok(run.stderr.endsWith(info(`✅ Virtualenv prêt : ${at.venv}`)));
				assert.equal(
					run.stderr.includes(info(`Mode bundle détecté — venv redirigé vers ${at.venv}`)),
					bundle
				);
				const [find, ...worked] = at.worked();
				assert.deepEqual(find, ['python', 'find', REQUEST]);
				const staged = assertPublished(at, worked, { bundle, request: REQUEST, probe: PROBE });
				assert.ok(run.stderr.includes(info(`Création du virtualenv candidat : ${staged}`)));
				assert.ok(
					run.stderr.includes(info('Synchronisation des dépendances depuis pyproject.toml…'))
				);
				assert.deepEqual(at.calls('xattr').at(0), ['-dr', 'com.apple.quarantine', staged]);
			}
		);
	check('uv works in the folder of the application, with its limits', () => {
		const at = plantMlx();
		fs.mkdirSync(path.join(at.owned, 'python'));
		at.hook(
			'uv',
			`[ "$1" != sync ] || { env | grep -E '^(UV_|VIRTUAL_ENV|PYTHONUNBUFFERED|HF_HUB)' | sort; pwd; } > '${at.base}/environment'`
		);
		assert.equal(at.start().status, 0);
		const staged = at.worked()[1][1];
		assert.equal(
			fs.readFileSync(path.join(at.base, 'environment'), 'utf8'),
			[...environment(at, staged, ['UV_PYTHON_PREFERENCE=only-managed']), at.macos, ''].join('\n')
		);
		assert.deepEqual(
			at.calls('xattr').map((call) => call.at(-1)),
			[staged, path.join(at.owned, 'python')]
		);
	});
}

function laterInstallations() {
	check('the same environment is used again without a word', () => {
		const at = plantMlx({ bundle: false });
		at.installed();
		const run = at.start();
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, '', '']);
		assert.deepEqual(at.probed(), [['-c', PROBE]]);
		assert.ok(at.isEarlier());
	});
	const rebuilt = (name, arrange, said) =>
		check(`${name} is replaced whole`, () => {
			const at = plantMlx();
			at.installed();
			arrange(at);
			const run = at.start();
			assert.deepEqual([run.status, run.stdout], [0, lines(MARKERS)], run.stderr);
			if (said) assert.ok(run.stderr.includes(said(at)), run.stderr);
			assert.ok(!at.isEarlier());
			assert.deepEqual(at.leftovers(), []);
		});
	outdated(rebuilt);
	for (const name of PACKAGES)
		rebuilt(
			`an environment without ${name}`,
			(at) => fs.rmdirSync(path.join(at.venv, 'lib', 'python3.12', 'site-packages', name)),
			() => info('Hash matched but site-packages incomplete — re-syncing dependencies.')
		);
	rebuilt(
		'an environment without packages at all',
		(at) => fs.rmSync(path.join(at.venv, 'lib'), { recursive: true }),
		() => info('Hash matched but site-packages incomplete — re-syncing dependencies.')
	);
	rebuilt(
		'an environment of another processor',
		(at) =>
			at.stub(
				'file',
				'case "$2" in */mlx-venv/*) echo "Mach-O x86_64" ;; *) echo "Mach-O arm64" ;; esac'
			),
		() =>
			info("The installed venv's Python is built for another processor than arm64 — rebuilding it.")
	);
	rebuilt(
		'an environment that does not import',
		(at) => at.hook('python', 'echo first; echo "no module" >&2; exit 1', 1),
		(at) =>
			`first\nno module\n${error(`MLX packages do not import with ${at.venv}/bin/python: no module`)}${info('The installed venv does not import MLX — rebuilding it.')}`
	);
	check('a Python of another processor is never started, not even to look', () => {
		const at = plantMlx();
		at.installed();
		at.stub(
			'file',
			'case "$2" in */mlx-venv/*) echo "Mach-O x86_64" ;; *) echo "Mach-O arm64" ;; esac'
		);
		assert.equal(at.start().status, 0);
		assert.equal(at.probed().length, 1);
	});
}

function installationSources() {
	sources();
	check('the verified copy of the installer finds its folder', () => {
		const at = plantMlx();
		const copy = path.join(at.base, 'copy.sh');
		fs.renameSync(path.join(at.engine, at.name), copy);
		const start = (snapshot, folder) =>
			at.source([], `/bin/bash ${quote(copy)}; exit $?`, {
				ERGOPTI_BOOTSTRAP_SNAPSHOT: snapshot,
				ERGOPTI_BOOTSTRAP_SCRIPT_DIR: folder
			});
		assert.equal(start(copy, 'relative').status, 78);
		assert.equal(start(copy, undefined).status, 78);
		assert.match(start('/other', at.engine).stderr, /Required bootstrap source is missing/);
		assert.equal(start(copy, at.engine).status, 0);
	});
}

/** Whatever fails, the environment of the user stays. */
function stepFailures() {
	stopped(
		'a project without its resolution is refused',
		(at) => fs.rmSync(path.join(at.project, 'uv.lock')),
		1,
		(at) => error(`uv.lock is missing at ${at.macos}/uv.lock — the project is incomplete.`)
	);
	stopped(
		'a project without its description is refused',
		(at) => fs.rmSync(path.join(at.project, 'pyproject.toml')),
		1,
		(at) => error(`pyproject.toml introuvable à ${at.macos}/pyproject.toml — projet corrompu.`)
	);
	for (const file of ['network-retry.sh', 'uv-release.sh'])
		stopped(
			`without ${file} nothing starts`,
			(at) => fs.rmSync(path.join(at.engine, file)),
			1,
			(at) => `[MLX-DEPS] ERROR: Required bootstrap source is missing at ${at.engine}/${file}.\n`
		);
	for (const call of [1, 2])
		stopped(
			`a project that cannot be read (file ${call}) is refused`,
			(at) => at.hook('shasum', 'exit 1', call),
			1,
			error('Cannot fingerprint pyproject.toml and uv.lock.')
		);
	stopped(
		'a project that cannot be read again is not published',
		(at) => at.hook('shasum', 'exit 1', 3),
		1,
		error('Cannot recompute the pyproject.toml and uv.lock fingerprint.')
	);
	const NETWORK =
		'[MLX-DEPS] ❌ The system network configuration is unavailable. No download was started.\n';
	stopped(
		'a network that is refused stops before anything is made',
		(at) => at.stub('scutil', 'exit 1'),
		78,
		NETWORK
	);
	stopped(
		'a network that is refused stops before a Python is downloaded',
		(at) => {
			fs.rmSync(path.join(at.env.STORE, 'python-there'));
			at.stub('scutil', 'exit 1');
		},
		78,
		NETWORK
	);
	const always = (word) => (at) => at.hook('uv', `[ "$1" != ${word} ] || exit 9`);
	stopped(
		'an environment that cannot be made is told',
		always('venv'),
		1,
		error("Impossible de créer le virtualenv candidat via 'uv venv'.")
	);
	stopped(
		'packages that do not come are told',
		always('sync'),
		1,
		error('uv sync failed; the uv error above names the cause.')
	);
	stopped(
		'an environment that does not import is not published',
		(at) => at.hook('python', 'echo "no module"; exit 1'),
		4,
		(at) => error(`MLX packages do not import with ${at.worked()[1][1]}/bin/python: no module`)
	);
	stopped(
		'an earlier environment that cannot be set aside stays',
		(at) => at.stub('mv', `[ "$1" != '${at.venv}' ] || exit 1; exec mv "$@"`),
		1,
		error('Impossible de préserver le virtualenv MLX existant.')
	);
}

function swapFailures() {
	stopped(
		'a new environment that cannot be published gives the earlier one back',
		(at) => at.stub('mv', `case "$1" in *.bootstrap.*) exit 1 ;; esac; exec mv "$@"`),
		1,
		error('Publication atomique du virtualenv MLX refusée.')
	);
	interruptions();
	for (const kind of ['bootstrap', 'rollback'])
		check(`a ${kind} folder of the same number is not built upon`, () => {
			const at = plantMlx();
			at.hook('scutil', `mkdir -p '${at.venv}'.${kind}."$PPID"`);
			at.stub('sync', `ps -o ppid= -p "$PPID" > /dev/null; mkdir -p '${at.venv}'.${kind}."$PPID"`);
			const run = at.start();
			assert.equal(run.status, 1);
			assert.ok(
				run.stderr.endsWith(
					error('Un ancien espace de staging MLX existe encore; publication refusée.')
				),
				run.stderr
			);
			assert.equal(at.leftovers().filter((name) => name.includes(kind)).length > 0, true);
		});
}

try {
	firstInstallations();
	laterInstallations();
	installationSources();
	stepFailures();
	swapFailures();
} finally {
	finish();
}
