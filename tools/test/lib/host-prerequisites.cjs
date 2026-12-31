// tools/test/lib/host-prerequisites.cjs

/**
 * ==============================================================================
 * MODULE: Host Prerequisite Probes
 * DESCRIPTION:
 * Answers, for the prerequisites a JS check declares in its suite.json entry or
 * a gate in verify-change's table ("requires"), whether this host has them.
 * verify-change asks about a JS check that failed, and about a gate before it
 * runs: what lacks a prerequisite is reported as not run here, with the reason,
 * and never as a regression of the change.
 *
 * FEATURES & RATIONALE:
 * 1. Each prerequisite has one explicit probe of the capability itself, never
 *    a reading of the failed check's error text.
 * 2. Only a local host may lack one. On GitHub Actions every probe reports
 *    present, so a red there always stays a red: the hosted runners must
 *    provide every prerequisite.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { chromiumExecutable } = require('./chromium-executable.cjs');
const { canCreateSymlinks } = require('./host-capabilities.cjs');

// A probe answers in well under this; a hung interpreter shim counts as absent.
const PROBE_TIMEOUT_MS = 60000;

/**
 * Whether a command runs and exits 0.
 * @param {string} command Executable.
 * @param {string[]} args Arguments.
 * @returns {boolean} Whether it ran successfully.
 */
function runs(command, args) {
	const result = spawnSync(command, args, {
		encoding: 'utf8',
		timeout: PROBE_TIMEOUT_MS,
		windowsHide: true,
		cwd: os.tmpdir()
	});
	return !result.error && result.status === 0;
}

// OWNED_PROGRAMS of stage-linux-network-runtime.py.
const PACKAGED_PROGRAMS = ['luajit', 'curl', 'sqlite3', 'openssl', 'zstd'];
// What the keyboard layout DLL is built with.
const LLVM_PROGRAMS = { clang: ['--version'], 'lld-link': ['--version'], 'llvm-rc': ['/?'] };
const ELF_MAGIC = Buffer.from([0x7f, 0x45, 0x4c, 0x46]);

/**
 * Whether the first program of that name on PATH is a compiled one.
 * @param {string} name Program name.
 * @returns {boolean}
 */
function isNativeProgram(name) {
	const file = process.env.PATH?.split(path.delimiter)
		.map((folder) => path.join(folder, name))
		.find((candidate) => fs.existsSync(candidate));
	return Boolean(file) && fs.readFileSync(file).subarray(0, 4).equals(ELF_MAGIC);
}

// Commands a check starts itself, with the arguments that prove one runs.
const COMMANDS = {
	// Windows ships a python3 alias that opens the Store instead of running.
	python3: ['--version'],
	pwsh: ['-NoProfile', '-Command', 'exit 0'],
	javac: ['-version'],
	lua: ['-v'],
	'lua5.4': ['-v'],
	luajit: ['-v'],
	makensis: ['-VERSION'],
	xmllint: ['--version'],
	'7z': ['i'],
	bzip2: ['--help'],
	cc: ['--version'],
	go: ['version'],
	cargo: ['--version'],
	sqlite3: ['--version'],
	'dpkg-deb': ['--version'],
	zsh: ['--version']
};

/**
 * The probe of one command.
 * @param {string} command Command name.
 * @param {string[]} args Arguments that make it succeed.
 * @returns {() => string|null}
 */
const commandProbe = (command, args) => () =>
	runs(command, args) ? null : `no working ${command} on PATH`;

