// tools/test/shipped_shell/release_stage_download.test.cjs

/**
 * ==============================================================================
 * MODULE: Release Stage Download
 * DESCRIPTION:
 * Runs the macOS release_stage.sh up to the archive: the calls it refuses, the
 * route it downloads by, and what the native owner must prove before its file is
 * believed. Whatever is refused leaves no stage and names no app.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { quote } = require('./lib/moved_script.cjs');
const { TIMEOUT_MS, URL, plantRelease, receipt } = require('./lib/release_stage_world.cjs');
const { DISPLAY } = require('./lib/product_names.cjs');

linuxOnly('Release Stage Download');

const cases = openCases('release stage download');
const { check, finish } = cases;
const plant = (options) => plantRelease(cases, options);

/** Asserts a refusal: its status, what it prints, and that no stage is left. */
function refused(at, run, status, said = '') {
	assert.deepEqual([run.status, run.stdout, run.stderr], [status, said, '']);
	assert.equal(fs.lstatSync(at.stage, { throwIfNoEntry: false }), undefined, 'the stage is gone');
}

/** A case whose native download is refused before the owner is asked. */
const notAsked = (name, arrange) =>
	check(name, () => {
		const at = plant();
		const env = arrange(at) || {};
		refused(at, at.run(env), 10);
		assert.deepEqual(at.downloads(), [], 'the native owner is not asked');
	});

/** Calls the updater never makes. */
function calls() {
	const at = plant();
	const wrong = (name, change, env = {}) =>
		check(name, () => {
			const args = [...at.args];
			change(args);
			refused(at, at.run(env, args), 20);
			assert.deepEqual(at.calls('mkdir'), []);
		});
	wrong('a missing argument is refused', (args) => args.pop());
	wrong('an argument too many is refused', (args) => args.push('more'));
	wrong('another archive format is refused', (args) => (args[5] = 'rar'));
	for (const bundle of ['', '.', '..', '../Other.app', 'folder/Other.app', 'Other.zip', '.app'])
		wrong(`the bundle « ${bundle} » is refused`, (args) => (args[6] = bundle));
	const TIMEOUT = 'ERGOPTI_RELEASE_STAGE_TIMEOUT_MS';
	const IDLE = 'ERGOPTI_RELEASE_STAGE_IDLE_MS';
	for (const [name, env] of [
		['no time limit', { [TIMEOUT]: undefined }],
		['no idle limit', { [IDLE]: undefined }],
		['a time limit that is no number', { [TIMEOUT]: '90000s' }],
		['an idle limit under a second', { [IDLE]: '999' }],
		['an idle limit above the time limit', { [TIMEOUT]: '15699' }]
	])
		wrong(`${name} is refused`, () => {}, env);
	check('a stage that already exists is left as it is', () => {
		const other = plant();
		fs.mkdirSync(other.stage);
		fs.writeFileSync(path.join(other.stage, 'earlier'), 'archive');
		const run = other.run();
		assert.deepEqual([run.status, run.stdout], [10, '']);
		assert.deepEqual(fs.readdirSync(other.stage), ['earlier']);
	});
}

/** An explicit proxy, or an updater without a native owner, downloads with curl. */
function curl() {
	const asked = (at, seconds, idle) => [
		...['--fail', '--location', '--silent', '--show-error'],
		...['--proto', '=https', '--proto-redir', '=https'],
		...['--max-time', seconds, '--speed-limit', '1', '--speed-time', idle],
		...['--output', at.archive, URL]
	];
	for (const [name, env] of [
		['without a native owner', { ERGOPTI_RELEASE_STAGE_REQUEST: undefined }],
		...['https_proxy', 'HTTPS_PROXY', 'all_proxy', 'ALL_PROXY'].map((key) => [
			`with ${key}`,
			{ [key]: 'http://proxy.invalid:1' }
		])
	])
		check(`${name} curl downloads over HTTPS alone`, () => {
			const at = plant();
			const run = at.run(env);
			assert.deepEqual([run.status, run.stdout, run.stderr], [0, `READY ${at.app}\n`, '']);
			assert.deepEqual(at.calls('curl'), [asked(at, '90', '15')]);
			assert.deepEqual(at.downloads(), []);
		});
	check('one second is the least of both limits', () => {
		const at = plant();
		const limits = {
			ERGOPTI_RELEASE_STAGE_TIMEOUT_MS: '1000',
			ERGOPTI_RELEASE_STAGE_IDLE_MS: '1000'
		};
		assert.equal(at.run({ ERGOPTI_RELEASE_STAGE_REQUEST: undefined, ...limits }).status, 0);
		assert.deepEqual(at.calls('curl'), [asked(at, '1', '1')]);
	});
	check('a failed curl is told by its number, even once the file is whole', () => {
		const at = plant();
		at.hook('curl', 'trap "exit 28" EXIT');
		refused(at, at.run({ https_proxy: 'http://proxy.invalid:1' }), 10, 'FAILED curl:28\n');
	});
}

