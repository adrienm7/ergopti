// tools/test/shipped_shell/ai_mlx_repairs.test.cjs

/**
 * ==============================================================================
 * MODULE: MLX Installer Repairs
 * DESCRIPTION:
 * What ensure-mlx-deps.sh removes. A repair removes the environment of the
 * application, never a folder that merely bears its name.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { BUILD, error, info, lines } = require('./lib/mlx_output.cjs');
const { plantVenv } = require('./lib/venv_world.cjs');

linuxOnly('MLX Installer Repairs');

const cases = openCases('mlx installer repairs');
const { check, plant, finish } = cases;
const plantMlx = (options) => plantVenv(cases, options);

/** The folder a download works in is removed only while it is ours. */
function workspaces() {
	const cleaned = (name, arrange, status, said) =>
		check(name, () => {
			const at = plantMlx({ uv: false });
			at.stub('sleep', 'kill -9 "$PPID"');
			arrange(at);
			const run = at.start();
			assert.ok(run.stderr.includes(said), run.stderr);
			assert.equal(run.stderr.includes(`failed (code ${status})`), true, run.stderr);
		});
	const work = (at) => `for work in '${at.temporary}'/ergopti-uv.*; do`;
	cleaned(
		'a folder replaced meanwhile is left, and that is a failure',
		(at) =>
			at.hook(
				'curl',
				`${work(at)} mv "$work" '${at.base}/moved'; mkdir "$work"; cat '${at.env.STORE}'/* > "$work/uv.whl"; done; exit 22`
			),
		1,
		'Refusing to remove an unverified MLX bootstrap workspace: '
	);
	cleaned(
		'a folder replaced by a link is left',
		(at) => {
			at.stub('stat', 'exec stat -Lc %d:%i "$3"');
			at.hook(
				'curl',
				`${work(at)} mv "$work" '${at.base}/moved'; ln -s '${at.base}/moved' "$work"; done; exit 22`
			);
		},
		1,
		'Refusing to remove an unverified MLX bootstrap workspace: '
	);
	cleaned(
		'a folder that cannot be removed is told',
		(at) => at.stub('rm', 'case "$2" in */ergopti-uv.*) exit 1 ;; esac; exec rm "$@"'),
		1,
		'Could not remove the owned MLX bootstrap workspace: '
	);
}

const REPAIR = { ERGOPTI_MLX_REPAIR: '1' };
const kept = (name, arrange, said, status = 5) =>
	check(name, () => {
		const at = plantMlx();
		at.installed();
		const place = arrange(at) || `${at.venv}.bootstrap.1`;
		const before = at.files();
		const run = at.start(REPAIR);
		assert.deepEqual([run.status, run.stdout], [status, 'VENV_SYNC_RAN\nVENV_REMOVING\n']);
		assert.ok(run.stderr.endsWith(error(said(place))), run.stderr);
		assert.deepEqual(at.files(), before);
	});

/** A repair removes what the application made, and nothing else. */
function repairs() {
	check('a repair removes the environment and its leftovers, then builds a new one', () => {
		const at = plantMlx();
		at.installed();
		for (const name of ['bootstrap.12', 'rollback.13'])
			plant(path.join(`${at.venv}.${name}`, 'pyvenv.cfg'));
		fs.mkdirSync(`${at.venv}.bootstrap.14`);
		const run = at.start(REPAIR);
		assert.equal(run.status, 0, run.stderr);
		assert.equal(run.stdout, lines(['VENV_SYNC_RAN', 'VENV_REMOVING', ...BUILD]));
		for (const name of ['', '.bootstrap.12', '.bootstrap.14', '.rollback.13'])
			assert.ok(
				run.stderr.includes(info(`Removing ${at.venv}${name} before rebuilding the MLX venv.`)),
				name
			);
		assert.ok(!at.isEarlier());
		assert.deepEqual(at.leftovers(), []);
		assert.ok(at.worked().at(-1).includes('--refresh'));
	});
	check('a repair of nothing builds one', () => {
		const at = plantMlx();
		const run = at.start(REPAIR);
		assert.equal(run.status, 0, run.stderr);
		assert.ok(!run.stderr.includes('Removing'));
	});
	check('only the word of the application asks for a repair', () => {
		const at = plantMlx();
		at.installed();
		assert.equal(at.start({ ERGOPTI_MLX_REPAIR: 'yes' }).stdout, '');
	});
	for (const [name, arrange] of [
		['a linked Python', (folder) => fs.symlinkSync('/absent', path.join(folder, 'bin', 'python'))],
		['a Python alone', (folder) => plant(path.join(folder, 'bin', 'python'))]
	])
		check(`${name} makes an environment that may be removed`, () => {
			const at = plantMlx();
			fs.mkdirSync(path.join(at.venv, 'bin'), { recursive: true });
			arrange(at.venv);
			assert.equal(at.start(REPAIR).status, 0);
		});
	kept(
		'a link in the place of a leftover stops the repair before the environment goes',
		(at) => {
			plant(path.join(at.home, 'mine', 'pyvenv.cfg'));
			fs.symlinkSync(path.join(at.home, 'mine'), `${at.venv}.bootstrap.1`);
		},
		(place) => `Refusing to remove '${place}': it is a symbolic link, not Ergopti's MLX venv.`
	);
	kept(
		'a file in the place of a leftover too',
		(at) => plant(`${at.venv}.bootstrap.1`),
		(place) => `Refusing to remove '${place}': it is not a folder.`
	);
	kept(
		'a folder of the user of that name too',
		(at) => plant(path.join(`${at.venv}.bootstrap.1`, '\n')),
		(place) => `Refusing to remove '${place}': it holds no Python environment.`
	);
	kept(
		'a folder nobody may look in too',
		(at) => {
			fs.mkdirSync(`${at.venv}.bootstrap.1`);
			at.stub('ls', 'exit 2');
		},
		() => 'Cannot inspect MLX repair candidate contents.'
	);
}

function repairFailures() {
	check('a leftover that cannot be removed is told with the reason', () => {
		const at = plantMlx();
		at.installed();
		at.stub(
			'rm',
			`case "$3" in *mlx-venv*) echo first; echo locked >&2; exit 1 ;; esac; exec rm "$@"`
		);
		const run = at.start(REPAIR);
		assert.equal(run.status, 6);
		assert.ok(run.stderr.endsWith(`first\nlocked\n${error(`Cannot remove '${at.venv}': locked`)}`));
		assert.ok(at.isEarlier());
	});
	check('a network that is refused keeps the environment to repair', () => {
		const at = plantMlx();
		at.installed();
		at.hook('scutil', 'exit 1', 2);
		assert.equal(at.start(REPAIR).status, 78);
		assert.ok(at.isEarlier());
	});
}

try {
	workspaces();
	repairs();
	repairFailures();
} finally {
	finish();
}
