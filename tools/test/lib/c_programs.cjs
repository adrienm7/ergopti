// tools/test/lib/c_programs.cjs

/**
 * ==============================================================================
 * MODULE: C Test Programs
 * DESCRIPTION:
 * Names the test programs of the shipped C sources, how each is compiled on a
 * Linux host, and how the release compiles each source. The gate that runs them
 * (run_c_tests.cjs) and the mutation lane (c_lane.cjs) both read it.
 *
 * FEATURES & RATIONALE:
 * 1. A « native » program is a Linux one, with the address and undefined
 *    behavior sanitizers; a « wine » program is a Windows one made by the mingw
 *    cross compiler, where the code needs the real Windows calls. Wine is no
 *    Windows: what only a real one shows stays on the lists of hardware checks.
 * 2. A test source holding a table `tests[] = { {"name", function}, … }` runs one
 *    case per process, named on its command line.
 * ==============================================================================
 */

'use strict';

const { createHash } = require('node:crypto');
const { spawnSync } = require('node:child_process');
const fs = require('node:fs');
const os = require('node:os');
const path = require('node:path');
const { REPO_ROOT, rel } = require('../../lib/repo-paths.cjs');

const NAVIGATION = rel('ergoptia.windows', 'platform/native');
const SCRIPT_NATIVE = rel('ergoptia.windows', 'platform/script_native');
const PAC = rel('ergoptia.shared', 'core/network/native');
const PORTABLE = rel('tools.test', 'support/nav_event_owner_portable');
const ARCHIVE = rel('updater.package', 'src/linux/native');
const CASES = rel('tools.test', 'support');
const LAUNCHER_TESTS = rel('ergoptia.macos', 'launcher/Tests/CPOSIXCompatibilityTests');
const WINDOWS_TESTS = rel('ergoptia.windows', 'tests/unit/platform/native');
const LAUNCHER = rel('ergoptia.macos', 'launcher/Sources/CPOSIXCompatibility');
const DARWIN = rel('tools.test', 'support/darwin_portable');
const ABSENT = rel('tools.test', 'support/windows_absent.h');
const TESTING = ['ERGOPTI_NAV_TESTING=1'];
const LUA_HEADERS = '/usr/include/lua5.4';
// Stands in a program's folders for the pinned Duktape and the generated PAC header.
const DUKTAPE = '<duktape>';
const MINGW = 'x86_64-w64-mingw32';
// What makes the POSIX headers of the portable navigation tests look like Windows.
const PORTABLE_DEFINES = [...TESTING, '_POSIX_C_SOURCE=200809L', '_WIN32=1'];

const navigation = (...names) => names.map((name) => `${NAVIGATION}/${name}`);
const NAVIGATION_CORE = navigation('replay_route_core.c', 'terminal_output_plan.c', 'hook_trace.c');

/**
 * @typedef {object} Program
 * @property {string} name Its name in the reports.
 * @property {'native'|'wine'} host What runs it.
 * @property {string} test The test source, holding main().
 * @property {string[]} sources What it is linked with.
 * @property {string[]} [includes] Folders of headers.
 * @property {string[]} [defines] Preprocessor names.
 * @property {string} [forced] A header read before each source.
 * @property {string[]} [libraries] Linked libraries.
 * @property {string[]} [doors] System calls the test stands before (the linker's --wrap).
 * @property {string} [elsewhere] Why run_c_tests.cjs leaves it out unless it is named.
 * @property {string[]} [only] The only cases of its table it runs.
 * @property {string[]} [without] Cases of its table another host runs.
 * @property {(root: string) => string[]} [args] Its arguments; `{scratch}` is a new folder.
 */

/** The macOS sources, read through the doubles of Apple's headers: a Linux host has no others. */
const MACOS = {
	defines: ['_GNU_SOURCE'],
	includes: [DARWIN, `${LAUNCHER}/include`],
	forced: `${DARWIN}/darwin.h`
};

/** A program of the macOS launcher: its sources, and the calls its test answers for. */
const launcher = (name, sources, doors = []) => ({
	name,
	host: 'native',
	test: `${LAUNCHER_TESTS}/${name.replaceAll('-', '_')}_test.c`,
	sources: sources.map((source) => `${LAUNCHER}/${source}.c`),
	includes: [CASES, ...MACOS.includes],
	defines: MACOS.defines,
	forced: MACOS.forced,
	doors
});

