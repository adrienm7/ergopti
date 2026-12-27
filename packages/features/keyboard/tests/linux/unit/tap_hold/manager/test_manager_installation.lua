--- tests/unit/keyboard/tap_hold/manager/test_manager_installation.lua

--- ==============================================================================
--- MODULE: How The Tap-Hold Manager Installs What It Built (Linux)
--- DESCRIPTION:
--- Every switch takes the engine out of the hook before it puts it back. A hook
--- or an engine that refuses a step stops the change there, and the manager
--- then says what is really installed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")
local replace = World.replace

local CHORDS_OFF = "[mod_combos]\nenabled = false\n"
local PAIR = '[shortcuts.key_combination_taps]\ncaps_lock_then_tab = "copy"\n'
local ONLY = "[tap_hold]\nenabled = true\ninherit_defaults = false\n"
local PAD = "046d_c31c"

local function plain(body) World.session({ config = CHORDS_OFF }, body) end
local function paired(body) World.session({ config = PAIR }, body) end

--- A hook answer for the engine's removal and one for its installation.
local function answering(removal, installation)
	return function(engine)
		if engine == nil then return removal end
		return installation
	end
end

local function hook_cases()
	helpers.it("takes a plain engine's silence for a yes, and a pair engine's for a no", function()
		plain(function(s, world)
			world.install = answering(nil, nil)
			helpers.assert_eq({ s.manager.set_enabled(false), s.manager.set_enabled(true), s.manager.is_active() }, { true, true, true })
			world.install = answering(nil, false)
			helpers.assert_eq({ s.manager.set_paused(false), s.manager.is_active() }, { false, true })
		end)
		paired(function(s, world)
			for _, answers in ipairs({ { nil, true }, { false, true }, { true, nil }, { true, false } }) do
				world.install = answering(answers[1], answers[2])
				helpers.assert_eq(s.manager.set_paused(false), false, tostring(answers[1]) .. " " .. tostring(answers[2]))
			end
			world.install = answering(true, true)
			helpers.assert_eq({ s.manager.set_paused(false), s.manager.is_active() }, { true, true })
		end)
	end)

	helpers.it("still calls an engine active that the hook would not let go", function()
		plain(function(s, world)
			world.install = answering(false, false)
			helpers.assert_eq({ s.manager.set_enabled(false), s.manager.is_enabled(), s.manager.is_active() }, { false, true, true })
		end)
	end)

	helpers.it("calls nothing active when a pause lands while the hook takes the engine", function()
		plain(function(s, world)
			world.install = function(engine)
				if engine ~= nil then
					world.install = answering(true, true)
					assert(s.manager.set_paused(true))
				end
				return true
			end
			helpers.assert_eq(s.manager.set_paused(false), true)
			world.install = answering(nil, false)
			helpers.assert_eq({ s.manager.set_paused(false), s.manager.is_active() }, { false, false })
		end)
	end)

	helpers.it("calls nothing active once a pair engine left the hook and did not come back", function()
		for _, refuse in ipairs({
			function(_, world) world.configure = function() return false end end,
			function(s) s.engine.set_tap_holds_enabled = function() return false end end,
			function(_, world) world.install = answering(true, false) end,
		}) do
			paired(function(s, world)
				helpers.assert_eq(s.manager.is_active(), true)
				refuse(s, world)
				helpers.assert_eq({ s.manager.set_enabled(true), s.manager.is_active() }, { false, false })
			end)
		end
	end)

	helpers.it("touches no hook for a pair source whose options are not its own", function()
		paired(function(s, world)
			local own, count = s.owner.engine_options, #world.installed
			local restore = replace(s.owner, "engine_options", function(...) return own(...) end)
			helpers.assert_eq({ s.manager.set_paused(true), #world.installed }, { false, count })
			restore()
			helpers.assert_eq(s.manager.set_paused(true), true)
		end)
	end)
end

local function switch_cases()
	helpers.it("runs the tap-holds of a pair engine only when no switch and no game says otherwise", function()
		paired(function(s)
			local manager, told = s.manager, {}
			local own = s.engine.set_tap_holds_enabled
			s.engine.set_tap_holds_enabled = function(self, on) told[#told + 1] = on; return own(self, on) end
			local loaded = manager.configuration_snapshot().loaded
			assert(manager.set_paused(false))
			assert(manager.set_game(true))
			assert(manager.set_game(false))
			assert(manager.set_enabled(false))
			helpers.assert_eq(manager.is_active(), true, "the pairs run with the tap-holds off")
			assert(manager.set_enabled(true))
			loaded.enabled = false
			assert(manager.set_paused(false))
			helpers.assert_eq(told, { true, false, true, false, true, false })
			assert(manager.set_paused(true))
			helpers.assert_eq(manager.is_active(), false)
		end)
		plain(function(s)
			assert(s.manager.set_game(true))
			helpers.assert_eq(s.manager.is_active(), false)
			assert(s.manager.set_game(false))
			assert(s.manager.set_enabled(false))
			helpers.assert_eq(s.manager.is_active(), false)
		end)
	end)

	helpers.it("joins the pairs a new configuration brings, once the engine left the hook", function()
		plain(function(s, world)
			local manager, owner, token = s.manager, s.owner, {}
			local bound = { taps = { caps_lock_then_tab = "copy" }, holds = {}, enabled = true }
			local function joins() return manager.configuration_snapshot().engine.has_combinations ~= nil end
			helpers.assert_eq(owner.acquire_configuration(token), true)
			helpers.assert_eq({ manager.is_active(), world.installed[#world.installed], joins() }, { false, "none", false })
			world.install = answering(false, true)
			helpers.assert_eq({ owner.apply_configuration(token, bound), joins() }, { false, false })
			world.install = nil
			helpers.assert_eq({ owner.apply_configuration(token, bound), joins(), manager.is_active() }, { true, true, false })
			helpers.assert_eq(owner.release_configuration(token), true)
			helpers.assert_eq({ manager.is_active(), rawequal(world.installed[#world.installed], manager.configuration_snapshot().engine) },
				{ true, true })
		end)
	end)

	helpers.it("installs the home row modifiers with the engine and takes them out with it", function()
		plain(function(s)
			local calls, machine = {}, {}
			local restore = replace(s.hook, "set_home_row", function(given) calls[#calls + 1] = given or "none" end)
			assert(s.manager.set_paused(true))
			s.manager.configuration_snapshot().loaded.home_row_machine = machine
			assert(s.manager.set_paused(true))
			helpers.assert_eq(#calls, 0, "none to install while paused, none to take out")
			assert(s.manager.set_paused(false))
			assert(s.manager.set_paused(true))
			assert(s.manager.set_paused(true))
			restore()
			helpers.assert_eq({ #calls, rawequal(calls[1], machine), calls[2] }, { 2, true, "none" })
		end)
	end)

	helpers.it("has the keyboards set apart read only while the feature is on", function()
		World.session({ config = CHORDS_OFF, tap_hold_text = ONLY .. "[keyboards." .. PAD .. "]\nname = \"Pad\"\n[keyboards."
			.. PAD .. ".keys.CapsLock]\ntap_action = \"copy\"\n" }, function(s)
			local Finder = require("hotstrings.engine.device_finder")
			helpers.assert_eq(Finder.apart, { PAD })
			assert(s.manager.set_enabled(false))
			helpers.assert_eq(Finder.apart, {})
			assert(s.manager.set_enabled(true))
			helpers.assert_eq(Finder.apart, { PAD })
		end)
	end)
end

local function snapshot_cases()
	helpers.it("runs nothing over a snapshot that holds no engine, and comes back from it", function()
		paired(function(s, world)
			local snapshot = s.manager.configuration_snapshot()
			helpers.assert_eq(s.manager.restore_configuration({ loaded = snapshot.loaded, one_shot = snapshot.one_shot }), true)
			helpers.assert_eq({ s.manager.is_active(), world.installed[#world.installed] }, { false, "none" })
			helpers.assert_eq(s.manager.restore_configuration(snapshot), true)
			helpers.assert_eq({ s.manager.is_active(), rawequal(world.installed[#world.installed], snapshot.engine) }, { true, true })
		end)
	end)

	helpers.it("keeps no engine a reload replaced", function()
		plain(function(s, world)
			local retired = setmetatable({ s.engine }, { __mode = "v" })
			assert(s.manager.reload())
			s.engine, world.installed = nil, {}
			collectgarbage()
			collectgarbage()
			helpers.assert_nil(retired[1])
		end)
	end)
end

helpers.describe("tap-hold manager: the hook's answers (manager-installation)", hook_cases)
helpers.describe("tap-hold manager: what its switches install (manager-installation)", switch_cases)
helpers.describe("tap-hold manager: a snapshot and a replaced engine (manager-installation)", snapshot_cases)
