// tools/test/lib/macos_mlx_host.cjs

/**
 * ==============================================================================
 * MODULE: The MLX Installer On A Private Mac
 * DESCRIPTION:
 * The project, the uv, the downloader and the launcher the checks of
 * ensure-mlx-deps.sh share.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { quote } = require('./macos_script_host.cjs');
const { installerOn, launcherOn, packWheel } = require('./macos_uv_host.cjs');

const FRESH = [
	'VENV_SYNC_RAN',
	'VENV_CREATING',
	'VENV_CREATED',
	'DEPS_SYNCING',
	'DEPS_SYNCED',
	'IMPORT_CHECKING'
];
const PACKAGES = ['mlx_lm', 'huggingface_hub', 'jinja2', 'safetensors', 'truststore'];
const MANAGED = 'cpython-3.11-macos-aarch64-none';
const VERSION = '9.9.9';
const RELAY = 'http://relay.example:3128';
const APPLICATION = { ERGOPTI_CONFIG_DIR: '/Applications/some' };
const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');

/** The installer with its project and, unless told otherwise, a uv. */
function prepare(host, { uv = true } = {}) {
	const mac = installerOn(host, 'ensure-mlx-deps.sh', ['uv-release.sh']);
	const folder = path.dirname(mac.file);
	host.write(path.join(mac.driver, 'pyproject.toml'), '[project]\n');
	host.write(path.join(mac.driver, 'uv.lock'), 'version = 1\n');
	const served = host.folder('served');
	host.double(
		'curl',
		`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
file=${quote(served)}/$(basename "$2")
[ -e "$file" ] || { echo 'curl: (22) 404' >&2; exit 22; }
cp "$file" "$out"`
	);
	const own = path.join(host.home, '.local/bin/uv');
	if (uv) mac.uv(own);
	const venv = path.join(mac.driver, '.venv');
	const python = (target) => path.join(target, 'bin/python');
	return {
		...mac,
		folder,
		served,
		own,
		venv,
		python: mac.python,
		markers: (run) => run.stdout.split('\n').slice(0, -1),
		beside: (target) =>
			fs
				.readdirSync(path.dirname(target))
				.filter((name) => name.startsWith(`${path.basename(target)}.`)),
		worked: () => host.calls('uv').filter(([command]) => !command.startsWith('--')),
		left: () => fs.readdirSync(host.temporary),
		/** Pins a wheel and serves it; `inside` is the program it holds. */
		pin(inside = `uv-${VERSION}.data/scripts/uv`, built = 'arm64') {
			const program = mac.uv(mac.at('uv-program'), built);
			// The archive may not say that its program can be started.
			fs.chmodSync(program, 0o644);
			fs.writeFileSync(path.join(served, 'uv.whl'), packWheel(host, program, inside));
			host.write(
				path.join(folder, 'uv-release.sh'),
				`UV_RELEASE_VERSION=${VERSION}
UV_WHEEL_ARM64_URL=https://files.example/uv.whl
UV_WHEEL_ARM64_SHA256=${digest(fs.readFileSync(path.join(served, 'uv.whl')))}
`
			);
		},
		/** An environment of a former run that has to be built again. */
		outdated() {
			this.installed({ fingerprint: 'older' });
		},
		/** An environment of a former run, valid unless told otherwise. */
		installed({ target = venv, fingerprint = mac.fingerprint(mac.driver) } = {}) {
			mac.python(python(target));
			host.write(path.join(target, 'pyvenv.cfg'), 'home = /fixture\n');
			host.write(path.join(target, '.last_sync_hash'), fingerprint);
			host.write(path.join(target, 'mine.txt'), 'former');
			for (const name of PACKAGES)
				host.folder(path.relative(host.root, target), 'lib/python3.12/site-packages', name);
		}
	};
}

/**
 * What a download does that is still writing when its owner is told to stop: it
 * notes whether its folder is there to the end.
 */
const endsLate = (host, folder, signal) =>
	`folder=${folder}; kill -${signal} $PPID; /bin/sleep 0.4; [ -d "$folder" ] && echo 'late|whole' >> ${quote(host.log)} || echo 'late|gone' >> ${quote(host.log)}`;

/**
 * The launcher of the application, which downloads natively: it reads its order
 * on stdin and serves the file of that name.
 */
function nativeLauncher(host, mac) {
	host.write(path.join(mac.folder, 'managed_bootstrap_http.py'), '');
	const { native } = launcherOn(
		host,
		`[ ! -e ${quote(mac.at('launcher-refuses'))} ] || exit 1
if [ -e ${quote(mac.at('launcher-signals'))} ]; then ${endsLate(host, '$(dirname "$(/usr/bin/sed \'s/.*"output":"\\([^"]*\\)".*/\\1/\')")', `$(cat ${quote(mac.at('launcher-signals'))})`)}; exit 1; fi
[ ! -e ${quote(mac.at('launcher-interrupts'))} ] || kill -INT $PPID
exec ${quote(host.python)} -c '
import json, shutil, sys
order = json.load(sys.stdin)
open(sys.argv[2], "w").write(json.dumps(order))
shutil.copyfile(sys.argv[1] + "/" + order["url"].split("/")[-1], order["output"])
' ${quote(mac.served)} ${quote(mac.at('order.json'))}`
	);
	return { ...APPLICATION, ...native };
}

module.exports = {
	APPLICATION,
	digest,
	endsLate,
	FRESH,
	MANAGED,
	nativeLauncher,
	PACKAGES,
	prepare,
	RELAY,
	VERSION
};
