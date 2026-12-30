// tools/test/shipped_shell/lib/ai_world.cjs

/**
 * ==============================================================================
 * MODULE: AI Installers World
 * DESCRIPTION:
 * Plants the shell installers of the macOS AI servers in a small bundle of their
 * own, with an uv, a Python and a network that a case plays. The digests they pin
 * are replaced by those of the played archives, so the real check decides.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { REPO_ROOT } = require('../../../lib/repo-paths.cjs');
const { HANG_BOUND_MS } = require('../../lib/hang-bound.cjs');
const { movedText, openStandIns, quote } = require('./moved_script.cjs');
const { filesBelow } = require('./planted_files.cjs');

process.umask(0o022);

const PACKAGE = path.join(REPO_ROOT, 'packages', 'services', 'ai');
const COMMON = path.join(REPO_ROOT, 'apps', 'ergoptia', 'src', 'common');
const HAND = path.join(PACKAGE, 'src', 'macos', 'engine');
const MADE = path.join(PACKAGE, '_generated', 'macos', 'engine');
const SCRIPTS = {
	'network-retry.sh': MADE,
	'managed-python-release.sh': MADE,
	'uv-release.sh': HAND,
	'native_python_bootstrap.sh': HAND,
	'ensure-managed-pyobjc.sh': HAND,
	'ensure-ollama-deps.sh': HAND,
	'ensure-ollama-native-deps.sh': HAND,
	'ensure-mlx-deps.sh': HAND,
	'ensure-mtplx-deps.sh': HAND
};
const SUPPORT = 'Library/Application Support/Ergoptia';
const PLAIN = '<dictionary> {\n}\n';

const sha256 = (value) => createHash('sha256').update(value).digest('hex');

/** A played program that notes its arguments and runs the hooks of the case. */
const played = (standIns, name, body) => {
	standIns.stub(name, body);
	return fs.readFileSync(path.join(standIns.tools, name), 'utf8');
};

// GNU stat with the one format of the BSD one these scripts ask for.
const STAT = 'exec stat -c %d:%i "$3"';
const CURL = [
	'for word in "$@"; do [ "$previous" != -o ] || destination="$word"; previous="$word"; done',
	'archive="$STORE/$(printf %s "${@: -1}" | sha256sum | cut -c 1-20)"',
	'[ -f "$archive" ] || exit 22',
	'cat "$archive" > "$destination"'
].join('\n');

/** Plays the programs of the system: a Mac with an Apple processor and a plain network. */
function playSystem(at) {
	at.stub('uname', 'echo arm64');
	at.stub(
		'file',
		'case "$2" in *intel*) echo "Mach-O 64-bit executable x86_64" ;; *) echo "Mach-O 64-bit executable arm64" ;; esac'
	);
	at.stub('stat', STAT);
	at.stub('xattr', 'exit 0');
	at.stub('shasum', 'exec sha256sum "$3"');
	at.stub('sleep', 'exit 0');
	at.stub('sync', 'exit 0');
	at.stub('scutil', `printf '%b' "$SCUTIL"`);
	at.stub('curl', CURL);
	// The wheel of a played uv is the program itself.
	at.stub(
		'unzip',
		[
			'if [ "$1" = -p ]; then exec cat "$2"; fi',
			'mkdir -p "$(dirname "$6/$4")" && cat "$3" > "$6/$4"'
		].join('\n')
	);
}

