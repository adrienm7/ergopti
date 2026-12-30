--- tests/helpers/init.lua

--- ==============================================================================
--- MODULE: Test Helpers
--- DESCRIPTION:
--- Shared utilities for the test suite — module loading with a fresh `hs` stub,
--- fixture readers, lightweight assertions, and a minimal `describe/it` layer
--- usable when busted is unavailable.
---
--- FEATURES & RATIONALE:
--- 1. Per-test isolation: `load_with_stubs` resets `package.loaded` and the `hs`
---    global so every test starts from a clean slate.
--- 2. Timed runner: works under plain Lua 5.4 with native luv.hrtime;
---    falls through transparently to busted when present.
--- 3. Discoverable assertions: `assert_eq` and friends produce diff-style error
---    messages that point straight at the failing field.
--- ==============================================================================

local M = {}

-- A test file run on its own, without tests/run.lua, still loads these helpers
-- first: isolating here keeps its logs and config away from the account's own
-- ~/Library/Logs/<app folder>. Idempotent, the runner already isolated.
require("tests.lua.core.runner_home").isolate()

--- English formats of the keys a caption with several getters (caption_getters) reads.
--- Such a caption refuses a format without its placeholders, so a stub that echoes
--- the key (the usual one) would drop the whole row; a stub that replaces the
--- baseline starts from these. A numbered caption (caption_format "numbered")
--- refuses one without its {1} the same way: the keyboard groups' Add rows echo
--- their key followed by the modifiers they are filled with.
M.I18N_PLACEHOLDER_FORMATS = {
	["menu.llm.server_port_label"] = "%s server port: %s",
	["menu.tapholds.key_dance_tap"] = "Tap ×%s → %s",
	["menu.tapholds.key_dance_hold"] = "Tap ×%s then hold → %s",
	["menu.shortcuts.alt_add"] = "menu.shortcuts.alt_add {1}",
	["menu.shortcuts.ctrl_add"] = "menu.shortcuts.ctrl_add {1}",
	["menu.shortcuts.ctrl_shift_add"] = "menu.shortcuts.ctrl_shift_add {1}",
	["menu.shortcuts.cmd_add"] = "menu.shortcuts.cmd_add {1}",
	["menu.shortcuts.cmd_shift_add"] = "menu.shortcuts.cmd_shift_add {1}",
	["menu.shortcuts.cmd_ctrl_add"] = "menu.shortcuts.cmd_ctrl_add {1}",
	-- A group counted in its title (caption_count_policy) refuses an untranslated
	-- title, so the Shortcuts groups that count their entries carry their English.
	["menu.shortcuts.key_combinations"] = "Key combinations",
	["menu.shortcuts.script_shortcuts"] = "Script management shortcuts",
	["menu.shortcuts.personal"] = "Personal shortcuts",
	["menu.shortcuts.wrap_symbols"] = "Wrapping symbols",
	["menu.keep_awake.title"] = "☕ Keep awake",
	["menu.caps_word.title"] = "Caps Word",
}

--- The shared timing registry, built from the real file on first use. A fixture that virtualises
--- the file system or the shared paths calls M.provide_timings() before it does, so a call-time
--- read of the registry (`require("core.timing.engine.timings").sec(...)`) answers with the real values
--- instead of failing on a missing virtual constants.toml.
local REAL_TIMINGS = nil

--- Builds the real timing registry reader once, while the file system is real. The runner calls it
--- before any test; M.provide_timings() builds it on demand when a suite runs without the runner.
local function real_timings()
	if REAL_TIMINGS == nil then
		local silent = setmetatable({}, { __index = function() return function() end end })
		REAL_TIMINGS = require("core.timing.engine.timings_core").new({
			logger = silent, log = "timings", loaded_level = "done",
			shared_path = function(rel) return M.shared(rel) end,
			parse = require("core.text.engine.toml.reader").parse,
		})
	end
	return REAL_TIMINGS
end

--- Reads the registry now, before a fixture replaces the file system.
function M.warm_timings()
	real_timings()
end

--- Installs the real timing registry reader as the module the code under test requires.
function M.provide_timings()
	package.loaded["core.timing.engine.timings"] = real_timings()
end
local SourceFile = require("tests.support.source_file")
local NativePath = require("core.fs.engine.native_path")

-- Value formatting and stack-trace helpers shared with Linux (single source of truth).
local fmt = require("tests.lua.format")
local _timing = nil
local _current_module = nil
M.inspect = fmt.inspect
M.deep_equal = fmt.deep_equal

-- fail_msg closure: skip this helpers file when resolving test file:line.
local _fail_msg = fmt.fail_msg_for("helpers[/\\\\]init%.lua$")


-- ===================================
-- ===================================
-- ======= 1/ Path Resolution ========
-- ===================================
-- ===================================

--- Returns the absolute path of the Hammerspoon driver root.
--- The harness sets `package.path` to include the driver root before any
--- helper loads, so we recover it from that environment.
--- @return string Absolute path with trailing slash.
function M.driver_root()
	-- Resolve from the helper's own debug source path.
	local src = debug.getinfo(1, "S").source
	if src:sub(1, 1) == "@" then src = src:sub(2) end
	-- src is .../tests/helpers/init.lua — go two dirs up.
	local helper_dir = src:match("^(.*)[/\\]helpers[/\\]init%.lua$") or "./tests"
	return helper_dir:gsub("[/\\]tests$", "") .. "/"
end

--- True for a UI source: a file under a ui/ folder of any feature. The core/ui
--- feature's own name is no such folder: its adapters and engine are not UI
--- sources, its ui/ role folder is. A source ratchet partitioned by this keeps
--- a file in its tree whichever feature folder the structure plan moves it to.
--- @param relative string Driver-relative path, separated by "/".
--- @return boolean
function M.is_ui_source(relative)
	local rest = relative:gsub("^core/ui/", "")
	return ("/" .. rest):find("/ui/", 1, true) ~= nil
end

-- Top-level folders of the driver's production Lua, read once per process.
local _production_heads = nil