const LINE_HOOK = rel('tools', 'coverage/lua');
/** The Lua coverage hook, for one interpreter. */
const lineHook = (name, defines) => ({
	name,
	host: 'native',
	test: `${LINE_HOOK}/line_hook_test.c`,
	sources: [],
	includes: [CASES],
	defines: ['_GNU_SOURCE', ...defines],
	doors: ['realloc', 'calloc', 'strdup', '_exit', 'getcwd'],
	args: () => ['{scratch}']
});

/** @type {Program[]} */
const PROGRAMS = [
	{
		name: 'archive-publication',
		host: 'native',
		test: rel('updater.package', 'tests/linux/unit/native/archive_publication_test.c'),
		sources: [`${ARCHIVE}/archive_publication.c`],
		includes: [ARCHIVE],
		doors: [
			'open',
			'openat',
			'close',
			'fstat',
			'fstatat',
			'fcntl',
			'mkdirat',
			'linkat',
			'unlinkat',
			'getrandom',
			'clock_gettime',
			'fstatfs',
			'fdopendir',
			'readdir',
			'closedir',
			'calloc'
		],
		args: () => ['{scratch}']
	},
	{
		name: 'replay-route',
		host: 'native',
		elsewhere: 'run-windows-replay-route-core.cjs runs it',
		test: `${NAVIGATION}/replay_route_core_test.c`,
		sources: navigation('replay_route_core.c')
	},
	{
		name: 'terminal-output-plan',
		host: 'native',
		elsewhere: 'run-windows-terminal-output-plan.cjs runs it',
		test: `${NAVIGATION}/terminal_output_plan_test.c`,
		sources: navigation('replay_route_core.c', 'terminal_output_plan.c')
	},
	{
		name: 'hook-trace',
		host: 'native',
		elsewhere: 'run-windows-hook-trace-core.cjs runs it',
		test: `${NAVIGATION}/hook_trace_test.c`,
		sources: navigation('hook_trace.c')
	},
	{
		name: 'navigation',
		host: 'native',
		elsewhere: 'run-nav-event-owner-portable.cjs runs it',
		test: `${NAVIGATION}/nav_event_owner_test.c`,
		sources: [...navigation('nav_event_owner.c'), ...NAVIGATION_CORE, `${PORTABLE}/runtime.c`],
		includes: [PORTABLE, NAVIGATION],
		defines: PORTABLE_DEFINES,
		// Its editor is a real Windows control.
		without: ['native editor receiver matrix']
	},
	{
		name: 'navigation-windows',
		host: 'wine',
		test: `${NAVIGATION}/nav_event_owner_test.c`,
		sources: [
			...navigation('nav_event_owner.c', 'editor_replace.c', 'editor_replace_test.c'),
			...NAVIGATION_CORE
		],
		defines: TESTING,
		libraries: ['user32'],
		only: ['native editor receiver matrix']
	},
	{
		name: 'terminal-capture-windows',
		host: 'wine',
		test: `${NAVIGATION}/terminal_capture_owned_test.c`,
		sources: [...navigation('editor_replace.c', 'editor_replace_test.c'), ...NAVIGATION_CORE],
		defines: TESTING,
		libraries: ['user32']
	},
	{
		name: 'tray-icon-windows',
		host: 'wine',
		test: `${NAVIGATION}/workers/tray_icon/tray_icon_worker_test.c`,
		sources: navigation('workers/tray_icon/tray_icon_worker.c'),
		defines: TESTING,
		libraries: ['user32', 'shell32']
	},
	{
		name: 'wlan-probe-windows',
		host: 'wine',
		test: `${NAVIGATION}/workers/wlan_probe/wlan_probe_test.c`,
		sources: navigation('workers/wlan_probe/wlan_probe.c'),
		defines: TESTING
	},
	{
		name: 'pac-runtime',
		host: 'native',
		elsewhere: 'it needs the Duktape archive',
		test: `${PAC}/test_pac_runtime.c`,
		sources: [`${PAC}/pac_runtime.c`, `${DUKTAPE}/duktape.c`],
		includes: [DUKTAPE, PAC],
		libraries: ['m'],
		args: (root) => [path.join(root, rel('ergoptia.shared', 'core/network/data/pac_helpers.js'))]
	},
	{
		name: 'lua-export',
		host: 'native',
		elsewhere: 'it needs the headers of Lua 5.4',
		test: `${SCRIPT_NATIVE}/ergopti_lua_export_test.c`,
		sources: [],
		includes: [LUA_HEADERS, SCRIPT_NATIVE],
		defines: ['ERGOPTI_LUA_EXPORT_FINGERPRINT=test'],
		libraries: ['lua5.4', 'm'],
		args: (root) => [path.join(root, rel('ergoptia.shared')), '{scratch}']
	},
	lineHook('line-hook-lua', ['HOOK_LUA54']),
	lineHook('line-hook-luajit', []),
	launcher(
		'owned-program',
		['OwnedProgramCompatibility'],
		[
			'getpid',
			'getppid',
			'getpgid',
			'setpgid',
			'getsid',
			'setsid',
			'getuid',
			'geteuid',
			'kill',
			'killpg',
			'waitpid',
			'clock_gettime',
			'close',
			'stat',
			'fstat',
			'fcntl',
			'isatty',
			'calloc',
			'strdup',
			'free',
			'posix_spawn',
			'posix_spawnattr_init',
			'posix_spawnattr_destroy',
			'posix_spawnattr_setflags',
			'posix_spawnattr_setpgroup',
			'posix_spawnattr_setsigdefault',
			'posix_spawnattr_setsigmask',
			'posix_spawn_file_actions_init',
			'posix_spawn_file_actions_destroy',
			'posix_spawn_file_actions_addopen',
			'posix_spawn_file_actions_adddup2'
		]
	),
	launcher('exit-monitor', ['CPOSIXCompatibility'], ['close']),
	launcher(
		'loopback-listener',
		['LoopbackListenerCompatibility'],
		[
			'clock_gettime',
			'geteuid',
			'getuid',
			'getsid',
			'calloc',
			'lstat',
			'realpath',
			'getsockopt',
			'getsockname',
			'getpeername'
		]
	),
	launcher(
		'owned-image',
		['OwnedSuspendedImageCompatibility'],
		['clock_gettime', 'geteuid', 'fstat', 'fcntl']
	),
	{
		...launcher(
			'listener-event',
			['OwnedListenerEventCompatibility'],
			[
				'getsid',
				'calloc',
				'open',
				'fstat',
				'lstat',
				'fstatat',
				'mkdtemp',
				'socket',
				'fcntl',
				'bind',
				'listen',
				'clock_gettime',
				'accept',
				'getsockopt',
				'read',
				'close',
				'unlinkat',
				'rmdir'
			]
		),
		args: () => ['{scratch}']
	},
	{
		...launcher(
			'image-alias',
			['OwnedImageAliasCompatibility'],
			[
				'realpath',
				'open',
				'openat',
				'close',
				'fstat',
				'lstat',
				'fstatat',
				'fcntl',
				'mkdirat',
				'linkat',
				'unlinkat'
			]
		),
		args: () => ['{scratch}']
	},
	launcher('report-socket', ['OwnedVHDReportSocketIdentity'], ['fstat', 'getsockopt']),
	{
		name: 'replay-route-edges',
		host: 'native',
		test: `${WINDOWS_TESTS}/replay_route_edges_test.c`,
		sources: navigation('replay_route_core.c'),
		includes: [CASES, NAVIGATION],
		defines: TESTING
	},
	{
		name: 'terminal-output-edges',
		host: 'native',
		test: `${WINDOWS_TESTS}/terminal_output_edges_test.c`,
		sources: navigation('replay_route_core.c', 'terminal_output_plan.c'),
		includes: [CASES, NAVIGATION],
		defines: TESTING
	},
	{
		name: 'hook-trace-edges',
		host: 'native',
		test: `${WINDOWS_TESTS}/hook_trace_edges_test.c`,
		sources: navigation('hook_trace.c'),
		includes: [CASES, NAVIGATION]
	},
	{
		name: 'key-press-ledger',
		host: 'native',
		test: `${WINDOWS_TESTS}/key_press_ledger_test.c`,
		sources: [],
		includes: [CASES, NAVIGATION]
	},
	{
		name: 'tray-icon-edges-windows',
		host: 'wine',
		test: `${WINDOWS_TESTS}/tray_icon_edges_test.c`,
		sources: [],
		includes: [CASES, NAVIGATION],
		libraries: ['user32', 'shell32']
	},
	{
		name: 'wlan-probe-edges-windows',
		host: 'wine',
		test: `${WINDOWS_TESTS}/wlan_probe_edges_test.c`,
		sources: [],
		includes: [CASES, NAVIGATION]
	},
	{
		name: 'editor-replace-edges-windows',
		host: 'wine',
		test: `${WINDOWS_TESTS}/editor_replace_edges_test.c`,
		sources: [],
		includes: [CASES, NAVIGATION],
		libraries: ['user32']
	}
];

