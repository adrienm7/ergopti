--- tests/unit/keyboard/engine/lifecycle_resources/test_init_settings.lua

--- ==============================================================================
--- MODULE: Remap Bridge Boot Settings
--- DESCRIPTION:
--- What a boot reads, saves and hands to the generator: the shipped data files,
--- the user's own settings unchanged, the renamed Tab action, and the output
--- file of this boot, which an override redirects.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.keyboard.remap_lifecycle")

--- Whether a file can be opened.
--- @param path string
--- @return boolean
local function is_readable(path)
	local file = io.open(path, "r")
	if file then file:close() end
	return file ~= nil
end

--- Deploys from an active lease and returns what the generator received.
--- @param engine table
--- @param world table
--- @return table arguments
local function deploy(engine, world)
	world.phase = "active"
	helpers.assert_eq(engine.regenerate(), true)
	return world.last("generator.build_karabiner_json")
end





-- ======================================
-- ======================================
-- ======= 1/ What The Boot Reads =======
-- ======================================
-- ======================================

helpers.describe("what the remap bridge reads at boot", function()
	helpers.it("offers empty lists before it is initialized", function()
		fixture.with_bridge(nil, function(engine)
			for _, name in ipairs({ "NON_CANONICAL_COMBOS", "AVAILABLE_ACTIONS", "TAP_HOLD_KEYS", "MOD_COMBOS" }) do
				helpers.assert_eq(engine[name], {}, name)
			end
		end)
	end)

	helpers.it("reads the three shipped data files and publishes them", function()
		fixture.with_running(nil, function(engine, world)
			for loader, file in pairs({ load_available_actions = "actions.json",
				load_tap_hold_keys = "tap_hold_keys.json", load_mod_combos = "mod_combos.json" }) do
				local path = world.last("config." .. loader)[1]
				helpers.assert_eq(path:match("/data/([^/]+)$"), file)
				helpers.assert_true(is_readable(path), path .. " must be the shipped file")
			end
			helpers.assert_eq(engine.AVAILABLE_ACTIONS, { { id = "none" }, { id = "escape" } })
			helpers.assert_eq(engine.TAP_HOLD_KEYS, { { id = "left_shift" } })
			helpers.assert_eq(engine.MOD_COMBOS, { { id = "a+b" }, { id = "b+a" }, { id = "c+d" } })
			helpers.assert_eq(engine.NON_CANONICAL_COMBOS, { ["b+a"] = true })
			helpers.assert_eq(world.last("config.compute_non_canonical_combos")[1], engine.MOD_COMBOS)
		end)
	end)

	helpers.it("carries the old settings over before it reads the user's file", function()
		fixture.with_running(nil, function(engine, world)
			helpers.assert_eq(world.last("paths.get")[1], "TapHoldConfigPath")
			local carried, read = world.last("tap_hold_file.import_legacy"), world.last("config.load_user_config")
			helpers.assert_eq(carried[1], "/config/TapHoldConfigPath")
			helpers.assert_eq(type(carried[2].read_with_status), "function", "the real file port writes it")
			helpers.assert_eq({ read[1], read[2], read[3] },
				{ engine.TAP_HOLD_KEYS, engine.MOD_COMBOS, "/config/TapHoldConfigPath" })
			local order = table.concat(world.order, " ")
			helpers.assert_true(order:find("import_legacy", 1, true) < order:find("load_user_config", 1, true))
		end)
	end)

	helpers.it("attributes the boot time to each phase", function()
		local phases = { ["config.load_available_actions"] = "load_available_actions",
			["config.load_tap_hold_keys"] = "load_tap_hold_keys", ["config.load_mod_combos"] = "load_mod_combos",
			["config.compute_non_canonical_combos"] = "compute_non_canonical_combos",
			["tap_hold_file.import_legacy"] = "import_legacy_tap_hold_file",
			["config.load_user_config"] = "load_user_config",
			["watchers.start_input_source_watcher"] = "start_input_source_watcher" }
		for port, phase in pairs(phases) do
			fixture.with_bridge(function(world)
				world.clock_ns = 7e12
				world.on[port] = function()
					world.clock_ns = world.clock_ns + 2.5e12
					if port == "config.load_user_config" then return world.settings, "loaded" end
					if port:find("^config") then return { { id = "a+b" } } end
					return true
				end
			end, function(_, world)
				helpers.assert_eq(world.boot(), true, phase)
				helpers.assert_eq(world.logged("info", "'" .. phase .. "': 2500000.0 ms"), 1, phase)
			end)
		end
	end)
end)





-- ========================================
-- ========================================
-- ======= 2/ What The Boot Applies =======
-- ========================================
-- ========================================

