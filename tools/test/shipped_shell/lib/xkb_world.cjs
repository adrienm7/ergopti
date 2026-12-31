// tools/test/shipped_shell/lib/xkb_world.cjs

/**
 * ==============================================================================
 * MODULE: XKB Installer World
 * DESCRIPTION:
 * Plants the two ways the XKB installer runs, from a packaged copy beside its
 * version folders or alone with a repository to download from, and runs it with
 * played programs: sudo runs its command and notes it, Python notes what the real
 * installers would be asked for, and no system folder is ever read or written.
 * ==============================================================================
 */

'use strict';

const fs = require('node:fs');
const path = require('node:path');
const { spawnSync } = require('node:child_process');
const { abs, rel } = require('../../../lib/repo-paths.cjs');
const { isolatedGitEnv } = require('../../lib/isolated-git-env.cjs');
const { HANG_BOUND_MS } = require('../../lib/hang-bound.cjs');
const { openStandIns, quote } = require('./moved_script.cjs');

process.umask(0o022);

const INSTALLER = abs('ergopti.linux.xkb_installation');
const PATHS_ENV = rel('tools.lib', '_generated', 'paths.env');
const URL = 'https://github.com/adrienm7/ergopti.git';
const PROGRAMS = [
	...['basename', 'bash', 'cat', 'cut', 'dirname', 'env', 'find', 'grep', 'head', 'mkdir'],
	...['mktemp', 'realpath', 'rm', 'sed', 'sleep', 'sort', 'tee', 'timeout', 'tr']
];
const PYTHON = [
	'case "$1$2" in',
	'	*print*) echo "${PYTHON_SAYS-3.11.2}"; exit 0 ;;',
	'	*version_info*) exit "${PYTHON_OLD:-0}" ;;',
	'esac',
	'echo "python ${2##*/}"'
].join('\n');

/** The files of one version of the layout. */
function plantVersion(
	plant,
	root,
	version,
	forms = ['', '_plus', '_ansi', '_plus_ansi', '_plus_plus']
) {
	const name = `Ergopti_${version}`;
	for (const form of forms) {
		plant(
			path.join(root, version, `${name}${form}.xkb`),
			`// first\nxkb_symbols "${name}${form}" {\n};\nxkb_symbols "other" {};\n`
		);
		plant(path.join(root, version, `${name}${form}.XCompose`));
	}
	plant(path.join(root, version, 'xkb_types.txt'));
}

/** The installer's folder: its two shell scripts are the real ones, their system paths moved. */
function plantInstallerFolder(plant, folder, base) {
	for (const name of ['install.sh', 'detect_installation_method.sh'])
		plant(
			path.join(folder, name),
			fs
				.readFileSync(path.join(INSTALLER, name), 'utf8')
				.replaceAll('/proc/mounts', quote(`${base}/mounts`))
				.replaceAll('/usr/share/xkeyboard-config-2', `${base}/versioned`)
				.replace(':-/etc/os-release}', `:-${base}/own-os-release}`)
				// Where a removal looks; the messages keep the names of the system.
				.replace(
					'extensions_root="${ERGOPTI_XKB_EXTENSIONS_ROOT:-/usr/share/xkeyboard-config.d}"',
					() => `extensions_root="\${ERGOPTI_XKB_EXTENSIONS_ROOT:-${base}/extensions}"`
				)
				.replace(
					'system_root="${ERGOPTI_XKB_SYSTEM_ROOT:-/usr/share/X11/xkb}"',
					() => `system_root="\${ERGOPTI_XKB_SYSTEM_ROOT:-${base}/system}"`
				)
		);
	for (const name of [
		'xkb_files_installer_legacy.py',
		'xkb_files_installer_clean.py',
		'xkb_diagnose.py'
	])
		plant(path.join(folder, name));
}

/** What Git is asked before anything is downloaded, in the isolated environment of the world. */
const PREPARING = ['init', 'remote', 'config'];