const WINDOWS = { target: MINGW };
/** How the release compiles each source; a header is read through a source including it. */
const SHIPPED = {
	[`${LINE_HOOK}/line_hook.c`]: { defines: ['HOOK_LUA54'] },
	[`${ARCHIVE}/archive_publication.c`]: {},
	...Object.fromEntries(
		navigation(
			'nav_event_owner.c',
			'replay_route_core.c',
			'terminal_output_plan.c',
			'hook_trace.c',
			'editor_replace.c',
			'workers/tray_icon/tray_icon_worker.c',
			'workers/wlan_probe/wlan_probe.c'
		).map((file) => [file, WINDOWS])
	),
	...Object.fromEntries(
		[
			'CPOSIXCompatibility.c',
			'LoopbackListenerCompatibility.c',
			'OwnedImageAliasCompatibility.c',
			'OwnedListenerEventCompatibility.c',
			'OwnedProgramCompatibility.c',
			'OwnedSuspendedImageCompatibility.c',
			'OwnedVHDReportSocketIdentity.c'
		].map((name) => [`${LAUNCHER}/${name}`, MACOS])
	),
	[`${NAVIGATION}/key_press_ledger.h`]: { ...WINDOWS, unit: `${NAVIGATION}/nav_event_owner.c` },
	[`${PAC}/pac_runtime.c`]: { ...WINDOWS, includes: [DUKTAPE, PAC] },
	[`${SCRIPT_NATIVE}/ergopti_network_pac.c`]: { ...WINDOWS, includes: [DUKTAPE, PAC] },
	[`${SCRIPT_NATIVE}/ergopti_network_pac_platform.c`]: {
		...WINDOWS,
		defines: ['_WIN32_WINNT=0x0602'],
		forced: ABSENT,
		includes: [DUKTAPE, PAC]
	},
	[`${SCRIPT_NATIVE}/ergopti_lua_export.c`]: {
		...WINDOWS,
		defines: ['ERGOPTI_LUA_EXPORT_FINGERPRINT=test'],
		includes: [LUA_HEADERS]
	}
};

