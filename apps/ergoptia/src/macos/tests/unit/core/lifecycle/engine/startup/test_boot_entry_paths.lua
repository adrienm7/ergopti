--- tests/unit/core/lifecycle/engine/startup/test_boot_entry_paths.lua

--- ==============================================================================
--- MODULE: Boot Paths and Logging Tests
--- DESCRIPTION:
--- What the entry point resolves before any module reads it: the configuration
--- and log folders, the log level, the snapshot cache and the search paths, and
--- which refusals there only cost a feature.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.boot_entry_world")

local LOGGER = "core.logger.engine.logger"
local CACHE = "core.fs.adapters.toml_cache"
local HELPER = "keyboard.adapters.karabiner.lease_helper"
local DEV = "core.lifecycle.engine.dev_source"

helpers.describe("boot paths", function()
	helpers.it("searches the shared tree first and resolves the config paths from its own folder", function()
		local world = World.booted()
		local root = helpers.driver_root()
		local shared = root:gsub("/[^/]+/$", "") .. "/_shared"
		helpers.assert_eq(world.env.package.path, shared .. "/?.lua;" .. shared .. "/?/init.lua;")
		helpers.assert_eq(world:calls("settings.engine.paths.init")[1][1], root)
		helpers.assert_eq(world:calls("core.logger.adapters.boot_journal.read_privacy_policy")[1][1], shared)
		helpers.assert_true(world:logged("info", "Config dir resolved: /cfg/ (local).") ~= nil)
	end)

	helpers.it("opens the log in the configured folder, keeping two weeks", function()
		local world = World.booted()
		local opened = world:calls(LOGGER .. ".init_log_path")[1]
		helpers.assert_eq(opened[1], "/Users/probe/Logs")
		helpers.assert_eq(opened[2], 14)
		helpers.assert_true(world:logged("info", "Log folder chosen: /Users/probe/Logs (local; usable: true).")
			~= nil)
		helpers.assert_eq(world:calls("core.logger.adapters.boot_journal.set_user_log_ready")[1][1], true)
	end)

	helpers.it("names why a log folder is not usable", function()
		local world = World.booted({ modules = { [LOGGER] = {
			init_log_path = function() return false, "read only" end,
		} } })
		helpers.assert_true(world:logged("info", "usable: false, read only).") ~= nil)
	end)

	helpers.it("applies the saved log level before and after the config overrides", function()
		local world = World.booted({ modules = { ["core.fs.adapters.storage"] = {
			get = function(key) return key == "log_level_leaf" and "TRACE" or nil end,
		} } })
		local applied = world:calls(LOGGER .. ".apply_level_setting")
		helpers.assert_eq(#applied, 2)
		for _, args in ipairs(applied) do
			helpers.assert_eq(args[1], "TRACE")
			helpers.assert_eq(args[2].default, "INFO")
		end
		helpers.assert_true(world:position("settings.engine.overrides.apply")
			> world:position(LOGGER .. ".apply_level_setting"))
	end)

	helpers.it("names the launcher keys present and missing", function()
		local function note(present, missing)
			local world = World.booted({ modules = { ["core.lifecycle.engine.launcher_environment"] = {
				presence = function() return present, missing end,
			} } })
			return world:logged("info", "Launcher environment keys present")
		end
		helpers.assert_contains(note({ "A", "B" }, { "C", "D" }), "present: A, B; missing: C, D.")
		helpers.assert_contains(note({}, {}), "present: none; missing: none.")
	end)

	helpers.it("warns when the native scripting witness is not acknowledged", function()
		local JOURNAL = "core.logger.adapters.boot_journal"
		for _, record in ipairs({ function() return false end, function() error("x") end }) do
			local world = World.booted({ modules = { [JOURNAL] = { record_native_scripting_state = record,
				describe_path = function() return "local" end,
				read_privacy_policy = function() return "{}" end } } })
			local appended = world:calls(JOURNAL .. ".append")
			local found = false
			for _, args in ipairs(appended) do
				found = found or args[2] == "Native scripting server witness publication unacknowledged."
			end
			helpers.assert_true(found)
		end
		for _, args in ipairs(World.booted():calls(JOURNAL .. ".append")) do
			helpers.assert_true(not args[2]:find("unacknowledged", 1, true))
		end
	end)
end)

helpers.describe("optional parts of the boot", function()
	helpers.it("names the launcher helper, or why it is refused", function()
		local resolved = World.booted()
		helpers.assert_true(resolved:logged("info", "Launcher helper resolved: /Applications/helper.") ~= nil)
		local world = World.booted({ modules = { [HELPER] = {
			resolve = function() return nil, "moved" end,
		} } })
		helpers.assert_true(world:logged("warn", "Launcher helper refused: moved.") ~= nil)
		local appended = world:calls("core.logger.adapters.boot_journal.append")
		local found = false
		for _, args in ipairs(appended) do
			found = found or (args[1] == "WARNING" and args[2] == "Launcher helper refused: moved.")
		end
		helpers.assert_true(found, "the refusal reaches the launcher log")
		helpers.assert_true(world:called("menu.ui.start"))
	end)

	helpers.it("boots on when repeat collapsing cannot be armed", function()
		local world = World.booted({ modules = { [LOGGER] = {
			enable_repeat_collapsing = function() return false, "no timer" end,
		} } })
		helpers.assert_true(world:logged("error", "stay uncollapsed: no timer") ~= nil)
		helpers.assert_true(world:called("menu.ui.start"))
	end)

	helpers.it("keeps the snapshot cache in the user's caches, wired to the reader", function()
		local world = World.booted()
		local folder = "/Users/probe/Library/Caches/Probe/toml_hotstrings"
		helpers.assert_eq(world:calls(CACHE .. ".init")[1][1], folder)
		helpers.assert_true(world:calls("core.text.engine.toml.reader.set_cache_provider")[1][1]
			== world.loaded[CACHE])
		local ignored = world:calls("core.fs.engine.file_watchers.start")[1][1].ignored_dirs
		helpers.assert_eq(ignored[1], folder)
		helpers.assert_true(world:logged("info", "1 hit(s), 2 miss(es), 3 write(s) (enabled=true)") ~= nil)
	end)

	for _, home in ipairs({ false, "" }) do
		helpers.it("keeps no cache without a home folder (" .. tostring(home) .. ")", function()
			local world = World.booted({ env = { HOME = home } })
			helpers.assert_eq(world:calls(CACHE .. ".init")[1][1], nil)
			helpers.assert_true(world:logged("warn", "HOME is unset") ~= nil)
			helpers.assert_eq(world:called("settings.engine.registry_cache.init"), false)
		end)
	end

	helpers.it("warns and parses in full when the cache adapter is unavailable", function()
		for _, options in ipairs({ { refuse = { [CACHE] = true } },
			{ modules = { [CACHE] = { init = World.ABSENT, stats = World.ABSENT } } } }) do
			local world = World.booted(options)
			helpers.assert_true(world:logged("warn", "cache adapter unavailable") ~= nil)
			helpers.assert_eq(world:called("core.text.engine.toml.reader.set_cache_provider"), false)
			helpers.assert_eq(world:logged("info", "TOML snapshot cache:"), nil)
		end
	end)

	helpers.it("survives a reader without a cache hook and counters without values", function()
		local world = World.booted({ modules = {
			["core.text.engine.toml.reader"] = { set_cache_provider = World.ABSENT },
			[CACHE] = { stats = function() return {} end },
		} })
		helpers.assert_true(world:logged("info", "0 hit(s), 0 miss(es), 0 write(s) (enabled=nil)") ~= nil)
	end)
end)

helpers.describe("the module search paths", function()
	helpers.it("searches the developer app's payload only when it runs a clone", function()
		local packaged = World.booted()
		helpers.assert_eq(packaged:called(DEV .. ".payload_searcher"), false)
		helpers.assert_eq(#packaged.env.package.searchers, 2, "the touch device searcher alone")
		local world = World.booted({ modules = { [DEV] = {
			root = function() return "/clone" end,
			is_active = function() return true end,
			payload_driver_dir = function(path) return path .. "/payload" end,
			payload_searcher = function() return "payload" end,
		} } })
		helpers.assert_eq(world:calls(DEV .. ".payload_driver_dir")[1][1], "/Applications/Probe.app")
		helpers.assert_eq(world:calls(DEV .. ".payload_searcher")[1][1], "/Applications/Probe.app/payload")
		helpers.assert_eq(world.env.package.searchers[2], "payload")
		local watched = world:calls("core.fs.engine.file_watchers.start")[1][1]
		helpers.assert_contains(watched.shared_source_dir, "/_shared")
		helpers.assert_eq(packaged:calls("core.fs.engine.file_watchers.start")[1][1].shared_source_dir, nil)
	end)

	helpers.it("starts a relative entry from the current folder", function()
		local world = World.booted()
		local searcher = world.env.package.searchers[2]
		helpers.assert_eq(searcher("hs.other"), nil)
		helpers.assert_eq(searcher(12), nil)
		local init = searcher("hs._asm.undocumented.touchdevice")
		local base = helpers.driver_root() .. "vendor/hs_asm/undocumented/touchdevice/"
		-- The vendored module has an entry file of the same name as the driver's
		helpers.assert_eq(init(), base .. world.entry:match("[^/]+$"))
		local missing = searcher("hs._asm.undocumented.touchdevice.watcher")
		helpers.assert_contains(missing, "no file '" .. base .. "watcher.so'")
		local loads = world:calls("package.loadlib")
		helpers.assert_eq(loads[1][1], base .. "watcher.so")
		helpers.assert_eq(loads[1][2], "luaopen_hs__asm_undocumented_touchdevice_watcher")
		helpers.assert_eq(loads[2][2], "luaopen_hs__asm_undocumented_touchdevice_watcher")
	end)
end)
