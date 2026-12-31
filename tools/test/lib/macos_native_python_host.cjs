// tools/test/lib/macos_native_python_host.cjs

/**
 * ==============================================================================
 * MODULE: The Native Python Installers On A Private Mac
 * DESCRIPTION:
 * ensure-ollama-native-deps.sh and ensure-managed-pyobjc.sh with the real network
 * policy and the real bootstrap they source. Only what answers them is made here:
 * the files served, a uv inside its wheel and the native commands.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const { folderName } = require('./app-dirs.cjs');
const { quote } = require('./macos_script_host.cjs');
const { installerOn, packWheel } = require('./macos_uv_host.cjs');

const OLLAMA = 'ensure-ollama-native-deps.sh';
const PYOBJC = 'ensure-managed-pyobjc.sh';
const VERSION = '9.9.9';
const RELAY = 'http://relay.example:3128';
const digest = (bytes) => crypto.createHash('sha256').update(bytes).digest('hex');
const APPLICATION = folderName('macos');

/** The uv of the fixture's wheel: it installs a Python where it is told. */
const uvProgram = (host, mark) => `#!/bin/sh
# ${mark}
root=${quote(host.root)}
{ line=uv; for word in "$@"; do line="$line|$word"; done; printf '%s\\n' "$line" >> ${quote(host.log)}; }
[ ! -e "$root/uv-$1-$2-fails" ] || { echo "$2 refused" >&2; exit 23; }
installed="$UV_PYTHON_INSTALL_DIR/cpython-3.11/bin/python3.11"
case "$1 $2" in
	'python install')
		env | grep '^UV_' | sort > "$root/uv-install.env"
		cat "$UV_PYTHON_CACHE_DIR"/* | head -c 14 > "$root/archive-seen"
		mkdir -p "$(dirname "$installed")"
		cp "$root/native-python" "$installed"
		;;
	'python find')
		if [ -e "$root/found-elsewhere" ]; then cat "$root/found-elsewhere"; else echo "$installed"; fi
		;;
	'pip install') ;;
	*) exit 97 ;;
esac
`;

/** Writes the two files of pins beside an installer. */
function pinsOf(host, folder, archive) {
	const pins = (bytes) =>
		host.write(
			path.join(folder, 'uv-release.sh'),
			`UV_RELEASE_VERSION=${VERSION}
UV_WHEEL_ARM64_URL=https://files.example/uv-arm64.whl
UV_WHEEL_ARM64_SHA256=${digest(bytes)}
UV_WHEEL_X86_64_URL=https://files.example/uv-x86_64.whl
UV_WHEEL_X86_64_SHA256=${digest(Buffer.concat([bytes, Buffer.from('intel')]))}
`
		);
	const release = (uv = VERSION) =>
		host.write(
			path.join(folder, 'managed-python-release.sh'),
			`MANAGED_PYTHON_UV_RELEASE=${uv}
MANAGED_PYTHON_REQUEST=cpython-3.11.0-macos-aarch64-none
MANAGED_PYTHON_URL=https://files.example/python.tar.gz
MANAGED_PYTHON_SHA256=${digest(archive)}
MANAGED_PYTHON_CACHE_BASENAME=cached-python.tar.gz
MANAGED_PYTHON_DOWNLOADS_BASENAME=managed-python-downloads.json
`
		);
	return { pins, release };
}

/** The curl that serves the files, and the Python the fixture's uv installs. */
function fixtureCommands(host, mac, served) {
	// curl -LsSf <limits…> -o <file> <address>
	host.double(
		'curl',
		`while [ "$#" -gt 2 ]; do [ "$1" != -o ] || out=$2; shift; done
[ ! -e ${quote(mac.at('waits'))} ] || { printf partial > "$out"; : > ${quote(mac.at('is-waiting'))}; exec /bin/sleep 60; }
file=${quote(served)}/$(basename "$2")
[ -e "$file" ] || { echo 'curl: (22) 404' >&2; exit 22; }
cp "$file" "$out"`
	);
	for (const name of ['curl', 'shasum'])
		host.write(`foreign/${name}`, '#!/bin/sh\nexit 99\n', 0o755);
	host.write(
		'native-python',
		`#!/bin/sh\nprintf 'python|%s\\n' "$1" >> ${quote(host.log)}\nexec ${quote(host.python)} "$@"\n`,
		0o755
	);
}