let prepared = null;

/** Runs a command and fails with what it said. */
function must(command, args) {
	const result = spawnSync(command, args, { encoding: 'utf8', maxBuffer: Infinity });
	if (result.error) throw new Error(`${command} could not run: ${result.error.message}`);
	if (result.status !== 0)
		throw new Error(`${command} ${args.join(' ')} failed:\n${result.stdout}${result.stderr}`);
	return result.stdout;
}

/**
 * The folder holding the pinned Duktape and the header the PAC build generates,
 * made as that build does; the archive is downloaded once and its digest checked.
 */
function duktapeFolder() {
	if (prepared) return prepared;
	const catalogue = rel('ergoptia.shared', 'core/network/data/linux_native_runtime.json');
	const pins = JSON.parse(fs.readFileSync(path.join(REPO_ROOT, catalogue), 'utf8'));
	const { url, sha256 } = pins.network_runtime.portable.flatpak_sources.duktape;
	const cache = path.join(
		process.env.XDG_CACHE_HOME || path.join(os.homedir(), '.cache'),
		'ergopti-duktape'
	);
	const archive = path.join(cache, `${sha256}.tar.xz`);
	const digest = (file) => createHash('sha256').update(fs.readFileSync(file)).digest('hex');
	fs.mkdirSync(cache, { recursive: true });
	if (!fs.existsSync(archive)) {
		const partial = `${archive}.${process.pid}`;
		must('curl', ['-fsSL', '--retry', '4', '-o', partial, url]);
		if (digest(partial) !== sha256) {
			fs.rmSync(partial);
			throw new Error(`the sha256 of ${url} is not the pinned one`);
		}
		fs.renameSync(partial, archive);
	}
	const folder = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-duktape-'));
	process.once('exit', () => fs.rmSync(folder, { recursive: true, force: true }));
	const script = path.join(REPO_ROOT, rel('tools', 'build/prepare_network_pac_sources.py'));
	// The receipt names the compiler's own source; nothing here compiles with it.
	const compiler = path.join(REPO_ROOT, rel('tools', 'build/build_windows_nav_owner.ps1'));
	must('python3', [
		script,
		'--repo',
		REPO_ROOT,
		'--archive',
		archive,
		'--output',
		folder,
		'--msvc-function',
		compiler
	]);
	prepared = folder;
	return folder;
}

