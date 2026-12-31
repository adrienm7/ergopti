// tools/test/test-macos-bundle-payload.cjs

/**
 * ==============================================================================
 * MODULE: macOS Bundle Payload Guard
 * DESCRIPTION:
 * Stages the packaged app's Contents/Resources/apps payload exactly as
 * build_macos_app.sh does ({tools.build}/macos/macos-bundle-payload.cjs) and proves
 * that every path the macOS runtime reads is inside it, and that no group the
 * runtime never reads has come back.
 *
 * ROOT CAUSE ENCODED:
 * The app builder copied whole trees, so v0.0.0-dev.146 shipped 99 MB: an
 * unused 49 MB Karabiner-Elements installer (onboarding downloads its own
 * pinned DMG), a second copy of every locale, website screenshots, tests,
 * documentation and debug symbols. Trimming that by hand is only safe when a
 * guard knows what the runtime reads; without one, the next exclusion that
 * catches a real runtime file ships an app that fails in the field.
 *
 * FEATURES & RATIONALE:
 * 1. The staged set is the real stager's output, compared with the resolver,
 *    so the guard judges the bytes the build ships, with their modes.
 * 2. Runtime references are read from the staged sources themselves: every
 *    require(), every path-like literal of the Lua, shell and JavaScript files
 *    (relative to the file, the driver root and the shared root), and every
 *    src/href of the WebView pages. A reference that resolves in the complete
 *    repository trees must resolve in the staged set too, so an exclusion can
 *    never remove a file the runtime opens.
 * 3. Reads that no literal shows (a file name joined at run time, the
 *    launcher's init.lua) are listed in CURATED_READS; each entry is pinned to
 *    the source text that makes it, so a moved reader invalidates the entry
 *    instead of leaving it stale. Every staged image must be one of them.
 * 4. Excluded groups are judged independently of the manifest (tests,
 *    documentation, debug symbols, developer tooling, launcher sources,
 *    duplicate top-level copies, a checkout's own state, the Karabiner
 *    installer, the Ollama binary), so deleting a manifest exclusion cannot
 *    quietly bring its files back.
 * 5. A self-check removes one runtime file per reference kind and injects one
 *    forbidden file per group: the guard must report each, or it could not
 *    fail for the regression it exists to catch.
 * 6. Every external output without a `condition` must exist in a built
 *    bundle: the release archive producer refuses one that lacks it. v1.0.10
 *    shipped without the owned runtime's capture module, which only the
 *    runtime build compiled, so the guard ties that module's Lua load path to
 *    the manifest entry and the build step, and replays the v1.0.10 layout.
 * ==============================================================================
 */

'use strict';

// A hook's GIT_DIR / GIT_INDEX_FILE must not reach a fixture repository's git calls.
require('./lib/isolated-git-env.cjs').isolateProcessGitEnv();

const fs = require('fs');
const { matching } = require('../lib/path_pattern.cjs');
const os = require('os');
const path = require('path');
const { execFileSync, spawnSync } = require('child_process');
const { readSpelled } = require('./lib/spelled-paths.cjs');

const payload = require('../build/macos/macos-bundle-payload.cjs');
const repoPaths = require('../lib/repo-paths.cjs');
const { isContributorTable } = require('./lib/contributor-tables.cjs');
const { parents } = require('./lib/path_spellings.cjs');

const ROOT = repoPaths.REPO_ROOT;
const BUILD_REL = repoPaths.expand('{tools.build}/macos/build_macos_app.sh');
const BUILD = readSpelled(path.join(ROOT, BUILD_REL));

// Static-root-relative roots the runtime resolves literals against
const DRIVER_ROOT = 'ergoptia/src/macos';
const SHARED_ROOT = 'ergoptia/src/common';

// Static-root entries the packaged app may contain: the staged trees plus the
// directories the keyboard-layout and registry functions own
const ALLOWED_TOP_LEVEL = new Set([path.basename(repoPaths.rel(repoPaths.APP_ID)), 'ergopti']);

