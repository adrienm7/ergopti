// tools/test/shipped_shell/ai_network.test.cjs

/**
 * ==============================================================================
 * MODULE: AI Installers Downloads
 * DESCRIPTION:
 * How network-retry.sh, which every macOS AI installer sources, downloads: how often
 * it tries again, what curl and the signed downloader of the application are asked,
 * and which launcher is trusted.
 * ==============================================================================
 */

'use strict';

const assert = require('node:assert/strict');
const fs = require('node:fs');
const path = require('node:path');
const { openCases } = require('../lib/planted-cases.cjs');
const { linuxOnly } = require('./lib/linux_only.cjs');
const { sha256 } = require('./lib/ai_world.cjs');
const { RELAY, both, plantPolicy } = require('./lib/network_world.cjs');
const { DISPLAY } = require('./lib/product_names.cjs');

linuxOnly('AI Installers Downloads');

const cases = openCases('ai installers downloads');
const { check, plant, finish } = cases;
const plantNetwork = () => plantPolicy(cases);

function attempts() {
	const TRIED =
		'tries=0; try() { tries=$((tries + 1)); echo "$*"; [ "$tries" -ge "$GOOD" ] || return 9; }; ';
	const tried = (run) => run.stdout.split('\n').filter(Boolean);
	check('a download that works is not tried again', () => {
		const at = plantNetwork();
		const run = at.policy(`${TRIED}retry_network try 'a b' c`, { GOOD: '1' });
		assert.deepEqual([run.status, tried(run), run.stderr], [0, ['a b c'], '']);
		assert.deepEqual(at.calls('sleep'), []);
	});
	check('a download that fails waits twice as long each time', () => {
		const at = plantNetwork();
		const run = at.policy(`${TRIED}retry_network try x`, { GOOD: '3' });
		assert.deepEqual([run.status, tried(run).length], [0, 3]);
		assert.deepEqual(at.calls('sleep'), [['5'], ['10']]);
		assert.equal(
			run.stderr,
			'INFO Network attempt 1/6 failed (code 9) -- retrying in 5s.\nINFO Network attempt 2/6 failed (code 9) -- retrying in 10s.\n'
		);
	});
	check('a download that never works is given up after six', () => {
		const at = plantNetwork();
		const run = at.policy(`${TRIED}retry_network try x`, { GOOD: '99' });
		assert.deepEqual([run.status, tried(run).length], [9, 6]);
		assert.deepEqual(at.calls('sleep').flat(), ['5', '10', '20', '40', '80']);
		assert.ok(run.stderr.endsWith('\nERROR Network attempt 6/6 failed (code 9) -- giving up.\n'));
	});
	check('a refused network is not tried again', () => {
		const at = plantNetwork();
		const run = at.policy('refuse() { return 78; }; retry_network refuse');
		assert.deepEqual([run.status, at.calls('sleep')], [78, []]);
		assert.equal(
			run.stderr,
			'ERROR Network attempt 1/6 refused by the configured network route (code 78) -- not retrying.\n'
		);
	});
	check('no attempt at all is a failure', () => {
		assert.equal(plantNetwork().policy('NETWORK_MAX_RETRIES=0; retry_network true').status, 1);
	});
}

/** What a download that went direct after an unusable configuration says at its end. */
function outcomes() {
	const STAGE = 'export OPAQUE_NETWORK_PAC_FALLBACK_STAGE=native_pac_download; ';
	const outcome = (name, lines, status, said) =>
		check(name, () => {
			const run = plantNetwork().policy(STAGE + lines);
			assert.deepEqual([run.status, run.stderr], [status, said]);
		});
	const WORKED =
		'INFO The direct connection worked after the automatic network configuration failed (native_pac_download).\n';
	const failed = (code) =>
		`ERROR The automatic network configuration was unreachable (native_pac_download) and the direct connection failed (code ${code}).\n`;
	outcome('that it worked is said once', 'retry_network true; retry_network true', 0, WORKED);
	outcome(
		'that it was refused is said after the refusal',
		'refuse() { return 78; }; retry_network refuse',
		78,
		`ERROR Network attempt 1/6 refused by the configured network route (code 78) -- not retrying.\n${failed(78)}`
	);
	outcome(
		'that it failed is said after the last attempt',
		'NETWORK_MAX_RETRIES=1; retry_network false',
		1,
		`ERROR Network attempt 1/1 failed (code 1) -- giving up.\n${failed(1)}`
	);
	check('a caller that has warnings gets one', () => {
		const run = plantNetwork().child(
			'log_warn() { echo "WARN $1" >&2; }; apply_pac_direct_fallback native_pac_download',
			both(RELAY)
		);
		assert.deepEqual([run.status, run.given], [0, {}]);
		assert.equal(
			run.said,
			'__ERGOPTI_PAC_DIRECT_FALLBACK_V1__:native_pac_download\nWARN The automatic network configuration could not be used (native_pac_download). Trying a direct connection.\n'
		);
	});
}

const URL = 'https://a.invalid/x';
const download = (more) => `managed_bootstrap_download ${URL} "$PWD/out" digest ${more}`;