/** An absolute path of a tree; a folder of the host stays what it is. */
function located(file, root) {
	if (file === DUKTAPE || file.startsWith(`${DUKTAPE}/`))
		return duktapeFolder() + file.slice(DUKTAPE.length);
	return path.isAbsolute(file) ? file : path.join(root, file);
}

const flags = ({ defines = [], includes = [], forced }, root) => [
	...defines.map((name) => `-D${name}`),
	...includes.map((folder) => `-I${located(folder, root)}`),
	...(forced ? ['-include', located(forced, root)] : [])
];

/** What clang is told to read a source as the release does: its flags, and the unit holding it. */
function shippedArguments(file, root) {
	const how = SHIPPED[file];
	if (!how) throw new Error(`${file}: c_programs.cjs does not say how the release compiles it`);
	const target = how.target ? [`--target=${how.target}`] : [];
	return { unit: how.unit || file, args: [...target, '-std=gnu11', ...flags(how, root)] };
}

/** The compiler of a program and what it is given for each source. */
function compilation(program, root) {
	const wine = program.host === 'wine';
	return {
		compiler: wine ? `${MINGW}-gcc` : 'gcc',
		gcov: wine ? `${MINGW}-gcov` : 'gcov',
		args: ['-std=gnu11', '-O0', '-w', '-UNDEBUG', '-pthread', ...flags(program, root)],
		link: [
			...(wine ? ['-static'] : []),
			...(program.doors || []).map((name) => `-Wl,--wrap=${name}`),
			...(program.libraries || []).map((name) => `-l${name}`)
		],
		sources: [program.test, ...program.sources].map((file) => located(file, root)),
		sanitizers: wine
			? []
			: ['-fsanitize=address,undefined', '-fno-sanitize-recover=all', '-fno-omit-frame-pointer']
	};
}

/** The cases a program runs one by one, or a single unnamed one. */
function casesOf(program, root = REPO_ROOT) {
	const source = fs.readFileSync(path.join(root, program.test), 'utf8');
	const table = /\btests\[\] = \{([\s\S]*?)\n\t\};/.exec(source);
	if (!table) return [''];
	const names = [...table[1].matchAll(/\{\s*"([^"\n]+)"\s*,\s*\w+\s*\}/g)].map(([, name]) => name);
	const chosen = names.filter((name) =>
		program.only ? program.only.includes(name) : !program.without?.includes(name)
	);
	if (chosen.length === 0) throw new Error(`${program.test}: its table names no case`);
	return chosen;
}

/** The command line of one case. */
function argumentsOf(program, name, { root, scratch }) {
	const args = (program.args?.(root) || []).map((arg) => (arg === '{scratch}' ? scratch : arg));
	return name ? [...args, name] : args;
}

module.exports = { argumentsOf, casesOf, compilation, PROGRAMS, shippedArguments };
