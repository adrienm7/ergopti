// tools/test/lib/macos_uv_host.cjs

/**
 * ==============================================================================
 * MODULE: A Private Mac For The Python Runtime Installers
 * DESCRIPTION:
 * The AI installers of macOS (ensure-mlx-deps.sh, ensure-mtplx-deps.sh and the
 * native Python bootstrap) build a Python environment with uv. This module lays
 * their folder out as the bundle does and gives them a uv, a processor and
 * network settings of the test's choosing.
 *
 * FEATURES & RATIONALE:
 * 1. A program of the fixture says in a comment which processor it is built
 *    for: « # built for x86_64 » reads as a Mach-O of that processor. Started,
 *    each notes its own path, so a test proves that none was.
 * 2. The uv double writes what it was given, its environment included, and
 *    builds an environment whose Python answers the import check.
 * ==============================================================================
 */

'use strict';

const crypto = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { bashExecutable } = require('../../lib/host/git-bash.cjs');
const repoPaths = require('../../lib/repo-paths.cjs');
const { folderName } = require('./app-dirs.cjs');
const { quote, signalled } = require('./macos_script_host.cjs');

const ENGINE = repoPaths.abs('ergoptia.macos', 'ai/engine');
const ORIGINS = 'core/network/data/route_origins.json';
const IDENTIFIERS = 'core/text/data/identifiers.sh';

/** A program of the fixture: it notes its start, then runs its body. */
const program = (host, body = '', built = '') =>
	`#!/bin/sh\n${built ? `# built for ${built}\n` : ''}printf '%s\\n' "$0" >> ${quote(path.join(host.root, 'started.log'))}\n${body}\n`;

/**
 * The Python of an environment: it answers the import check, refuses it on
 * demand, and notes any other program it is given.
 */
const environmentPython = (host) =>
	program(
		host,
		`[ "$1" = -c ] || { line=offline; for word in "$@"; do line="$line|$word"; done; printf '%s\\n' "$line" >> ${quote(host.log)}; [ ! -e ${quote(path.join(host.root, 'offline-fails'))} ]; exit; }
printf '%s\\n' "$2" >> ${quote(path.join(host.root, 'imports.log'))}
[ ! -e ${quote(path.join(host.root, 'import-refused'))} ] || {
	echo 'Traceback (most recent call last):' >&2
	echo "ModuleNotFoundError: No module named 'mlx'" >&2
	exit 1
}`
	);

/** What the uv double does, once it noted its call. */
const uvBody = (host) => `
env | grep -E '^(UV_|HTTPS_PROXY|NO_PROXY|VIRTUAL_ENV|PYTHONUNBUFFERED|HF_HUB)' | sort > ${quote(host.root)}/uv-"$1".env
pwd > ${quote(host.root)}/uv-"$1".folder
for refusal in ${quote(host.root)}/uv-"$1"-fails ${quote(host.root)}/uv-"$1-\${2:-}"-fails; do
	[ -f "$refusal" ] || continue
	left=$(cat "$refusal")
	if [ "$left" = 1 ]; then rm "$refusal"; else echo $((left - 1)) > "$refusal"; fi
	# A command may answer and still fail: its status decides, not its words.
	[ "$1 $2" != 'python find' ] || cat ${quote(host.root)}/uv-finds 2>/dev/null
	echo 'error: connection reset' >&2
	exit 2
done
case "$1" in
	--help) [ -e ${quote(host.root)}/uv-is-old ] || echo '      --system-certs' ;;
	--version) echo 'uv 0.0.0-fixture' ;;
	venv)
		mkdir -p "$2/bin" "$2/lib/python3.11/site-packages"
		echo 'home = /fixture' > "$2/pyvenv.cfg"
		cp ${quote(host.root)}/environment-python "$2/bin/python"
		;;
	sync)
		if [ -e ${quote(host.root)}/uv-waits ]; then
			: > ${quote(host.root)}/uv-is-waiting
			exec sleep 60
		fi
		[ ! -e ${quote(host.root)}/uv-resolves ] || echo '# resolved' >> "$3/uv.lock"
		for name in mlx_lm huggingface_hub jinja2 safetensors truststore; do
			mkdir -p "$UV_PROJECT_ENVIRONMENT/lib/python3.11/site-packages/$name"
		done
		;;
	python) [ "$2" != find ] || cat ${quote(host.root)}/uv-finds 2>/dev/null || : ;;
	*) echo "unexpected uv command: $*" >&2; exit 97 ;;
esac`;

