// tools/audit/structure/edits.cjs

/**
 * ==============================================================================
 * MODULE: Structure Plan Explicit Edits
 * DESCRIPTION:
 * The few sites whose new text is a decision rather than a rewrite: a scan
 * over a folder the plan scatters, whose new scope (what it must now include
 * or skip) no path rule can know. Each edit names the file as it stands when
 * the edit runs, the folder whose emptying triggers it (tree-relative), or
 * with `moves` the file whose move does, and its exact text before and after.
 * A `from` the file no longer holds refuses the step instead of passing
 * silently.
 *
 * This file is never rewritten by the steps (plan.cjs NEVER_REWRITTEN): its
 * texts are what the files hold before their step.
 * ==============================================================================
 */

'use strict';
const repoPaths = require('../../lib/repo-paths.cjs');

const FOLDER_EDITS = [
	{
		// _shared/modules and _shared/lua become the feature folders of _shared:
		// the scan reads all of it but the tests and the migration registry,
		// which must keep naming the retired key until explicit cleanup.
		file: repoPaths.expand('{tools.test}/test-space-wrap-toggle-retired.cjs'),
		empties: '_shared/lua',
		from: `	{ dir: path.join(SP, '_shared', 'modules'), exts: ['.toml', '.json', '.lua'] },
	{ dir: path.join(SP, '_shared', 'lua'), exts: ['.lua'], skip: ['test'] },`,
		to: `	{ dir: path.join(SP, '_shared'), exts: ['.toml', '.json', '.lua'], skip: ['tests', 'settings'] },
	{ dir: path.join(SP, '_shared', 'settings'), exts: ['.toml', '.json', '.lua'], skip: ['data'] },
	{ dir: path.join(SP, '_shared', 'settings', 'data'), exts: ['.toml', '.json', '.lua'], skip: ['config_schema'] },`
	},
	{
		// _shared/keymap/ and _shared/data/keycodes/ join the layouts data folder.
		file: repoPaths.expand('{tools.test}/test-shared-contract-gate-coverage.cjs'),
		empties: '_shared/keymap',
		from: `const SHARED_TREES = ['core', 'tests', 'keymap'];
const SHARED_FILES = ['data/keycodes/physical_keys.json'];`,
		to: `const SHARED_TREES = ['core', 'tests', 'layouts/data'];
const SHARED_FILES = ['layouts/data/keycodes/physical_keys.json'];`
	},
	{
		// A one-word module name in a table field the load-site rule cannot tell
		// from an error record's module tag.
		file: repoPaths.expand('{ergoptia}/src/_shared/lua/test/byte_limits_contract.lua'),
		empties: '_shared/lua',
		from: '{ module = "program_providers", field = "MAX_CATALOGUE_BYTES"',
		to: '{ module = "apps.engine.program_providers", field = "MAX_CATALOGUE_BYTES"'
	},
	{
		// The site loader check matches the folder by a regular expression.
		file: repoPaths.expand('{tools.test}/test-action-catalogue-codegen.cjs'),
		empties: '_shared/modules/actions',
		from: '/ACTIONS_ROOT[\\s\\S]*?modules[/\\\\]actions/.test(SITE_LOADER)',
		to: '/ACTIONS_ROOT[\\s\\S]*?shortcuts[/\\\\]data[/\\\\]actions/.test(SITE_LOADER)'
	},
	{
		// Paths.shared_llm_path(name) resolves under the AI data folder.
		file: repoPaths.expand('{tools.test}/test-shared-root-resolvers.cjs'),
		empties: '_shared/modules/llm',
		from: "m[1] === 'shared_llm_path' ? `modules/llm/${arg}` : arg",
		to: "m[1] === 'shared_llm_path' ? `ai/data/${arg}` : arg"
	},
	{
		// The walk fixture's expected request of that wrapper, under the same
		// folder and in the sorted place its new name takes.
		file: repoPaths.expand('{tools.test}/test-shared-root-resolvers.cjs'),
		empties: '_shared/modules/llm',
		from: "[...requested.keys()].sort(), [\n\t\t'missing-runtime.txt',\n\t\t'modules/llm/fixture.json',",
		to: "[...requested.keys()].sort(), [\n\t\t'ai/data/fixture.json',\n\t\t'missing-runtime.txt',"
	},
	{
		// The E2E bootstrap check joins the shared decoder onto run_e2e.lua's
		// own shared_lua variable, which no scan of this file can read.
		file: repoPaths.expand('{tools.test}/test-bash-resolution.cjs'),
		empties: '_shared/lua',
		from: 'assert(json_path == shared_lua .. "/json.lua"',
		to: 'assert(json_path == shared_lua .. "/core/text/engine/json.lua"'
	},
	{
		// The resolver's synthetic source, spelled one separator at a time:
		// S04 moves the resolver to core/fs/engine, so its source path does too.
		file: repoPaths.expand(
			'{ergoptia.linux}/tests/unit/infra/config/test_paths_shared_root_layouts.lua'
		),
		moves: 'linux/infra/paths.lua',
		from: '\t\t\tlocal source = "@" .. case.prefix .. separator .. "linux" .. separator .. "infra" .. separator .. "paths.lua"',
		to: '\t\t\tlocal source = "@" .. case.prefix .. separator .. "linux" .. separator .. "core" .. separator .. "fs"\n\t\t\t\t.. separator .. "engine" .. separator .. "paths.lua"'
	},
	{
		// The same relative launch, named in the file's header.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/infra/i18n/test_locale_path_layouts.lua'),
		moves: 'linux/infra/locale.lua',
		from: '---   - a checkout launch ("./infra/locale.lua") read nothing at all.',
		to: '---   - a checkout launch ("./core/i18n/engine/locale.lua") read nothing at all.'
	},
	{
		// The locale resolver loaded as if installed (a package root, a relative
		// checkout): S05 moves it to core/i18n/engine, and so do its layouts.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/infra/i18n/test_locale_path_layouts.lua'),
		moves: 'linux/infra/locale.lua',
		from: '\t\t{ name = "a system package (/usr/lib/ergopti)", chunk = "/usr/lib/ergopti/infra/locale.lua" },\n\t\t{ name = "a relative checkout launch", chunk = "./infra/locale.lua" },',
		to: '\t\t{ name = "a system package (/usr/lib/ergopti)", chunk = "/usr/lib/ergopti/core/i18n/engine/locale.lua" },\n\t\t{ name = "a relative checkout launch", chunk = "./core/i18n/engine/locale.lua" },'
	},
	{
		// The installed-shaped network runtime tree creates the folder of the one
		// regular-file reader it copies; S04 moves the reader to core/fs/engine.
		file: repoPaths.expand('{tools.test}/test-linux-network-runtime.cjs'),
		moves: 'linux/infra/regular_file_reader.lua',
		from: "\t\tfs.mkdirSync(path.join(driver, 'infra'), { recursive: true });",
		to: "\t\tfs.mkdirSync(path.join(driver, 'core/fs/engine'), { recursive: true });"
	},
	{
		// The feature requirements name the WebView2 host helpers by their file
		// name prefix; S12 moves the three of them into core/ui/engine/webview.
		file: repoPaths.expand('{ergoptia}/src/_shared/settings/data/features/requirements.toml'),
		moves: 'windows/infra/webview_utils.ahk',
		from: '"infra/webview_" = "the WebView2 host helpers the windows share"',
		to: '"core/ui/engine/webview/" = "the WebView2 host helpers the windows share"'
	},
	{
		// The trusted guardian controls stage the native receiver beside the
		// guardian in a bundle tree built on self.platform; S08 moves the receiver
		// to core/network/adapters, where the respelled guardian now looks.
		file: repoPaths.expand(
			'{tools}/diagnostics/macos/processes/tests/macos_trusted_native_guardian_test.py'
		),
		moves: 'macos/platform/network/native_http.py',
		from: '        (self.platform / "network").mkdir(parents=True)',
		to: '        self.platform.mkdir(parents=True)\n        (self.platform.parent / "core/network/adapters").mkdir(parents=True)'
	},
	{
		file: repoPaths.expand(
			'{tools}/diagnostics/macos/processes/tests/macos_trusted_native_guardian_test.py'
		),
		moves: 'macos/platform/network/native_http.py',
		from: '            self.platform / "network/native_http.py",',
		to: '            self.platform.parent / "core/network/adapters/native_http.py",'
	},
	{
		// The uninstall sandbox builds a package tree holding the dialog host
		// and creates its folder by name; S12 moves the host to core/ui/ui.
		file: repoPaths.expand('{tools.test}/test-linux-uninstall-sandbox.cjs'),
		moves: 'linux/ui/dialog_host.lua',
		from: "\tfs.mkdirSync(path.join(packaged, 'ui'), { recursive: true });",
		to: "\tfs.mkdirSync(path.join(packaged, 'core/ui/ui'), { recursive: true });"
	},
	{
		// The network runtime's actual-native phase stages the probe and the
		// native proxy runtime in an installed-shaped tree built on a variable
		// driver root; S08 moves both to core/network/adapters, where the
		// respelled probe path now runs from.
		file: repoPaths.expand('{tools.test}/test-linux-network-runtime.cjs'),
		moves: 'linux/platform/network/runtime_probe.lua',
		from: "\t\tfs.mkdirSync(path.join(driver, 'platform/network'), { recursive: true });",
		to: "\t\tfs.mkdirSync(path.join(driver, 'core/network/adapters'), { recursive: true });"
	},
	{
		file: repoPaths.expand('{tools.test}/test-linux-network-runtime.cjs'),
		moves: 'linux/platform/network/runtime_probe.lua',
		from: "\t\t\t\tpath.join(driver, 'platform/network', name)\n",
		to: "\t\t\t\tpath.join(driver, 'core/network/adapters', name)\n"
	},
	{
		// The Windows runner's CI lots are path patterns over the suite; the
		// TOML tests belong to config-updater. S10 moves all thirty of them to
		// unit/core/text/toml, which the core lot's pattern would take.
		file: repoPaths.expand('{ergoptia.windows}/tests/test_framework.ahk'),
		moves: 'windows/tests/unit/infra/toml/test_toml_writer_admission.ahk',
		from: '["config-updater", "^unit/infra/(config|toml)/|',
		to: '["config-updater", "^unit/infra/config/|^unit/core/text/toml/|'
	},
	{
		// The literal AppDir contract runs workers from the driver root as its
		// working directory (./adapters/x.lua); the plan reads ./ from the
		// fixture's own folder. S09 moves the SQLite worker under core/process.
		file: repoPaths.expand('{ergoptia.linux}/tests/fixtures/literal_appdir_contract.py'),
		moves: 'linux/adapters/sqlite_process_worker.lua',
		from: '"./adapters/sqlite_process_worker.lua",',
		to: '"./core/process/adapters/sqlite_process_worker.lua",'
	},
	{
		// The owned dialog host test pins the installed command line, under
		// /usr/lib/ergopti, the Linux driver root; S12 moves the host.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/ui/webview/test_dialog_host.lua'),
		moves: 'linux/ui/dialog_host.lua',
		from: '"</opt/ergopti/runtime/bin/luajit> </usr/lib/ergopti/ui/dialog_host.lua>"',
		to: '"</opt/ergopti/runtime/bin/luajit> </usr/lib/ergopti/core/ui/ui/dialog_host.lua>"'
	},
	{
		// The bash resolution check runs one macOS test module by its --only
		// name, which no load site carries; S10 moves the module under core/text.
		file: repoPaths.expand('{tools.test}/test-bash-resolution.cjs'),
		moves: 'macos/tests/unit/infra/text_and_paths/paths/test_native_path.lua',
		from: "'--only=tests.unit.infra.text_and_paths.paths.test_native_path'",
		to: "'--only=tests.unit.core.text.text_and_paths.paths.test_native_path'"
	},
	{
		// The focus audit's overlay detector names two adapters in one pattern;
		// S12 moves graphics_renderer to core.ui.adapters, S30 moves wpm_surface.
		file: repoPaths.expand('{tools.test}/test-ui-focus-fix.cjs'),
		moves: 'linux/adapters/graphics_renderer.lua',
		from: `/["']adapters[./](?:graphics_renderer|wpm_surface)["']/g`,
		to: `/["'](?:core[./]ui[./]adapters[./]graphics_renderer|adapters[./]wpm_surface)["']/g`
	},
	{
		// The source-run owner check names the Linux owner by joined pieces in a
		// tool that names every driver; S06 moves it to core/lifecycle/engine.
		file: repoPaths.expand('{tools.test}/test-source-run-single-owner.cjs'),
		moves: 'linux/infra/installation.lua',
		from: "const LINUX_OWNER = path.join('infra', 'installation.lua');",
		to: "const LINUX_OWNER = path.join('core', 'lifecycle', 'engine', 'installation.lua');"
	},
	{
		// The flatpak manifest runs the network runtime probe from the installed
		// tree (/app/lib/ergopti is the Linux driver root); S08 moves the probe
		// to core/network/adapters.
		file: repoPaths.expand('{tools.build}/linux/build-linux-flatpak.sh'),
		moves: 'linux/platform/network/runtime_probe.lua',
		from: '/app/lib/ergopti/platform/network/runtime_probe.lua',
		to: '/app/lib/ergopti/core/network/adapters/runtime_probe.lua'
	},
	{
		// The portable runtime check pins that manifest command.
		file: repoPaths.expand('{tools.test}/test-linux-portable-network-runtime.cjs'),
		moves: 'linux/platform/network/runtime_probe.lua',
		from: "'/app/lib/ergopti/platform/network/runtime_probe.lua /app/lib/ergopti/_shared'",
		to: "'/app/lib/ergopti/core/network/adapters/runtime_probe.lua /app/lib/ergopti/_shared'"
	},
	{
		// Its package fixture creates the probe's folder under usr/lib/ergopti.
		file: repoPaths.expand('{tools.test}/test-linux-portable-network-runtime.cjs'),
		moves: 'linux/platform/network/runtime_probe.lua',
		from: "(driver/'platform/network').mkdir(parents=True)",
		to: "(driver/'core/network/adapters').mkdir(parents=True)"
	},
	{
		// The read interlock child copies the reader adapter's ports sibling by
		// its bare name beside the copied adapter; S04 renames it ports.ahk.
		file: repoPaths.expand('{ergoptia.windows}/tests/unit/adapters/test_file_read_activity.ahk'),
		moves: 'windows/adapters/file_system_ports.ahk',
		from: '\tFileCopy(AdapterDir . "\\file_system_ports.ahk", PublishedDir . "\\file_system_ports.ahk")',
		to: '\tFileCopy(AdapterDir . "\\ports.ahk", PublishedDir . "\\ports.ahk")'
	},
	{
		// The opaque admission fixture stages the macOS receiver in a bootstrap
		// tree and names it by a concatenated owner path; S08 moves it to
		// core/network/adapters, emptying platform/network.
		file: repoPaths.expand('{tools.test}/test-macos-opaque-network-admission.cjs'),
		moves: 'macos/platform/network/native_http.py',
		from: "\tfs.mkdirSync(path.join(bootstrapRoot, 'platform/network'), { recursive: true });",
		to: "\tfs.mkdirSync(path.join(bootstrapRoot, 'core/network/adapters'), { recursive: true });"
	},
	{
		file: repoPaths.expand('{tools.test}/test-macos-opaque-network-admission.cjs'),
		moves: 'macos/platform/network/native_http.py',
		from: "[owner + '/platform/network/native_http.py']",
		to: "[owner + '/core/network/adapters/native_http.py']"
	},
	{
		// The Linux evdev and uinput plumbing names the adapters/ folder that
		// held the reader, hook and writer; S15 moves all three into
		// platform/input, and adapters/ then reaches neither requirement.
		file: repoPaths.expand('{ergoptia}/src/_shared/settings/data/features/requirements.toml'),
		moves: 'linux/adapters/uinput_writer.lua',
		from: '[detection.linux.evdev.plumbing]\n"adapters/" = "the evdev and uinput adapters the owners call"',
		to: '[detection.linux.evdev.plumbing]\n"platform/input/" = "the evdev and uinput adapters the owners call"'
	},
	{
		file: repoPaths.expand('{ergoptia}/src/_shared/settings/data/features/requirements.toml'),
		moves: 'linux/adapters/uinput_writer.lua',
		from: '[detection.linux.uinput.plumbing]\n"adapters/" = "the evdev and uinput adapters the owners call"',
		// adapters/ still holds the XKB source probe, which reaches uinput too.
		to: '[detection.linux.uinput.plumbing]\n"adapters/" = "the evdev and uinput adapters the owners call"\n"platform/input/" = "the evdev and uinput adapters the owners call"'
	},
	{
		// The literal AppDir contract runs the AT-SPI workers from the driver
		// root (cwd), so "./adapters/x.lua" is relative to the process, not to
		// the fixture; S14 moves both workers into platform/focus.
		file: repoPaths.expand('{ergoptia.linux}/tests/fixtures/literal_appdir_contract.py'),
		moves: 'linux/adapters/atspi_context_worker.lua',
		from: "io.popen('luajit ./adapters/atspi_context_worker.lua bus / 0 '",
		to: "io.popen('luajit ./platform/focus/atspi_context_worker.lua bus / 0 '"
	},
	{
		file: repoPaths.expand('{ergoptia.linux}/tests/fixtures/literal_appdir_contract.py'),
		moves: 'linux/adapters/atspi_context_worker.lua',
		from: '"./adapters/atspi_context_worker.lua",',
		to: '"./platform/focus/atspi_context_worker.lua",'
	},
	{
		file: repoPaths.expand('{ergoptia.linux}/tests/fixtures/literal_appdir_contract.py'),
		moves: 'linux/adapters/atspi_focus_watch_worker.lua',
		from: '"./adapters/atspi_focus_watch_worker.lua",',
		to: '"./platform/focus/atspi_focus_watch_worker.lua",'
	},
	{
		// The OS-purity ratchets exempt adapters/ by folder; S02 and S03 put three
		// adapters in core/ without one, S06 folds the driver control adapter into
		// core/lifecycle (the singleton pass), and S03 adds core/ to the scan.
		file: repoPaths.expand('{ergoptia.windows}/tests/meta/suite/test_ahk_os_purity_ratchet.ahk'),
		moves: 'windows/adapters/boot_clock.ahk',
		from: '; Every .ahk file under the given driver subdirectories, recursively, with\n; adapters/ excluded \u2014 OS calls there are the legitimate isolation layer.',
		to: '; Every .ahk file under the given driver subdirectories, recursively, with\n; adapters/ excluded \u2014 OS calls there are the legitimate isolation layer. The\n; crypto adapter (S02), the boot clock and timer scheduler (S03) and the\n; driver control adapter (S06), the one adapter of core/lifecycle, live in\n; core/ outside any adapters/ folder: they stay the same isolation layer.'
	},
	{
		// The same exemption, in the ratchets' file walk.
		file: repoPaths.expand('{ergoptia.windows}/tests/meta/suite/test_ahk_os_purity_ratchet.ahk'),
		moves: 'windows/adapters/boot_clock.ahk',
		from: '\t\t\tif InStr(A_LoopFilePath, "\\adapters\\") || _AOPR_IsUiSource(A_LoopFilePath)\n\t\t\t\tcontinue',
		to: '\t\t\tif InStr(A_LoopFilePath, "\\adapters\\") || _AOPR_IsUiSource(A_LoopFilePath)\n\t\t\t\t|| RegExMatch(A_LoopFilePath, "\\\\core\\\\(?:crypto\\\\crypto|events\\\\(?:boot_clock|timer_scheduler)|lifecycle\\\\driver_control)\\.ahk$")\n\t\t\t\tcontinue'
	},
	{
		// The input probe's child drops the probe's relative includes, which named
		// only adapters/ until S03 moved its clock to core/events: any relative
		// include is the probe's own, and the count stays its two.
		file: repoPaths.expand(
			'{ergoptia.windows}/tests/unit/infra/input_probe/test_input_probe_rival_owner.ahk'
		),
		moves: 'windows/adapters/boot_clock.ahk',
		from: '\tBody := RegExReplace(Body, "m)^#Include\\s+\\.\\./adapters/\\S+\\R", "", &RelativeIncludes)',
		to: '\tBody := RegExReplace(Body, "m)^#Include\\s+\\.\\./\\S+\\R", "", &RelativeIncludes)'
	},
	{
		// The same relative includes of the probe, in the entry owner's child.
		file: repoPaths.expand(
			'{ergoptia.windows}/tests/unit/infra/input_probe/test_input_probe_entry_owner.ahk'
		),
		moves: 'windows/adapters/boot_clock.ahk',
		from: '\tSource := RegExReplace(Source, "m)^#Include\\s+\\.\\./adapters/\\S+\\R", "")',
		to: '\tSource := RegExReplace(Source, "m)^#Include\\s+\\.\\./\\S+\\R", "")'
	},
	{
		// The port wiring check joins each Lua driver's file-system adapter with
		// the driver as a variable piece; S04 moves both to core/fs/adapters.
		file: repoPaths.expand('{tools.test}/test-file-system-port-wired.cjs'),
		moves: 'macos/adapters/file_system.lua',
		from: "\tpath.join(ROOT, 'apps', 'ergoptia', driver, 'adapters', 'file_system.lua')", // move-folder: history
		to: "\tpath.join(ROOT, 'apps', 'ergoptia', driver, 'core', 'fs', 'adapters', 'file_system.lua')" // move-folder: history
	},
	{
		// The hs.fs.dir guard exempts the one wrapper by its file stem; S04
		// renames macos/infra/fs_dir.lua to core/fs/engine/dir.lua.
		file: repoPaths.expand(
			'{ergoptia.macos}/tests/meta/lua_safety/test_fs_dir_iterator_contract.lua'
		),
		moves: 'macos/infra/fs_dir.lua',
		from: '\t\t\tif not path:find("fs_dir", 1, true) then',
		to: '\t\t\tif not path:find("/fs/engine/dir.lua", 1, true) then'
	},
	{
		// The staged driver root's folders, one argument per folder, for the
		// resolver copy S04 moves to core/fs/engine.
		file: repoPaths.expand(
			'{ergoptia.linux}/tests/unit/infra/config/test_paths_shared_root_layouts.lua'
		),
		moves: 'linux/infra/paths.lua',
		from: '\tmkdir_chain(FIXTURE_BASE, case, "ergopti", "infra")',
		to: '\tmkdir_chain(FIXTURE_BASE, case, "ergopti", "core", "fs", "engine")'
	},
	{
		// The comment naming the resolver's relative load path.
		file: repoPaths.expand(
			'{ergoptia.linux}/tests/unit/infra/config/test_paths_shared_root_layouts.lua'
		),
		moves: 'linux/infra/paths.lua',
		from: '\t\t-- both load infra/paths.lua as "./infra/paths.lua". The root it derived',
		to: '\t\t-- both load core/fs/engine/paths.lua as "./core/fs/engine/paths.lua". The root it derived'
	},
	{
		// The config migration's adapter identity vectors: synthetic sources
		// (a cwd of /r/linux, package roots under /usr/lib/ergopti) whose driver
		// adapter S04 moves to core/fs/adapters, inputs and answers alike.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/infra/config/test_config_migrate.lua'),
		moves: 'linux/adapters/file_system.lua',
		from: '\t\t\t{ "@./adapters/file_system.lua", "/r/linux", "@/r/linux/adapters/file_system.lua" },',
		to: '\t\t\t{ "@./core/fs/adapters/file_system.lua", "/r/linux", "@/r/linux/core/fs/adapters/file_system.lua" },'
	},
	{
		// The same vectors, continued.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/infra/config/test_config_migrate.lua'),
		moves: 'linux/adapters/file_system.lua',
		from: '\t\tlocal before = sibling("@./adapters/file_system.lua", "linux/adapters/file_system.lua",',
		to: '\t\tlocal before = sibling("@./core/fs/adapters/file_system.lua", "linux/core/fs/adapters/file_system.lua",'
	},
	{
		// The same vectors, continued.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/infra/config/test_config_migrate.lua'),
		moves: 'linux/adapters/file_system.lua',
		from: '\t\t\thelpers.assert_eq(sibling("@./adapters/file_system.lua", "macos/adapters/file_system.lua",',
		to: '\t\t\thelpers.assert_eq(sibling("@./core/fs/adapters/file_system.lua", "macos/core/fs/adapters/file_system.lua",'
	},
	{
		// The same vectors, continued.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/infra/config/test_config_migrate.lua'),
		moves: 'linux/adapters/file_system.lua',
		from: repoPaths.expand(
			'\t\thelpers.assert_eq(inside("@/repo/{ergoptia}/linux/adapters/file_system.lua", own_checkout, "linux"), true)\n\t\thelpers.assert_eq(inside("@/usr/lib/ergopti/adapters/file_system.lua", own_package, "linux"), true)\n\t\thelpers.assert_eq(inside("@/tmp/.mount_Ergo12/usr/lib/ergopti/adapters/file_system.lua", own_appimage, "linux"), true)\n\t\thelpers.assert_eq(inside("@/tmp/elsewhere/adapters/file_system.lua", own_package, "linux"), false,'
		),
		to: repoPaths.expand(
			'\t\thelpers.assert_eq(inside("@/repo/{ergoptia}/linux/core/fs/adapters/file_system.lua", own_checkout, "linux"), true)\n\t\thelpers.assert_eq(inside("@/usr/lib/ergopti/core/fs/adapters/file_system.lua", own_package, "linux"), true)\n\t\thelpers.assert_eq(inside("@/tmp/.mount_Ergo12/usr/lib/ergopti/core/fs/adapters/file_system.lua", own_appimage, "linux"), true)\n\t\thelpers.assert_eq(inside("@/tmp/elsewhere/core/fs/adapters/file_system.lua", own_package, "linux"), false,'
		)
	},
	{
		// The same vectors, continued.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/infra/config/test_config_migrate.lua'),
		moves: 'linux/adapters/file_system.lua',
		from: repoPaths.expand(
			'\t\thelpers.assert_eq(inside("@/repo/{ergoptia}/macos/adapters/file_system.lua", own_checkout, "linux"), false)'
		),
		to: repoPaths.expand(
			'\t\thelpers.assert_eq(inside("@/repo/{ergoptia}/macos/core/fs/adapters/file_system.lua", own_checkout, "linux"), false)'
		)
	},
	{
		// The serve-command receiving test copies the shared Python the emitted
		// command loads; S01 splits _shared/python into the ai and network
		// features, so the one source folder becomes the two it lands in.
		file: repoPaths.expand(
			'{tools}/diagnostics/macos/ollama/macos_ollama_serve_command_receiving_test.py'
		),
		empties: '_shared/python',
		from: repoPaths.expand('                "{ergoptia}/src/_shared/python",'),
		to: repoPaths.expand(
			'                "{ergoptia}/src/_shared/ai/adapters/python",\n                "{ergoptia}/src/_shared/core/network/adapters",'
		)
	},
	{
		// The bundle guard's needle for the daemon authority's shared load: the
		// longer path no longer fits the Python line, and the formatter breaks
		// the expression before its operator, as the needle now spells it.
		file: repoPaths.expand('{tools.test}/test-macos-bundle-payload.cjs'),
		empties: '_shared/python',
		from: `'Path(__file__).absolute().parents[2] / "_shared/python/managed_ollama_daemon_authority.py"'`,
		to: `'Path(__file__).absolute().parents[2]\\n    / "_shared/ai/adapters/python/managed_ollama_daemon_authority.py"'`
	},
	{
		// The sourcing gate's self-test sources the identifiers from a synthetic
		// script three folders below _shared, which no move carries along.
		file: repoPaths.expand('{tools.test}/test-shell-identifiers-sourcing.cjs'),
		moves: '_shared/data/identifiers.sh',
		from: `'. "$SCRIPT_DIR/../../../data/identifiers.sh"',`, // move-folder: history
		to: `'. "$SCRIPT_DIR/../../../core/text/data/identifiers.sh"',` // move-folder: history
	},
	{
		// The shared helper ratchet scans the production Lua of _shared/lua but
		// its tests. The root switch widens the scan to _shared, whose test tree
		// (tests/lua and the fixtures beside it) it must skip whole.
		file: repoPaths.expand('{tools.test}/test-shared-lua-helpers-single-use.cjs'),
		empties: '_shared/lua',
		from: "{ dir: '_shared/lua', excluded: '_shared/lua/test/', minFiles: 200 }",
		to: "{ dir: '_shared', excluded: '_shared/tests/', minFiles: 200 }"
	},
	// The port compliance gate reads the AHK adapters of windows/adapters. S02
	// moves the crypto adapter to windows/core/crypto, and the folder's nearest
	// new home is the driver root, whose top level holds no adapter: the gate
	// reads both homes instead.
	{
		file: repoPaths.expand('{tools.test}/test-port-compliance.cjs'),
		moves: 'windows/adapters/crypto.ahk',
		from: repoPaths.expand(
			"const AHK_ADAPTERS_DIR = path.join(ROOT, '{ergoptia.windows}/adapters');"
		),
		to:
			'const AHK_ADAPTERS_DIRS = [\n' +
			repoPaths.expand("\tpath.join(ROOT, '{ergoptia.windows}/adapters'),\n") +
			repoPaths.expand("\tpath.join(ROOT, '{ergoptia.windows}/core/crypto')\n") +
			'];'
	},
	{
		file: repoPaths.expand('{tools.test}/test-port-compliance.cjs'),
		moves: 'windows/adapters/crypto.ahk',
		from:
			'const ahkFiles = fs\n' +
			'\t.readdirSync(AHK_ADAPTERS_DIR)\n' +
			"\t.filter((f) => f.endsWith('.ahk'))\n" +
			'\t.map((f) => path.join(AHK_ADAPTERS_DIR, f));',
		to:
			'const ahkFiles = AHK_ADAPTERS_DIRS.flatMap((dir) =>\n' +
			'\tfs\n' +
			'\t\t.readdirSync(dir)\n' +
			"\t\t.filter((f) => f.endsWith('.ahk'))\n" +
			'\t\t.map((f) => path.join(dir, f))\n' +
			');'
	},
	{
		file: repoPaths.expand('{tools.test}/test-port-compliance.cjs'),
		moves: 'windows/adapters/crypto.ahk',
		from:
			'\tconst adapterFile = path.join(\n' +
			'\t\tAHK_ADAPTERS_DIR,\n' +
			"\t\tpascalToUpperSnake(portName).toLowerCase() + '.ahk'\n" +
			'\t);',
		to:
			'\tconst adapterName = pascalToUpperSnake(portName).toLowerCase();\n' +
			'\tconst adapterFile =\n' +
			'\t\tAHK_ADAPTERS_DIRS.map((dir) => path.join(dir, `${adapterName}.ahk`)).find((f) =>\n' +
			'\t\t\tfs.existsSync(f)\n' +
			'\t\t) || path.join(AHK_ADAPTERS_DIRS[0], `${adapterName}.ahk`);'
	},
	{
		// windows/platform was never in the convention lint's scan; S28 moves this
		// file into keyboard/engine, which is, and its banner was never balanced.
		// The fix lands with the move, so the cohort receipt pinning it is
		// requalified there.
		file: repoPaths.expand('{ergoptia.windows}/platform/remap/altgr_criteria.ahk'),
		moves: 'windows/platform/remap/altgr_criteria.ahk',
		from: '; ==============================================\n; ==============================================\n; ======= 1/ AltGr tap-hold owner criteria =====\n; ==============================================\n; ==============================================\n',
		to: '; ================================================\n; ================================================\n; ======= 1/ AltGr tap-hold owner criteria =======\n; ================================================\n; ================================================\n'
	},
	{
		// windows/platform was never in the convention lint's scan; S28 moves this
		// file into keyboard/engine, which is, and its first section followed
		// #Requires with no blank line. The fix lands with the move, so the cohort
		// receipt pinning it is requalified there.
		file: repoPaths.expand('{ergoptia.windows}/platform/remap/one_shot_shift.ahk'),
		moves: 'windows/platform/remap/one_shot_shift.ahk',
		from: '#Requires AutoHotkey v2.0\n; ====',
		to: '#Requires AutoHotkey v2.0\n\n\n\n\n\n; ===='
	},
	{
		// windows/platform was never in the convention lint's scan; S34 moves this
		// file into tap_hold/engine, which is, and one section had four blank lines
		// before it. The fix lands with the move, so the cohort receipt pinning it
		// is requalified there.
		file: repoPaths.expand('{ergoptia.windows}/platform/remap/tap_hold_loader.ahk'),
		moves: 'windows/platform/remap/tap_hold_loader.ahk',
		from: '\treturn Resolved\n}\n\n\n\n\n; =========================================',
		to: '\treturn Resolved\n}\n\n\n\n\n\n; ========================================='
	},
	{
		// windows/platform was never in the convention lint's scan; S34 moves this
		// file into tap_hold/engine, which is, and its first section followed the
		// includes with one blank line. The fix lands with the move, so the cohort
		// receipt pinning it is requalified there.
		file: repoPaths.expand('{ergoptia.windows}/platform/remap/tap_hold_writer.ahk'),
		moves: 'windows/platform/remap/tap_hold_writer.ahk',
		// Anchored after the include, which earlier steps respell.
		from: 'native_number.ahk\n\n; ===========================\n; ======',
		to: 'native_number.ahk\n\n\n\n\n\n; ===========================\n; ======'
	},
	{
		// The neutral category's expected tail names the bundled hotstrings
		// root by its last folder; S01 makes that root hotstrings/data/catalogue.
		// No file has the tail, so no path rule can follow it.
		file: repoPaths.expand(
			'{ergoptia.windows}/tests/unit/modules/hotstrings/catalogue/test_hotstring_language_packs.ahk'
		),
		moves: '_shared/modules/hotstrings/_index.toml',
		from: 'AssertTrue(SubStr(Neutral, -StrLen("\\hotstrings\\autocorrection.toml")) == "\\hotstrings\\autocorrection.toml",',
		to: 'AssertTrue(SubStr(Neutral, -StrLen("\\catalogue\\autocorrection.toml")) == "\\catalogue\\autocorrection.toml",'
	},
	{
		// The section order vectors name a bundled file by its tail under the
		// shared hotstrings root, which S01 moves to hotstrings/data/catalogue.
		// The folder alone would read as the driver's own modules/hotstrings.
		file: repoPaths.expand(
			'{ergoptia.windows}/tests/unit/infra/config/scope/test_hotstring_category_scope.ahk'
		),
		moves: '_shared/modules/hotstrings/_index.toml',
		from: 'Wanted := "\\modules\\hotstrings\\" . (Vector',
		to: 'Wanted := "\\hotstrings\\data\\catalogue\\" . (Vector'
	},
	{
		// The source contract test pins the clock evidence's expression as text;
		// S38 moves the fixture into tests/support/core, and the expression
		// follows it there (MAC + '...' is rewritten in the evidence itself).
		file: repoPaths.expand('{tools.test}/test-native-pac-source-contract.cjs'),
		moves: 'macos/tests/support/native_http_fixture_main.swift',
		from: "(MAC + 'tests/support/native_http_fixture_main.swift',)",
		to: "(MAC + 'tests/support/core/native_http_fixture_main.swift',)"
	},
	{
		// The manifest reader climbs one named folder per level to its driver;
		// S19 moves it from infra/ into menu/engine/, one level deeper.
		file: repoPaths.expand('{ergoptia.macos}/infra/manifest_reader.lua'),
		moves: 'macos/infra/manifest_reader.lua',
		from: 'local infra_dir = NativePath.dirname(source) or source\nlocal driver_dir = NativePath.dirname(infra_dir) or infra_dir',
		to: 'local engine_dir = NativePath.dirname(source) or source\nlocal feature_dir = NativePath.dirname(engine_dir) or engine_dir\nlocal driver_dir = NativePath.dirname(feature_dir) or feature_dir'
	},
	{
		// The manifest reader climbs one named folder per level to its driver;
		// S19 moves it from infra/ into menu/engine/, one level deeper.
		file: repoPaths.expand('{ergoptia.linux}/infra/manifest_reader.lua'),
		moves: 'linux/infra/manifest_reader.lua',
		from: 'local infra_dir = NativePath.dirname(source) or source\nlocal driver_dir = NativePath.dirname(infra_dir) or infra_dir',
		to: 'local engine_dir = NativePath.dirname(source) or source\nlocal feature_dir = NativePath.dirname(engine_dir) or engine_dir\nlocal driver_dir = NativePath.dirname(feature_dir) or feature_dir'
	},
	{
		// The lease helper finds its driver by the names of the folders it sits
		// in; S28 moves it from platform/remap to keyboard/adapters/karabiner.
		file: repoPaths.expand('{ergoptia.macos}/platform/remap/lease_helper.lua'),
		moves: 'macos/platform/remap/lease_helper.lua',
		from: '\tlocal remap = NativePath.dirname(source)\n\tlocal platform = remap and NativePath.basename(remap) == "remap" and NativePath.dirname(remap) or nil\n\tif not platform or NativePath.basename(platform) ~= "platform" then return nil end\n\treturn NativePath.dirname(platform)',
		to: '\tlocal karabiner = NativePath.dirname(source)\n\tlocal adapters = karabiner and NativePath.basename(karabiner) == "karabiner" and NativePath.dirname(karabiner) or nil\n\tlocal keyboard = adapters and NativePath.basename(adapters) == "adapters" and NativePath.dirname(adapters) or nil\n\tif not keyboard or NativePath.basename(keyboard) ~= "keyboard" then return nil end\n\treturn NativePath.dirname(keyboard)'
	},
	{
		// The webview manager finds its driver by the folder it sits in; S12
		// moves it from ui/ to core/ui/ui/, two levels deeper.
		file: repoPaths.expand('{ergoptia.linux}/ui/webview_manager.lua'),
		moves: 'linux/ui/webview_manager.lua',
		from: '\tif NativePath.basename(src) ~= "ui" then return "." end\n\treturn NativePath.dirname(src) or "."',
		to: '\tif NativePath.basename(src) ~= "ui" then return "." end\n\tlocal feature = NativePath.dirname(src) or ""\n\tif NativePath.basename(feature) ~= "ui" then return "." end\n\tlocal core = NativePath.dirname(feature) or ""\n\tif NativePath.basename(core) ~= "core" then return "." end\n\treturn NativePath.dirname(core) or "."'
	},
	{
		// The remap core reads the keyboard data beside it; S28 moves the core
		// into keyboard/engine and the data into keyboard/data.
		file: repoPaths.expand('{ergoptia.macos}/platform/remap/init.lua'),
		moves: 'macos/platform/remap/data/tap_hold_keys.json',
		from: 'or "./") .. "data/"',
		to: 'or "./") .. "../data/"'
	},
	{
		// The tap-hold file reads the same data from platform/remap until S34
		// moves it to tap_hold/engine, as deep: both reach keyboard/data alike.
		file: repoPaths.expand('{ergoptia.macos}/platform/remap/tap_hold_file.lua'),
		moves: 'macos/platform/remap/data/tap_hold_keys.json',
		from: 'or "./") .. "data/"',
		to: 'or "./") .. "../../keyboard/data/"'
	},
	{
		// The tray source reader read every section from ui/menu/; the sections
		// leave it for their features from S18 on, so it finds each by name.
		file: repoPaths.expand('{ergoptia.linux}/tests/helpers.lua'),
		moves: 'linux/ui/menu/menu_configuration.lua',
		from: '\tlocal directory = M.driver_root() .. "/ui/menu/"\n\tlocal function read(name)\n\t\tlocal handle = assert(io.open(directory .. name .. ".lua", "rb"))\n\t\tlocal text = assert(handle:read("*a"))\n\t\tassert(handle:close())\n\t\treturn text\n\tend\n\t-- A part may bind another part (the dialogs), which the root no longer names.\n\tlocal texts, seen, index = { read("builder") }, {}, 1\n\twhile texts[index] do\n\t\tfor name in texts[index]:gmatch(\'require%("ui%.menu%.(menu_[a-z_]+)"%)\') do\n\t\t\tif not seen[name] then\n\t\t\t\tseen[name] = true\n\t\t\t\ttexts[#texts + 1] = read(name)\n\t\t\tend\n\t\tend',
		to: '\tlocal root = M.driver_root()\n\tlocal search = root .. "/?.lua;" .. root .. "/?/init.lua"\n\tlocal function read(path)\n\t\tlocal handle = assert(io.open(path, "rb"))\n\t\tlocal text = assert(handle:read("*a"))\n\t\tassert(handle:close())\n\t\treturn text\n\tend\n\t-- A part may bind another part (the dialogs), which the root no longer names.\n\t-- The sections live in their features\' folders: each is found by its module\n\t-- name; a menu module outside the driver (a shared one) is not a section.\n\tlocal texts, seen, index = { read(assert(package.searchpath("ui.menu.builder", search))) }, {}, 1\n\twhile texts[index] do\n\t\tfor name in texts[index]:gmatch(\'require%("([%w_%.]*menu[%w_%.]*)"%)\') do\n\t\t\tlocal path = not seen[name] and package.searchpath(name, search)\n\t\t\tseen[name] = true\n\t\t\tif path then texts[#texts + 1] = read(path) end\n\t\tend'
	},
	{
		// The flush bridge test names each dashboard bridge by its app folder;
		// S30 moves both under metrics/ui.
		file: repoPaths.expand('{ergoptia.linux}/tests/unit/ui/metrics/test_metrics_flush_bridge.lua'),
		moves: 'linux/ui/metrics_apps/bridge.lua',
		from: 'H.load_module("ui." .. app .. ".bridge")',
		to: 'H.load_module("metrics.ui." .. app .. ".bridge")'
	},
	{
		// The native HTTP worker's historical whole-source pin names the bundled
		// proxy policy at its first place; S01 moves the policy, so the reader
		// spells it back there before every pinned projection.
		file: repoPaths.expand('{tools.test}/macos_native_http_receiving_facts_test.py'),
		moves: '_shared/modules/network/proxy_policy.json',
		from: 'def worker_source():\n    """Read the worker with the newest reviewed layer peeled, as every historical pin expects."""\n    return managed_lookup_stage_projection(\n        route_kind_observation_projection(WORKER.read_text(encoding="utf-8"))\n    )\n',
		to: repoPaths.expand(
			'# The structure migration moved the bundled proxy policy into the network\n# feature; every historical pin names its first place.\nSTRUCTURE_MOVE_INVERSE = (\n    (\n        "Contents/Resources/{ergoptia}/_shared/core/network/data/proxy_policy.json",\n        "Contents/Resources/{ergoptia}/_shared/modules/network/proxy_policy.json",\n    ),\n)\n\n\ndef structure_move_projection(source):\n    """Spell each moved resource at its historical place, exactly once."""\n    for new, old in STRUCTURE_MOVE_INVERSE:\n        if source.count(new) != 1 or old in source:\n            raise ValueError("Structure move projection refused")\n        source = source.replace(new, old, 1)\n    return source\n\n\ndef worker_source():\n    """Read the worker with the newest reviewed layer peeled, as every historical pin expects."""\n    return managed_lookup_stage_projection(\n        route_kind_observation_projection(\n            structure_move_projection(WORKER.read_text(encoding="utf-8"))\n        )\n    )\n'
		)
	},
	{
		// The installed network fixture stages two shared modules under _shared/lua;
		// S01 sends them to folders of different depths, which it must create.
		file: repoPaths.expand('{tools.test}/test-linux-network-runtime.cjs'),
		moves: '_shared/lua/json.lua',
		from: "\t\tfs.mkdirSync(path.join(shared, 'lua'), { recursive: true });\n\t\tfs.mkdirSync(cwd);\n\t\tfor (const name of ['runtime_probe.lua', 'native_proxy_runtime.lua'])\n\t\t\tfs.copyFileSync(\n\t\t\t\tpath.join(ROOT, DRIVER, 'platform/network', name),\n\t\t\t\tpath.join(driver, 'platform/network', name)\n\t\t\t);\n\t\tfs.copyFileSync(path.join(ROOT, SHARED, 'lua/json.lua'), path.join(shared, 'lua/json.lua'));\n\t\tfs.mkdirSync(path.join(shared, 'lua/compat'));\n\t\tfs.copyFileSync(\n\t\t\tpath.join(ROOT, SHARED, 'lua/compat/utf8.lua'),\n\t\t\tpath.join(shared, 'lua/compat/utf8.lua')\n\t\t);",
		to: "\t\tfs.mkdirSync(shared, { recursive: true });\n\t\tfs.mkdirSync(cwd);\n\t\tfor (const name of ['runtime_probe.lua', 'native_proxy_runtime.lua'])\n\t\t\tfs.copyFileSync(\n\t\t\t\tpath.join(ROOT, DRIVER, 'platform/network', name),\n\t\t\t\tpath.join(driver, 'platform/network', name)\n\t\t\t);\n\t\t// Each shared module is staged under its own folder, whatever its depth.\n\t\tfor (const name of ['core/text/engine/json.lua', 'core/lifecycle/engine/compat/utf8.lua']) {\n\t\t\tfs.mkdirSync(path.dirname(path.join(shared, name)), { recursive: true });\n\t\t\tfs.copyFileSync(path.join(ROOT, SHARED, name), path.join(shared, name));\n\t\t}"
	},
	{
		// The launcher test climbs from the locales folder to _shared by count;
		// S01 moves the locales two levels deeper, into core/i18n/data.
		file: repoPaths.expand(
			'{ergoptia.macos}/launcher/Tests/ErgoptiPlusTests/CatalogUpdateUserDriverTests.swift'
		),
		moves: '_shared/data/locales/en.json',
		from: '\t\tlet manifestURL = URL(fileURLWithPath: localesDirectory)\n\t\t\t.deletingLastPathComponent().deletingLastPathComponent()\n\t\t\t.appendingPathComponent("ui/apps.manifest.json")',
		to: '\t\tlet manifestURL = URL(fileURLWithPath: localesDirectory)\n\t\t\t.deletingLastPathComponent().deletingLastPathComponent()\n\t\t\t.deletingLastPathComponent().deletingLastPathComponent()\n\t\t\t.appendingPathComponent("ui/apps.manifest.json")'
	},
	{
		// The XI2 receiver derives the shared Lua root from the logger shim's
		// path; S01 moves the shim to core/logger/engine under _shared itself.
		file: repoPaths.expand('{ergoptia.linux}/tests/hardware/xi2_luajit_receiver.lua'),
		moves: '_shared/lua/logger/shim.lua',
		from: 'logger_source:match("^(.*)/logger/shim%.lua$")',
		to: 'logger_source:match("^(.*)/core/logger/engine/shim%.lua$")'
	},
	{
		// The ledger's family contracts leave one folder for two, and lose the
		// name prefixes that told them from their neighbours there.
		file: repoPaths.expand('{tools.test}/test-contract-vector-ledger.cjs'),
		moves: '_shared/lua/test/menu_numbered_caption_contract.lua',
		from: "const FAMILY = [[['lua', 'test'], /^(config_scope|toml_|menu_)/]];",
		to:
			'const FAMILY = [\n' +
			"\t[['tests', 'lua', 'menu'], /^(?!feature_notice_contract)/],\n" +
			"\t[['tests', 'lua', 'settings'], /^(scope_(?!owner_|sparse_)|toml_)/]\n" +
			'];'
	},
	{
		// The package setup fixture makes the folder it copies the identifiers
		// into; _shared/data scatters, and its nearest home (_shared) is not
		// where the identifiers land.
		file: repoPaths.expand('{tools.test}/test-linux-package-setup.cjs'),
		moves: '_shared/data/identifiers.sh',
		from: "fs.mkdirSync(path.join(bundle, '_shared/data'), { recursive: true });",
		to: "fs.mkdirSync(path.join(bundle, '_shared/core/text/data'), { recursive: true });"
	},
	{
		// The locale is found relative to the page under test, a variable
		// the scan cannot evaluate.
		file: repoPaths.expand('{tools.test}/support/metrics-apps-page.cjs'),
		empties: '_shared/data/locales',
		from: "path.resolve(path.dirname(page), '../../data/locales/fr.json')",
		to: "path.resolve(path.dirname(page), '../../core/i18n/data/locales/fr.json')"
	},
	// The Windows bundle excludes three shared folders whole. S01 scatters
	// them, and their nearest new folder (_shared itself) would exclude every
	// shared file: each glob lists the new homes of exactly what it matched.
	{
		file: repoPaths.expand('{tools.build}/windows/windows_bundle_manifest.json'),
		empties: '_shared/core/config_schema',
		from: repoPaths.expand('"globs": ["{ergoptia}/src/_shared/core/**"],'),
		to:
			repoPaths.expand('"globs": [\n\t\t\t\t"{ergoptia}/src/_shared/core/features.json",\n') +
			repoPaths.expand('\t\t\t\t"{ergoptia}/src/_shared/core/ports/**",\n') +
			repoPaths.expand('\t\t\t\t"{ergoptia}/src/_shared/core/text/data/domain/**",\n') +
			repoPaths.expand('\t\t\t\t"{ergoptia}/src/_shared/settings/data/config_schema/**"\n\t\t\t],')
	},
	{
		file: repoPaths.expand('{tools.build}/windows/windows_bundle_manifest.json'),
		empties: '_shared/modules',
		from: repoPaths.expand('"globs": ["{ergoptia}/src/_shared/modules/**/*.js"],'),
		to:
			repoPaths.expand('"globs": [\n\t\t\t\t"{ergoptia}/src/_shared/core/network/data/*.js",\n') +
			repoPaths.expand('\t\t\t\t"{ergoptia}/src/_shared/core/ui/data/tooltip/*.js",\n') +
			'\t\t\t\t"' +
			repoPaths.rel('updater', 'data/*.js') +
			'"\n\t\t\t],'
	},
	{
		// The shared Lua root becomes _shared itself; its one non-Lua file
		// keeps its exclusion, and **/*.lua covers the rest.
		file: repoPaths.expand('{tools.build}/windows/windows_bundle_manifest.json'),
		empties: '_shared/lua',
		from: repoPaths.expand('"globs": ["{ergoptia}/src/_shared/lua/**", "**/*.lua"],'),
		to: repoPaths.expand(
			'"globs": ["**/*.lua", "{ergoptia}/src/_shared/keyboard/engine/chord/vectors.json"],'
		)
	},
	{
		// The standalone layout editor fetches its Lua sources from the shared
		// Lua root, spelled as a URL relative to the page: now _shared itself.
		file: repoPaths.rel('lab.ui', 'layout_editor/standalone.js'),
		empties: '_shared/lua',
		from: "const LUA_ROOT = new URL('../../lua/', location.href);",
		to: "const LUA_ROOT = new URL('../../', location.href);"
	},
	{
		// verify-change's cross-driver contracts were the specifications under
		// _shared/core; their nearest new folder (_shared) would make every
		// shared file one, selecting every suite. The new homes of exactly them.
		file: repoPaths.expand('{tools.test}/verify-change.cjs'),
		empties: '_shared/core/config_schema',
		from: repoPaths.expand("\t\tf.startsWith('{ergoptia}/src/_shared/core/') ||\n"),
		to:
			repoPaths.expand("\t\tf === '{ergoptia}/src/_shared/core/features.json' ||\n") +
			repoPaths.expand("\t\tf.startsWith('{ergoptia}/src/_shared/core/ports/') ||\n") +
			repoPaths.expand("\t\tf.startsWith('{ergoptia}/src/_shared/core/text/data/domain/') ||\n") +
			repoPaths.expand(
				"\t\tf.startsWith('{ergoptia}/src/_shared/settings/data/config_schema/') ||\n"
			)
	},
	{
		// The gate coverage test probes a contract under each of those trees;
		// _shared/core becomes a feature folder, its contracts are the ports.
		file: repoPaths.expand('{tools.test}/test-shared-lua-gate-coverage.cjs'),
		empties: '_shared/core/config_schema',
		from: "for (const tree of ['core', 'tests']) {",
		to: "for (const tree of ['core/ports', 'tests']) {"
	},
	{
		// The Go sources join the native folder, which the pattern above
		// already excludes (the edit holds the new spelling of both).
		file: repoPaths.expand('{tools.build}/macos/macos-bundle-manifest.json'),
		empties: '_shared/go',
		from: '"ergopti_plus/_shared/native/**",\n\t\t\t\t"ergopti_plus/_shared/go/**"',
		to: '"ergopti_plus/_shared/core/network/native/**"'
	},
	{
		// The shared test contracts join the shared test tree, which the
		// pattern above already excludes.
		file: repoPaths.expand('{tools.build}/macos/macos-bundle-manifest.json'),
		empties: '_shared/lua',
		from: '"ergopti_plus/_shared/tests/**",\n\t\t\t\t"ergopti_plus/_shared/lua/test/**",',
		to: '"ergopti_plus/_shared/tests/**",'
	},
	{
		file: repoPaths.expand('{tools.build}/windows/windows_bundle_manifest.json'),
		empties: '_shared/python',
		from: repoPaths.expand('"{ergoptia}/src/_shared/python/**",'),
		to: repoPaths.expand('"{ergoptia}/src/_shared/ai/adapters/python/**",')
	}
];

