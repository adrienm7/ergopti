// tools/test/lib/macos_environment_scenarios.cjs

/**
 * ==============================================================================
 * MODULE: What Every Python Environment Installer Owes The Former One
 * DESCRIPTION:
 * The MLX and MTPLX installers replace an environment a user works with by the same
 * steps. These scenarios hold both to the same promises: a step that fails, a
 * folder that is busy or a signal leaves the former environment or the new one,
 * whole, and nothing beside it.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');

/** Requires the environment of a former run to be whole, alone and in place. */
function keepsFormer(mac) {
	assert.equal(fs.readFileSync(path.join(mac.venv, 'mine.txt'), 'utf8'), 'former');
	assert.deepEqual(mac.beside(mac.venv), []);
}

// The interpreter uv is asked for when no native one fits.
const MANAGED = 'cpython-3.11-macos-aarch64-none';

/** What a failure or a signal owes the former environment. */
const replacing = (prepare) => [
	[
		'an installation that is stopped puts everything back and keeps the signal in its status',
		async (host) => {
			const mac = prepare(host);
			mac.outdated();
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
		'a former environment that is busy when it is removed does not end inside the new one',
		(host) => {
			const mac = prepare(host);
			mac.outdated();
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
			mac.outdated();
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
		'interrupted while it cleans up, it finishes and keeps the status of what failed',
		(host) => {
			const mac = prepare(host);
			host.write('uv-sync-fails', '99');
			mac.interruptedBy('*.bootstrap.*');
			const run = mac.install();
			assert.equal(run.status, 1, run.stderr);
			assert.deepEqual(mac.beside(mac.venv), []);
		}
	]
];

/** What the installers take from the machine, or do without. */
const starting = (prepare) => [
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
			for (const said of ['', 'Mach-O 64-bit executable x86_64\n']) {
				host.write('file-refuses', said);
				const run = mac.install();
				assert.equal(run.status, 0, `« ${said} » ${run.stderr}`);
			}
		}
	],
	[
		'a native Python the application found is used, the first that fits',
		(host) => {
			const mac = prepare(host);
			const venv = () => mac.worked().find(([command]) => command === 'venv');
			const intel = mac.python('pythons/intel', { built: 'x86_64' });
			const old = mac.python('pythons/old', { answer: 1 });
			const good = mac.python('pythons/good', { built: 'arm64' });
			const other = mac.python('pythons/other');
			const closed = host.write('pythons/closed', 'nothing');
			const list = ['/nowhere/python3', closed, intel, old, good, other].join(':');
			assert.equal(mac.install({ ERGOPTI_NATIVE_PYTHONS: list }).status, 0);
			assert.equal(venv().at(-1), good);
			assert.equal(mac.started().includes(intel), false);
			assert.equal(mac.started().includes(other), false);
			fs.rmSync(mac.venv, { recursive: true });
			host.forget();
			assert.equal(mac.install({ ERGOPTI_NATIVE_PYTHONS: `${intel}:${old}` }).status, 0);
			assert.equal(venv().at(-1), MANAGED, 'none fits: uv brings its own');
		}
	]
];

/**
 * The scenarios both installers share.
 * @param {(host: object) => object} prepare The installer on a host, with `venv`,
 *   `beside`, `worked` and `outdated`, which lays a former environment out.
 * @returns {[string, Function][]}
 */
const environmentScenarios = (prepare) => [...replacing(prepare), ...starting(prepare)];

module.exports = { environmentScenarios, keepsFormer };