/** The words curl gets. */
function transfers() {
	const RETRY = [
		'--retry',
		'5',
		'--retry-delay',
		'5',
		'--retry-max-time',
		'300',
		'--retry-all-errors'
	];
	const QUICK = ['-LsSf', '--connect-timeout', '30', '--max-time', '600', ...RETRY];
	const LARGE = [
		...['-LsSf', '--connect-timeout', '30', '--speed-limit', '1024', '--speed-time', '60'],
		...[...RETRY, '--continue-at', '-']
	];
	const asked = (name, lines, expected) =>
		check(name, () => {
			const at = plantNetwork();
			at.serve(URL, 'body\n');
			const run = at.policy(`${lines}; echo after`);
			assert.deepEqual(
				[run.status, run.stdout, run.stderr],
				[0, expected.replaced ? '' : 'after\n', '']
			);
			assert.deepEqual(at.calls('curl'), [
				[...expected.words, '-o', path.join(at.base, 'out'), URL]
			]);
			assert.equal(fs.readFileSync(path.join(at.base, 'out'), 'utf8'), 'body\n');
		});
	const OUT = '-o "$PWD/out"';
	asked('a small download has a limit', `curl_resilient ${OUT} ${URL}`, { words: QUICK });
	asked('a large download goes on where it stopped', `curl_resumable ${OUT} ${URL}`, {
		words: LARGE
	});
	asked(
		'a large download may take the place of its shell',
		`curl_resumable --replace-owner ${OUT} ${URL}`,
		{
			words: LARGE,
			replaced: true
		}
	);
	asked('a checkout downloads with curl', download(''), { words: LARGE });
	asked('a checkout downloads a small file whole', download('"" resilient'), { words: QUICK });
	asked('a checkout may give its place too', download('"" resumable --replace-owner'), {
		words: LARGE,
		replaced: true
	});
	asked(
		'without the settings tool of macOS the download is the same',
		`rm "$(command -v scutil)"; ${download('')}`,
		{
			words: LARGE
		}
	);
	check('another kind of transfer is refused', () => {
		const at = plantNetwork();
		assert.equal(at.policy(download('"" other')).status, 64);
		assert.deepEqual(at.calls('curl'), []);
	});
	check('a network that cannot be read stops the download of a checkout', () => {
		const at = plantNetwork();
		at.stub('scutil', 'exit 1');
		const run = at.policy(download(''));
		assert.deepEqual([run.status, at.calls('curl')], [78, []]);
		assert.equal(
			run.stderr,
			'ERROR The system network configuration is unavailable. No download was started.\n'
		);
	});
	check('a transfer that fails keeps its status', () => {
		for (const more of ['"" resilient', '']) {
			const at = plantNetwork();
			assert.equal(at.policy(`${download(more)}; exit $?`).status, 22, more);
		}
	});
}

function digests() {
	check('the digest of a file is its first word, whatever its name', () => {
		const at = plantNetwork();
		fs.writeFileSync(path.join(at.base, 'a\\b'), 'x');
		const run = at.policy(`sha256_file_digest "$PWD/a\\\\b"`);
		assert.deepEqual([run.status, run.stdout], [0, `${sha256('x')}\n`]);
		at.stub('shasum', 'echo partial; exit 1');
		const failed = at.policy('sha256_file_digest x');
		assert.deepEqual([failed.status, failed.stdout], [1, '']);
	});
}