/** An installer with its pins, its files served, and nothing installed yet. */
function prepare(host, script) {
	const mac = installerOn(host, script, ['native_python_bootstrap.sh']);
	const folder = path.dirname(mac.file);
	const served = host.folder('served');
	const pack = (mark) => {
		host.write('uv-program', uvProgram(host, mark));
		return packWheel(host, mac.at('uv-program'), `uv-${VERSION}.data/scripts/uv`);
	};
	const wheel = pack('genuine');
	const archive = Buffer.from('python archive');
	const { pins, release } = pinsOf(host, folder, archive);
	pins(wheel);
	release();
	fs.writeFileSync(path.join(served, 'uv-arm64.whl'), wheel);
	fs.writeFileSync(
		path.join(served, 'uv-x86_64.whl'),
		Buffer.concat([wheel, Buffer.from('intel')])
	);
	fs.writeFileSync(path.join(served, 'python.tar.gz'), archive);
	fixtureCommands(host, mac, served);
	const prefix = path.join(
		host.home,
		'Library/Application Support',
		APPLICATION,
		'native-bootstrap'
	);
	return {
		...mac,
		folder,
		served,
		wheel,
		archive,
		pack,
		pins,
		release,
		prefix,
		uvPath: path.join(prefix, 'bin/uv'),
		interpreter: path.join(prefix, 'python/cpython-3.11/bin/python3.11'),
		/** Runs it through a relay of the environment: the way that ends in curl. */
		install: (extra) =>
			host.run(bashExecutable(), [mac.file], {
				HTTPS_PROXY: RELAY,
				// A command of the caller's PATH must never stand in for the system's.
				PATH: `${host.folder('foreign')}:/usr/bin:/bin`,
				ERGOPTI_BOOTSTRAP_TIMEOUT_MS: '1800999',
				...extra
			}),
		/** The names curl was asked for. */
		fetched: () => host.calls('curl').map((call) => path.basename(call.at(-1))),
		/** What the run left in the temporary folder. */
		left: () => fs.readdirSync(host.temporary)
	};
}

/** The Ollama installer, with a runtime program that notes its arguments. */
function prepareOllama(host) {
	const mac = prepare(host, OLLAMA);
	host.write(
		path.join(mac.folder, 'ollama/managed_ollama_runtime.py'),
		`import os, signal, sys
open(${JSON.stringify(mac.at('runtime.log'))}, 'w').write('\\n'.join(sys.argv[1:]))
if os.path.exists(${JSON.stringify(mac.at('runtime-fails'))}):
    code = int(open(${JSON.stringify(mac.at('runtime-fails'))}).read())
    if code < 0: os.kill(os.getpid(), -code)
    sys.exit(code)
`
	);
	return mac;
}

/** The PyObjC installer, with two wheels and the modules they give. */
function preparePyobjc(host) {
	const mac = prepare(host, PYOBJC);
	const asked = host.run(host.python, ['-c', 'import sys; print("cp%d%d" % sys.version_info[:2])']);
	const tag = asked.stdout.trim();
	const wheels = ['alpha', 'beta'].map((name) => {
		const bytes = Buffer.from(`wheel ${name}`);
		const file = `${name}-1.0-${tag}-${tag}-macosx_10_9_universal2.whl`;
		fs.writeFileSync(path.join(mac.served, file), bytes);
		const url = `https://files.pythonhosted.org/packages/${file}`;
		return { file_name: file, url, sha256: digest(bytes), size: bytes.length };
	});
	const manifest = path.join(mac.folder, 'managed-pyobjc.json');
	const declare = (changes = {}) =>
		host.write(
			manifest,
			JSON.stringify({
				schema_version: 1,
				python_tag: tag,
				import_check: ['json', 're'],
				wheels,
				...changes
			})
		);
	declare();
	return { ...mac, wheels, manifest, declare, link: path.join(mac.prefix, 'app-cloner/python3') };
}

/** What the bootstrap says it does, in order. */
const PYTHON_STAGES = [
	'uv_download',
	'uv_extract',
	'python_download',
	'python_install',
	'python_find'
];
/** The stages a run went through, in order. */
const stagesOf = (run) => [...run.stderr.matchAll(/^\[[\w-]+\] stage: (.*)$/gm)].map((m) => m[1]);

/** Runs lines of a caller that sourced the bootstrap and goes on after a refusal. */
const caller =
	(host, mac) =>
	(lines, root = mac.prefix) =>
		host.run(
			bashExecutable(),
			[
				'-c',
				`set -eu
SCRIPT_DIR=$1
. "$1/network-retry.sh"
. "$1/native_python_bootstrap.sh"
bootstrap() { native_bootstrap_python "$root" && echo ready || echo "refused $?"; }
root=$2
${lines}`,
				'caller',
				mac.folder,
				root
			],
			{ HTTPS_PROXY: RELAY }
		);

module.exports = {
	APPLICATION,
	caller,
	digest,
	prepareOllama,
	preparePyobjc,
	PYTHON_STAGES,
	RELAY,
	stagesOf
};