/** The probes, each returning null when present or why it is missing. */
const PROBES = {
	...Object.fromEntries(
		Object.entries(COMMANDS).map(([command, args]) => [command, commandProbe(command, args)])
	),
	// A check that takes whichever interpreter the host has.
	python: () =>
		['python3', 'python'].some((command) => runs(command, ['--version']))
			? null
			: 'no working python3 or python on PATH',
	llvm: () => {
		const absent = Object.keys(LLVM_PROGRAMS).filter(
			(command) => !runs(command, LLVM_PROGRAMS[command])
		);
		return absent.length === 0 ? null : `no working ${absent.join(', ')} on PATH`;
	},
	symlink: () =>
		canCreateSymlinks()
			? null
			: 'this account cannot create symlinks (EPERM); enable Developer Mode to run it here',
	'git-long-paths': () => {
		if (process.platform !== 'win32') return null;
		const result = spawnSync('git', ['config', '--get', 'core.longpaths'], {
			encoding: 'utf8',
			cwd: os.tmpdir(),
			windowsHide: true
		});
		return result.status === 0 && result.stdout.trim() === 'true'
			? null
			: 'git core.longpaths is not true, so git refuses paths over 260 characters';
	},
	zstd: () => (runs('zstd', ['--version']) ? null : 'no zstd on PATH (install-cloud-host.sh)'),
	// What stage-linux-network-runtime.py copies into the package: real programs,
	// where a cloud image may put a shell script named curl first on PATH.
	'linux-packaging-host': () => {
		const foreign = PACKAGED_PROGRAMS.filter((name) => !isNativeProgram(name));
		if (foreign.length > 0) return `PATH gives no native program for ${foreign.join(', ')}`;
		return runs('pkg-config', ['--exists', 'libcrypto', 'gobject-introspection-1.0'])
			? null
			: 'pkg-config finds no libcrypto and gobject-introspection-1.0';
	},
	meson: () =>
		runs('python3', ['-c', 'import mesonbuild'])
			? null
			: 'python3 has no mesonbuild module, which builds the native Lua 5.4 provider',
	// CI builds this curl from pinned sources; no host has it by default.
	'managed-curl': () => {
		const curl = process.env.ERGOPTI_MANAGED_NATIVE_MODERN_CURL;
		return curl && fs.existsSync(curl)
			? null
			: 'ERGOPTI_MANAGED_NATIVE_MODERN_CURL names no curl built by setup_validation_curl.py';
	},
	chromium: () => {
		const found = chromiumExecutable(require('playwright').chromium);
		return found ? null : 'no Chromium (npx playwright install chromium, or CHROMIUM_EXECUTABLE)';
	},
	'nix-single-user': () => {
		if (!fs.existsSync('/usr/bin/nix')) return 'no /usr/bin/nix';
		try {
			for (const folder of ['/nix/store', '/nix/var/nix'])
				if (fs.statSync(folder).uid !== process.getuid())
					return `${folder} belongs to another user, and the gate never adopts a shared store`;
		} catch (error) {
			return `no single-user Nix store: ${error.message}`;
		}
		return null;
	}
};

/**
 * What the native gates of verify-change cannot make themselves. A host without
 * it defers the gate and says why; they used to be red on every cloud host,
 * whatever the change.
 */
const GATE_REQUIRES = {
	'linux-nix-native': ['nix-single-user'],
	'linux-updater-temp-native': ['zstd', 'meson'],
	'linux-updater-archive-native': ['zstd', 'linux-packaging-host', 'managed-curl'],
	'linux-managed-http-native': ['managed-curl'],
	'linux-runtime-native': ['zstd'],
	'linux-portable-network-native': ['zstd', 'linux-packaging-host'],
	site: ['chromium'],
	'rename-drill': ['luajit', 'lua5.4', 'makensis', 'xmllint', 'sqlite3']
};

const cache = new Map();

/**
 * Names the declared prerequisites this host lacks.
 * @param {string[]} names Declared prerequisite names.
 * @param {{hostedCi?: boolean, probes?: object}} [options] Test seams.
 * @returns {{name: string, why: string}[]} Missing prerequisites.
 */
function missingPrerequisites(names, options = {}) {
	const hostedCi = options.hostedCi ?? process.env.GITHUB_ACTIONS === 'true';
	const probes = options.probes || PROBES;
	if (hostedCi) return [];
	const missing = [];
	for (const name of names) {
		if (!Object.hasOwn(probes, name)) throw new Error(`unknown host prerequisite ${name}`);
		// The probes of a test are never remembered.
		const known = options.probes ? new Map() : cache;
		if (!known.has(name)) known.set(name, probes[name]());
		const why = known.get(name);
		if (why) missing.push({ name, why });
	}
	return missing;
}

module.exports = { PROBES, GATE_REQUIRES, missingPrerequisites };