/** What the launcher and the request must be before the owner is asked. */
function admission() {
	check('the native owner receives the request and its time limit', () => {
		const at = plant();
		at.env.DURING = `printf '%s' "$request" > ${quote(path.join(at.base, 'asked'))}`;
		const run = at.run();
		assert.deepEqual([run.status, run.stdout, run.stderr], [0, `READY ${at.app}\n`, '']);
		assert.deepEqual(at.downloads(), ['--managed-bootstrap-download', String(TIMEOUT_MS)]);
		assert.deepEqual(JSON.parse(fs.readFileSync(path.join(at.base, 'asked'), 'utf8')), at.request);
		assert.deepEqual(at.calls('curl'), []);
		assert.equal(fs.statSync(at.stage).mode & 0o777, 0o700, 'the stage is private');
	});
	notAsked('no launcher is refused', () => ({ ERGOPTI_LAUNCHER_EXECUTABLE: undefined }));
	notAsked('a launcher of another app is refused', (at) => {
		const other = path.join(at.base, DISPLAY);
		fs.linkSync(at.launcher, other);
		return { ERGOPTI_LAUNCHER_EXECUTABLE: other };
	});
	notAsked('a launcher that may not run is refused', (at) => fs.chmodSync(at.launcher, 0o644));
	for (const key of ['ERGOPTI_LAUNCHER_DEVICE', 'ERGOPTI_LAUNCHER_INODE'])
		notAsked(`a launcher without its ${key} is refused`, () => ({ [key]: undefined }));
	const other = (name, make) =>
		notAsked(name, (at) => {
			fs.rmSync(at.launcher);
			make(at.launcher);
			const { dev, ino } = fs.lstatSync(at.launcher);
			return { ERGOPTI_LAUNCHER_DEVICE: String(dev), ERGOPTI_LAUNCHER_INODE: String(ino) };
		});
	other('a linked launcher is refused', (launcher) => fs.symlinkSync('/bin/true', launcher));
	other('a folder in the launcher’s place is refused', (launcher) => fs.mkdirSync(launcher));
	notAsked('a launcher whose identity cannot be read is refused', (at) =>
		at.hook('stat', 'stat -c %d:%i "$3"; exit 1', 1)
	);
	check('a stage replaced by a link receives no request', () => {
		const at = plant();
		const foreign = path.join(at.base, 'foreign');
		fs.mkdirSync(foreign);
		at.hook('stat', `rmdir ${quote(at.stage)}; ln -s ${quote(foreign)} ${quote(at.stage)}`, 1);
		refused(at, at.run(), 10);
		assert.deepEqual(fs.readdirSync(foreign), []);
	});
	notAsked('a stage that is no folder any more is refused', (at) =>
		at.hook('stat', `rmdir ${quote(at.stage)}; : > ${quote(at.stage)}`, 1)
	);
	notAsked('a stage whose identity cannot be read is refused', (at) =>
		at.hook('stat', 'stat -c %d:%i "$3"; exit 1', 2)
	);
	check('a request that cannot be written is refused', () => {
		const at = plant();
		const file = path.join(at.stage, 'download-request.json');
		at.hook(
			'stat',
			`printf '%s' ${quote(JSON.stringify(at.request))} > ${quote(file)}\nchmod 400 ${quote(file)}`,
			2
		);
		const run = at.run();
		assert.deepEqual([run.status, run.stdout], [10, '']);
		assert.deepEqual(at.downloads(), []);
	});
	for (const [name, hook] of [
		['whose size cannot be read', 'echo 100; exit 1'],
		['of no size', 'echo; exit 0'],
		['whose size is no number', 'echo " 100 "; exit 0'],
		['above 64 KiB', 'echo 65537; exit 0']
	])
		notAsked(`a request ${name} is refused`, (at) => at.hook('stat', hook, 3));
	check('a request of 64 KiB is accepted', () => {
		const at = plant();
		at.hook('stat', 'echo 65536; exit 0', 3);
		assert.equal(at.run().status, 0);
	});
	for (const key of ['version', 'url', 'sha256', 'output', 'timeout_ms', 'idle_timeout_ms']) {
		notAsked(`a request with another ${key} is refused`, (at) => {
			at.request[key] = typeof at.request[key] === 'number' ? 2 : `${at.request[key]}0`;
		});
		notAsked(`a request whose ${key} cannot be read is refused`, (at) =>
			at.hook('plutil', `if [ "$2" = ${key} ]; then trap 'exit 1' EXIT; fi`)
		);
	}
}

