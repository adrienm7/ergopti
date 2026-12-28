--- tests/unit/keyboard/tap_hold/manager/test_manager_candidates.lua

--- ==============================================================================
--- MODULE: What Runs After A Refused Tap-Hold Change (Linux)
--- DESCRIPTION:
--- A new configuration replaces the one in force whole or not at all: a loader
--- exchanged on the way, a hook that refuses, throws or changes its mind each
--- leave a manager that says what really runs.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.unit.keyboard.tap_hold.manager.manager_session")

local EXCHANGED = "original tap-hold loader exports changed"

--- Exchanges the loader's reading for an equivalent one.
local function exchange()
	local Loader = require("tap_hold.engine.loader")
	local load = Loader.load
	Loader.load = function(...) return load(...) end
end

--- Exchanges the loader when config.toml is next read.
local function exchange_when_read()
	local Loader = require("tap_hold.engine.loader")
	local read = Loader.read_config
	Loader.read_config = function(path) exchange(); return read(path) end
end

--- Each way in, with what its log line starts with.
local WAYS = {
	{ "Tap-hold reload failed", function(s) return s.manager.reload() end, " during read" },
	{ "Tap-hold scope candidate refused", function(s) return s.manager.apply_configuration({}) end, " during candidate read" },
}

--- The four parts of a configuration, by identity.
local function in_force(s)
	local now = s.manager.configuration_snapshot()
	return { now.loaded, now.one_shot, now.engine, now.combinations }
end

local function assert_same(before, after, message)
	for index = 1, 4 do
		helpers.assert_true(before[index] ~= nil and before[index] == after[index], message .. " part " .. index)
	end
end

local function loader_cases()
	helpers.it("says when the loader was exchanged, and at which step", function()
		for _, way in ipairs(WAYS) do
			for step, arrange in pairs({
				[""] = exchange,
				[way[3]] = exchange_when_read,
				[" during construction"] = function(s) s.on_names = function() s.on_names = nil; exchange() end end,
			}) do
				Session.run(nil, function(s)
					local before = in_force(s)
					Session.drain(s)
					arrange(s)
					helpers.assert_eq(way[2](s), false, way[1] .. step)
					local said = Session.drain(s)
					local head, tail = "error " .. way[1] .. ", the previous configuration stays: ", EXCHANGED .. step .. "."
					helpers.assert_eq({ said[#said]:sub(1, #head), said[#said]:sub(-#tail) }, { head, tail })
					assert_same(before, in_force(s), way[1] .. step)
				end)
			end
		end
	end)

	helpers.it("puts a candidate in force with the switch it is given, else the file's", function()
		Session.run({ text = "[tap_hold]\nenabled = true\nsticky_timeout_ms = 1234\n" }, function(s)
			local m = s.manager
			helpers.assert_eq({ m.apply_configuration({}, nil, { tap_holds = { enabled = false, sticky_timeout_ms = 900 } }),
				m.file_enabled(), m.one_shot_timeout_ms() }, { true, false, 900 })
			helpers.assert_eq({ m.apply_configuration({}), m.file_enabled(), m.one_shot_timeout_ms() }, { true, true, 1234 })
		end)
	end)
end

local function refusal_cases()
	helpers.it("keeps every part of what ran, still active, when the hook refuses", function()
		Session.run(nil, function(s)
			local before = in_force(s)
			local other = s.manager.configuration_snapshot()
			helpers.assert_eq(s.manager.apply_configuration({}), true)
			local running = in_force(s)
			helpers.assert_true(running[3] ~= before[3])
			s.install = function() return false end
			Session.drain(s)
			for name, change in pairs({
				reload = function() return s.manager.reload() end,
				candidate = function() return s.manager.apply_configuration({}) end,
				snapshot = function() return s.manager.restore_configuration(other) end,
				switch = function() return s.manager.set_enabled(false) end,
			}) do
				helpers.assert_eq({ change(), s.manager.is_active(), s.manager.is_enabled() }, { false, true, true }, name)
				assert_same(running, in_force(s), name)
				for _, line in ipairs(Session.drain(s)) do helpers.assert_eq(line:sub(1, 5), "info ", name) end
			end
		end)
	end)

	helpers.it("holds nothing for active once the hook threw, and says why", function()
		Session.run(nil, function(s)
			local before = in_force(s)
			s.install = function() error("unplugged", 0) end
			Session.drain(s)
			helpers.assert_eq({ s.manager.reload(), s.manager.is_active() }, { false, false })
			local said = Session.drain(s)
			helpers.assert_eq(said[#said], "error Tap-hold installation failed: unplugged.")
			assert_same(before, in_force(s), "a throw")
		end)
		Session.run(nil, function(s)
			s.install = function() error("unplugged", 0) end
			helpers.assert_eq({ s.manager.set_enabled(false), s.manager.is_enabled(), s.manager.is_active() }, { false, true, false })
		end)
	end)

	helpers.it("keeps the change made while the hook was refusing another", function()
		Session.run(nil, function(s)
			local nested
			s.install = function()
				s.install = nil
				nested = s.manager.reload() and in_force(s)
				return false
			end
			helpers.assert_eq(s.manager.apply_configuration({}), false)
			assert_same(nested, in_force(s), "the later reload")
			s.install = function()
				s.install = nil
				helpers.assert_eq(s.manager.set_enabled(false), true)
				return false
			end
			helpers.assert_eq({ s.manager.set_enabled(true), s.manager.is_enabled() }, { false, false })
		end)
	end)
end

local function switch_cases()
	helpers.it("skips the tap-holds in a game and takes them back after", function()
		Session.run(nil, function(s)
			local engine, installs = s.hook.engine, 0
			local set = s.hook.set_remapper
			s.hook.set_remapper = function(...) installs = installs + 1; return set(...) end
			helpers.assert_eq({ s.manager.set_game(false), installs }, { true, 0 }, "nothing to change")
			helpers.assert_eq({ s.manager.set_game(true), s.hook.engine }, { true })
			local once = installs
			helpers.assert_eq({ s.manager.set_game(true), installs }, { true, once })
			helpers.assert_eq({ s.manager.set_game(nil), s.hook.engine == engine }, { true, true })
			s.install = function() return false end
			helpers.assert_eq(s.manager.set_game(true), false, "the hook's refusal is told")
		end)
	end)

	helpers.it("pauses on true alone, and tells the hook's refusal", function()
		Session.run(nil, function(s)
			helpers.assert_eq({ s.manager.set_paused("yes"), s.manager.is_active() }, { true, true })
			helpers.assert_eq({ s.manager.set_paused(true), s.manager.is_active() }, { true, false })
			helpers.assert_eq({ s.manager.set_paused(false), s.manager.is_active() }, { true, true })
			s.install = function() return false end
			helpers.assert_eq(s.manager.set_paused(true), false)
		end)
	end)
end

helpers.describe("tap-hold manager: a candidate's reading (manager-candidates)", loader_cases)
helpers.describe("tap-hold manager: a refused candidate (manager-candidates)", refusal_cases)
helpers.describe("tap-hold manager: its switches (manager-candidates)", switch_cases)