// Reads that no path literal of the reader shows. `reader` is a staged target
// or, for the launcher, a repository path; every `needle` must still be in it.
const CURATED_READS = [
	{
		reader: repoPaths.expand('repo:{ergoptia.macos}/launcher/Sources/ErgoptiPlus/main.swift'),
		needles: ['bundledConfigDir() + "/init.lua"'],
		targets: ['ergoptia/src/macos/init.lua'],
		why: 'the launcher points MJConfigFile at the bundled init.lua'
	},
	{
		reader: repoPaths.expand(
			'repo:{ergoptia.macos}/launcher/Sources/ErgoptiPlus/LuaSourceSelection.swift'
		),
		needles: [
			'"\\(bundlePath)/Contents/Resources/\\(driverSubpath)"',
			repoPaths.expand('static let driverSubpath = "{ergoptia.macos}"')
		],
		targets: ['ergoptia/src/macos/init.lua'],
		why: 'a packaged launcher selects the bundled driver folder'
	},
	{
		reader: 'ergoptia/src/macos/menu/ui/init.lua',
		needles: ['MenubarLogo.choose(Paths.shared("tray/")'],
		targets: [
			`${SHARED_ROOT}/tray/data/ergopti_tray.png`,
			`${SHARED_ROOT}/tray/_generated/ergopti_tray_paused.png`,
			`${SHARED_ROOT}/tray/_generated/ergopti_tray_black.png`,
			`${SHARED_ROOT}/tray/data/ergopti_tray_white.png`
		],
		why: 'the menu bar icon passes the logo folder to the logo chooser'
	},
	{
		reader: 'ergoptia/src/macos/menu/ui/menubar_logo.lua',
		needles: [
			'"data/ergopti_tray.png"',
			'"_generated/ergopti_tray_paused.png"',
			'"_generated/ergopti_tray_black.png"',
			'"data/ergopti_tray_white.png"',
			'logo_dir .. (paused and files.paused or files.active)'
		],
		targets: [
			`${SHARED_ROOT}/tray/data/ergopti_tray.png`,
			`${SHARED_ROOT}/tray/_generated/ergopti_tray_paused.png`,
			`${SHARED_ROOT}/tray/_generated/ergopti_tray_black.png`,
			`${SHARED_ROOT}/tray/data/ergopti_tray_white.png`
		],
		why: 'the logo chooser joins one of four logo names to the logo folder'
	},
	{
		reader: 'ergoptia/src/macos/core/ui/engine/notifications.lua',
		needles: ['require("core.fs.engine.paths").shared("tray/data/ergopti_tray.png")'],
		targets: [`${SHARED_ROOT}/tray/data/ergopti_tray.png`],
		why: 'notifications carry the logo'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/ensure-mlx-deps.sh',
		needles: [
			'HS_ROOT="$(cd "$SCRIPT_DIR/../.." && pwd)"',
			'"$HS_ROOT/pyproject.toml"',
			'"$HS_ROOT/uv.lock"'
		],
		targets: ['ergoptia/src/macos/pyproject.toml', 'ergoptia/src/macos/uv.lock'],
		why: 'the MLX bootstrap fingerprints and syncs the committed Python project'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/ensure-mtplx-deps.sh',
		needles: [
			'PROJECT_DIR="$SCRIPT_DIR/runtimes/mtplx_python"',
			'"$PROJECT_DIR/pyproject.toml"',
			'"$PROJECT_DIR/uv.lock"'
		],
		targets: [
			'ergoptia/src/macos/ai/engine/runtimes/mtplx_python/pyproject.toml',
			'ergoptia/src/macos/ai/engine/runtimes/mtplx_python/uv.lock'
		],
		why: 'the MTPLX bootstrap fingerprints and syncs its own committed Python project'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/network-retry.sh',
		needles: ['"$SCRIPT_DIR/managed_bootstrap_http.py"'],
		targets: ['ergoptia/src/macos/ai/engine/managed_bootstrap_http.py'],
		why: 'native bootstrap downloads use the bundled offline-input producer'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/managed_bootstrap_http.py',
		needles: [
			'SHARED_ROOT / "core/network/data/http/redirect_policy.json"',
			'SHARED_ROOT / "core/network/data/download_retry.json"',
			'SHARED_ROOT / "core/network/adapters/python_network_proxy_policy.py"',
			'SHARED_ROOT / "ai/data/managed_python_release.json"',
			'DRIVER_ROOT / "core/network/adapters/native_http.py"'
		],
		targets: [
			...['http/redirect_policy.json', 'download_retry.json'].map(
				(file) => 'ergoptia/src/common/core/network/data/' + file
			),
			'ergoptia/src/common/core/network/adapters/python_network_proxy_policy.py',
			'ergoptia/src/common/ai/data/managed_python_release.json',
			'ergoptia/src/macos/core/network/adapters/native_http.py'
		],
		why: 'offline inputs retain the canonical routing policy, pinned Python and native request owner'
	},
	{
		reader: 'ergoptia/src/macos/ai/ui/menu/models/manager_mlx_download.lua',
		needles: ['from managed_http import install_huggingface_transport'],
		targets: ['ergoptia/src/macos/core/network/adapters/managed_http.py'],
		why: 'the emitted Hugging Face downloader activates the bundled native HTTPX transport'
	},
	{
		reader: 'ergoptia/src/macos/core/network/adapters/managed_http.py',
		needles: [
			'with_name("native_http.py")',
			'_ROOT.parent / "common/core/network/adapters/python_network_proxy_policy.py"'
		],
		targets: [
			'ergoptia/src/macos/core/network/adapters/native_http.py',
			'ergoptia/src/common/core/network/adapters/python_network_proxy_policy.py'
		],
		why: 'the HTTPX transport loads the exact native protocol owner and shared policy'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/ollama/managed_ollama_runtime.py',
		needles: [
			'SHARED / "ai/adapters/python/managed_ollama_runtime.py"',
			'DRIVER / "ai/engine/managed_bootstrap_http.py"',
			'SHARED / "core/network/adapters/python_network_proxy_policy.py"',
			'SHARED / "ai/adapters/python/managed_source_alias.py"',
			'SHARED / "ai/data/managed_ollama_runtime.json"',
			'SHARED / "ai/data/managed_ollama_release.json"'
		],
		targets: [
			'ergoptia/src/common/ai/adapters/python/managed_ollama_runtime.py',
			'ergoptia/src/macos/ai/engine/managed_bootstrap_http.py',
			'ergoptia/src/common/core/network/adapters/python_network_proxy_policy.py',
			'ergoptia/src/common/ai/adapters/python/managed_source_alias.py',
			'ergoptia/src/common/ai/data/managed_ollama_runtime.json',
			'ergoptia/src/common/ai/data/managed_ollama_release.json'
		],
		why: 'native runtime admission retains its canonical source, alias and network policy'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/ollama/managed_ollama_pull.py',
		needles: [
			'DRIVER / "core/network/adapters/native_ollama_api.py"',
			'with_name("managed_ollama_runtime.py")',
			'SHARED / "ai/adapters/python/managed_ollama_pull.py"',
			'SHARED / "ai/adapters/python/managed_ollama_sessions.py"',
			'SHARED / "ai/adapters/python/managed_operation_receipt.py"',
			'SHARED / "ai/adapters/python/managed_ollama_operation_authority.py"',
			'with_name("managed_ollama_cleanup.py")',
			'DRIVER / "ai/adapters/ollama_daemon_authority.py"',
			'DRIVER / "ai/adapters/ollama_bootstrap_owner.py"',
			'SHARED / "core/network/adapters/python_network_proxy_policy.py"',
			'SHARED / "ai/data/managed_ollama_bootstrap.json"'
		],
		targets: [
			'ergoptia/src/macos/core/network/adapters/native_ollama_api.py',
			'ergoptia/src/macos/ai/engine/ollama/managed_ollama_runtime.py',
			'ergoptia/src/common/ai/adapters/python/managed_ollama_pull.py',
			'ergoptia/src/common/ai/adapters/python/managed_ollama_sessions.py',
			'ergoptia/src/common/ai/adapters/python/managed_operation_receipt.py',
			'ergoptia/src/common/ai/adapters/python/managed_ollama_operation_authority.py',
			'ergoptia/src/macos/ai/engine/ollama/managed_ollama_cleanup.py',
			'ergoptia/src/macos/ai/adapters/ollama_daemon_authority.py',
			'ergoptia/src/macos/ai/adapters/ollama_bootstrap_owner.py',
			'ergoptia/src/common/core/network/adapters/python_network_proxy_policy.py',
			'ergoptia/src/common/ai/data/managed_ollama_bootstrap.json'
		],
		why: 'the request owner loads its original session, receipt and cleanup authorities'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/ollama/managed_ollama_cleanup.py',
		needles: [
			'DRIVER / "core/network/adapters/native_ollama_api.py"',
			'SHARED / "ai/adapters/python/managed_ollama_operation_authority.py"',
			'with_name("managed_ollama_runtime.py")',
			'SHARED / "ai/adapters/python/managed_operation_receipt.py"'
		],
		targets: [
			'ergoptia/src/macos/core/network/adapters/native_ollama_api.py',
			'ergoptia/src/common/ai/adapters/python/managed_ollama_operation_authority.py',
			'ergoptia/src/macos/ai/engine/ollama/managed_ollama_runtime.py',
			'ergoptia/src/common/ai/adapters/python/managed_operation_receipt.py'
		],
		why: 'explicit retirement resumes only the original request authority'
	},
	{
		reader: 'ergoptia/src/macos/ai/adapters/managed_ollama_hint.lua',
		needles: ['driver .. "/ai/engine/ollama/managed_ollama_hint.py"'],
		targets: ['ergoptia/src/macos/ai/engine/ollama/managed_ollama_hint.py'],
		why: 'asynchronous metadata dispatch reads the fixed bundled native hint entry'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/ollama/managed_ollama_hint.py',
		needles: [
			'SHARED / "ai/adapters/python/managed_ollama_runtime.py"',
			'SHARED / "ai/adapters/python/managed_ollama_hint.py"',
			'DRIVER / "ai/adapters/ollama_hint_metadata.py"',
			'driver / "ai/engine/network-retry.sh"',
			'driver.parent / "common/ai/data"',
			'shared / "managed_ollama_bootstrap.json"',
			'shared / "managed_ollama_runtime.json"',
			'shared / "managed_ollama_release.json"',
			'driver.parent / "common/core/network/data/bootstrap_retry.json"'
		],
		targets: [
			'ergoptia/src/common/ai/adapters/python/managed_ollama_runtime.py',
			'ergoptia/src/common/ai/adapters/python/managed_ollama_hint.py',
			'ergoptia/src/macos/ai/adapters/ollama_hint_metadata.py',
			'ergoptia/src/macos/ai/engine/network-retry.sh',
			'ergoptia/src/common/ai/data/managed_ollama_bootstrap.json',
			'ergoptia/src/common/ai/data/managed_ollama_runtime.json',
			'ergoptia/src/common/ai/data/managed_ollama_release.json',
			'ergoptia/src/common/core/network/data/bootstrap_retry.json'
		],
		why: 'bounded metadata reads retain actual shared policy, native FD owner and catalogue inputs'
	},
	{
		reader: 'ergoptia/src/common/ai/adapters/python/managed_ollama_pull.py',
		needles: ['Path(__file__).with_name("managed_ollama_runtime.py")'],
		targets: ['ergoptia/src/common/ai/adapters/python/managed_ollama_runtime.py'],
		why: 'the shared operation caller retains the exact runtime admission policy'
	},
	{
		reader: 'ergoptia/src/macos/ai/adapters/managed_ollama_pull.lua',
		needles: [
			'context.arguments[2]:gsub("/managed_ollama_pull%.py$", "/managed_ollama_cleanup.py")'
		],
		targets: ['ergoptia/src/macos/ai/engine/ollama/managed_ollama_cleanup.py'],
		why: 'explicit retirement derives its worker from the original caller script'
	},
	{
		reader: 'ergoptia/src/common/ai/adapters/python/managed_ollama_sessions.py',
		needles: ['Path(__file__).with_name("managed_ollama_runtime.py")'],
		targets: ['ergoptia/src/common/ai/adapters/python/managed_ollama_runtime.py'],
		why: 'session authentication reuses the shared runtime admission policy'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/ollama/managed_ollama_serve.py',
		needles: [
			'with_name("managed_ollama_runtime.py")',
			'DRIVER / "ai/adapters/suspended_image_owner.py"',
			'DRIVER / "ai/adapters/source_alias_owner.py"',
			'DRIVER / "ai/adapters/ollama_bootstrap_owner.py"',
			'DRIVER / "ai/adapters/ollama_daemon_authority.py"',
			'SHARED / "core/network/adapters/python_network_proxy_policy.py"',
			'DRIVER / "core/network/adapters/native_http.py"',
			'SHARED / "ai/data/managed_ollama_bootstrap.json"',
			'SHARED / "core/network/data/proxy_policy.json"',
			'Path(__file__).with_name("managed_ollama_proxy_relay.py")'
		],
		targets: [
			'ergoptia/src/macos/ai/engine/ollama/managed_ollama_runtime.py',
			'ergoptia/src/macos/ai/adapters/suspended_image_owner.py',
			'ergoptia/src/macos/ai/adapters/source_alias_owner.py',
			'ergoptia/src/macos/ai/adapters/ollama_bootstrap_owner.py',
			'ergoptia/src/macos/ai/adapters/ollama_daemon_authority.py',
			'ergoptia/src/common/core/network/adapters/python_network_proxy_policy.py',
			'ergoptia/src/macos/core/network/adapters/native_http.py',
			'ergoptia/src/common/ai/data/managed_ollama_bootstrap.json',
			'ergoptia/src/common/core/network/data/proxy_policy.json',
			'ergoptia/src/macos/ai/engine/ollama/managed_ollama_proxy_relay.py'
		],
		why: 'the serve owner binds original source, empty bootstrap and sealed daemon authority'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/ollama/managed_ollama_proxy_relay.py',
		needles: ['SHARED / "core/network/adapters/python_proxy_auth_relay.py"'],
		targets: ['ergoptia/src/common/core/network/adapters/python_proxy_auth_relay.py'],
		why: 'the managed daemon owner reads the sign-in relay probe through the shared policy'
	},
	{
		reader: 'ergoptia/src/common/core/network/adapters/python_proxy_auth_relay.py',
		needles: ['parents[1] / "data/proxy_auth_relay.json"'],
		targets: ['ergoptia/src/common/core/network/data/proxy_auth_relay.json'],
		why: 'the relay policy reads the closed refusal and probe sets'
	},
	{
		reader: 'ergoptia/src/macos/ai/adapters/suspended_image_owner.py',
		needles: ['Path(__file__).with_name("trusted_native_guardian.py")'],
		targets: ['ergoptia/src/macos/ai/adapters/trusted_native_guardian.py'],
		why: 'the suspended original image uses only the admitted bundle guardian'
	},
	{
		reader: 'ergoptia/src/macos/ai/adapters/trusted_native_guardian.py',
		needles: ['Path(__file__).parent.parent.parent / "core/network/adapters/native_http.py"'],
		targets: ['ergoptia/src/macos/core/network/adapters/native_http.py'],
		why: 'guardian admission retains the existing native helper trust boundary'
	},
	{
		reader: 'ergoptia/src/macos/ai/adapters/ollama_bootstrap_owner.py',
		needles: [
			'Path(__file__).with_name("suspended_image_owner.py")',
			`Path(__file__).absolute()${parents(3)} / "common/ai/adapters/python/managed_ollama_bootstrap.py"`
		],
		targets: [
			'ergoptia/src/macos/ai/adapters/suspended_image_owner.py',
			'ergoptia/src/common/ai/adapters/python/managed_ollama_bootstrap.py'
		],
		why: 'native descriptor ownership delegates bootstrap data and policy to shared code'
	},
	{
		reader: 'ergoptia/src/macos/ai/adapters/ollama_daemon_authority.py',
		needles: [
			'Path(__file__).with_name("suspended_image_owner.py")',
			`Path(__file__).absolute()${parents(3)}\n    / "common/ai/adapters/python/managed_ollama_daemon_authority.py"`
		],
		targets: [
			'ergoptia/src/macos/ai/adapters/suspended_image_owner.py',
			'ergoptia/src/common/ai/adapters/python/managed_ollama_daemon_authority.py'
		],
		why: 'the same-session source receipt retains its shared lexical authority'
	},
	{
		reader: 'ergoptia/src/common/ai/adapters/python/managed_ollama_daemon_authority.py',
		needles: [
			'Path(__file__).with_name("managed_ollama_runtime.py")',
			'Path(__file__).with_name("managed_source_alias.py")'
		],
		targets: [
			'ergoptia/src/common/ai/adapters/python/managed_ollama_runtime.py',
			'ergoptia/src/common/ai/adapters/python/managed_source_alias.py'
		],
		why: 'sealed source admission preserves the original session and strict alias policy'
	},
	{
		reader: 'ergoptia/src/macos/ai/adapters/source_alias_owner.py',
		needles: [
			`Path(__file__).resolve()${parents(3)} / "common/ai/adapters/python/managed_source_alias.py"`
		],
		targets: ['ergoptia/src/common/ai/adapters/python/managed_source_alias.py'],
		why: 'the native alias owner retains the canonical private namespace admission'
	},
	{
		reader: 'ergoptia/src/macos/core/network/adapters/native_ollama_api.py',
		needles: [
			'Path(__file__).with_name("native_http.py")',
			`Path(__file__).resolve()${parents(4)} / "common/ai/adapters/python/managed_source_alias.py"`
		],
		targets: [
			'ergoptia/src/macos/core/network/adapters/native_http.py',
			'ergoptia/src/common/ai/adapters/python/managed_source_alias.py'
		],
		why: 'authenticated loopback calls keep the actual native wire and alias contract'
	},
	{
		reader: 'ergoptia/src/macos/ai/engine/bootstrap/managed_native_python.lua',
		needles: [
			'require("core.lifecycle._generated.managed_python_locator")',
			'require("ai.adapters.native_python_probe")',
			'require("core.events.timer_scheduler")',
			'require("ai.engine.bootstrap.retry_generated")'
		],
		targets: [
			'ergoptia/src/common/core/lifecycle/_generated/managed_python_locator.lua',
			'ergoptia/src/macos/ai/adapters/native_python_probe.lua',
			'ergoptia/src/macos/core/events/timer_scheduler.lua',
			'ergoptia/src/macos/ai/engine/bootstrap/retry_generated.lua'
		],
		why: 'private Python selection consumes the generated pinned locator and retained native header probe'
	},
	{
		reader: 'ergoptia/src/macos/ai/adapters/native_python_probe.lua',
		needles: ['require("ai.engine.bootstrap.retry_generated")'],
		targets: ['ergoptia/src/macos/ai/engine/bootstrap/retry_generated.lua'],
		why: 'the exact native header probe preserves canonical original admission and retirement budgets'
	},
	{
		reader: 'ergoptia/src/common/core/network/adapters/python_network_proxy_policy.py',
		needles: ['Path(__file__).parent.parent / "data/proxy_policy.json"'],
		targets: ['ergoptia/src/common/core/network/data/proxy_policy.json'],
		why: 'Python routing consumes the same canonical proxy policy as the other clients'
	}
];