/**
 * Files whose path literals are synthetic coordinates, not references to the
 * tree: a fake source root (@C:/repo/shared/config_migrate.lua) that a
 * lexical owner normalizes, compares or derives siblings from. Rewriting some
 * of them to the new layout breaks the arithmetic between the others, and
 * none of them names a file of the repository.
 */
const SYNTHETIC_PATHS = [
	{
		file: repoPaths.expand('{ergoptia}/src/_shared/lua/test/module_source_identity_contract.lua'),
		why: 'module_source_identity.sibling() derives one fake source from another'
	}
];

/**
 * Tools that name Lua modules in their own tables, compared against the
 * require sites they parse (a menu delegation map keyed by module name):
 * every quoted name of a moved module in them is a module name.
 */
/**
 * Text that describes something already published or already run: a
 * released package's payload, a receipt of a past proof. Its paths name the
 * layout of that artifact, not of the tree, so no step rewrites them (v1.0.9
 * still extracts _shared/core/config_schema/migrations.toml; S01 respelled it
 * and Windows Install and launch failed). An entry names a whole file, every
 * file under a prefix, or the regions of a file a pattern matches.
 */
/**
 * The README markers a step writes (Convention P: every driver ships every
 * platform/ sub-folder; one with nothing to put there explains the mechanism
 * it uses instead). A step that moves `moves` into a platform domain writes
 * each listed marker of the drivers without that domain, from its authored
 * source under {tools}/audit/structure/markers/.
 * @type {{moves: string, file: string}[]}
 */