const FOLDER = 'macos/ai/engine';

/** The doubles of the native commands, by the path the scripts name. */
function nativeCommands(host, at) {
	const natives = {
		'/usr/bin/uname': host.double('uname', '[ "$1" = -m ] || exit 90\necho arm64'),
		'/usr/bin/file': host.double(
			'file',
			`[ "$1" = -bL ] || exit 90
[ ! -e ${quote(at('file-refuses'))} ] || { cat ${quote(at('file-refuses'))}; exit 1; }
[ -e "$2" ] || { echo "cannot open '$2' (No such file or directory)"; exit 0; }
built=$(sed -n 's/^# built for //p' "$2" | head -n 1)
if [ -n "$built" ]; then echo "Mach-O 64-bit executable $built"; else echo 'POSIX shell script text'; fi`
		),
		'/usr/bin/xattr': host.double('xattr', `[ ! -e ${quote(at('xattr-refuses'))} ] || exit 1`)
	};
	const network = {
		'/usr/sbin/scutil': host.double(
			'scutil',
			`[ "$1" = --proxy ] && [ ! -e ${quote(at('scutil-refuses'))} ] || exit 1\ncat ${quote(at('proxy'))}`
		),
		'/usr/bin/stat': host.pythonDouble(
			'stat',
			`import fnmatch, os, sys
assert sys.argv[1:3] == ["-f", "%d:%i"]
refused = ${JSON.stringify(at('stat-refuses'))}
# A volume may give the number of a removed folder to what takes its name.
if os.path.exists(${JSON.stringify(at('stat-reuses'))}): print("1:2"); sys.exit(0)
seen = os.lstat(sys.argv[3])
print(f"{seen.st_dev}:{seen.st_ino}")
if os.path.exists(refused) and fnmatch.fnmatch(sys.argv[3], open(refused).read()): sys.exit(1)
`
		)
	};
	// Some installers put the system folders before the caller's: here, the doubles.
	natives['/usr/bin:/bin:/usr/sbin:/sbin:$PATH'] = { text: `${host.bin}:$PATH` };
	natives['/opt/homebrew/bin:/usr/local/bin:'] = { text: `${host.folder('brew')}:${host.bin}:` };
	return { natives, network };
}

/** Copies the scripts and the shared data they read, laid out as in the bundle. */
function portSources(host, at, scripts) {
	const { natives, network } = nativeCommands(host, at);
	host.write('proxy', '<dictionary> {\n}\n');
	const named = Object.fromEntries(
		Object.entries({ ...natives, ...network }).filter(([native]) =>
			scripts.some((name) => fs.readFileSync(path.join(ENGINE, name), 'utf8').includes(native))
		)
	);
	host.port(
		scripts.map((name) => path.join(ENGINE, name)),
		FOLDER,
		named
	);
	host.port([path.join(ENGINE, 'network-retry.sh')], FOLDER, network);
	for (const shared of [ORIGINS, IDENTIFIERS])
		host.write(
			path.join('common', shared),
			fs.readFileSync(repoPaths.abs('ergoptia.shared', shared))
		);
}

/** The commands both the installers and the policy call by their name. */
function commonCommands(host, at) {
	host.double('sleep');
	// Nothing an installer says waits for the disks.
	host.double('sync', 'exit 1');
	host.double(
		'shasum',
		`[ "$1 $2" = '-a 256' ] || exit 90
if [ -e ${quote(at('shasum-fails'))} ]; then case "$3" in $(cat ${quote(at('shasum-fails'))})*) exit 1 ;; esac; fi
sum=$(${quote(host.python)} -c 'import hashlib, sys; print(hashlib.sha256(open(sys.argv[1], "rb").read()).hexdigest())' "$3") && echo "$sum  $3"`
	);
}

/**
 * Lays an installer out on a host.
 * @param {import('./macos_script_host.cjs').MacosScriptHost} host
 * @param {string} script The installer's file name.
 * @param {string[]} [others] The sources it needs beside network-retry.sh.
 */