// Paths that must never be staged, whatever the manifest says
const FORBIDDEN = [
	{ group: 'tests', test: (target) => /(^|\/)tests\//.test(target) },
	{ group: 'tests', test: (target) => target.startsWith(`${SHARED_ROOT}/tests/lua/`) },
	{ group: 'tests', test: (target) => /(^|\/)test_[^/]*\.py$/.test(target) },
	{
		group: 'documentation',
		test: (target) => target.endsWith('.md') && !/(^|\/)LICENSES?\.md$/.test(target)
	},
	{ group: 'documentation', test: (target) => target.includes('/config_schema/examples/') },
	{ group: 'debug-symbols', test: (target) => target.includes('.dSYM/') },
	{ group: 'launcher-sources', test: (target) => target.startsWith(`${DRIVER_ROOT}/launcher/`) },
	{
		group: 'developer-tooling',
		test: (target) =>
			/(^|\/)(generate_models|validate_[^/]*)\.py$/.test(target) ||
			isContributorTable(target) ||
			target.startsWith(`${SHARED_ROOT}/modules/llm/install/`) ||
			target.startsWith(`${SHARED_ROOT}/core/network/native/`) ||
			target.startsWith(`${SHARED_ROOT}/core/network/native/go/`)
	},
	{
		group: 'duplicate-copies',
		test: (target) => !ALLOWED_TOP_LEVEL.has(target.split('/')[0])
	},
	{
		// The former rsync excluded these by name; a checkout's own state must
		// never ship (paths.toml is a user file, prefetch caches hold metrics)
		group: 'developer-state',
		test: (target) =>
			/(^|\/)(paths\.toml|prefetch\.json)$/.test(target) ||
			/(^|\/)(\.venv|\.pytest_cache|__pycache__|\.build)\//.test(target)
	}
];

const errors = [];
const check = (condition, message) => {
	if (!condition) errors.push(message);
};

// ===========================================
// ===========================================
// ======= 1/ Path sets ======================
// ===========================================
// ===========================================

/**
 * Indexes a file set with every directory prefix, so a literal naming a
 * folder resolves when the set holds a file below it.
 * @param {Iterable<string>} files Static-root-relative file paths.
 * @return {{files: Set<string>, directories: Set<string>}}
 */
function indexPaths(files) {
	const index = { files: new Set(), directories: new Set() };
	for (const file of files) {
		index.files.add(file);
		const parts = file.split('/');
		for (let length = 1; length < parts.length; length += 1) {
			index.directories.add(parts.slice(0, length).join('/'));
		}
	}
	return index;
}

/**
 * Tells whether a path is present in an index or owned by an external entry.
 * @param {{files: Set<string>, directories: Set<string>}} index Indexed set.
 * @param {string[]} externals External target paths.
 * @param {string} target Static-root-relative path.
 * @param {boolean} directory True when the literal names a folder.
 * @return {boolean}
 */
function present(index, externals, target, directory) {
	for (const external of externals) {
		if (target === external || target.startsWith(`${external}/`)) return true;
		if (directory && external.startsWith(`${target}/`)) return true;
	}
	return directory ? index.directories.has(target) : index.files.has(target);
}

/**
 * Joins a literal to a static-root-relative base; null when it leaves the root.
 * @param {string} base Folder relative to the static root ('' for the root).
 * @param {string} literal Path literal from a source file.
 * @return {string|null}
 */
function joinWithin(base, literal) {
	const trimmed = literal.replace(/^\/+/, '');
	const joined = path.posix.normalize(base ? `${base}/${trimmed}` : trimmed).replace(/\/+$/, '');
	if (joined === '.' || joined === '' || joined === '..' || joined.startsWith('../')) return null;
	return joined;
}

// ===========================================
// ===========================================
// ======= 2/ Runtime reference scanners =====
// ===========================================
// ===========================================

/**
 * Removes Lua comments while keeping string contents, one line at a time.
 * @param {string} line One source line.
 * @return {string}
 */
function stripLuaComment(line) {
	let quote = null;
	for (let index = 0; index < line.length; index += 1) {
		const character = line[index];
		if (quote) {
			if (character === '\\') index += 1;
			else if (character === quote) quote = null;
		} else if (character === '"' || character === "'") {
			quote = character;
		} else if (character === '-' && line[index + 1] === '-') {
			return line.slice(0, index);
		}
	}
	return line;
}

// A literal is a path candidate when it holds a slash and none of the
// characters of a pattern, a URL, a shell expansion or a user path
// The packs are found by listing their folder: a text « extensions/ » names the layouts the user
// downloaded, not the demonstration pack left out.
const PACK_FILES = `${repoPaths.rel('ergoptia.extensions').replace(/^apps\//, '')}/`;
const NOT_A_PATH = /[%*^$\\<>(){}|?~:\s]|^\/tmp\//;

/**
 * Lists the ways one path literal can resolve for its reader.
 * @param {string} reader Static-root-relative path of the reading file.
 * @param {string} literal The literal.
 * @param {string} kind 'lua', 'shell', 'js' or 'html'.
 * @return {string[]}
 */
function interpretations(reader, literal, kind) {
	const readerDir = path.posix.dirname(reader);
	const bases = [readerDir];
	if (kind === 'lua' || kind === 'shell') bases.push(DRIVER_ROOT, SHARED_ROOT);
	const out = [];
	for (const base of bases) {
		const joined = joinWithin(base, literal);
		if (joined) out.push(joined);
	}
	if (literal.startsWith('/static/')) {
		const joined = joinWithin('', literal.slice('/static/'.length));
		if (joined) out.push(joined);
	}
	return out;
}

/**
 * Extracts every runtime reference of one staged source file.
 * @param {string} reader Static-root-relative path.
 * @param {string} text File contents.
 * @return {{reader: string, line: number, literal: string, candidates: string[], directory: boolean, require?: boolean}[]}
 */
function referencesOf(reader, text) {
	const references = [];
	const lines = text.split('\n');
	if (reader.endsWith('.lua')) {
		lines.forEach((raw, index) => {
			const line = stripLuaComment(raw);
			const requirePattern =
				/\brequire\s*\(?\s*["']([A-Za-z0-9_.]+)["']|pcall\s*\(\s*require\s*,\s*["']([A-Za-z0-9_.]+)["']/g;
			let match;
			while ((match = requirePattern.exec(line))) {
				const name = match[1] || match[2];
				const touchdevice = /^hs\._asm\.undocumented\.touchdevice(?:\.(\w+))?$/.exec(name);
				const candidates = touchdevice
					? [
							`${DRIVER_ROOT}/vendor/hs_asm/undocumented/touchdevice/${
								touchdevice[1] ? `${touchdevice[1]}.so` : 'init.lua'
							}`
						]
					: [SHARED_ROOT, DRIVER_ROOT].flatMap((root) => {
							const stem = `${root}/${name.replace(/\./g, '/')}`;
							return [`${stem}.lua`, `${stem}/init.lua`];
						});
				references.push({
					reader,
					line: index + 1,
					literal: `require("${name}")`,
					candidates,
					directory: false,
					require: true
				});
			}
			const literalPattern = /"([^"\n]*)"|'([^'\n]*)'/g;
			while ((match = literalPattern.exec(line))) {
				const literal = match[1] ?? match[2];
				if (!literal.includes('/') || NOT_A_PATH.test(literal)) continue;
				references.push({
					reader,
					line: index + 1,
					literal,
					candidates: interpretations(reader, literal, 'lua'),
					directory: literal.endsWith('/')
				});
			}
		});
	} else if (reader.endsWith('.sh')) {
		lines.forEach((line, index) => {
			if (/^\s*#/.test(line)) return;
			const pattern = /\$\{?(?:SCRIPT_DIR|HS_ROOT)\}?\/([A-Za-z0-9_./-]+)/g;
			let match;
			while ((match = pattern.exec(line))) {
				const root = match[0].includes('HS_ROOT') ? DRIVER_ROOT : path.posix.dirname(reader);
				const joined = joinWithin(root, match[1]);
				if (!joined) continue;
				references.push({
					reader,
					line: index + 1,
					literal: match[0],
					candidates: [joined],
					directory: match[1].endsWith('/')
				});
			}
		});
	} else if (reader.endsWith('.html')) {
		lines.forEach((line, index) => {
			const pattern = /\b(?:src|href)\s*=\s*["']([^"'#?]+)/g;
			let match;
			while ((match = pattern.exec(line))) {
				const literal = match[1];
				if (/^(?:[a-z]+:|\/)/i.test(literal) || literal.includes('{')) continue;
				const joined = joinWithin(path.posix.dirname(reader), literal);
				if (!joined) continue;
				references.push({
					reader,
					line: index + 1,
					literal,
					candidates: [joined],
					directory: false
				});
			}
		});
	} else if (reader.endsWith('.js')) {
		lines.forEach((line, index) => {
			if (/^\s*(\/\/|\*)/.test(line)) return;
			const pattern = /["'`](\.\.?\/[^"'`\n]*)["'`]/g;
			let match;
			while ((match = pattern.exec(line))) {
				const literal = match[1];
				if (NOT_A_PATH.test(literal)) continue;
				references.push({
					reader,
					line: index + 1,
					literal,
					candidates: interpretations(reader, literal, 'js'),
					directory: literal.endsWith('/')
				});
			}
		});
	}
	return references;
}

// ===========================================
// ===========================================
// ======= 3/ Audit ==========================
// ===========================================
// ===========================================

/**
 * Judges one staged payload. Pure: the self-check reruns it on mutated sets.
 * @param {object} input
 * @param {Set<string>} input.staged Staged static-root-relative files.
 * @param {Set<string>} input.unfiltered Every file the trees would ship unfiltered.
 * @param {string[]} input.externals External target paths.
 * @param {function(string): string} input.read Reads a staged target or a repo: path.
 * @return {{problems: string[], checked: number}} Problems found, and how many
 *   runtime references resolved in the repository and were therefore judged.
 */
function audit({ staged, unfiltered, externals, read }) {
	const problems = [];
	let checked = 0;
	const stagedIndex = indexPaths(staged);
	const named = [...unfiltered].filter((target) => !target.startsWith(PACK_FILES));
	const knownIndex = indexPaths([...named, ...staged]);

	// Every reference the complete trees can satisfy must survive the exclusions
	for (const reader of [...staged].sort()) {
		if (!/\.(lua|sh|html|js)$/.test(reader)) continue;
		for (const reference of referencesOf(reader, read(reader))) {
			const known = reference.candidates.filter((candidate) =>
				present(knownIndex, externals, candidate, reference.directory)
			);
			if (known.length === 0) continue;
			checked += 1;
			const satisfied = known.some((candidate) =>
				present(stagedIndex, externals, candidate, reference.directory)
			);
			if (!satisfied) {
				problems.push(
					`${reader}:${reference.line} reads ${reference.literal}, which resolves to ${known.join(
						' or '
					)} in the repository but is missing from the staged payload`
				);
			}
		}
	}

	// Curated reads: the source still makes them, and their targets are staged
	for (const entry of CURATED_READS) {
		const readerStaged = entry.reader.startsWith('repo:') || staged.has(entry.reader);
		if (!readerStaged) {
			problems.push(`curated reader ${entry.reader} is not staged (${entry.why})`);
			continue;
		}
		const text = read(entry.reader);
		for (const needle of entry.needles) {
			if (!text.includes(needle)) {
				problems.push(`${entry.reader} no longer contains ${needle}: re-inventory "${entry.why}"`);
			}
		}
		for (const target of entry.targets) {
			if (!present(stagedIndex, externals, target, false)) {
				problems.push(
					`${target} is missing from the staged payload (${entry.why}, ${entry.reader})`
				);
			}
		}
	}

	// Images have no literal-shaped reader: each one must be curated
	const curatedTargets = new Set(CURATED_READS.flatMap((entry) => entry.targets));
	for (const target of staged) {
		if (target.startsWith('img/') && !curatedTargets.has(target)) {
			problems.push(
				`${target} is staged but no runtime read of it is inventoried in CURATED_READS`
			);
		}
	}

	// License notices ship with the third-party code they cover
	for (const target of unfiltered) {
		if (/(^|\/)LICEN[CS]ES?(\.[^/]*)?$/i.test(target) && !staged.has(target)) {
			problems.push(
				`${target} is a license notice of bundled code but is missing from the staged payload`
			);
		}
	}

	// Groups the runtime never reads stay out, whatever the manifest says
	for (const target of staged) {
		for (const rule of FORBIDDEN) {
			if (rule.test(target)) problems.push(`${target} belongs to the excluded group ${rule.group}`);
		}
	}
	return { problems, checked };
}

// ===========================================
// ===========================================
// ======= 4/ Build script contract ==========
// ===========================================
// ===========================================

/**
 * Extracts one shell function body from a build script.
 * @param {string} source Build script text.
 * @param {string} name Function name.
 * @return {string} Body, or '' when absent.
 */
function shellFunction(source, name) {
	const match = new RegExp(`^${name}\\(\\) \\{\\n[\\s\\S]*?\\n\\}\\n`, 'm').exec(source);
	return match ? match[0] : '';
}

// The only functions allowed to copy repository static files themselves
const OWNED_COPIES = new Set(['bundle_layout_registry']);

// This one absent repository file is generated only by its exact qualified
// owner. An external entry inventories an output; it never supplies its bytes.
const MANAGED_CATALOGUE_TARGET = 'ergoptia/src/common/ai/data/managed_ollama_release.json';
const MANAGED_CATALOGUE_OWNER = repoPaths.expand(
	'{tools.build}/macos/managed-ollama/stage-macos-managed-ollama-inputs.py'
);
const MANAGED_CATALOGUE_RECIPE = [
	repoPaths.expand(
		'python3 "$REPO_ROOT/{tools.build}/macos/managed-ollama/stage-macos-managed-ollama-inputs.py" \\'
	),
	'--repository "$REPO_ROOT" --inputs "$ERGOPTI_MANAGED_OLLAMA_INPUTS" \\',
	'--source "${ERGOPTI_OLLAMA_SOURCE:?native source inputs are required}" \\',
	'--official-archive "${ERGOPTI_OLLAMA_OFFICIAL_ARCHIVE:?official archive is required}" \\',
	'--go "${ERGOPTI_MANAGED_OLLAMA_GO:?absolute pinned Go is required}" \\',
	'--release "${ERGOPTI_RELEASE:-false}" --release-tag "${ERGOPTI_RELEASE_TAG:-}" \\',
	'--release-version "${ERGOPTI_RELEASE_VERSION:-}" --release-channel "$ERGOPTI_CHANNEL" \\',
	'--reused-arm64-commit "${ERGOPTI_OLLAMA_REUSED_ARM64_COMMIT:-}" \\',
	'--output "$app_root/common/ai/data/managed_ollama_release.json"'
];

/** Bind the precise generated external to one actual source-qualified owner. */
function managedCatalogueProblems(source, externals) {
	const problems = [];
	const entries = externals.filter(
		(entry) => entry.target === MANAGED_CATALOGUE_TARGET || entry.owner === MANAGED_CATALOGUE_OWNER
	);
	if (
		entries.length !== 1 ||
		entries[0].target !== MANAGED_CATALOGUE_TARGET ||
		entries[0].owner !== MANAGED_CATALOGUE_OWNER
	) {
		problems.push('the generated managed catalogue requires exactly one exact target/owner pair');
	}
	const body = shellFunction(source, 'assemble_app');
	const lines = body.split(/\r?\n/).map((line) => line.trim());
	const starts = lines.flatMap((line, index) =>
		line === MANAGED_CATALOGUE_RECIPE[0] ? [index] : []
	);
	const sourceCalls = source
		.split(/\r?\n/)
		.filter((line) => line.trim() === MANAGED_CATALOGUE_RECIPE[0]);
	const start = starts[0];
	if (
		starts.length !== 1 ||
		sourceCalls.length !== 1 ||
		JSON.stringify(lines.slice(start, start + MANAGED_CATALOGUE_RECIPE.length)) !==
			JSON.stringify(MANAGED_CATALOGUE_RECIPE) ||
		lines[start - 1] !== 'if [ -n "${ERGOPTI_MANAGED_OLLAMA_INPUTS:-}" ]; then' ||
		lines[start + MANAGED_CATALOGUE_RECIPE.length] !== 'fi'
	) {
		problems.push(
			'assemble_app must conditionally invoke the exact source-qualified managed catalogue owner and output'
		);
	}
	return problems;
}

/**
 * Judges how a build script fills Contents/Resources. Pure: the self-check
 * reruns it on mutated scripts.
 * @param {string} source Build script text.
 * @param {{target: string, owner: string}[]} externals Manifest external entries.
 * @return {string[]} Problems found.
 */
function buildScriptProblems(source, externals) {
	const problems = [];
	problems.push(...managedCatalogueProblems(source, externals));
	const assembleApp = shellFunction(source, 'assemble_app');
	if (assembleApp === '') problems.push(`${BUILD_REL}: assemble_app() not found`);
	if (
		!matching.m`^\tnode "\$REPO_ROOT/{tools.build}/macos/macos-bundle-payload\.cjs" stage "\$REPO_ROOT" "\$static_root"$`.test(
			assembleApp
		)
	) {
		problems.push(
			`${BUILD_REL}: assemble_app() must stage the payload with macos-bundle-payload.cjs into "$static_root"`
		);
	}
	if (/\brsync\b/.test(source)) problems.push(`${BUILD_REL}: rsync bypasses the payload manifest`);
	for (const match of source.matchAll(/^([a-z_]+)\(\) \{\n[\s\S]*?\n\}\n/gm)) {
		if (OWNED_COPIES.has(match[1])) continue;
		for (const line of match[0].split('\n')) {
			if (/^\s*#/.test(line) || !/\bcp\b[^\n]*\$REPO_ROOT\/apps\//.test(line)) continue;
			problems.push(
				`${BUILD_REL}: ${match[1]}() copies repository static files outside the payload manifest: ${line.trim()}`
			);
		}
	}
	if (/Tools\/Karabiner|download_karabiner|Karabiner-Elements\.(?:app|pkg)/.test(source)) {
		problems.push(
			`${BUILD_REL}: the Karabiner-Elements installer is back in the bundle; onboarding downloads its own pinned DMG (keyboard/engine/runtime/onboarding.lua)`
		);
	}
	// The 79.6 MB Ollama binary is downloaded on the first Ollama selection
	if (
		/Tools\/Ollama|download_ollama|ollama-darwin\.tgz|OLLAMA_RELEASE_FILE|ERGOPTI_OLLAMA_BIN/.test(
			source
		)
	) {
		problems.push(
			`${BUILD_REL}: the Ollama binary is back in the bundle; the first Ollama selection installs the app's own runtime (ai/engine/ensure-ollama-native-deps.sh)`
		);
	}
	// Maximum deflate is still the plain zip ditto, Sparkle and Homebrew read
	if (!/^\t\(cd "\$BUILD_DIR" && zip -qry -9 /m.test(shellFunction(source, 'zip_app'))) {
		problems.push(`${BUILD_REL}: zip_app() must compress the release archive with zip -9`);
	}
	for (const entry of externals) {
		if (!source.includes(entry.owner)) {
			problems.push(
				`${BUILD_REL}: external payload ${entry.target} names owner ${entry.owner}, which the build never runs`
			);
		}
	}
	return problems;
}

const manifest = payload.loadManifest(ROOT);
errors.push(...buildScriptProblems(BUILD, manifest.external));

// The build validated the Karabiner pin on every package run; with the
// installer gone, the launcher cell of macOS E2E, which every package waits
// for, must still run that validation, or a bad pin first fails on a new
// user's onboarding.
const e2eJob =
	(readSpelled(repoPaths.abs('github.workflows', 'ci-macos.yml')).match(
		/^ {2}e2e-hs:\n[\s\S]*?(?=^ {2}[a-z][a-z-]*:\n|(?![\s\S]))/m
	) || [])[0] || '';
check(
	matching.m`^ {6}- name: Validate the Karabiner-Elements pin onboarding downloads\n {8}if: \$\{\{ steps\.stage-admission\.outcome == 'success' && env\.MACOS_STAGE_ROLE == 'launcher-native' \}\}\n {8}run: python3 -m unittest discover -s {tools.build}/macos -p 'karabiner_manifest_test\.py'$`.test(
		e2eJob
	),
	repoPaths.expand(
		'ci-macos.yml: the macOS launcher cell no longer validates the Karabiner-Elements pin ({tools.build}/macos/karabiner_manifest_test.py)'
	)
);

// Self-check: each way of bypassing the manifest must be reported
const stageLine = repoPaths.expand(
	'\tnode "$REPO_ROOT/{tools.build}/macos/macos-bundle-payload.cjs" stage "$REPO_ROOT" "$static_root"\n'
);
const bypasses = [
	['the staging call removed', BUILD.replace(stageLine, '')],
	[
		'a tree copied with rsync',
		BUILD.replace(
			stageLine,
			`${stageLine}\trsync -a "$REPO_ROOT/$P_SITE_IMG/" "$static_root/img/"\n`
		)
	],
	[
		'a duplicate copy at the static root',
		BUILD.replace(
			stageLine,
			`${stageLine}\tcp -R "$REPO_ROOT/${repoPaths.expand('{i18n}')}/data/locales" "$static_root/"\n`
		)
	],
	[
		'the Karabiner installer vendored again',
		BUILD.replace(
			stageLine,
			`${stageLine}\tmkdir -p "$APP_PATH/Contents/Resources/Tools/Karabiner"\n`
		)
	],
	[
		'the Ollama binary bundled again',
		BUILD.replace(
			stageLine,
			`${stageLine}\tcp "$ollama_bin_path" "$APP_PATH/Contents/Resources/Tools/Ollama/ollama"\n`
		)
	],
	['the archive back at default compression', BUILD.replace('zip -qry -9 ', 'zip -qry ')]
];
for (const [label, mutated] of bypasses) {
	check(mutated !== BUILD, `self-check: the staging call drifted; re-derive "${label}"`);
	check(
		buildScriptProblems(mutated, manifest.external).length > 0,
		`self-check: a build script with ${label} went unreported`
	);
}

// Independently retain the literal generated-output boundary, including a
// comment that still contains the owner text but cannot generate any bytes.
const managedRecipe =
	'\t\t' +
	MANAGED_CATALOGUE_RECIPE[0] +
	'\n\t\t\t' +
	MANAGED_CATALOGUE_RECIPE.slice(1).join('\n\t\t\t');
check(BUILD.includes(managedRecipe), 'self-check: the exact managed catalogue recipe drifted');
const managedOwnerMutants = [
	['missing owner call', BUILD.replace(MANAGED_CATALOGUE_RECIPE[0], '')],
	[
		'comment-only owner',
		BUILD.replace(MANAGED_CATALOGUE_RECIPE[0], '# ' + MANAGED_CATALOGUE_RECIPE[0])
	],
	[
		'foreign output',
		BUILD.replace(
			'--output "$app_root/common/ai/data/managed_ollama_release.json"',
			'--output "$static_root/foreign_catalogue.json"'
		)
	],
	[
		'foreign inputs',
		BUILD.replace('--inputs "$ERGOPTI_MANAGED_OLLAMA_INPUTS"', '--inputs "$FOREIGN_INPUTS"')
	],
	['duplicate owner call', BUILD.replace(managedRecipe, managedRecipe + '\n' + managedRecipe)],
	['owner outside assemble_app', BUILD.replace(managedRecipe, '') + '\n' + managedRecipe + '\n'],
	[
		'inverted optional input guard',
		BUILD.replace(
			'if [ -n "${ERGOPTI_MANAGED_OLLAMA_INPUTS:-}" ]; then',
			'if [ -z "${ERGOPTI_MANAGED_OLLAMA_INPUTS:-}" ]; then'
		)
	]
];
for (const [label, mutated] of managedOwnerMutants) {
	check(mutated !== BUILD, `self-check: the catalogue mutation did not hit ${label}`);
	check(
		buildScriptProblems(mutated, manifest.external).length > 0,
		`self-check: ${label} was admitted`
	);
}
const managedExternal = manifest.external.find(
	(entry) => entry.target === MANAGED_CATALOGUE_TARGET
);
for (const [label, externals] of [
	['missing catalogue owner', manifest.external.filter((entry) => entry !== managedExternal)],
	['duplicate catalogue owner', [...manifest.external, managedExternal]],
	[
		'foreign catalogue owner',
		manifest.external.map((entry) =>
			entry === managedExternal ? { ...entry, owner: 'write_build_stamp.sh' } : entry
		)
	],
	[
		'foreign catalogue target',
		manifest.external.map((entry) =>
			entry === managedExternal
				? { ...entry, target: 'ergoptia/src/common/ai/data/foreign_catalogue.json' }
				: entry
		)
	]
]) {
	check(buildScriptProblems(BUILD, externals).length > 0, `self-check: ${label} was admitted`);
}

// ===========================================
// ===========================================
// ======= 5/ Real staging and audit =========
// ===========================================
// ===========================================

/**
 * Lists every regular file below a folder, relative to it.
 * @param {string} directory Absolute folder.
 * @return {string[]}
 */
function walk(directory) {
	const out = [];
	const visit = (absolute, relative) => {
		for (const entry of fs.readdirSync(absolute, { withFileTypes: true })) {
			const childAbsolute = path.join(absolute, entry.name);
			const childRelative = relative ? `${relative}/${entry.name}` : entry.name;
			if (entry.isDirectory()) visit(childAbsolute, childRelative);
			else out.push(childRelative);
		}
	};
	visit(directory, '');
	return out;
}

const resolved = payload.resolvePayload(manifest, payload.trackedFiles(ROOT, manifest));
const scratch = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-macos-payload-'));
let staged;
let checkedReferences = 0;
// A junction needs no privilege on Windows and reads as a link like a symlink
const linkType = process.platform === 'win32' ? 'junction' : 'dir';
try {
	// Stage through a symbolic-link ancestor, as every macOS temporary folder
	// and a checkout under /tmp are (/var and /tmp point into /private): the
	// stager must accept links above the root it is given
	const realParent = path.join(scratch, 'real');
	const linkedParent = path.join(scratch, 'linked');
	fs.mkdirSync(realParent);
	fs.symlinkSync(realParent, linkedParent, linkType);
	const staticRoot = path.join(linkedParent, 'static');
	const copied = payload.stage(ROOT, staticRoot);
	staged = new Set(walk(staticRoot));
	check(
		copied === resolved.files.length,
		`stage() copied ${copied} files, the resolver lists ${resolved.files.length}`
	);
	const expected = new Set(resolved.files.map((file) => file.target));
	for (const target of expected) check(staged.has(target), `stage() did not write ${target}`);
	for (const target of staged) check(expected.has(target), `stage() wrote unexpected ${target}`);
	if (process.platform !== 'win32') {
		for (const file of resolved.files) {
			const sourceMode = fs.statSync(path.join(ROOT, file.source)).mode & 0o111;
			const stagedMode = fs.statSync(path.join(staticRoot, file.target)).mode & 0o111;
			check(sourceMode === stagedMode, `stage() changed the executable bits of ${file.target}`);
		}
	}
	// ...but never a link below that root, which would write the payload
	// outside the bundle
	const hijacked = path.join(scratch, 'hijacked');
	const outside = path.join(scratch, 'outside');
	fs.mkdirSync(hijacked);
	fs.mkdirSync(outside);
	fs.symlinkSync(
		outside,
		path.join(hijacked, path.basename(repoPaths.rel(repoPaths.APP_ID))),
		linkType
	);
	let refusal = '';
	try {
		payload.stage(ROOT, hijacked);
	} catch (error) {
		refusal = error.message;
	}
	check(
		refusal.startsWith('Unsafe payload directory'),
		`stage() did not refuse a link below its root: ${refusal || 'no error'}`
	);
	check(fs.readdirSync(outside).length === 0, 'stage() wrote through a link below its root');

	// The build's stage command copies tracked files only, so it must refuse an
	// untracked runtime file (a module never added would be missing at boot)
	// while leaving ignored state and untracked files of excluded groups alone
	const checkout = path.join(scratch, 'checkout');
	const writeFile = (relative, text) => {
		fs.mkdirSync(path.dirname(path.join(checkout, relative)), { recursive: true });
		fs.writeFileSync(path.join(checkout, relative), text);
	};
	writeFile(
		payload.MANIFEST_REL,
		JSON.stringify({
			trees: [{ source: 'driver', target: 'app', reason: 'fixture' }],
			external: [{ target: 'stamp.txt', owner: 'fixture', reason: 'fixture' }],
			exclude: [{ group: 'tests', reason: 'fixture', patterns: ['app/tests/**'] }]
		})
	);
	writeFile('.gitignore', '*.log\n');
	writeFile('driver/init.lua', 'require("modules.fresh")\n');
	writeFile('driver/tests/run.lua', '');
	writeFile('driver/modules/fresh.lua', 'return {}\n');
	writeFile('driver/tests/fresh_test.lua', '');
	writeFile('driver/cache.log', '');
	// A hook's GIT_DIR or GIT_INDEX_FILE would point the fixture at the real index
	const env = Object.fromEntries(
		Object.entries(process.env).filter(([key]) => !key.startsWith('GIT_'))
	);
	const git = (...args) => execFileSync('git', ['-C', checkout, ...args], { stdio: 'pipe', env });
	git('init', '-q');
	git('add', '--', 'driver/init.lua', 'driver/tests/run.lua');
	const stageCommand = (destination) =>
		spawnSync(
			process.execPath,
			[
				repoPaths.abs('tools.build', 'macos/macos-bundle-payload.cjs'),
				'stage',
				checkout,
				destination
			],
			{ encoding: 'utf8', env }
		);
	const untrackedRun = stageCommand(path.join(scratch, 'untracked-static'));
	check(
		untrackedRun.status !== 0 && untrackedRun.stderr.includes('driver/modules/fresh.lua'),
		`the stage command shipped a bundle without an untracked runtime file (exit ${untrackedRun.status})`
	);
	check(
		!untrackedRun.stderr.includes('fresh_test.lua') && !untrackedRun.stderr.includes('cache.log'),
		'the stage command refused an untracked test or an ignored file it never ships'
	);
	git('add', '--', 'driver/modules/fresh.lua');
	const trackedStatic = path.join(scratch, 'tracked-static');
	const trackedRun = stageCommand(trackedStatic);
	check(
		trackedRun.status === 0 && fs.existsSync(path.join(trackedStatic, 'app/modules/fresh.lua')),
		`the stage command failed once every runtime file was tracked: ${trackedRun.stderr}`
	);
	check(
		!fs.existsSync(path.join(trackedStatic, 'app/cache.log')),
		'the stage command shipped an ignored file'
	);

	const read = (target) =>
		target.startsWith('repo:')
			? readSpelled(path.join(ROOT, target.slice('repo:'.length)))
			: fs.readFileSync(path.join(staticRoot, target), 'utf8');
	// Outputs below Contents/Resources rather than the static root hold no
	// static-root reference.
	const externals = manifest.external
		.filter((entry) => entry.root === undefined)
		.map((entry) => entry.target);
	const verdict = audit({ staged, unfiltered: resolved.unfiltered, externals, read });
	errors.push(...verdict.problems);
	checkedReferences = verdict.checked;
	check(
		checkedReferences > 1000,
		`only ${checkedReferences} runtime references were judged: a scanner went blind`
	);

	// ===========================================
	// ===========================================
	// ======= 6/ Self-check =====================
	// ===========================================
	// ===========================================

	// One removal per reference kind: the audit must name the missing file
	const removals = [
		['ergoptia/src/common/core/text/engine/json.lua', 'a required shared Lua module'],
		['ergoptia/src/macos/ai/engine/network-retry.sh', 'a file a bootstrap script sources'],
		['ergoptia/src/common/ui/host_bridge.js', 'a script a WebView page loads'],
		['ergoptia/src/common/hotstrings/data/catalogue/defaults.toml', 'a shared data file'],
		[`${SHARED_ROOT}/tray/data/ergopti_tray_white.png`, 'a curated image read'],
		['ergoptia/src/macos/uv.lock', 'the committed MLX lock file'],
		['ergoptia/src/common/ui/vendor/LICENSES.md', 'the vendored code license notice']
	];
	for (const [removed, kind] of removals) {
		check(staged.has(removed), `self-check: ${removed} (${kind}) is not staged to begin with`);
		const mutated = new Set([...staged].filter((target) => target !== removed));
		const found = audit({
			staged: mutated,
			unfiltered: resolved.unfiltered,
			externals,
			read
		}).problems;
		check(
			found.some((problem) => problem.includes(removed)),
			`self-check: removing ${kind} (${removed}) went unreported`
		);
	}

	// One injection per forbidden group: the audit must refuse it
	const injections = [
		`${SHARED_ROOT}/settings/data/features/phone_parity.toml`,
		`${DRIVER_ROOT}/tests/run.lua`,
		`${SHARED_ROOT}/tests/corpus/x.json`,
		`${SHARED_ROOT}/tests/lua/format.lua`,
		`${DRIVER_ROOT}/README.md`,
		`${DRIVER_ROOT}/vendor/hs_asm/undocumented/touchdevice/watcher.so.dSYM/Contents/Info.plist`,
		`${DRIVER_ROOT}/launcher/Package.swift`,
		`${SHARED_ROOT}/ai/data/validate_api_providers.py`,
		'locales/fr.json',
		'img/social-preview.png',
		`${DRIVER_ROOT}/paths.toml`
	];
	for (const injected of injections) {
		const mutated = new Set([...staged, injected]);
		const found = audit({
			staged: mutated,
			unfiltered: resolved.unfiltered,
			externals,
			read: (target) => (target === injected ? '' : read(target))
		}).problems;
		check(
			found.some((problem) => problem.startsWith(injected)),
			`self-check: staging ${injected} went unreported`
		);
	}

	// Dropping a manifest exclusion must bring its files into the audit's view
	const withoutTests = payload.parseManifest(
		JSON.stringify({
			...repoPaths.readData(path.join(ROOT, payload.MANIFEST_REL)),
			exclude: manifest.exclude
				.filter((group) => group.group !== 'tests')
				.map(({ group, reason, patterns }) => ({ group, reason, patterns }))
		})
	);
	const leaked = payload.resolvePayload(withoutTests, payload.trackedFiles(ROOT, withoutTests));
	const leakedSet = new Set(leaked.files.map((file) => file.target));
	const leakedFound = audit({
		staged: leakedSet,
		unfiltered: leaked.unfiltered,
		externals,
		read: (target) =>
			target.startsWith('repo:')
				? read(target)
				: readSpelled(path.join(ROOT, leaked.files.find((file) => file.target === target).source))
	}).problems;
	check(
		leakedFound.some((problem) => problem.includes('excluded group tests')),
		'self-check: a manifest without its tests exclusion went unreported'
	);
} finally {
	fs.rmSync(scratch, { recursive: true, force: true });
}

// ===========================================
// ===========================================
// ======= 7/ Built external outputs =========
// ===========================================
// ===========================================

// v1.0.10 booted the owned runtime by default, but its app had no
// installed_physical_source.so: only the runtime build compiled that module,
// into a scaffold it never published, so the capture was refused and the
// tap-holds stayed off. The module is a declared external with a real owner in
// the build, at the path the Lua adapter loads, and the archive producer
// refuses a built bundle that lacks it (installed-source-module-2026-11-26).
const MODULE_LUA = repoPaths.expand(
	'{ergoptia.macos}/layouts/adapters/installed_physical_source.lua'
);
const moduleRelative = (
	readSpelled(path.join(ROOT, MODULE_LUA)).match(
		/^M\.MODULE_RELATIVE = "([^"\n]+)" \.\. "([^"\n]+)"$/m
	) || []
)
	.slice(1)
	.join('');
check(moduleRelative !== '', `${MODULE_LUA}: MODULE_RELATIVE not found`);
const STATIC_PREFIX = '/Contents/Resources/apps/';
const moduleExternal = manifest.external.find(
	(entry) => STATIC_PREFIX + entry.target === moduleRelative
);
check(
	moduleExternal !== undefined && moduleExternal.condition === undefined,
	`macos-bundle-manifest.json: no unconditional external entry ships ${moduleRelative}, which ${MODULE_LUA} loads`
);
// The build names the module below the bundled driver root, where it stages
// and signs it, so together they must spell the path the adapter loads.
const DRIVER_PREFIX = `${STATIC_PREFIX}${DRIVER_ROOT}/`;
const buildModule = (BUILD.match(/^INSTALLED_SOURCE_MODULE="([^"\n]+)"$/m) || [])[1] || '';
check(
	DRIVER_PREFIX + buildModule === moduleRelative &&
		BUILD.includes(
			repoPaths.expand('"$APP_PATH/Contents/Resources/{ergoptia.macos}/$INSTALLED_SOURCE_MODULE"')
		) &&
		BUILD.includes('"$driver_root/$INSTALLED_SOURCE_MODULE"'),
	`${BUILD_REL}: INSTALLED_SOURCE_MODULE must stage and sign ${moduleRelative}, the path the Lua adapter loads`
);
const buildMain = shellFunction(BUILD, 'main');
const luasocketAt = buildMain.indexOf(
	repoPaths.expand('{tools.build}/macos/bundle-macos-luasocket.sh')
);
const moduleAt = buildMain.indexOf('\n\tbuild_installed_source_module\n');
const signAt = buildMain.indexOf('\n\tcodesign_app\n');
check(
	luasocketAt >= 0 && moduleAt > luasocketAt && signAt > moduleAt,
	`${BUILD_REL}: main() must build the installed source module after the LuaSocket headers exist and before codesign_app`
);
check(
	matching.m`^\tpython3 "\$REPO_ROOT/{tools.build}/remap-runtime/publisher/build_installed_source_module\.py" `.test(
		shellFunction(BUILD, 'build_installed_source_module')
	),
	`${BUILD_REL}: build_installed_source_module() must compile through build_installed_source_module.py`
);

// The compile reuses the runtime build's module rows; the Python owner proves
// it here on every host, since only a Mac can run the compile itself.
const roster = spawnSync(
	'python3',
	[
		'-B',
		repoPaths.abs(
			'tools.build',
			'remap-runtime/publisher/tests/build_installed_source_module_test.py'
		)
	],
	{ encoding: 'utf8' }
);
check(
	roster.status === 0,
	`${repoPaths.expand('{tools.build}')}/remap-runtime/publisher/tests/build_installed_source_module_test.py failed: ${(roster.stderr || String(roster.error)).trim().split('\n').slice(-3).join(' | ')}`
);

/**
 * Builds a static root holding the given external targets as empty files.
 * @param {string} directory Fresh static root.
 * @param {string[]} targets Static-root-relative targets.
 */
function fabricate(directory, targets) {
	for (const target of targets) {
		const file = path.join(directory, ...target.split('/'));
		fs.mkdirSync(path.dirname(file), { recursive: true });
		fs.writeFileSync(file, '');
	}
}

const required = manifest.external.filter((entry) => entry.condition === undefined);
const outputs = fs.mkdtempSync(path.join(os.tmpdir(), 'ergopti-macos-externals-'));
try {
	const complete = path.join(outputs, 'complete');
	fabricate(
		complete,
		required.map((entry) => payload.externalPath(entry))
	);
	check(
		payload.missingExternals(manifest, complete).length === 0,
		'a bundle with every required external output must pass, conditional ones left out'
	);
	// The v1.0.10 layout: every other output present, the capture module absent.
	const app = path.join(outputs, 'Ergoptia.app');
	const released = path.join(app, 'Contents', 'Resources', 'static');
	fabricate(
		released,
		required.filter((entry) => entry !== moduleExternal).map((entry) => payload.externalPath(entry))
	);
	check(
		JSON.stringify(payload.missingExternals(manifest, released)) ===
			JSON.stringify([moduleExternal?.target]),
		'the v1.0.10 layout, without the installed source module, must be reported missing exactly it'
	);
	// The builders refuse that bundle before the release producer archives or
	// receipts it (the producer itself also serves the launcher's fixture apps).
	const guard = spawnSync(
		process.execPath,
		[
			repoPaths.abs('tools.build', 'macos/macos-bundle-payload.cjs'),
			'require-externals',
			ROOT,
			app
		],
		{ encoding: 'utf8' }
	);
	check(
		guard.status !== 0 && guard.stderr.includes(moduleExternal?.target ?? '<no module entry>'),
		`macos-bundle-payload.cjs require-externals: a bundle without the installed source module must be refused, got ${guard.status}: ${guard.stderr.trim().split('\n').slice(-3).join(' | ')}`
	);
	const guardCall = repoPaths.expand(
		'{tools.build}/macos/macos-bundle-payload.cjs" require-externals "$REPO_ROOT" "$APP_PATH"'
	);
	const builder = readSpelled(repoPaths.abs('tools.build', 'macos/build_macos_app.sh'));
	const archiveCall = builder.indexOf(
		repoPaths.expand(
			'{tools.build}/macos/release/macos-release-archives.cjs" "$APP_PATH" "$BUILD_DIR"'
		)
	);
	check(
		builder.split(guardCall).length === 2 &&
			archiveCall > 0 &&
			builder.indexOf(guardCall) < archiveCall,
		'build_macos_app.sh must refuse a bundle missing a required output before archiving it'
	);
	// The receipt step lives in the shared macOS build action, which
	// ci-macos.yml's package-macos and prerelease-fast.yml both run.
	const workflow = readSpelled(repoPaths.abs('github', 'actions/build-macos/action.yml'));
	const receiptGuard =
		repoPaths.expand(
			'node {tools.build}/macos/macos-bundle-payload.cjs require-externals "$PWD" "$PWD/build/macos/Ergoptia.app"\n'
		) +
		repoPaths.expand(
			'        node {tools.build}/macos/release/macos-release-archives.cjs --ci-receipt'
		);
	check(
		workflow.split(receiptGuard).length === 2,
		'the CI receipt step must refuse a bundle missing a required output before receipting it'
	);
} finally {
	fs.rmSync(outputs, { recursive: true, force: true });
}

if (errors.length > 0) {
	console.error('\x1b[31m[ERROR] macOS bundle payload guard:\x1b[0m');
	for (const error of errors) console.error(`  - ${error}`);
	process.exit(1);
}
console.log(
	`\x1b[32m[OK] macOS bundle payload: ${staged.size} staged files, ${checkedReferences} runtime references resolve, no excluded group is shipped, and the self-check caught every seeded regression.\x1b[0m`
);