helpers.describe("the settings a boot applies", function()
	helpers.it("hands every saved setting to the generator unchanged", function()
		fixture.with_running(function(world)
			world.settings.tap_hold_config = { left_shift = { tap = "escape", hold = "layer" } }
			world.settings.mod_combos_config = { ["a+b"] = { tap = "none", hold = "none", combo = "escape" } }
			world.settings.keyboards_apart = false
		end, function(engine, world)
			local state = deploy(engine, world)[1]
			for name, value in pairs(world.settings) do helpers.assert_eq(state[name], value, name) end
			helpers.assert_eq(engine.get_enabled(), true)
		end)
	end)

	helpers.it("keeps the tap-holds on unless the user turned them off", function()
		for _, case in ipairs({ { nil, true }, { true, true }, { false, false } }) do
			fixture.with_running(function(world) world.settings.tap_holds_enabled = case[1] end,
				function(engine, world)
					helpers.assert_eq(deploy(engine, world)[1].tap_holds_enabled, case[2], tostring(case[1]))
				end)
		end
	end)

	helpers.it("uses the default runtime for a file that names none", function()
		fixture.with_running(function(world) world.settings.runtime = nil end, function(engine)
			helpers.assert_eq(engine.owned_runtime_selected(), false, "the modeled default is the shared runtime")
		end)
	end)

	helpers.it("writes to the user's Karabiner file, or to the override alone", function()
		for _, case in ipairs({ { nil, "/home/.config/karabiner/karabiner.json" },
			{ "", "/home/.config/karabiner/karabiner.json" }, { "/ci/karabiner.json", "/ci/karabiner.json" } }) do
			fixture.with_running(function(world) world.env[fixture.OUTPUT_ENV] = case[1] end,
				function(engine, world)
					deploy(engine, world)
					helpers.assert_eq(world.last("generator.merge_and_deploy_config")[2], case[2])
				end)
		end
	end)

	helpers.it("creates the folder of the physical key log once, only when it is missing", function()
		for _, exists in ipairs({ false, true }) do
			fixture.with_running(nil, function(engine, world)
				package.loaded["keyboard.engine.runtime.generator"].KE_PHYSICAL_KC_LOG = "/logs/metrics/kc.txt"
				hs.fs.attributes = function(path) return exists and path == "/logs/metrics" and "directory" or nil end
				hs.execute = world.port("hs.execute")
				deploy(engine, world)
				deploy(engine, world)
				helpers.assert_eq(world.count("hs.execute"), exists and 0 or 1)
				if not exists then
					helpers.assert_eq(world.last("hs.execute")[1], "/bin/mkdir -p '/logs/metrics'")
				end
			end)
		end
	end)

	helpers.it("counts the combinations that do something, whatever a damaged entry holds", function()
		local names = { "off", "off too", "tap", "hold", "chord", "damaged" }
		fixture.with_running(function(world)
			local combos, config = {}, {}
			for index, name in ipairs(names) do combos[index] = { id = name } end
			for _, name in ipairs(names) do config[name] = { tap = "none", hold = "none", combo = "none" } end
			config.tap.tap, config.hold.hold, config.chord.combo = "escape", "layer", "escape"
			config.damaged = 5
			world.answer("config.load_mod_combos", combos)
			world.settings.mod_combos_config = config
		end, function(_, world)
			helpers.assert_eq(world.logged("success", "2 action(s), 3 combo(s) active"), 1)
		end)
	end)
end)





-- ======================================
-- ======================================
-- ======= 3/ What The Boot Saves =======
-- ======================================
-- ======================================

helpers.describe("the settings a boot saves", function()
	helpers.it("saves nothing over an existing file", function()
		fixture.with_running(nil, function(_, world)
			helpers.assert_eq(world.count("config.save_user_config"), 0)
		end)
	end)

	helpers.it("writes the defaults it starts with on the first launch", function()
		for _, case in ipairs({ { nil, true }, { false, false } }) do
			fixture.with_running(function(world)
				world.settings_status = "absent"
				world.settings.tap_holds_enabled = case[1]
			end, function(_, world)
				helpers.assert_eq(world.count("config.save_user_config"), 1)
				local saved = world.last("config.save_user_config")
				helpers.assert_eq(saved[2], "/config/TapHoldConfigPath")
				helpers.assert_eq(saved[1].tap_holds_enabled, case[2])
				helpers.assert_eq(saved[1].sticky_timeout_ms, world.settings.sticky_timeout_ms)
			end)
		end
	end)

	helpers.it("renames the Tab action that no longer exists, and touches no other one", function()
		fixture.with_running(function(world)
			world.settings.tap_hold_config = { tab = { tap = "cmd_tab", hold = "layer" } }
		end, function(engine, world)
			local saved = world.last("config.save_user_config")
			helpers.assert_eq(saved[1].tap_hold_config.tab, { tap = "alt_tab_windows", hold = "layer" })
			helpers.assert_eq(saved[2], "/config/TapHoldConfigPath")
			helpers.assert_eq(engine.get_tap_action("tab"), "alt_tab_windows")
		end)
		for _, tab in ipairs({ { tap = "escape" }, {}, 5 }) do
			fixture.with_running(function(world) world.settings.tap_hold_config = { tab = tab } end,
				function(_, world) helpers.assert_eq(world.count("config.save_user_config"), 0) end)
		end
		fixture.with_running(function(world) world.settings.tap_hold_config = nil end,
			function(_, world) helpers.assert_eq(world.count("config.save_user_config"), 0) end)
	end)
end)