function installerOn(host, script, others = []) {
	const at = (name) => path.join(host.root, name);
	portSources(host, at, [script, ...others]);
	commonCommands(host, at);
	fs.writeFileSync(at('environment-python'), environmentPython(host), { mode: 0o755 });
	return { at, ...actionsOf(host, at, path.join(host.root, FOLDER, script)) };
}

/** What a test does with an installer, and what it reads of its run. */
function actionsOf(host, at, file) {
	const lines = (name) =>
		fs.existsSync(at(name)) ? fs.readFileSync(at(name), 'utf8').split('\n').slice(0, -1) : [];
	return {
		file,
		driver: path.join(host.root, 'macos'),
		support: path.join(host.home, 'Library/Application Support', folderName('macos')),
		/** Installs a uv; `built` names its processor. */
		uv: (target, built) =>
			host.write(
				target,
				program(
					host,
					`{ line=uv; for word in "$@"; do line="$line|$word"; done; printf '%s\\n' "$line" >> ${quote(host.log)}; }${uvBody(host)}`,
					built
				),
				0o755
			),
		/** Installs a Python; `answer` is the status of its version check. */
		python: (target, { built = '', answer = 0 } = {}) =>
			host.write(target, program(host, `exit ${answer}`, built), 0o755),
		/** Runs the installer. */
		install: (extra) => host.run(bashExecutable(), [file], extra),
		/** Signals it once uv waits; answers how it ended. */
		interrupt(signal) {
			host.write('uv-waits', '');
			return signalled(host, [bashExecutable(), file], { waited: at('uv-is-waiting'), signal });
		},
		/** Makes the first removal of a former environment fail, as a busy file does. */
		busyOnce: () =>
			host.double(
				'rm',
				`case "$*" in *.rollback.*) [ -e ${quote(at('was-busy'))} ] || { : > ${quote(at('was-busy'))}; exit 1; } ;; esac\nexec /bin/rm "$@"`
			),
		/** Makes the removal of matching folders interrupt the shell that asked for it. */
		interruptedBy: (pattern) =>
			host.double('rm', `case "$*" in ${pattern}) kill -INT $PPID ;; esac\nexec /bin/rm "$@"`),
		/** The programs of the fixture that were started. */
		started: () => lines('started.log'),
		/** What each import check was asked. */
		imports: () => lines('imports.log'),
		/** The folder the last call of one uv command ran in. */
		ranIn: (command) => lines(`uv-${command}.folder`)[0],
		/** The environment of the last call of one uv command. */
		handed: (command) =>
			Object.fromEntries(
				lines(`uv-${command}.env`).map((line) => line.split(/=(.*)/s).slice(0, 2))
			),
		/** The fingerprint of a project. */
		fingerprint: (project) =>
			['pyproject.toml', 'uv.lock']
				.map((name) =>
					crypto
						.createHash('sha256')
						.update(fs.readFileSync(path.join(project, name)))
						.digest('hex')
				)
				.join(':')
	};
}

/**
 * Installs the launcher of the application, which downloads natively.
 * @param {string} body What it does after it noted its call, in sh.
 * @returns {{launcher: string, native: object}} Its path, and what names it to a script.
 */
function launcherOn(host, body) {
	const name = folderName('macos');
	const launcher = host.write(
		`${name}.app/Contents/MacOS/${name}`,
		`#!/bin/sh\nprintf 'launcher|%s|%s\\n' "$1" "$2" >> ${quote(host.log)}\n${body}\n`,
		0o755
	);
	const { dev, ino } = fs.statSync(launcher);
	return {
		launcher,
		native: {
			ERGOPTI_LAUNCHER_EXECUTABLE: launcher,
			ERGOPTI_LAUNCHER_DEVICE: String(dev),
			ERGOPTI_LAUNCHER_INODE: String(ino)
		}
	};
}

/** Packs one program into a wheel and returns the bytes. */
function packWheel(host, program, inside) {
	const wheel = path.join(host.root, 'packed.whl');
	const code =
		'import sys, zipfile\nwith zipfile.ZipFile(sys.argv[1], "w") as wheel: wheel.write(sys.argv[2], sys.argv[3])';
	const made = host.run(host.python, ['-c', code, wheel, program, inside]);
	if (made.status !== 0) throw new Error(made.stderr);
	return fs.readFileSync(wheel);
}

module.exports = { ENGINE, installerOn, launcherOn, packWheel };