/** Adds the archives the releases pin, and what changes a planted script. */
function addArchives(at, standIns, store) {
	const { engine } = at;
	/** Serves an archive at an address. */
	at.serve = (url, body) => fs.writeFileSync(path.join(store, sha256(url).slice(0, 20)), body);
	/** The text of a script played by the case, for an archive or a folder. */
	at.played = (name, body) => played(standIns, name, body);
	/** Reads one assignment of a planted script. */
	at.pin = (script, name) =>
		new RegExp(`^\\s*${name}="([^"]*)"`, 'm').exec(
			fs.readFileSync(path.join(engine, script), 'utf8')
		)[1];
	/** Replaces every occurrence of a text of a planted script. */
	at.change = (script, from, to) => {
		const file = path.join(engine, script);
		const text = fs.readFileSync(file, 'utf8');
		if (!text.includes(from)) throw new Error(`${script} does not hold ${from}`);
		fs.writeFileSync(
			file,
			text.replaceAll(from, () => to)
		);
	};
	/** Makes the archives the releases pin: a played uv, and an interpreter it installs. */
	at.releases = (uv) => {
		const wheel = at.played('uv', uv);
		fs.rmSync(path.join(at.tools, 'uv'));
		for (const processor of ['ARM64', 'X86_64']) {
			const url = at.pin('uv-release.sh', `UV_WHEEL_${processor}_URL`);
			at.serve(url, wheel);
			at.change(
				'uv-release.sh',
				at.pin('uv-release.sh', `UV_WHEEL_${processor}_SHA256`),
				sha256(wheel)
			);
		}
		const release = fs.readFileSync(path.join(engine, 'managed-python-release.sh'), 'utf8');
		for (const [, url] of release.matchAll(/MANAGED_PYTHON_URL="([^"]*)"/g))
			at.serve(url.replace('${ERGOPTI_HOST_GITHUB}', 'github.com'), 'python archive\n');
		for (const [, digest] of release.matchAll(/MANAGED_PYTHON_SHA256="([^"]*)"/g))
			at.change('managed-python-release.sh', digest, sha256('python archive\n'));
		return wheel;
	};
}

/**
 * Plants a bundle with its scripts and its played programs.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 */
function plantAi({ folder, plant }) {
	// The scripts name their system programs without quotes: no space above them.
	const base = folder();
	const standIns = openStandIns(base);
	const macos = path.join(base, 'bundle', 'macos');
	const engine = path.join(macos, 'ai', 'engine');
	const store = path.join(base, 'store');
	const at = {
		...standIns,
		base,
		macos,
		engine,
		home: path.join(base, 'home'),
		temporary: path.join(base, 'temporary')
	};
	for (const made of [store, at.home, at.temporary]) fs.mkdirSync(made);
	at.support = path.join(at.home, SUPPORT);
	for (const [name, from] of Object.entries(SCRIPTS))
		plant(
			path.join(engine, name),
			movedText(path.join(from, name), standIns.tools)
				.replaceAll('/usr/bin:/bin:/usr/sbin:/sbin', standIns.tools)
				.replaceAll('/opt/homebrew/bin:/usr/local/bin', `${base}/brew:${base}/local`)
		);
	const data = 'core/network/data/route_origins.json';
	plant(
		path.join(base, 'bundle', 'common', data),
		fs.readFileSync(path.join(COMMON, data), 'utf8')
	);
	const hosts = 'core/text/data/identifiers.sh';
	plant(
		path.join(base, 'bundle', 'common', hosts),
		fs.readFileSync(path.join(COMMON, hosts), 'utf8')
	);
	plant(path.join(engine, 'managed-python-downloads.json'), '{}\n');
	playSystem(at);
	at.env = {
		HOME: at.home,
		TMPDIR: at.temporary,
		PATH: `${at.tools}:/usr/bin:/bin`,
		LC_ALL: 'C',
		STORE: store,
		SCUTIL: PLAIN.replaceAll('\n', '\\n')
	};
	addArchives(at, standIns, store);
	at.run = (script, args = [], env = {}) => {
		const given = { ...at.env, ...env };
		for (const [key, value] of Object.entries(given)) if (value === undefined) delete given[key];
		const result = spawnSync('/bin/bash', [path.join(engine, script), ...args], {
			cwd: base,
			encoding: 'utf8',
			env: given,
			timeout: HANG_BOUND_MS
		});
		if (result.error) throw result.error;
		return result;
	};
	/** Runs lines of shell after the scripts they need. */
	at.source = (scripts, lines, env = {}) => {
		const file = path.join(engine, 'case.sh');
		const text = [
			'set -u',
			`SCRIPT_DIR=${quote(engine)}`,
			'log_info() { printf "INFO %s\\n" "$1" >&2; }',
			'log_error() { printf "ERROR %s\\n" "$1" >&2; }',
			...scripts.map((name) => `. "$SCRIPT_DIR/${name}"`),
			lines
		];
		fs.writeFileSync(file, `${text.join('\n')}\n`);
		return at.run('case.sh', [], env);
	};
	at.files = (root = at.home) => filesBelow(root);
	/** The addresses curl was asked for. */
	at.addresses = () => at.calls('curl').map((call) => call.at(-1));
	return at;
}

module.exports = { HAND, MADE, PLAIN, SUPPORT, plantAi, quote, sha256 };