const PLATFORM_MARKERS = [
	{
		moves: 'linux/desktop_focus/gnome/metadata.json',
		file: 'macos/platform/desktop_focus/README.md'
	},
	{
		moves: 'linux/desktop_focus/gnome/metadata.json',
		file: 'windows/platform/desktop_focus/README.md'
	},
	{
		moves: 'windows/native/nav_event_owner/nav_event_owner.c',
		file: 'macos/platform/native/README.md'
	},
	{
		moves: 'windows/native/nav_event_owner/nav_event_owner.c',
		file: 'linux/platform/native/README.md'
	}
];

const PUBLISHED_RECORDS = [
	{
		file: repoPaths.expand('{tools.test}/fixtures/windows-upgrade-prior.json'),
		why: 'the v1.0.9 release, its asset and the paths its bundle extracts'
	},
	{
		file: repoPaths.expand('{tools.test}/test-compiled-save-upgrade.cjs'),
		region: /extracted_assets: \[[\s\S]*?\n\t+\]/g,
		why: 'the released payload the compiled upgrade pins'
	},
	{
		file: repoPaths.expand('{tools.build}/linux/add-linux-legacy-update-probes.sh'),
		why: 'the paths the Linux updaters released before the structure move probe'
	},
	{
		file: repoPaths.expand('{tools.test}/test-linux-legacy-update-probes.cjs'),
		why: 'the staged-tree checks of the released v1.0.9 and v1.0.10-dev.175 updaters'
	},
	{
		prefix: repoPaths.expand('{ergoptia.linux}/tests/hardware/desktop/receipts/'),
		why: 'receipts of past hardware runs at a named base commit'
	}
];