--- True when `name` is a module of this driver's production code: its first
--- segment is a top-level folder holding the driver's Lua (tests/ excluded),
--- and it does not resolve to a shared module. The folders come from the tree,
--- never from a list of their names, so a package.loaded sweep through this
--- predicate keeps covering a module that moves to another folder; a stub a
--- test placed under such a name is covered too.
--- @param name any A package.loaded key.
--- @return boolean
function M.is_driver_module(name)
	if type(name) ~= "string" then return false end
	if not _production_heads then
		local root = (M.driver_root():gsub("[/\\]$", ""))
		local paths, detail = require("tests.lua.core.runner_discovery").files(root, function(file)
			return file:match("%.lua$") ~= nil
		end, { tests = true })
		assert(paths, detail)
		local heads = {}
		for _, path in ipairs(paths) do
			local head = path:sub(#root + 2):match("^([^/\\]+)[/\\]")
			if head then heads[head] = true end
		end
		-- An empty inventory is no evidence: a sweep over it would clear nothing.
		assert(next(heads), "no production folder under " .. root)
		_production_heads = heads
	end
	local head = name:match("^([%w_]+)%.")
	if not head or not _production_heads[head] then return false end
	local file = package.searchpath(name, package.path)
	return not (file and file:gsub("\\", "/"):find("/_shared/", 1, true))
end

--- Returns the path to the tests/fixtures directory.
--- @return string Absolute path with trailing slash.
function M.fixtures_dir()
	return M.driver_root() .. "tests/fixtures/"
end

--- Resolves the writable scratch directory for test fixtures.
---
--- Ten test files used to spell this inline as
--- ``os.getenv("TEMP") or os.getenv("TMP") or "."``. On macOS -- the platform
--- this suite exists for -- TEMP and TMP are normally unset and TMPDIR is the
--- one that is set, so every one of those expressions resolved to `"."`: the
--- process working directory, which is the driver root. The suite therefore
--- wrote its .toml fixtures straight into the repository, and one of them left a
--- stable `.ergoptiplus-write-lock-v1` sidecar behind as tracked-looking dirt
--- (macos-test-fixtures-escape-into-the-repo).
---
--- Ordered TMPDIR first for that reason. There is deliberately no `"."` fallback
--- and no silent default: a machine with no writable scratch directory must fail
--- loudly here rather than quietly turn the checkout into one.
--- @return string Absolute native path, no trailing separator; forward slashes on Windows.
function M.temp_dir()
	local candidate = os.getenv("TMPDIR") or os.getenv("TEMP") or os.getenv("TMP")
		or "/tmp"
	if package.config:sub(1, 1) == "\\" then candidate = candidate:gsub("\\", "/") end
	candidate = NativePath.without_trailing_separators(candidate)
	-- A relative answer would land inside the checkout, which is the whole defect.
	if candidate == "" or not NativePath.is_absolute(candidate) then
		error("tests: no absolute scratch directory (TMPDIR/TEMP/TMP resolved to '"
			.. candidate .. "'); refusing to write fixtures into the checkout", 2)
	end
	return candidate
end

-- THE single source of truth for the shared-tree location in tests: a path
-- relative to the macOS driver root. _shared/ is a sibling of macos/ (both live
-- under ergopti_plus/), so it sits one level up. A future rename of the
-- _shared/ tree only needs editing this one constant.
local SHARED_REL = "../_shared"

--- Resolves a path inside the _shared/ tree, relative to the driver root.
--- Mirrors the production Paths.shared contract (nil/"" -> the shared root dir).
--- Every test that needs a shared resource MUST go through this helper rather
--- than hand-rolling ``driver_root() .. "../_shared/..."`` so the folder name
--- lives in exactly one place.
--- @param rel string|nil Path relative to _shared/, e.g. ``"llm/models.json"``.
--- @return string Absolute path.
function M.shared(rel)
	local root = M.driver_root() .. SHARED_REL
	if rel and rel ~= "" then
		return root .. "/" .. rel
	end
	return root
end


-- Read canonical data before individual fixtures replace file and environment ports.
-- The shared TOML writer splices the refused setting into this notice's {1}: a stub
-- that echoes the key would hide that name, so the baseline carries the real format.
-- It is read on first use: a suite that re-roots the driver has no locale tree.
local CASE_TWIN_KEY = "dialog.config_save.case_twin"
setmetatable(M.I18N_PLACEHOLDER_FORMATS, { __index = function(formats, key)
	if key ~= CASE_TWIN_KEY then return nil end
	local english = require("core.i18n.engine.product_names").fill_catalogue(
		require("core.text.engine.json").decode(SourceFile.read(M.shared("core/i18n/data/locales/en.json"))))
	rawset(formats, key, assert(english[key], "the case-twin notice is localized"))
	return formats[key]
end })
local logger_privacy_policy = SourceFile.read(M.shared("diagnostics/data/redaction.json"))
local logger_privacy_owners = setmetatable({}, { __mode = "k" })

--- Gives a real logger instance the same explicit privacy boot as production.
--- Existing injected logger doubles do not own persisted sinks.
--- @param logger table Logger instance or fixture double.
--- @return table The same instance.
function M.admit_logger_privacy(logger)
	if type(logger.initialize_privacy) == "function" and not logger_privacy_owners[logger] then
		logger.initialize_privacy(logger_privacy_policy, { home = "/Users/PrivateUser", user = "PrivateUser" })
		logger_privacy_owners[logger] = true
	end
	return logger
end





-- =====================================
-- =====================================
-- ======= 2/ Module Stub Loader =======
-- =====================================
-- =====================================

--- Adds the native task environment surface to a historical task double.
--- Real Hammerspoon task userdata always expose both methods. Preserve partial
--- doubles unchanged so tests can still model a malformed or refusing native
--- implementation explicitly.
--- @param task any Candidate native task double.
--- @param initial table|nil Initial string environment.
--- @return any task The same candidate.
function M.attach_native_task_environment(task, initial)
	if type(task) ~= "table" or task.environment ~= nil
		or task.setEnvironment ~= nil then
		return task
	end

	local task_environment = {}
	for key, value in pairs(initial or {
		HOME = "/Users/tester",
		PATH = "/usr/bin:/bin",
	}) do
		task_environment[key] = value
	end

	function task:environment()
		local copy = {}
		for key, value in pairs(task_environment) do copy[key] = value end
		return copy
	end

	function task:setEnvironment(candidate)
		task_environment = {}
		for key, value in pairs(candidate or {}) do task_environment[key] = value end
		return self
	end

	return task
end

--- Runs a fixture against freshly required modules, then restores the exact
--- package cache entries even if setup or an assertion raises. Stateful parent
--- modules and their exact-owned children must be listed together; otherwise a
--- reload creates an impossible hybrid that production correctly refuses.
--- @param module_names string[] Unique dotted Lua module names.
--- @param callback function Fixture callback.
--- @return ... Callback results.
function M.with_fresh_modules(module_names, callback)
	assert(type(module_names) == "table", "module_names must be a table")
	assert(type(callback) == "function", "callback must be a function")
	local saved = {}
	local seen = {}
	local owned_names = {}
	local count = 0
	-- Validate the complete ownership set before changing any cache entry.
	for index, module_name in pairs(module_names) do
		assert(type(index) == "number" and index >= 1 and index % 1 == 0,
			"module_names must use positive integer indices")
		assert(type(module_name) == "string" and module_name ~= "",
			"module_names entries must be non-empty strings")
		assert(not seen[module_name], "duplicate module name: " .. module_name)
		seen[module_name] = true
		owned_names[index] = module_name
		count = count + 1
	end
	for index = 1, count do
		assert(owned_names[index] ~= nil, "module_names must be a dense sequence")
	end
	for index, module_name in ipairs(owned_names) do
		saved[index] = package.loaded[module_name]
		package.loaded[module_name] = nil
	end

	local outcome = { n = 0 }
	local function capture(...)
		outcome.n = select("#", ...)
		for index = 1, outcome.n do outcome[index] = select(index, ...) end
	end
	capture(xpcall(callback, debug.traceback))
	-- The callback may mutate its input table, but cannot redirect restoration.
	for index, module_name in ipairs(owned_names) do
		package.loaded[module_name] = saved[index]
	end
	if not outcome[1] then error(outcome[2], 0) end
	return (table.unpack or unpack)(outcome, 2, outcome.n)
end

local active_stub_scope

--- Reloads a module after wiping the package cache and stubbing `hs`.
--- @param module_name string Dotted Lua module name to require.
--- @param hs_overrides table|nil Optional table merged onto the default `hs` stub.
--- @return any The module's return value.
-- The interpreter the modelled Mac of load_with_stubs resolves: the universal
-- python3 of its Command Line Tools.
M.HEALTHY_PYTHON = "/Library/Developer/CommandLineTools/usr/bin/python3"

local _python_resolver_chunk = nil

--- A fresh real adapters.python_interpreter over a modelled Apple silicon Mac
--- whose only interpreter is HEALTHY_PYTHON, universal.
--- @return table resolver
function M.healthy_python_resolver()
	if _python_resolver_chunk == nil then
		_python_resolver_chunk = assert(loadfile(M.driver_root() .. "ai/adapters/python_interpreter.lua"))
	end
	local resolver = _python_resolver_chunk()
	local universal = "\202\254\186\190" .. "\0\0\0\2"
		.. "\1\0\0\7" .. string.rep("\0", 16) .. "\1\0\0\12" .. string.rep("\0", 16)
	resolver._set_deps({
		read_head = function(path)
			if path == M.HEALTHY_PYTHON then return universal end
			return nil
		end,
		realpath = function(path) return path end,
		getenv = function() return nil end,
		select_link_target = function() return nil end,
		process_arch = function() return "arm64" end,
	})
	return resolver
end

function M.load_with_stubs(module_name, hs_overrides)
	local loaded = package.loaded
	local scope = active_stub_scope
	if scope then
		loaded = setmetatable({}, {
			__index = package.loaded,
			__pairs = function() return pairs(package.loaded) end,
			__newindex = function(_, name, value)
				if not scope.seen[name] then
					scope.seen[name] = true
					scope.saved[name] = package.loaded[name]
				end
				package.loaded[name] = value
			end,
		})
	end
	-- Drop any previous instance so module-level state resets between tests.
	--
	-- Only the NAMED module, deliberately. Clearing the subtree as well looks
	-- like the more thorough choice and breaks twenty-one tests: many place a
	-- stub submodule in loaded and then load the parent to assert it
	-- calls into that stub, and wiping the subtree throws the stub away. The
	-- caller decides what its module tree contains; this helper does not.
	--
	-- The cost is a real one and worth naming: a submodule that captures `hs`
	-- with `local hs = hs` at load time keeps whatever stub was global when IT
	-- was first required, and no later call here can reach it. A test that needs
	-- such a submodule re-read must clear it itself.
	loaded[module_name] = nil
	-- Foreign ledger readers retain the native hash API across ingest turns.
	loaded["diagnostics.adapters.foreign_ledger_snapshot"] = nil
	if module_name == "metrics.engine.reader.export" or module_name == "diagnostics.adapters.foreign_ledger_snapshot" then
		loaded["core.timing.engine.paced_job"] = nil
		loaded["core.events.timer_scheduler"] = nil
	end
	-- The keystats and its process-lifetime physical-source settlement port
	-- form one ownership unit. A fresh fixture parent cannot inherit a child
	-- bound to the preceding CoreState; the scoped proxy restores both caches.
	if module_name == "metrics.engine" or module_name == "metrics.engine.init" then
		loaded["metrics.engine.capture.physical_accounting_mode"] = nil
	end
	-- Expander and TerminatorReplay form one ownership unit: Expander.init now
	-- consumes the replay module's exact commitment, and replay correctly refuses
	-- rebinding to a different CoreState. Reloading only the parent would therefore
	-- create an impossible hybrid fixture (fresh parent, stale child).
	if module_name == "hotstrings.engine.expander.expander" then
		loaded["hotstrings.engine.expander.terminator_replay"] = nil
	end
	-- The system-action facade now exposes three stateful child owners. Reloading
	-- only the facade would retain their pause claims, exact native debt, and the
	-- previous test's native contracts as an impossible fresh-parent/stale-child
	-- composition.
	if module_name == "shortcuts.engine.actions.system" then
		loaded["shortcuts.engine.actions.system_pixel"] = nil
		loaded["shortcuts.engine.actions.system_mouse"] = nil
		loaded["shortcuts.engine.actions.screenshot_save"] = nil
	end
	-- The Shortcuts facade starts and stops the navigation layer's wheel owner:
	-- a fresh facade must not inherit the previous fixture's bound scroll tap.
	if module_name == "shortcuts.engine" or module_name == "shortcuts.engine.init" then
		loaded["shortcuts.engine.layer_wheel"] = nil
	end
	if module_name == "shortcuts.engine.actions.text" or module_name == "hotstrings.engine.expander.utils" then
		loaded["clipboard.adapters.clipboard"] = nil
	end
	-- Every screen-capture owner shares the flow's once-per-process permission
	-- prompt. A fresh owner must not inherit the previous fixture's prompt.
	if module_name == "shortcuts.engine.actions.system"
		or module_name == "shortcuts.engine.actions.system_pixel"
		or module_name == "shortcuts.engine.actions.screenshot_save"
		or module_name == "gestures.engine.actions" then
		loaded["shortcuts.engine.actions.screen_capture_flow"] = nil
	end
	-- Dependency checkers and their backend-local pause controller form one
	-- stateful ownership unit. A fresh checker must never inherit the previous
	-- fixture's registered owner, epoch token, or resume-stage timer.
	if module_name == "ai.engine.local_servers.mlx_deps_checker"
		or module_name == "ai.engine.ollama.deps_checker" then
		loaded["ai.engine.bootstrap.dependency_bootstrap_pause_owner"] = nil
	end
	loaded["hs"] = nil
	-- Force a fresh stub table each call so overrides from one test never leak
	-- into the next. Modules that override hs.execute or hs.timer with a partial
	-- table would otherwise corrupt the shared singleton for all later tests.
	loaded["tests.stubs.hs"] = nil

	-- Fresh hs stub for this test
	local hs_stub = require("tests.stubs.hs")
	hs_stub.__reset()

	if type(hs_overrides) == "table" then
		for k, v in pairs(hs_overrides) do hs_stub[k] = v end
	end

	-- Every real hs.task userdata exposes environment()/setEnvironment(). Most
	-- historical unit doubles predate that surface and focus on an unrelated
	-- lifecycle edge. Complete only doubles that omit BOTH methods, so security
	-- regressions can still inject partial/refusing implementations explicitly.
	if type(hs_stub.task) == "table" and type(hs_stub.task.new) == "function" then
		local native_task_new = hs_stub.task.new
		hs_stub.task.new = function(...)
			return M.attach_native_task_environment(native_task_new(...))
		end
	end

	_G.hs = hs_stub
	-- Anchor the stub under the bare "hs" key so that any subsequent
	-- `require("hs")` call in the harness or cascaded modules returns
	-- exactly this same stub — not a fresh reload. Without this, Lua
	-- re-executes tests/stubs/hs.lua and creates a second KEYSTROKES
	-- table; keyStroke/keyStrokes closures captured by utils and expander
	-- would then write to the first table while the harness reads from the
	-- second, making all keystroke assertions see 0 entries.
	loaded["hs"] = hs_stub

	-- Clear any partial or stubbed lib.text_utils installed by a previous test file
	-- (e.g. test_apply_prediction_arms_guard.lua installs a minimal stub that lacks
	-- utf8_len / repl_title). Without this, modules that capture text_utils at
	-- require-time get the stub instead of the full shared module, causing
	-- "attempt to call a nil value (field 'utf8_len')" crashes in subsequent tests.
	-- core/text/engine/utils_core.lua is pure Lua with no hs deps, so reloading it is safe.
	loaded["core.text.engine.utils"] = nil

	-- Clear any toml_codec stub installed at module level by test files that
	-- treat it as a native C library (e.g. test_config.lua). The real codec is
	-- pure Lua and loads fine in CI; the stub's encode() returns "" which
	-- causes preferences.save() to write an empty TOML file and all persistence
	-- tests to see flat = {}.
	loaded["core.text.engine.toml.codec"]   = nil
	loaded["core.text.engine.toml_codec"]       = nil
	loaded["core.text.engine.toml_codec.codec"] = nil

	-- Clear any partial lib.timings stub installed at module level by test files
	-- that only need M.sec (e.g. test_apply_prediction_paste_ops.lua installs
	-- { sec = function() ... end }, no M.ms). lib.timings has no hs dependency
	-- and is cheap to re-parse from constants.toml, so always reloading the real
	-- module is safe. Without this, any later test whose require chain reaches
	-- modules.keystats (which calls Timings.ms(...) at module load time, e.g.
	-- via modules.keymap.llm_bridge) crashes with "attempt to call a nil value
	-- (field 'ms')" the moment modules.keystats is not already cached.
	-- The real registry itself is immutable and survives: a fixture that
	-- virtualised the file system installed it through M.provide_timings(), and
	-- re-parsing constants.toml here would fail under that virtual file system.
	if loaded["core.timing.engine.timings"] ~= REAL_TIMINGS then loaded["core.timing.engine.timings"] = nil end

	-- Clipboard borrowing admission is process-global: each test starts with no
	-- borrower registered by a previous test's module instances.
	loaded["clipboard.borrowers"] = nil

	-- Drop the keyboard-layout install / input-source modules (split out of
	-- layouts/ui/menu/keyboard_layout.lua in audit F4). They hold session caches and
	-- capture `local hs` at require-time, so a test that stubs hs.task to drive the
	-- async active-layout probe must get them reloaded under the fresh stub — not a
	-- cached instance bound to a previous test's hs. Same rationale as text_utils.
	loaded["layouts.engine.registry.install"] = nil
	loaded["layouts.engine.input_sources"]  = nil
	loaded["keyboard.adapters.one_shot_shift"] = nil
	-- The console owner captures the native API and must follow the current stub.
	loaded["diagnostics.ui.console_window"] = nil
	-- The header pill's centring owner keeps one started session and its
	-- measured widths: a fresh menu fixture must not inherit a previous one.
	loaded["menu.ui.builder.badge_measure"] = nil
	-- The Accessibility adapter remembers which application left a read
	-- unanswered and captures hs: each test starts with no cooldown.
	loaded["onboarding.adapters.accessibility_permission"] = nil

	-- Drop every cached hotstrings.engine.expander.registry* sub-module (registry.lua was split
	-- into registry_groups.lua + registry_index.lua). All three capture `local hs = hs`
	-- at require-time; when a test file requires only "hotstrings.engine.expander.registry" (which
	-- itself requires the two split files), load_with_stubs's first line only clears
	-- the exact module_name key, leaving registry_index/registry_groups cached from
	-- whatever earlier test file first required them — bound to THAT test's now
	-- disconnected hs stub instance. Registry.is_section_enabled then silently
	-- reads/writes hs.settings against a stale store for the rest of the run
	-- (F-HIGH-23 fix). Pattern-based like the ui.menu sweep above so any future split
	-- under hotstrings.engine.expander.registry* is covered automatically.
	for name in pairs(loaded) do
		if type(name) == "string" and name:match("^hotstrings%.engine%.expander%.registry") then
			loaded[name] = nil
		end
	end

	-- Drop every cached ui.menu.* module so a menu builder that captured lib.i18n at
	-- require-time (e.g. menu_karabiner / menu_utils call i18n.section) is ALWAYS
	-- re-bound to THIS test's canonical lib.i18n stub set below — never a section-less
	-- `{ get = ... }` stub a previous test file installed at module scope. Without this
	-- the full run.lua suite was order/GC-dependently RED at menu_karabiner.lua:317
	-- (i18n.section nil), masking real regressions behind a flaky failure (F-T1).
	-- Setting an existing key to nil during pairs() is safe (only ADDING keys is not).
	-- The menu modules sit under ui.menu before the structure moves and under each
	-- feature's ui/menu (settings.ui.menu.paths, updater.ui.menu_about) and the menu
	-- feature itself after them, so the sweep reads a name's first two segments
	-- rather than one prefix a structure step would respell.
	for name in pairs(loaded) do
		local first, second
		if type(name) == "string" then first, second = name:match("^([%w_]+)%.?([%w_]*)") end
		if first and ((first == "ui" and second == "menu") or (first == "menu" and second == "ui")
			or name:find("^[%w_]+%.ui%.menu")) then
			loaded[name] = nil
		end
	end

	-- Always inject a minimal lib.i18n stub so that modules calling i18n.get()
	-- at require-time (terminators, conflicts, actions, profiles …) never crash
	-- with "attempt to call a nil value (field 'get')". The real lib.i18n depends
	-- on hs.settings and locale JSON files unavailable in headless unit tests.
	-- Tests that need a richer stub should override loaded["core.i18n.engine.i18n"]
	-- AFTER calling load_with_stubs (this baseline is always restored here).
	-- decorate_section / section mirror the real i18n: menu builders (via
	-- ui.menu.menu_utils.build_section_header) wrap disabled headers in the
	-- shared header format (menu.labels), so the stub must expose them or any builder
	-- that renders a section header crashes with a nil-field call.
	-- A caption that takes several getters (caption_getters) refuses a format without its
	-- placeholders, so the keys the AI menu builds that way carry their English format.
	local PLACEHOLDER_FORMATS = M.I18N_PLACEHOLDER_FORMATS
	loaded["core.i18n.engine.i18n"] = {
		get             = function(key) return PLACEHOLDER_FORMATS[key] or key end,
		-- get answers a key it cannot translate with the key itself, so only a
		-- key with a format resolves.
		has             = function(key) return PLACEHOLDER_FORMATS[key] ~= nil end,
		get_locale      = function() return "fr" end,
		set_locale      = function() end,
		decorate_section = function(text) return require("menu.engine.labels").decorate_section(text) end,
		section          = function(key) return require("menu.engine.labels").decorate_section(key) end,
		-- Mirrors the real {n} substitution. A stub narrower than the module it
		-- stands in for is how a production call to a missing function reaches
		-- nil under test and nobody notices: every consumer of i18n.format would
		-- otherwise crash here for a reason that has nothing to do with its own bug.
		format          = function(key, ...)
			local text = tostring(key)
			local args = table.pack(...)
			for n = 1, args.n do
				text = text:gsub("{" .. n .. "}", (tostring(args[n]):gsub("%%", "%%%%")))
			end
			return text
		end,
	}

	-- Stub lib.paths so that any module (e.g. llm/api_remote, profiles resolution)
	-- can find _shared/ai/data/api_providers.json and profiles.json during headless
	-- tests. Without this, io.open fails or returns nil path, causing "not found"
	-- errors in tests that load api_remote or exercise catalogue-dependent code.
	loaded["core.fs.engine.paths"] = {
		-- Single shared-tree resolver: all three helpers delegate to M.shared so
		-- the folder name lives in exactly one place (SHARED_REL). Mirrors the
		-- production Paths.shared contract (nil/"" → the shared root dir).
		shared          = function(rel) return M.shared(rel) end,
		shared_root     = function() return M.shared() end,
		shared_llm_path = function(name) return M.shared("ai/data/" .. name) end,
		find_from_configdir = function(relative_target)
			-- relative_target is usually "{i18n}/data/locales"
			-- M.driver_root() is .../apps/ergoptia/src/macos/
			-- We want to return .../relative_target
			return M.driver_root() .. "../../" .. relative_target
		end,
	}

	-- adapters.python_interpreter reads the host's own interpreters, which a CI
	-- runner has (an Intel /usr/local, its Command Line Tools) and a Linux host
	-- lacks. Every other module under test gets the REAL resolver over a
	-- modelled Apple silicon Mac whose developer tools hold a universal python3
	-- (HEALTHY_PYTHON); a test of a refusal replaces its deps with _set_deps.
	if module_name ~= "ai.adapters.python_interpreter" then
		loaded["ai.adapters.python_interpreter"] = M.healthy_python_resolver()
	end

	-- Register sub-module aliases so that `require("hs.json")` etc. resolve to
	-- the same tables as `hs.json`. Some production modules call require("hs.*")
	-- directly rather than accessing the global `hs` table.
	local hs_sub_modules = {
		"json", "fs", "sqlite3", "timer", "http", "logger",
		"settings", "keycodes", "eventtap", "canvas", "styledtext",
		"notify", "dialog", "application", "window", "host",
		"pathwatcher", "urlevent", "pasteboard", "osascript",
		"spaces", "fnutils", "inspect", "task", "webview",
		"distributednotifications", "image", "menubar", "hotkey",
	}
	for _, sub in ipairs(hs_sub_modules) do
		if hs_stub[sub] ~= nil then
			loaded["hs." .. sub] = hs_stub[sub]
		end
	end

	local result = require(module_name)
	if module_name == "core.logger.engine.logger" then M.admit_logger_privacy(result) end
	return result
end

--- Restores native stub state and every cache entry written by load_with_stubs.
--- Callers still name direct injections and real transitive consumers: require's
--- automatic cache publications are not writes performed by the loader.
--- @param module_names string[] Explicit fixture-owned modules.
--- @param callback function Runs construction, callbacks and assertions.
--- @return ... Callback results.
function M.with_stub_scope(module_names, callback)
	return M.with_fresh_modules(module_names, function()
		local previous_scope = active_stub_scope
		local previous_hs = rawget(_G, "hs")
		local scope = { seen = {}, saved = {} }
		active_stub_scope = scope
		local outcome = table.pack(xpcall(callback, debug.traceback))
		for name in pairs(scope.seen) do
			package.loaded[name] = scope.saved[name]
		end
		_G.hs = previous_hs
		active_stub_scope = previous_scope
		if not outcome[1] then error(outcome[2], 0) end
		return table.unpack(outcome, 2, outcome.n)
	end)
end

--- Reads the contents of a fixture file relative to tests/fixtures/.
--- @param relative_path string Path under tests/fixtures.
--- @return string|nil File contents or nil if unreadable.
function M.read_fixture(relative_path)
	local path = M.fixtures_dir() .. relative_path
	local fh = io.open(path, "r")
	if not fh then return nil end
	local body = fh:read("*a")
	fh:close()
	return body
end

--- Production sources, read once per process.
---
--- The scan used to re-run its `find`/`dir` and re-read all 201 production files
--- on EVERY call, and there are several hundred call sites: ~3.3 MB of file I/O
--- per read, ~1.2 GB per suite run, for a tree that no test is allowed to
--- mutate. Caching it is what makes the symbol-keyed scan affordable enough to
--- be the DEFAULT way a source invariant is written rather than a reluctant
--- alternative to naming a path.
--- @type table|nil
local _production_sources = nil

--- Loads (once) every production Lua file under the driver root.
--- @return table Array of file bodies, tests/ excluded.
--- Source text in which each generated config-key reference reads as the quoted string it
--- stands for, for tests that scan driver source for the literal a call passes. A name the
--- generated tables do not hold is left as written, so the scan still refuses it.
--- @param text string Lua source text.
--- @return string expanded
function M.expand_config_keys(text)
	local keys = require("settings.engine.keys")
	local function resolve(whole, root_table, name)
		local found, tbl = pcall(function() return keys[root_table] end)
		if not found then return whole end
		local ok, value = pcall(function() return tbl[name] end)
		return ok and type(value) == "string" and string.format("%q", value) or whole
	end
	text = text:gsub('require%("settings.engine.keys"%)%.(%u+)%.([%u%d_]+)', function(root_table, name)
		return resolve('require("settings.engine.keys").' .. root_table .. "." .. name, root_table, name)
	end)
	return (text:gsub("ConfigKeys%.(%u+)%.([%u%d_]+)", function(root_table, name)
		return resolve("ConfigKeys." .. root_table .. "." .. name, root_table, name)
	end))
end

local function production_sources()
	if _production_sources then return _production_sources end

	local Discovery = require("tests.lua.core.runner_discovery")

	-- The relative directory census excludes the harness, never a checkout's parents.
	-- Native pathnames remain data, including newlines and shell syntax.
	local paths, detail = Discovery.files(M.driver_root(), function(name)
		return name:match("%.lua$") ~= nil
	end, { tests = true })
	assert(paths, detail)

	local bodies = {}
	for _, path in ipairs(paths) do
		bodies[#bodies + 1] = M.expand_config_keys(SourceFile.read(path))
	end

	-- A completed but empty inventory is not reusable source evidence. Leaving
	-- it uncached lets the caller's coverage floor reject it and permits a retry.
	if #bodies > 0 then _production_sources = bodies end
	return bodies
end

--- Returns the concatenated production source containing an optional symbol.
---
--- Source-invariant tests must not name a production file: the implementation
--- can be split or moved without turning a useful invariant into a path error.
--- The scan deliberately excludes tests/ and works with the plain Lua runner on
--- macOS, Linux CI, and Windows.
---
--- The returned string is the concatenation of every production file containing
--- `symbol`, so a selector matching two files changes what the caller asserts —
--- pick one unique to the module under test, and prefer a declaration over a
--- path-like literal.
--- @param symbol string|nil Optional literal to select relevant source files.
--- @return string|nil Matching production Lua source, or nil when not found.
function M.read_driver_source(symbol)
	local parts = {}
	for _, body in ipairs(production_sources()) do
		if not symbol or body:find(symbol, 1, true) then
			parts[#parts + 1] = body
		end
	end
	if #parts == 0 then return nil end
	return table.concat(parts, "\n")
end

--- Whether a driver-relative path is a menu source: under ui/menu before the
--- structure moves, then a feature's ui/menu/ or ui/menu_<x> and the menu
--- feature's ui/ tree. Read by segments, which no structure step respells.
--- @param path string Driver-relative path, forward slashes.
--- @return boolean
local function is_menu_source_path(path)
	local segments = {}
	for segment in path:gmatch("[^/]+") do segments[#segments + 1] = segment end
	if segments[1] == "menu" and segments[2] == "ui" then return true end
	for index = 1, #segments - 1 do
		local following = segments[index + 1]
		if segments[index] == "ui" and (following == "menu" or following:find("^menu_")) then return true end
	end
	return false
end

--- Returns the concatenated source of every production menu module, found by
--- the path its header names, wherever its feature folder keeps it.
--- @return string|nil source nil when no menu module is found.
function M.read_menu_source()
	local parts = {}
	for _, body in ipairs(production_sources()) do
		local header = body:match("^%-%-%- (%S+)")
		if header and is_menu_source_path(header) then parts[#parts + 1] = body end
	end
	if #parts == 0 then return nil end
	return table.concat(parts, "\n")
end

--- The ONE production file containing `symbol`, for invariants about ORDER.
---
--- read_driver_source concatenates every matching file, which is right for
--- "does this appear anywhere" and wrong for "does A appear before B": byte
--- offsets across unrelated files answer a question nobody asked. The boot
--- guard compared `hs.shutdownCallback = function` against `"keyboard.engine"`
--- that way; both live in init.lua, but two OTHER files carry the second marker
--- alone, so whichever the scan reached first decided the verdict.
---
--- Sorting the scan made that deterministic. It did not make it meaningful —
--- init.lua happens to sort first, so the guard would have passed for a reason
--- unrelated to what it asserts. Ordering is a property of one translation
--- unit, and this returns one or fails.
---
--- Still no path is named: the caller gives a symbol, not a file, so the
--- implementation can move.
--- @param symbol string A string unique to the file being asked for.
--- @return string|nil body, string|nil err Body, or nil plus why.
function M.read_driver_unit(symbol)
	if type(symbol) ~= "string" or symbol == "" then
		return nil, "read_driver_unit() needs a symbol to look for"
	end
	local matches = {}
	for _, body in ipairs(production_sources()) do
		if body:find(symbol, 1, true) then matches[#matches + 1] = body end
	end
	if #matches == 0 then
		return nil, string.format("no production file contains %q", symbol)
	end
	if #matches > 1 then
		return nil, string.format(
			"%d production files contain %q — an ordering invariant needs a symbol "
				.. "unique to one file, or it compares offsets across unrelated sources",
			#matches, symbol)
	end
	return matches[1]
end

--- The module name a driver-relative source path is required by: dots for
--- slashes, `.lua` dropped, and a package's `init` dropped. Whole-tree scans key
--- their allowlists by this name, as the code names the module, never by path.
--- @param rel string Path under the driver root, e.g. "metrics/engine/init.lua".
--- @return string module_name e.g. "metrics.engine".
function M.module_name_of(rel)
	local name = rel:gsub("\\", "/"):gsub("^%./", ""):gsub("%.lua$", ""):gsub("/", ".")
	return (name:gsub("%.init$", ""))
end

--- The source of a production module, resolved from its module name through
--- package.searchpath exactly as require would find it (the Linux helper of the
--- same name is its twin).
--- The read goes through SourceFile, so an open, read or close failure raises
--- naming its phase and path instead of reading as an absent module.
--- @param module_name string Dotted module name, e.g. "core.fs.engine.dir".
--- @return string|nil body, string|nil err Body, or nil plus why the module is not found.
function M.read_module_source(module_name)
	local path, missing = package.searchpath(module_name, package.path)
	if not path then
		-- Loaded here: the end-to-end bootstrap reads these helpers without the native SDK
		path = require("tests.lua.core_lifecycle.driver_tests").path((M.driver_root():gsub("/$", "")), module_name)
		if not require("luv").fs_stat(path) then return nil, missing end
	end
	return SourceFile.read(path)
end




-- ==================================
-- ==================================
-- ======= 3/ Assertions ============
-- ==================================
-- ==================================

--- Convenience aliases to the shared format module (single source of truth).
--- deep_equal is used by assert_eq and is also available to test files.
local deep_equal = fmt.deep_equal

-- The seven assertions come from _shared/tests/lua/assertions.lua. Both drivers
-- carried their own copy: six of the seven bodies were byte-identical once
-- whitespace was normalised, and the seventh differed by a single COMMENT line.
-- Two copies of an assertion library is two places for a fix to land in one of,
-- and every other test's credibility rests on these.
--
-- fail_msg is injected because it is the one genuinely per-driver part: it skips
-- the stack frames belonging to THIS file so a failure reports the caller's line.
local _assertions = require("tests.lua.assertions").build("helpers[/\\\\]init%.lua$", fmt)
M.assert_eq        = _assertions.assert_eq
M.assert_true      = _assertions.assert_true
M.assert_nil       = _assertions.assert_nil
M.assert_not_nil   = _assertions.assert_not_nil
M.assert_type      = _assertions.assert_type
M.assert_contains  = _assertions.assert_contains
M.assert_throws    = _assertions.assert_throws












--- ===================================
--- ===================================
--- ======= 4/ Mini Test Runner =======
--- ===================================
--- ===================================

local _suite_results = { passed = 0, failed = 0, failures = {} }
local _before_each_fn = nil
-- When set (via --only), M.it runs only tests whose name contains this substring.
local _only_filter = nil

--- Declares a test suite (analogous to busted’s `describe`).
--- @param name string Suite name, printed in the output.
--- @param fn function Suite body that calls `it()`.
function M.describe(name, fn)
	print(string.format("\n=== %s ===", name))
	-- Save and reset before_each so nested describes don’t inherit the outer hook
	local prev_before_each = _before_each_fn
	_before_each_fn = nil
	local ok, err = pcall(fn)
	_before_each_fn = prev_before_each
	if not ok then
		print(string.format("  ! suite error: %s", tostring(err)))
		_suite_results.failed = _suite_results.failed + 1
		_suite_results.failures[#_suite_results.failures + 1] = {
			name = name, err = tostring(err), kind = "suite", module = _current_module,
		}
	end
end

--- Registers a function to run before each subsequent `it()` in the current describe block.
--- @param fn function Setup function to run before each test.
function M.before_each(fn)
	_before_each_fn = fn
end

--- Declares a single test case (analogous to busted’s `it`).
--- @param name string Test name, printed in the output.
--- @param fn function Test body.
function M.it(name, fn)
	-- --only <substr>: run only tests whose name contains the filter (plain
	-- substring, no Lua pattern magic) so one behaviour can be re-run in
	-- isolation from a red message.
	local ok, err
	if _timing then
		ok, err = _timing.case(name, fn, _before_each_fn, _only_filter, _current_module)
		if ok == nil then return end
	else
		if _only_filter and not string.find(name, _only_filter, 1, true) then return end
		ok, err = pcall(function()
			if _before_each_fn then _before_each_fn() end
			fn()
		end)
	end
	if ok then
		_suite_results.passed = _suite_results.passed + 1
		print("  ok   " .. name)
	else
		_suite_results.failed = _suite_results.failed + 1
		_suite_results.failures[#_suite_results.failures + 1] = { name = name, err = tostring(err), kind = "case", module = _current_module }
		print("  FAIL " .. name .. " — " .. tostring(err))
	end
end

--- Counterpart of the Linux helper shared contracts call before an io.open
--- double keyed on a source path. The shared TOML writer's fallback opens
--- sources with stdio on macOS, so there is nothing to route.
--- @return function restore No-op.
function M.route_source_through_stdio()
	return function() end
end

--- Builds an hs.execute double that answers FileSystem.exists()'s `/bin/test -e`
--- probe honestly. Real Hammerspoon always has hs.fs.attributes; a fixture whose
--- hs double omits hs.fs makes exists() stat through test(1), and a constant
--- execute stub then classifies every bundled file as absent.
--- @param fallback function|nil Receives every other command; nil raises.
--- @param stat function|nil Path -> truthy when present; defaults to the hs stub's real stat.
--- @return function execute The hs.execute double.
function M.existence_probe_execute(fallback, stat)
	local probe = stat or require("tests.stubs.hs").fs.attributes
	return function(command, ...)
		local operand = type(command) == "string" and command:match("^/bin/test %-e (.+)$")
		if operand then
			-- Fixtures may stub infra.text_utils with an identity shell_quote.
			local quoted = operand:match("^'(.*)'$")
			local path = quoted and (quoted:gsub("'\\''", "'")) or operand
			if probe(path) then return "", true, "exit", 0 end
			return "", nil, "exit", 1
		end
		if fallback == nil then error("unexpected hs.execute in fixture: " .. tostring(command), 2) end
		return fallback(command, ...)
	end
end

--- Builds a minimal lib.logger stub suitable for injection via package.loaded.
--- All log methods are no-ops so modules can log without crashing in headless tests.
--- @return table Logger stub with the same public API as core/logger/engine/logger.lua.
function M.make_logger_stub()
	local noop = function() end
	return {
		debug   = noop, trace   = noop, done    = noop,
		info    = noop, start   = noop, success = noop, evidence = noop,
		warn    = noop, error   = noop,
		set_level = noop, set_sink = noop, is_enabled = function() return false end,
		-- The level table is the real shared one: production reads Logger.LEVELS
		-- to gate work that only an enabled level prints.
		LEVELS = require("core.logger.engine").LEVELS,
		ring_buffer_snapshot = function() return {} end,
		session_issues = function() return { warn_count = 0, err_count = 0, last_error = nil } end,
		pcall   = function(_, fn, ...) return pcall(fn, ...) end,
		callback = function(_, _, fn, ...) return xpcall(fn, debug.traceback, ...) end,
		build   = function() return noop end,
		-- Every dialog_util modal runs through this wrapper; it has no clock here.
		run_modal = function(fn, ...) return fn(...) end,
		redact_message = function(text) return text end,
		follow_config_dir = noop,
		install_runtime_error_capture = noop,
		init_log_path = noop,
		-- The logs-folder resolver every consumer asks; a stub without it would
		-- turn a production call into a nil-call the test never meant to probe.
		FALLBACK_LOG_DIR = "/tmp/ergopti_plus_test_logs/",
		logs_dir = function() return "/tmp/ergopti_plus_test_logs/" end,
		today_log_path = function() return "/tmp/ergopti_plus_test_logs/Ergoptia_" .. os.date("%Y-%m-%d") .. ".log" end,
		today_errors_path = function()
			return "/tmp/ergopti_plus_test_logs/Ergoptia_errors_" .. os.date("%Y-%m-%d") .. ".log"
		end,
		crash_reports_dir = function() return "/tmp/ergopti_plus_test_logs/crash_reports/" end,
		start_async_sink = function() return true end,
		classify_async_sink_boot_environment = function() return "standalone" end,
		set_async_sink_failure_handler = function() return true end,
		begin_async_sink_shutdown = function(callback) callback(true); return true end,
		stop_async_sink = function() return true end,
		async_sink_status = function() return { active = true } end,
	}
end

--- Returns the global test result tally.
--- @return table {passed, failed, failures}
function M.get_results() return _suite_results end

--- Resets the cumulative result counters.
function M.reset_results()
	_suite_results.passed = 0
	_suite_results.failed = 0
	_suite_results.failures = {}
end

--- Restricts M.it execution to tests whose name contains `substr` (the --only filter).
--- @param substr string|nil Substring to match; nil clears the filter (run all).
function M.set_only_filter(substr) _only_filter = substr end


--- Initializes the unit runner clock before test modules can replace stubs.
--- Support imports by E2E do not acquire a clock or claim unit timing coverage.
function M.initialize_timing()
	assert(_timing == nil, "Lua unit timing is already initialized")
	_timing = require("tests.lua.core.runner_timing").capture("macos")
end

--- Measures one module load while retaining its current case ownership.
--- @param name string Exact test module identity.
--- @param callback function Original require operation.
--- @return boolean ok Original protected-call verdict.
--- @return any result Original protected-call result or error.
function M.measure_module(name, callback)
	assert(_timing ~= nil, "Lua unit timing is not initialized")
	local previous = _current_module
	_current_module = name
	local ok, result = _timing.measure("module", name, callback, name)
	_current_module = previous
	return ok, result
end

--- Reports timing admission failure without changing assertion counters.
--- @return boolean failed True if clock or output diagnostics were incomplete.
function M.timing_failed() return _timing ~= nil and _timing.has_errors() end

--- The modules of a feature family a test forgets or stubs as one set: the
--- names that once shared one prefix (modules.keymap, modules.llm). The
--- structure plan moves them into several feature folders over several steps,
--- so no prefix pattern follows them; each member is listed by its module name,
--- which every step respells. A name under the family's original prefix (a
--- module not moved yet, or a stub's made-up name) belongs to it too.
local MODULE_FAMILIES = {
	["hotstrings.engine.expander"] = {
		"hotstrings.engine.expander",
		"layouts.engine.composer.check",
		"hotstrings.engine.expander.control_sentinels",
		"hotstrings.engine.expander.expander",
		"layouts.engine.input_sources",
		"layouts.engine.layout",
		"layouts.engine.registry.emulation",
		"layouts.engine.registry.install",
		"layouts.engine.registry.registry",
		"layouts.engine.registry.rows_build",
		"layouts.engine.registry.sources_cache",
		"ai.engine.bridge",
		"ai.engine.api.context",
		"layouts.engine.emulation.number_row_live",
		"tap_hold.engine.one_shot_shift",
		"layouts.engine.pending_layout_activation",
		"hotstrings.engine.expander.registry",
		"hotstrings.engine.expander.registry_groups",
		"hotstrings.engine.expander.registry_index",
		"hotstrings.engine.expander.section_keys",
		"hotstrings.engine.expander.selftest_gate",
		"hotstrings.engine.expander.state",
		"hotstrings.engine.expander.tap_copy",
		"hotstrings.engine.expander.terminator_replay",
		"hotstrings.engine.expander.terminators",
		"hotstrings.engine.expander.utils",
	},
	["ai.engine"] = {
		"ai.engine",
		"ai.engine.agent.connectors",
		"ai.engine.agent.learning",
		"ai.engine.agent.runner",
		"ai.engine.api.common",
		"ai.engine.api.mlx",
		"ai.engine.api.mlx_discovery",
		"ai.engine.api.mlx_fetch",
		"ai.engine.api.mlx_inference",
		"ai.engine.api.ollama",
		"ai.engine.api.remote",
		"ai.engine.api.token_crypto",
		"ai.engine.prediction.app_filter",
		"ai.engine.api.backend_detector",
		"ai.engine.bootstrap.boot_cleanup",
		"ai.engine.bootstrap.exit_signal",
		"ai.engine.bootstrap.output",
		"ai.engine.bootstrap.retry_generated",
		"ai.engine.bootstrap.dependency_bootstrap_pause_owner",
		"ai.engine.ollama.local_model_offer",
		"ai.engine.local_servers.ports",
		"ai.engine.local_servers.local_servers",
		"ai.engine.bootstrap.managed_native_python",
		"ai.engine.bootstrap.managed_pyobjc",
		"ai.engine.local_servers.mlx_bootstrap_diagnosis",
		"ai.engine.local_servers.mlx_deps_checker",
		"ai.engine.local_servers.mlx_stream_retirement",
		"ai.engine.api.network_env",
		"ai.engine.ollama.binary",
		"ai.engine.ollama.deps_checker",
		"ai.engine.ollama.endpoint",
		"ai.engine.ollama.server_command",
		"ai.engine.api.opaque_network_admission",
		"ai.engine.api.parser",
		"ai.engine.prediction.engine",
		"ai.engine.settings.profiles",
		"ai.engine.prediction.progressive_reveal",
		"ai.engine.prediction.prompt_builder",
		"ai.engine.api.provider_uses",
		"ai.engine.api.proxy_relay_receipt",
		"ai.engine.bootstrap.pty_process_group",
		"ai.engine.prediction.screen_answer",
		"ai.engine.prediction.selection_publication",
		"ai.engine.prediction.selection_translation",
		"ai.engine.api.stream_payload_cleanup",
		"ai.engine.api.streaming_handler",
		"ai.engine.api.thinking_families",
		"ai.engine.prediction.tone_rewrite",
		"ai.engine.local_servers.warmup_controller",
	},
	["ai.ui.menu"] = {
		"ai.ui.menu",
		"ai.ui.menu.activation_pause_owner",
		"ai.ui.menu.panels.agent_panel",
		"ai.ui.menu.panels.api_panel",
		"ai.ui.menu.backend_labels",
		"ai.ui.menu.panels.backend_panel",
		"ai.ui.menu.config_guard",
		"ai.ui.menu.models.custom_models",
		"ai.ui.menu.panels.local_server_panel",
		"ai.ui.menu.layout",
		"ai.ui.menu.models.mlx_repair_offer",
		"ai.ui.menu.models.selector_page",
		"ai.ui.menu.models.switcher",
		"ai.ui.menu.models.manager",
		"ai.ui.menu.models.manager_mlx",
		"ai.ui.menu.models.manager_mlx_download",
		"ai.ui.menu.models.manager_mlx_hf",
		"ai.ui.menu.models.manager_mlx_repo",
		"ai.ui.menu.models.manager_mlx_server",
		"ai.ui.menu.models.manager_ollama",
		"ai.ui.menu.models.ollama_enable_probe",
		"ai.ui.menu.prediction_lock_registry",
		"ai.ui.menu.profile_label",
		"ai.ui.menu.profiles_manager",
		"ai.ui.menu.requirement_operation_registry",
		"ai.ui.menu.runtime_install_offer",
		"ai.ui.menu.scope_runtime",
		"ai.ui.menu.settings_manager",
		"ai.ui.menu.startup_controller",
		"ai.ui.menu.panels.streaming_panel",
		"ai.ui.menu.panels.temperature_panel",
		"ai.ui.menu.trigger_orchestrator",
		"ai.ui.menu.panels.trigger_panel",
		"ai.ui.menu.unreachable_backend_offer",
		"ai.ui.menu.warmup_controller",
	},
	["metrics.engine"] = {
		"metrics.engine",
		"metrics.engine.aggregator.aggregator",
		"metrics.engine.aggregator.core",
		"metrics.engine.aggregator.events",
		"metrics.engine.aggregator.physical",
		"metrics.engine.aggregator.sql",
		"metrics.engine.aggregator.state",
		"metrics.adapters.clipboard_telemetry",
		"metrics.engine.context_tracker",
		"metrics.engine.reader.export",
		"metrics.engine.capture.host_signature",
		"metrics.engine.journal.ingest_trace",
		"metrics.adapters.kc_bridge",
		"metrics.engine.reader.ledger_replay",
		"metrics.engine.journal.log_manager",
		"metrics.engine.journal.purge_entries",
		"metrics.engine.journal.purge_ledger",
		"metrics.engine.journal.purge_offline",
		"metrics.engine.journal.purge_rewrite",
		"metrics.engine.journal.purge_sources",
		"metrics.adapters.network_watcher",
		"metrics.engine.capture.physical_accounting_mode",
		"metrics.engine.capture.physical_baseline",
		"metrics.engine.capture.physical_capture",
		"metrics.engine.capture.physical_clock",
		"metrics.engine.capture.physical_context",
		"metrics.engine.capture.physical_delivery",
		"metrics.engine.capture.physical_history_session",
		"metrics.engine.capture.physical_key_identity",
		"metrics.engine.capture.physical_media_metrics",
		"metrics.engine.capture.physical_protocol",
		"metrics.engine.capture.physical_transport",
		"metrics.engine.capture.physical_wire",
		"metrics.engine.privacy.context",
		"metrics.engine.reader.rebuild_snapshot",
		"metrics.engine.journal.rotation",
		"metrics.engine.session_machine",
		"metrics.engine.reader.sqlite_reader",
		"metrics.engine.journal.sqlite_writer",
		"metrics.engine.studio_snapshot",
		"metrics.engine.privacy.text_cipher",
		"metrics.engine.privacy.text_migration",
		"metrics.engine.journal.timestamp",
		"metrics.adapters.topology_watcher",
		"metrics.engine.system.watchers",
	},
}
local _family_members = {}
for family, members in pairs(MODULE_FAMILIES) do
	local set = {}
	for _, name in ipairs(members) do set[name] = true end
	_family_members[family] = set
end

--- Whether a module name belongs to a feature family of MODULE_FAMILIES.
--- @param name any A package.loaded key.
--- @param family string The family's original prefix, as MODULE_FAMILIES keys it.
--- @param members_only boolean|nil true excludes the family's own root module name.
--- @return boolean
function M.in_module_family(name, family, members_only)
	local members = assert(_family_members[family], "unknown module family " .. tostring(family))
	if type(name) ~= "string" then return false end
	if name == family then return not members_only end
	if members[name] then return true end
	-- A prefix that ends a name segment (infra.llm_) continues it; any other is a parent.
	local stem = family:sub(-1) == "_" and family or family .. "."
	return name:sub(1, #stem) == stem
end


return M