/** The signed downloader of the application. */
function nativeDownloads() {
	const ASKED = 'printf "%s\\n" "$@" > "$HOME/asked"; cat > "$HOME/payload"; exit "${ENDS:-0}"';
	const URL = 'https://a.invalid/x';
	const native = (
		name,
		{ url = URL, output = 'out', more = '', ends = 0, replaced = false },
		size
	) =>
		check(name, () => {
			const at = plantNetwork();
			const env = { ...at.launcher(ASKED), ENDS: `${ends}`, URL: url, OUTPUT: output };
			const run = at.policy(
				`managed_bootstrap_download "$URL" "$OUTPUT" digest ${more}; status=$?; echo after; exit "$status"`,
				env
			);
			assert.deepEqual([run.status, run.stdout, run.stderr], [ends, replaced ? '' : 'after\n', '']);
			assert.equal(
				fs.readFileSync(path.join(at.home, 'asked'), 'utf8'),
				'--managed-bootstrap-download\n600000\n'
			);
			assert.deepEqual(JSON.parse(fs.readFileSync(path.join(at.home, 'payload'), 'utf8')), {
				version: 1,
				url,
				sha256: 'digest',
				output,
				timeout_ms: 600000,
				...(size ? { size } : {})
			});
			assert.deepEqual(at.calls('curl'), []);
		});
	native('the application downloads through its launcher', {});
	native('the size is told when it is known', { more: '1050' }, 1050);
	native('a place with any sign is told as it is', { output: '/a "b"\\c\td\u001f é 🙂\n' });
	native('the launcher may take the place of the shell', {
		more: '"" resumable --replace-owner',
		replaced: true
	});
	native('a launcher that fails keeps its status', { ends: 7 });
	const stopped = (name, arrange, status, said, more = '') =>
		check(name, () => {
			const at = plantNetwork();
			const env = { ...at.launcher(ASKED), ...(arrange(at) || {}) };
			const run = at.policy(`managed_bootstrap_download ${URL} out digest ${more}`, env);
			assert.deepEqual([run.status, run.stderr], [status, said]);
			assert.ok(!fs.existsSync(path.join(at.home, 'asked')));
			assert.deepEqual(at.calls('curl'), []);
		});
	for (const size of ['0', '1a', 'x'])
		stopped(`the size « ${size} » is refused`, () => {}, 64, '', size);
	const UNAVAILABLE =
		'ERROR The native download input owner is unavailable. No download was started.\n';
	const launchers = {
		'that is not the application': (at) => at.launcher(ASKED, 'Contents/MacOS/Other'),
		'that is gone': (at) => fs.rmSync(path.join(at.base, `Contents/MacOS/${DISPLAY}`)),
		'that is a folder': (at) => {
			const file = path.join(at.base, `Contents/MacOS/${DISPLAY}`);
			fs.rmSync(file);
			fs.mkdirSync(file);
			const { dev, ino } = fs.statSync(file);
			return { ERGOPTI_LAUNCHER_DEVICE: `${dev}`, ERGOPTI_LAUNCHER_INODE: `${ino}` };
		},
		'that may not run': (at) =>
			fs.chmodSync(path.join(at.base, `Contents/MacOS/${DISPLAY}`), 0o644),
		'that is a link': (at) => {
			const file = path.join(at.base, `Contents/MacOS/${DISPLAY}`);
			fs.renameSync(file, `${file}-real`);
			fs.symlinkSync(`${file}-real`, file);
			const { dev, ino } = fs.lstatSync(file);
			return { ERGOPTI_LAUNCHER_DEVICE: `${dev}`, ERGOPTI_LAUNCHER_INODE: `${ino}` };
		},
		'that was replaced': () => ({ ERGOPTI_LAUNCHER_INODE: '1' }),
		'on another disk': () => ({ ERGOPTI_LAUNCHER_DEVICE: '1' }),
		'nobody can identify': (at) => {
			at.stub('stat', 'exit 1');
			return { ERGOPTI_LAUNCHER_DEVICE: '', ERGOPTI_LAUNCHER_INODE: '' };
		}
	};
	for (const [name, arrange] of Object.entries(launchers))
		stopped(`a launcher ${name} is not started`, arrange, 78, UNAVAILABLE);
}

/** The Python that is already there downloads by itself. */
function pythonDownloads() {
	const URL = 'https://a.invalid/x';
	const plantPython = () => {
		const at = plantNetwork();
		at.stub('managed', 'exit 6');
		plant(path.join(at.engine, 'managed_bootstrap_http.py'));
		at.python = { ...at.launcher(), ERGOPTI_BOOTSTRAP_PYTHON: path.join(at.tools, 'managed') };
		return at;
	};
	const words = (at, ...more) => [
		path.join(at.engine, 'managed_bootstrap_http.py'),
		...['--timeout', '600', '--idle-timeout', '60', 'download', '--url', URL],
		...['--output', 'out', '--sha256', 'digest', ...more]
	];
	for (const [name, more, expected, after] of [
		['a file of unknown size', '', [], 'after\n'],
		['a file of a known size', '1050', ['--size', '1050'], 'after\n'],
		['a file, in the place of the shell', '"" resumable --replace-owner', [], '']
	])
		check(`the managed Python downloads ${name}`, () => {
			const at = plantPython();
			const run = at.policy(
				`managed_bootstrap_download ${URL} out digest ${more}; status=$?; echo after; exit "$status"`,
				at.python
			);
			assert.deepEqual([run.status, run.stdout], [6, after]);
			assert.deepEqual(at.calls('managed'), [words(at, ...expected)]);
		});
	check('a managed Python without its helper downloads nothing', () => {
		const at = plantPython();
		fs.rmSync(path.join(at.engine, 'managed_bootstrap_http.py'));
		const run = at.policy(`managed_bootstrap_download ${URL} out digest`, at.python);
		assert.deepEqual([run.status, at.calls('managed')], [78, []]);
		assert.equal(
			run.stderr,
			'ERROR The native download input helper is missing. No download was started.\n'
		);
	});
	for (const [name, env] of [
		['a relay of the shell', { https_proxy: RELAY }],
		['a relay of the settings', { ERGOPTI_PROXY_OVERRIDE: RELAY }],
		['a direct connection of the settings', { ERGOPTI_PROXY_OVERRIDE: 'direct' }]
	])
		check(`${name} is followed by curl, not by the launcher`, () => {
			const at = plantPython();
			at.serve(URL, 'x');
			assert.equal(
				at.policy(`managed_bootstrap_download ${URL} out digest`, { ...at.python, ...env }).status,
				0
			);
			assert.deepEqual([at.calls('managed').length, at.calls('curl').length], [0, 1]);
		});
}

try {
	attempts();
	outcomes();
	transfers();
	digests();
	nativeDownloads();
	pythonDownloads();
} finally {
	finish();
}
