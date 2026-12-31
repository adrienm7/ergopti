// tools/test/lib/c_programs.cjs

/**
 * ==============================================================================
 * MODULE: C Test Programs
 * DESCRIPTION:
 * Names the test programs of the shipped C sources, how each is compiled on a
 * Linux host, and how the release compiles each source. What turns them into command
 * lines is c_compilation.cjs; the gate that runs them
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

const path = require('node:path');
const { rel } = require('../../lib/repo-paths.cjs');

const NAVIGATION = rel('ergoptia.windows', 'platform/native');
const SCRIPT_NATIVE = rel('ergoptia.windows', 'platform/script_native');
const PAC = rel('ergoptia.shared', 'core/network/native');
const PORTABLE = rel('tools.test', 'support/nav_event_owner_portable');
const ARCHIVE = `${rel('updater.package')}/src/linux/native`;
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

/** A program of the update archive, and the calls its test stands before. */
const archive = (name, doors) => ({
	name,
	host: 'native',
	test: rel('updater.package', `tests/linux/unit/native/${name.replaceAll('-', '_')}_test.c`),
	sources: [`${ARCHIVE}/archive_publication.c`],
	includes: [CASES, ARCHIVE],
	doors: doors.split(' '),
	args: () => ['{scratch}']
});

/** The host of the Lua exports: a Windows build runs the cases of its Windows code. */
const luaExport = (name, fields) => ({
	name,
	test: `${WINDOWS_TESTS}/lua_export_host_test.c`,
	sources: [],
	includes: [CASES, LUA_HEADERS, SCRIPT_NATIVE],
	defines: ['ERGOPTI_LUA_EXPORT_FINGERPRINT=test'],
	...fields
});
const LUA_EXPORT_WINDOWS = ['a path of Windows', 'the streams of Windows'];

/** The two halves of the PAC worker, each test holding the source it judges. */
const pacWindows = (half, fields) => ({
	name: `pac-${half}-windows`,
	host: 'wine',
	test: `${WINDOWS_TESTS}/pac_${half}_test.c`,
	sources: [],
	includes: [CASES, DUKTAPE, PAC, SCRIPT_NATIVE],
	defines: ['_WIN32_WINNT=0x0602'],
	libraries: ['ws2_32', 'iphlpapi'],
	...fields
});

/** @type {Program[]} */
const PROGRAMS = [
	archive(
		'archive-publication',
		'open openat close fstat fstatat fcntl mkdirat linkat unlinkat getrandom clock_gettime ' +
			'fstatfs fdopendir readdir closedir calloc'
	),
	archive(
		'archive-publication-edges',
		'openat close fstat fstatat mkdirat unlinkat getrandom clock_gettime readdir fdopendir ' +
			'closedir calloc strdup free snprintf'
	),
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
	launcher('lifecycle-contract', ['OwnedRuntimeLifecycleContract']),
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
	},
	// The cases of the shipped navigation owner, compiled without its test seams.
	...['decisions', 'capture', 'modifiers'].map((name) => ({
		name: `navigation-${name}-edges`,
		host: 'native',
		test: `${WINDOWS_TESTS}/nav_${name}_edges_test.c`,
		sources: [...NAVIGATION_CORE, `${PORTABLE}/runtime.c`],
		includes: [CASES, PORTABLE, NAVIGATION],
		defines: PORTABLE_DEFINES.filter((define) => !TESTING.includes(define))
	})),
	{
		name: 'navigation-api-edges',
		host: 'native',
		test: `${WINDOWS_TESTS}/nav_api_edges_test.c`,
		// The test holds nav_event_owner.c itself: Windows answers from there.
		sources: [...NAVIGATION_CORE, `${PORTABLE}/runtime.c`],
		includes: [CASES, PORTABLE, NAVIGATION],
		defines: PORTABLE_DEFINES
	},
	{
		name: 'navigation-hook-thread',
		host: 'native',
		test: `${WINDOWS_TESTS}/nav_hook_thread_test.c`,
		sources: [...NAVIGATION_CORE, `${PORTABLE}/runtime.c`],
		includes: [CASES, PORTABLE, NAVIGATION],
		// Without its test seams: these are the branches that ship.
		defines: PORTABLE_DEFINES.filter((name) => !TESTING.includes(name))
	},
	{
		name: 'pac-limits',
		host: 'native',
		elsewhere: 'it needs the Duktape archive',
		test: `${WINDOWS_TESTS}/pac_limits_test.c`,
		sources: [`${PAC}/pac_runtime.c`, `${DUKTAPE}/duktape.c`],
		includes: [CASES, DUKTAPE, PAC],
		libraries: ['m'],
		doors: [
			'malloc',
			'realloc',
			'_Exit',
			'duk_create_heap',
			'duk_destroy_heap',
			'duk_get_current_magic',
			'duk_push_buffer_raw',
			'duk_get_lstring'
		]
	},
	pacWindows('worker'),
	pacWindows('platform', { forced: ABSENT }),
	luaExport('lua-export-host', {
		host: 'native',
		elsewhere: 'it needs the headers of Lua 5.4',
		libraries: ['lua5.4', 'm'],
		without: LUA_EXPORT_WINDOWS,
		args: (root) => [path.join(root, rel('ergoptia.shared')), '{scratch}']
	}),
	luaExport('lua-export-host-windows', { host: 'wine', only: LUA_EXPORT_WINDOWS })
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
			'OwnedRuntimeLifecycleContract.c',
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

module.exports = { DUKTAPE, MINGW, PROGRAMS, SHIPPED };
