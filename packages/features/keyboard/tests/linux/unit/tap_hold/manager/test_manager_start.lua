--- tests/unit/keyboard/tap_hold/manager/test_manager_start.lua

--- ==============================================================================
--- MODULE: How The Tap-Hold Manager Starts And Stops (Linux)
--- DESCRIPTION:
--- A start says what it loaded and whether the engine runs, reads the
--- config.toml beside the keys, survives a broken file, and may be tried again
--- after a refusal. A stop forgets everything of the session before.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.unit.keyboard.tap_hold.manager.manager_session")
local World = require("tests.unit.keyboard.tap_hold.manager.manager_ports_world")

local ONE_KEY = "[tap_hold]\nenabled = true\ninherit_defaults = false\n[tap_hold.keys.tab]\nenabled = false\ntap_action = \"copy\"\n"
	.. "[tap_hold.keys.caps_lock]\ntap_action = \"enter\"\nhold_modifier = \"ctrl\"\n"
local PAIR = '[mod_combos.config.tab_then_caps_lock]\ncombo = "copy"\n'

local function start_cases()
	helpers.it("says what it loaded, and whether the tap-holds run", function()
		for state, text in pairs({ ["on, engine active"] = ONE_KEY,
			["off, engine inactive"] = ONE_KEY:gsub("enabled = true", "enabled = false", 1) }) do
			Session.run({ text = text }, function(s)
				local said = Session.drain(s)
				helpers.assert_eq({ #said, said[1]:match("^%a+"), said[2] },
					{ 3, "start", "info Tap-holds loaded: 1 key(s), feature " .. state:match("^%a+") .. "." })
				helpers.assert_eq({ said[3]:match("^(success) Tap%-holds .+ %(feature (.+)%)%.$") }, { "success", state })
			end)
		end
	end)

	helpers.it("reads the config.toml beside the keys when it is given none", function()
		Session.run({ idle = true, text = "[tap_hold]\nenabled = true\nsticky_timeout_ms = 1234\n" }, function(s)
			helpers.assert_eq(s.start({ config_path = false }), true)
			helpers.assert_eq({ s.manager.config_path(), s.manager.one_shot_timeout_ms() }, { s.config_path, 1234 })
		end)
	end)

	helpers.it("starts neutral on a broken file, which a later reading refuses by name", function()
		Session.run({ idle = true }, function(s)
			Session.put(s.path, "[tap_hold\n")
			helpers.assert_eq(s.start(), true)
			helpers.assert_eq({ next(s.manager.keys()) }, {})
			Session.drain(s)
			helpers.assert_eq(s.manager.reload(), false)
			local line = Session.drain(s)[1]
			helpers.assert_eq(line:find("error Tap-hold reload failed, the previous configuration stays: tap-hold user file malformed",
				1, true), 1, line)
		end)
	end)

	helpers.it("refuses a second start and keeps the first", function()
		Session.run(nil, function(s)
			local engine = s.hook.engine
			local call = assert(loadstring("return function(start, options) local made = start(options) return made end", "=caller"))()
			local ok, err = pcall(call, s.manager.init, {})
			helpers.assert_eq({ ok, tostring(err):match("^(caller:1: tap%-hold manager already )%a+$") },
				{ false, "caller:1: tap-hold manager already " }, err)
			helpers.assert_true(engine ~= nil and s.hook.engine == engine)
		end)
	end)

	helpers.it("names where it was used before its start", function()
		Session.run({ idle = true }, function(s)
			for _, name in ipairs({ "keys", "global_seconds", "has_own_delay", "key_catalog", "file_enabled", "config_path",
				"user_path", "defaults_path", "tap_actions", "tap_dance_fields", "hold_options", "canonical_hold" }) do
				local ok, err = pcall(s.manager[name], "none")
				helpers.assert_eq({ ok, tostring(err):match(":%d+: (.*)$") }, { false, "tap-hold manager used before init()" }, name)
			end
		end)
	end)
end

local function refused_cases()
	helpers.it("stays unstarted when the hook refuses, and says no success", function()
		Session.run({ idle = true }, function(s)
			s.install = function() return false end
			helpers.assert_eq({ s.start(), s.manager.is_initialized() }, { false, false })
			helpers.assert_eq(#Session.drain(s), 2)
			s.install = nil
			helpers.assert_eq({ s.start(), s.manager.is_active() }, { true, true })
		end)
	end)

	helpers.it("keeps its hold on a hook that took the engine without acknowledging it", function()
		Session.run({ idle = true, chords = PAIR }, function(s)
			s.install = function(engine) if engine == nil then return true end end
			helpers.assert_eq({ s.start(), s.manager.is_initialized() }, { false, true })
		end)
	end)

	helpers.it("starts on and unpaused, whatever a refused start was told meanwhile", function()
		Session.run({ idle = true }, function(s)
			s.install = function()
				s.install = function() return false end
				s.manager.set_paused(true)
				s.manager.set_enabled(false)
				return false
			end
			helpers.assert_eq(s.start(), false)
			s.install = nil
			helpers.assert_eq({ s.start(), s.manager.is_enabled(), s.manager.is_active() }, { true, true, true })
		end)
	end)
end

local function stop_cases()
	helpers.it("stops before any start, with no clipboard watch loaded", function()
		Session.run({ idle = true }, function(s)
			local name = "clipboard.adapters.wayland_selection_counter"
			local counter, stopped = package.loaded[name], 0
			package.loaded[name] = nil
			local bare = s.manager._reset_for_test()
			package.loaded[name] = { stop = function() stopped = stopped + 1 end }
			local watched = s.manager._reset_for_test()
			package.loaded[name] = counter
			helpers.assert_eq({ bare, watched, stopped }, { true, true, 1 })
		end)
	end)

	helpers.it("keeps running when the hook refuses to give the engine back", function()
		Session.run(nil, function(s)
			s.install = function() return false end
			helpers.assert_eq({ s.manager._reset_for_test(), s.manager.is_active() }, { false, true })
		end)
	end)

	helpers.it("forgets the session before", function()
		Session.run({ text = Session.PRESET .. "[home_row]\nenabled = true\n" }, function(s)
			local m, tap = s.manager, s.hook.on_tap
			m.set_paused(true)
			helpers.assert_eq({ m.set_enabled(false), m.is_enabled() }, { true, false })
			helpers.assert_eq({ m._reset_for_test(), m.is_enabled(), m.is_initialized() }, { true, true, false })
			local Injector = require("hotstrings.engine.injector")
			local inject = Injector.inject
			Injector.inject = function() return { ok = true } end
			pcall(tap, { type_text = "x" })
			Injector.inject = inject
			helpers.assert_eq(s.injected, {}, "a stopped manager tells nobody")
			s.install = function() return false end
			helpers.assert_eq({ s.start(), m.is_initialized() }, { false, false }, "nothing is installed any more")
		end)
	end)

	helpers.it("gives the home row back once, and starts without it", function()
		Session.run({ text = Session.PRESET .. "[home_row]\nenabled = true\n" }, function(s)
			local calls, set = {}, s.hook.set_home_row
			s.hook.set_home_row = function(machine, trace)
				calls[#calls + 1] = machine == nil and "off" or trace and "traced" or "on"
				set(machine, trace)
			end
			helpers.assert_eq(s.manager.watch_home_row(function() end), true)
			helpers.assert_eq({ s.manager._reset_for_test(), s.hook.home_row }, { true })
			helpers.assert_eq(s.manager._reset_for_test(), true)
			helpers.assert_eq(calls, { "traced", "off" }, "a second stop has nothing to give back")
			helpers.assert_eq(s.start(), true)
			helpers.assert_eq(calls, { "traced", "off", "on" }, "the test field's listener is gone")
		end)
	end)
end

local function forgotten_cases()
	helpers.it("holds no engine of the session before for installed", function()
		Session.run(nil, function(s)
			helpers.assert_eq({ s.manager.is_active(), s.manager._reset_for_test() }, { true, true })
			s.install = function() return false end
			helpers.assert_eq({ s.start(), s.manager.is_initialized() }, { false, false })
		end)
	end)

	helpers.it("ends the pause for the key pairs too", function()
		Session.run(nil, function(s)
			local pairs_owner = s.manager.configuration_snapshot().combinations
			s.manager.set_paused(true)
			helpers.assert_nil(pairs_owner.capture_runtime())
			helpers.assert_eq({ s.manager._reset_for_test(), type(pairs_owner.capture_runtime()) }, { true, "function" })
		end)
	end)

	helpers.it("answers and runs nothing once stopped, and starts afresh after a dry run", function()
		Session.run({ idle = true }, function(s)
			local m = s.manager
			helpers.assert_eq(s.start({ dry_run = true }), true)
			local tap = s.hook.on_tap
			helpers.assert_eq(m._reset_for_test(), true)
			for _, name in ipairs({ "config_path", "user_path", "defaults_path", "keys" }) do
				helpers.assert_eq({ (pcall(m[name])) }, { false }, name)
			end
			helpers.assert_eq({ tap("copy", "tap_hold__left_shift"), s.actions }, { false, {} })
			helpers.assert_nil(m.capture_configuration_edit())
			helpers.assert_nil(m.capture_tap_action("tap_hold__left_shift", "copy"))
			helpers.assert_nil(m.capture_collision_inventory())
			helpers.assert_eq({ s.start({ config_path = false }), m.config_path(), m.get_tap_action("left_shift") },
				{ true, s.config_path, "copy" })
			helpers.assert_eq({ s.hook.on_tap("copy", "tap_hold__left_shift"), s.actions }, { true, { "copy@tap_hold__left_shift" } })
		end)
	end)

	helpers.it("lets go of what its caller gave it", function()
		Session.run({ idle = true, text = ONE_KEY }, function(s)
			local given = setmetatable({}, { __mode = "v" })
			do
				local calls = 0
				given.execute = function() calls = calls + 1 end
				assert(s.start({ execute_action = given.execute }) == true)
			end
			helpers.assert_eq(s.manager._reset_for_test(), true)
			collectgarbage(); collectgarbage()
			helpers.assert_nil(given.execute)
		end)
	end)

	helpers.it("lets go of the proof a rolled key was given", function()
		World.session({}, function(s, world)
			local given = setmetatable({}, { __mode = "v" })
			given.proof = assert(world.pair.roll.capture_runtime())
			collectgarbage()
			helpers.assert_true(given.proof ~= nil, "it serves the next roll")
			helpers.assert_eq(s.manager._reset_for_test(), true)
			for _ = 1, 3 do collectgarbage() end
			helpers.assert_nil(given.proof)
		end)
	end)
end

helpers.describe("tap-hold manager: its start (manager-start)", start_cases)
helpers.describe("tap-hold manager: a refused start (manager-start)", refused_cases)
helpers.describe("tap-hold manager: its stop (manager-start)", stop_cases)
helpers.describe("tap-hold manager: what a stop forgets (manager-start)", forgotten_cases)