const MODULE_NAME_FILES = [
	{
		file: repoPaths.expand('{tools.lib}/menu/linux-menu-parts.cjs'),
		why: 'PART_MODULES and ROOT_LOG name the Linux tray root and its part modules'
	},
	{
		file: repoPaths.expand('{tools.lib}/menu/menu-native-root-binding.cjs'),
		why: 'its imported() checks name the modules the macOS tray root and badge import'
	},
	{
		file: repoPaths.expand('{tools.lib}/menu/menu-native-root-binding-predecessor.cjs'),
		why: 'its imported() checks name the modules of the frozen predecessor root, as its fixture spells them'
	},
	{
		file: repoPaths.expand('{tools.test}/test-linux-portable-commands.cjs'),
		why: 'LUA_LAUNCHERS is keyed by the module names of the Linux launchers it scans'
	},
	{
		file: repoPaths.expand('{tools.lib}/menu/menu-shared-delegation.cjs'),
		why: 'MODULES and its comparisons name the shared menu modules a driver delegates to'
	},
	{
		file: repoPaths.expand('{tools.lib}/menu/menu-native-llm-parent-binding.cjs'),
		why: 'its imports tables name the modules a Linux menu part requires'
	},
	{
		file: repoPaths.expand('{tools.lib}/menu/menu-hotstring-language-binding.cjs'),
		why: 'its imports table names the modules the hotstring language menu requires'
	},
	{
		file: repoPaths.rel('lab.ui', 'layout_editor/lua_runner.js'),
		why: 'MODULES lists the shared Lua modules the page loads into fengari, in load order'
	},
	{
		file: repoPaths.expand('{tools.lib}/drivers/config-key-tokens.cjs'),
		why: "it collapses require('config_keys').KEY.X by comparing the module's name"
	},
	{
		file: repoPaths.expand('{tools.test}/test-layouts-defaults-single-source.cjs'),
		why: 'it compares a parsed require argument with the layout registry module'
	}
];