/** The repository the installer downloads from, with its paths manifest. */
function plantRepository(plant, base) {
	const repository = path.join(base, 'repository');
	const git = (...args) => {
		const run = spawnSync(
			'/usr/bin/git',
			[
				'-c',
				'user.name=x',
				'-c',
				'user.email=x@example.invalid',
				'-c',
				'commit.gpgsign=false',
				...args
			],
			{
				cwd: repository,
				encoding: 'utf8',
				env: isolatedGitEnv({ PATH: '/usr/bin:/bin', HOME: base, GIT_CONFIG_NOSYSTEM: '1' })
			}
		);
		if (run.status !== 0) throw new Error(run.stderr);
	};
	plant(
		path.join(repository, PATHS_ENV),
		'P_ERGOPTI_LINUX=versions/linux\nP_ERGOPTI_LINUX_XKB_INSTALLATION=code/installer\n'
	);
	plantVersion(plant, path.join(repository, 'versions/linux'), 'v2_2_1');
	plantVersion(plant, path.join(repository, 'versions/linux'), 'v2_10_0');
	plantInstallerFolder(plant, path.join(repository, 'code/installer'), base);
	plant(path.join(repository, 'unrelated', 'file'));
	git('init', '-q', '-b', 'main');
	git('config', 'uploadpack.allowFilter', 'true');
	git('add', '-A');
	git('commit', '-q', '-m', 'x');
	git('branch', 'dev');
	return repository;
}

/** Plays what the installer asks of the system, and the lists it shows. */
function playPrograms(at, PATH) {
	at.stub('id', 'echo "${TEST_UID-1000}"');
	at.stub('sudo', `${PATH} exec "$@"`);
	at.stub('python3', PYTHON);
	at.stub('xkbcli', 'echo 1.13.1');
	at.stub('tput', 'exit 1');
	at.stub(
		'fzf',
		'cat > "$FZF_LIST.$call"; [ -z "${FZF_PICK:-}" ] || sed -n "${FZF_PICK}p" "$FZF_LIST.$call"'
	);
}

/** Adds what starts the installer, in the environment of its world alone. */
function openRuns(at) {
	const launch = (command, args, env, input) => {
		const given = { ...at.env, ...env };
		for (const [key, value] of Object.entries(given)) if (value === undefined) delete given[key];
		const result = spawnSync(command, args, {
			cwd: at.base,
			encoding: 'utf8',
			input,
			env: given,
			timeout: HANG_BOUND_MS
		});
		if (result.error) throw result.error;
		return result;
	};
	/** Runs it from another program: no terminal. */
	at.run = (args = [], env = {}) => launch('/bin/bash', [at.script, ...args], env, '');
	/** Runs it in a terminal, where someone types; both outputs come together. */
	at.typed = (args = [], env = {}, answers = '') => {
		const command = ['/bin/bash', at.script, ...args].map(quote).join(' ');
		const result = launch('/usr/bin/script', ['-qec', command, '/dev/null'], env, answers);
		return { ...result, stdout: result.stdout.replaceAll('\r\n', '\n') };
	};
}

/**
 * Plants one installer.
 * @param {{folder: Function, plant: Function}} cases The open cases.
 * @param {{remote?: boolean}} [options] A script alone, which downloads the rest.
 */