/** What must still hold once the native owner has ended. */
function afterwards() {
	const during = (name, script) =>
		check(name, () => {
			const at = plant();
			at.env.DURING = script(at);
			refused(at, at.run(), 10);
			assert.equal(at.downloads().length, 2);
			assert.deepEqual(at.calls('shasum'), [], 'the file is not even read');
		});
	during(
		'a launcher replaced during the download is refused',
		({ launcher }) =>
			`cp ${quote(launcher)} ${quote(launcher)}.new; mv ${quote(launcher)}.new ${quote(launcher)}`
	);
	during(
		'a stage replaced during the download is refused',
		({ stage }) =>
			`cp -R ${quote(stage)} ${quote(stage)}.new; mv ${quote(stage)} ${quote(stage)}.old; mv ${quote(stage)}.new ${quote(stage)}; printf '%b' "$RECEIPT" > ${quote(stage)}/download-receipt.json`
	);
	during(
		'a receipt that is a link is refused',
		({ stage }) =>
			`mv ${quote(stage)}/download-receipt.json ${quote(stage)}/real; ln -s real ${quote(stage)}/download-receipt.json`
	);
	during(
		'a receipt that is gone is refused',
		({ stage }) => `rm ${quote(stage)}/download-receipt.json`
	);
	for (const [name, hook] of [
		['whose size cannot be read', 'stat -c %s "$3"; exit 1'],
		['of no size', 'echo; exit 0'],
		['whose size is no number', `printf ' %s ' "$(stat -c %s "$3")"; exit 0`]
	])
		check(`a receipt ${name} is refused`, () => {
			const at = plant();
			at.hook('stat', hook, 6);
			refused(at, at.run(), 10);
		});
	const whole = receipt('complete').trim();
	for (const [name, text] of [
		['of two lines', `${whole}\\n\\n`],
		['without its line end', `${whole}\\0000`],
		['with another key', `${whole.slice(0, -1)},"more":1}\\n`],
		['of an unknown reason', receipt('other')],
		['that failed for no reason', receipt('complete', false)],
		['that succeeded for a reason', receipt('http', true)]
	])
		check(`a receipt ${name} is refused`, () => {
			const at = plant();
			for (const status of ['0', '74'])
				refused(at, at.run({ RECEIPT: text, LAUNCHER_STATUS: status }), 10);
		});
}

/** The one line and the status of the native owner, together. */
function reasons() {
	const at = plant();
	const told = (reason, status) =>
		at.run({ RECEIPT: receipt(reason), LAUNCHER_STATUS: String(status) });
	const named = [
		...['protocol', 'cancelled', 'offline', 'certificate', 'connect', 'unavailable', 'proxy'],
		...['content_encoding', 'http', 'file_create', 'file_write', 'file_publish', 'cleanup']
	];
	for (const reason of named)
		check(`the native reason ${reason} is told`, () => {
			refused(at, told(reason, 74), 10, `FAILED native:${reason}\n`);
		});
	check('the native deadline is told', () =>
		refused(at, told('deadline', 75), 10, 'FAILED native:deadline\n')
	);
	check('a digest the native owner refused has its own status', () =>
		refused(at, told('verify', 74), 21)
	);
	for (const [reason, status] of [
		['deadline', 74],
		['http', 75],
		['http', 0],
		['verify', 0],
		['complete', 74]
	])
		check(`the reason ${reason} with the status ${status} proves nothing`, () =>
			refused(at, told(reason, status), 10)
		);
	const pairs = { version: '1', success: 'true', reason: '"complete"' };
	const orders = [
		...['version success reason', 'version reason success', 'success version reason'],
		...['success reason version', 'reason version success', 'reason success version']
	];
	for (const order of orders)
		check(`a receipt in the order « ${order} » is read`, () => {
			const other = plant();
			const keys = order.split(' ').map((key) => `"${key}":${pairs[key]}`);
			assert.equal(other.run({ RECEIPT: `{${keys.join(',')}}\\n` }).status, 0);
			const failed = keys.join(',').replace('true', 'false').replace('complete', 'http');
			refused(
				at,
				at.run({ RECEIPT: `{${failed}}\\n`, LAUNCHER_STATUS: '74' }),
				10,
				'FAILED native:http\n'
			);
		});
}

try {
	calls();
	curl();
	admission();
	afterwards();
	reasons();
} finally {
	finish();
}