// Tools that name a shared module's method by the record name the menu
// delegation builds, '<module>.<method>': the module part follows the module.
const MODULE_MEMBER_FILES = [
	{
		file: repoPaths.expand('{tools.test}/test-menu-shared-delegation.cjs'),
		why: 'it asserts the record names delegatedMenuSources builds from MODULES'
	},
	{
		file: repoPaths.expand('{tools.test}/test-menu-manifest.cjs'),
		why: 'it finds the magic key source rows by their delegated record name'
	}
];

// Pins of a value derived from a file rather than of its bytes. repin.cjs
// re-derives each one: the derivation must reproduce the pin from the
// pre-step bytes, or the step stops, so an entry cannot fall behind its test.
// `derive(source, holder, lib, sourcePath)` gets the source file and the pin
// holder as text, `lib(path)` loads a module of the tree being measured, and
// `sourcePath` is the source's absolute path in that tree.
const DERIVED_PINS = [
	{
		file: repoPaths.expand('{tools.test}/fixtures/personal-section-owner-counterexamples.cjs'),
		source: repoPaths.expand('{ergoptia.macos}/ui/menu/menu_hotstrings_custom.lua'),
		why:
			'it pins the producer, read through the config-key source view, with its ' +
			'section row restored to ORIGINAL_SECTION_ROW',
		derive(raw, holder, lib) {
			const { expandConfigKeys } = lib(
				repoPaths.expand('{tools.lib}/drivers/config-key-tokens.cjs')
			);
			const source = expandConfigKeys(raw);
			const row = holder.match(/const ORIGINAL_SECTION_ROW = `([^`]*)`;/)[1];
			const start = '\n\t\t\t\tlocal ready = group_enabled';
			const end = '\n\t\t\t\ttarget[#target + 1] = row';
			const at = source.indexOf(start);
			const last = source.indexOf(end, at);
			if (at < 0 || last < 0) return null;
			const original = source.slice(0, at) + row + source.slice(last + end.length);
			return require('node:crypto').createHash('sha256').update(original).digest('hex');
		}
	},
	{
		// The Windows proxy relay manifest pins its sources: the Go pin, then
		// each source of the module by sorted relative path and SHA-256, as the
		// relay builder computes it. A step that rewrites only their comments,
		// the module path kept (apply-step.cjs GO_MODULE_PATH), builds the same
		// binary (checked with the pinned Go on S01), so the pin follows them.
		file: repoPaths.expand('{ergoptia.windows}/vendor/ergopti-proxy-relay.json'),
		source: repoPaths.expand('{ergoptia}/src/_shared/go/native_http/go.mod'),
		why: 'source_fingerprint is the identity of the relay sources the committed binary was built from',
		derive(_goMod, holder, _lib, goModPath) {
			const fs = require('node:fs');
			const path = require('node:path');
			const crypto = require('node:crypto');
			const sha = (b) => crypto.createHash('sha256').update(b).digest('hex');
			const module = path.dirname(goModPath);
			const sources = ['go.mod'];
			for (const directory of ['proxyrelay', 'cmd/ergopti-proxy-relay'])
				for (const name of fs.readdirSync(path.join(module, directory)))
					if (name.endsWith('.go') && !name.endsWith('_test.go'))
						sources.push(`${directory}/${name}`);
			let identity = `${JSON.parse(holder).go_version}\n`;
			for (const relative of sources.sort((a, b) => (a < b ? -1 : a > b ? 1 : 0)))
				identity += `${relative}\n${sha(fs.readFileSync(path.join(module, relative)))}\n`;
			return sha(Buffer.from(identity, 'utf8'));
		}
	},
	{
		// The navigation owner manifest pins its sources and recipe as the
		// builder's Get-SourceRecipeFingerprint computes them: each fingerprint
		// file by repository path and canonical-LF SHA-256, then the recipe. A
		// step moves the sources and rewrites only their comments and the
		// builder's paths; no __FILE__ and no debug record reach the /Brepro
		// DLL, and every Windows CI lane recompiles and tests the moved sources.
		file: repoPaths.expand('{ergoptia.windows}/vendor/ergopti_nav_owner.manifest.json'),
		source: repoPaths.expand('{tools.build}/windows/build_windows_nav_owner.ps1'),
		why: 'source_fingerprint_sha256 is the identity of the sources and recipe the tracked DLL was built from',
		derive(builder, holder, _lib, builderPath) {
			const fs = require('node:fs');
			const path = require('node:path');
			const crypto = require('node:crypto');
			const root = repoPaths.findRepoRoot(path.dirname(builderPath));
			const own = path.relative(root, builderPath).split(path.sep).join('/');
			// The folder is spelled out, or read from the paths manifest by its id.
			const dir = builder.match(
				/^\$sourceDir = Join-Path \$repoRoot (?:"([^"]+)"|\(Get-RepoRel -Id '([^']+)' -Child '([^']+)'\))$/m
			);
			if (!dir) return null;
			const sourceDir = dir[1] ? dir[1].split('\\').join('/') : repoPaths.rel(dir[2], dir[3]);
			// Recursive, as the builder's Get-ChildItem -Recurse: a component folder
			// (tray_icon/) is a build input like the rest.
			const files = fs
				.readdirSync(path.join(root, sourceDir), { withFileTypes: true, recursive: true })
				.filter((d) => d.isFile() && (/\.(c|h|def)$/.test(d.name) || d.name === 'CMakeLists.txt'))
				.map((d) =>
					path.posix.join(
						sourceDir,
						path
							.relative(path.join(root, sourceDir), path.join(d.parentPath, d.name))
							.split(path.sep)
							.join('/')
					)
				)
				.concat(own)
				.sort((a, b) => (a < b ? -1 : a > b ? 1 : 0));
			const manifest = JSON.parse(holder);
			// The builder rejects a manifest whose list differs from the tree's.
			if (JSON.stringify(manifest.fingerprint_files) !== JSON.stringify(files)) return null;
			const lines = ['ergopti-nav-owner-source-recipe-v1'];
			files.forEach((f, i) => {
				const text = fs
					.readFileSync(path.join(root, f), 'utf8')
					.replace(/^\uFEFF/, '')
					.replace(/\r\n?/g, '\n');
				lines.push(`input[${i}].path=${f}`);
				lines.push(
					`input[${i}].sha256=${crypto.createHash('sha256').update(text, 'utf8').digest('hex').toUpperCase()}`
				);
			});
			lines.push(`recipe.executable=${manifest.build_recipe.executable}`);
			manifest.build_recipe.arguments.forEach((a, i) => lines.push(`recipe.argument[${i}]=${a}`));
			return crypto
				.createHash('sha256')
				.update(`${lines.join('\n')}\n`, 'utf8')
				.digest('hex')
				.toUpperCase();
		}
	}
];

// Receipts designed to be immutable: the Windows cohort input frames and the
// pins of those frames. A step re-pins them only as an explicit
// requalification: repin.cjs reports every old→new pin with the file it
// follows, the runner writes them into the step's commit body, and a pin in
// them that no file of the step accounts for stops the step. The cohorts are
// then requalified on the real Windows PC.
const REQUALIFIED_PINS = [
	{
		file: repoPaths.expand(
			'{tools.ci}/windows/windows-key-combination-cohort-original-inputs.json'
		),
		why: 'the original key-combination cohort frame, read by its owner as --legacy-inputs'
	},
	{
		file: repoPaths.expand('{tools.test}/portable-control-inputs.json'),
		why: 'the portable control inputs of the key-combination cohort'
	},
	{
		file: repoPaths.expand('{tools.ci}/windows/prepare_windows_key_combination_cohort_inputs.py'),
		why: 'LEGACY_SHA pins the original key-combination frame'
	},
	{
		file: repoPaths.expand('{tools.test}/test_windows_key_combination_source_roster.py'),
		why: 'OLD and HELPER pin the original frame and the cohort runner'
	}
];

// Files whose [detection.<driver>.…] sections key paths relative to that
// driver ("modules/llm/" = macos/modules/llm under [detection.macos.ollama]),
// never to the shared tree the file lives in.
const DRIVER_SECTION_FILES = [
	{
		file: repoPaths.expand('{ergoptia}/src/_shared/modules/features/requirements.toml'),
		why: 'the owner and plumbing selectors of each driver are folders or file prefixes of that driver'
	}
];

module.exports = {
	PLATFORM_MARKERS,
	DRIVER_SECTION_FILES,
	REQUALIFIED_PINS,
	FOLDER_EDITS,
	SYNTHETIC_PATHS,
	MODULE_NAME_FILES,
	PUBLISHED_RECORDS,
	MODULE_MEMBER_FILES,
	DERIVED_PINS
};