function plantXkb({ folder, plant }, { remote = false } = {}) {
	const base = folder('case with space');
	const standIns = openStandIns(base);
	const programs = path.join(base, 'programs');
	fs.mkdirSync(programs);
	for (const program of PROGRAMS)
		fs.symlinkSync(`/usr/bin/${program}`, path.join(programs, program));
	const at = { ...standIns, base, programs, root: path.join(base, remote ? 'alone' : 'tree') };
	at.folder = remote ? at.root : path.join(at.root, 'xkb_installation');
	at.script = path.join(at.folder, 'install.sh');
	at.temporary = path.join(base, 'temporary');
	at.home = path.join(base, 'home');
	at.system = path.join(base, 'system');
	at.extensions = path.join(base, 'extensions');
	for (const made of [at.temporary, at.home, at.system, at.extensions]) fs.mkdirSync(made);
	fs.writeFileSync(path.join(base, 'mounts'), '/dev/a / ext4 rw,noatime 0 0\n');
	plant(path.join(base, 'os-release'), 'ID=debian\n');
	const PATH = `PATH=${quote(`${at.tools}:${programs}`)}`;
	plantInstallerFolder(plant, at.folder, base);
	if (remote) {
		fs.rmSync(path.join(at.folder, 'detect_installation_method.sh'));
		at.repository = plantRepository(plant, base);
		// Git, whose remote is the repository of the case: nothing may reach the network.
		const GIT = `cd ${quote('$PWD').replaceAll("'", '"')}; GIT_CONFIG_NOSYSTEM=1 HOME=${quote(base)} exec git -c advice.detachedHead=false -c ${quote(`url.file://${at.repository}.insteadOf=${URL}`)} "$@"`;
		at.git = GIT;
		at.stub('git', GIT);
		/** Runs lines after the calls of Git that match a pattern, which keep their status. */
		at.afterGit = (pattern, lines) =>
			at.stub(
				'git',
				`case "$*" in ${pattern}) (${GIT}); status=$?; ${lines}; exit "$status" ;; esac; ${GIT}`
			);
	} else
		for (const version of ['v2_2_1', 'v2_10_0', 'v2_9_0']) plantVersion(plant, at.root, version);
	playPrograms(at, PATH);
	at.env = {
		HOME: at.home,
		TMPDIR: at.temporary,
		PATH: `${at.tools}:${programs}`,
		LANG: 'C.UTF-8',
		// A first-level bash whose input is a socket, as Node gives, reads /etc/bash.bashrc.
		SHLVL: '1',
		XDG_SESSION_TYPE: 'wayland',
		FZF_LIST: path.join(base, 'list'),
		ERGOPTI_OS_RELEASE_FILE: path.join(base, 'os-release'),
		ERGOPTI_XKB_EXTENSIONS_ROOT: at.extensions,
		ERGOPTI_XKB_SYSTEM_ROOT: at.system,
		ERGOPTI_XKB_USER_HOME: at.home
	};
	openRuns(at);
	/** What the real installers were asked for: the interpreter's calls but its own checks. */
	at.asked = () =>
		at
			.calls('python3')
			.filter(([option]) => option === '-B')
			.map(([, script, ...args]) => [path.basename(script), ...args]);
	/** The commands that ran with the rights of root. */
	at.elevated = () => at.calls('sudo');
	at.version = (name) => path.join(at.root, name);
	return at;
}

/** A text without its colors. */
// eslint-disable-next-line no-control-regex -- the escape sequences themselves are removed.
const plain = (text) => text.replace(/\u001b\[\d+m/g, '');

const LEGACY = 'xkb_files_installer_legacy.py';
const CLEAN = 'xkb_files_installer_clean.py';
const choose = (version = 'v2_2_1', variant = 'ergopti') => [
	...['--yes', '--version', version],
	...['--variant', variant]
];
const CHOSEN = choose();
/** The last part of a page, from one of its lines. */
const from = (run, line) => plain(run.stdout).slice(plain(run.stdout).indexOf(line));
/** The files the installer of the files is given. */
const files = (at, version, name) => [
	...['--xkb', path.join(at.version(version), `${name}.xkb`)],
	...['--types', path.join(at.version(version), 'xkb_types.txt')],
	...['--xcompose', path.join(at.version(version), `${name}.XCompose`)]
];

module.exports = {
	PREPARING,
	PATHS_ENV,
	CHOSEN,
	CLEAN,
	LEGACY,
	choose,
	files,
	from,
	INSTALLER,
	plain,
	plantVersion,
	plantXkb
};
