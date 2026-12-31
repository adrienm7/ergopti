// tools/test/shipped_shell/lib/venv_cases.cjs

/**
 * ==============================================================================
 * MODULE: Environment Installers Cases
 * DESCRIPTION:
 * What ensure-mlx-deps.sh and ensure-mtplx-deps.sh both promise of the Python
 * environment they publish: when it is replaced, and that a run which fails or
 * is stopped gives the earlier one back.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

const SIGNALS = [
	['INT', 130],
	['TERM', 143],
	['HUP', 129]
];

const mark = (at) => fs.readFileSync(path.join(at.venv, '.last_sync_hash'), 'utf8');

/** What uv is told, and what the published environment is marked with. */
function describeSources({ check, plantOne, info }) {
	check('an old uv is told to trust the system by its former name', () => {
		const at = plantOne();
		at.hook(
			'uv',
			`[ "$1" != --help ] || exit 0; [ "$1" != venv ] || printf '%s' "$UV_NATIVE_TLS" > '${at.base}/tls'`
		);
		assert.equal(at.start().status, 0);
		assert.equal(fs.readFileSync(path.join(at.base, 'tls'), 'utf8'), '1');
	});
	check('a resolution changed by the installation is the one that is marked', () => {
		const at = plantOne({ bundle: false });
		at.hook('uv', `[ "$1" != sync ] || printf 'new\\n' > '${at.project}/uv.lock'`);
		assert.equal(at.start().status, 0);
		assert.equal(mark(at), at.fingerprint('project\n', 'new\n'));
	});
	check('the network lookup is given the origins of uv, and does without', () => {
		const at = plantOne();
		fs.rmSync(path.join(at.base, 'bundle', 'common', 'core', 'network'), { recursive: true });
		const run = at.start();
		assert.equal(run.status, 0);
		const said = 'The shared origin inventory of the package installer is unreadable.';
		assert.ok(run.stderr.includes(info(said)));
		assert.ok(!plantOne().start().stderr.includes('inventory'));
	});
}

/** A stop at any moment, and an earlier environment that resists the swap. */
function describeInterruptions({ check, plantOne, stopped }) {
	for (const [name, status] of SIGNALS) {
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
		const at = plantOne();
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

/** What a first installation did: the environment, its packages, its mark. */
function assertPublished(at, [venv, sync, ...more], { bundle, request, probe }) {
	const staged = venv[1];
	assert.deepEqual(more, []);
	assert.match(staged, new RegExp(`^${at.venv.replace('.', '\\.')}\\.bootstrap\\.\\d+$`));
	assert.deepEqual(venv, ['venv', staged, '--python', request]);
	assert.deepEqual(sync, [
		...['sync', '--project', at.project, '--python', `${staged}/bin/python`],
		...(bundle ? ['--frozen'] : []),
		...['--verbose', '--no-progress']
	]);
	assert.deepEqual(at.probed(), [['-c', probe]]);
	assert.equal(mark(at), at.fingerprint());
	assert.deepEqual(at.leftovers(), []);
	return staged;
}

/**
 * The shared cases of one installer.
 * @param {Function} check Records one case.
 * @param {(options?: object) => object} plantOne Plants the installer.
 * @param {(text: string) => string} info A line of its log.
 */
function venvCases(check, plantOne, info) {
	/** A run that fails with its reason, and leaves the earlier environment alone. */
	const stopped = (name, arrange, status, said, options) =>
		check(name, () => {
			const at = plantOne(options);
			at.installed('old');
			const env = arrange(at);
			const run = at.start(env);
			assert.equal(run.status, status, run.stderr);
			assert.ok(run.stderr.endsWith(typeof said === 'function' ? said(at) : said), run.stderr);
			assert.ok(at.isEarlier(), 'the earlier environment is there');
			assert.deepEqual(at.leftovers(), []);
		});

	/** The environments both replace; the caller says what replacing one shows. */
	const outdated = (rebuilt) => {
		const change = (file) => (at) => fs.appendFileSync(path.join(at.project, file), 'x');
		rebuilt('an environment of another project', change('pyproject.toml'));
		rebuilt('an environment of another resolution', change('uv.lock'));
		const lose =
			(...place) =>
			(at) =>
				fs.rmSync(path.join(at.venv, ...place));
		rebuilt('an environment without its mark', lose('.last_sync_hash'));
		rebuilt('an environment without its Python', lose('bin', 'python'));
	};

	const sources = () => describeSources({ check, plantOne, info });
	const interruptions = () => describeInterruptions({ check, plantOne, stopped });
	return { interruptions, outdated, sources, stopped };
}

/** What uv finds in its environment: its folders, its limits, and the trust of the system. */
const environment = (at, staged, preference = []) => [
	...['HF_HUB_DISABLE_XET=1', 'PYTHONUNBUFFERED=1', `UV_CACHE_DIR=${at.owned}/cache`],
	...['UV_CONCURRENT_DOWNLOADS=2', 'UV_HTTP_TIMEOUT=120', `UV_INSTALL_DIR=${at.owned}/bin`],
	...['UV_NO_MODIFY_PATH=1', `UV_PROJECT_ENVIRONMENT=${staged}`],
	...[`UV_PYTHON_BIN_DIR=${at.owned}/python-bin`, `UV_PYTHON_INSTALL_DIR=${at.owned}/python`],
	...[...preference, 'UV_SYSTEM_CERTS=1', `VIRTUAL_ENV=${staged}`]
];

module.exports = {
	environment,
	assertPublished,
	venvCases
};
