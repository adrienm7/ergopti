--- tests/unit/keyboard/test_pair_engine_options.lua

--- ==============================================================================
--- MODULE: Engine Options of the Pair Settings (Linux)
--- DESCRIPTION:
--- The options the combination engine receives are copies of the settings, and
--- a first key is held back for a chord only while the very options object the
--- owner issued, its manager and its file are all unchanged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.unit.keyboard.key_combinations_owner_fixture")
local PAIR, TEXT = Fixture.PAIR, Fixture.TEXT
local MANAGER = "tap_hold.engine.manager"

helpers.describe("the options given to the combination engine", function()
	helpers.it("carry the settings, the shared tap minimum and the owner's checks", function()
		Fixture.with(nil, function(state)
			local owner, thresholds = state.owner, { caps_lock = 300, tab = 300, space = 300 }
			local options = owner.engine_options(thresholds)
			helpers.assert_eq(options.keys, { "caps_lock", "tab", "space" })
			helpers.assert_eq({ options.taps[PAIR], options.holds[PAIR], options.chords[PAIR] }, { "copy", "shift", "paste" })
			helpers.assert_eq(options.thresholds, thresholds)
			helpers.assert_eq(options.chord_settings, { simultaneous_threshold_ms = 100, combo_symmetric = false })
			helpers.assert_eq(options.tap_min_ms, require("core.timing.engine.timings").ms("tap_hold", "tap_min_duration_ms"))
			helpers.assert_eq(options.enabled, true)
			helpers.assert_eq(options.capture, owner.capture_runtime)
			helpers.assert_eq(options.capture_action, owner.capture_action)
			helpers.assert_eq(options.capture_chord, owner.capture_chord)
			thresholds.tab = 1
			options.keys[1], options.taps[PAIR], options.holds[PAIR], options.chords[PAIR] = "x", "x", "x", "x"
			options.chord_settings.combo_symmetric = true
			local again = owner.engine_options({ tab = 2 })
			helpers.assert_eq({ again.keys[1], again.taps[PAIR], again.holds[PAIR], again.chords[PAIR], again.chord_settings.combo_symmetric },
				{ "caps_lock", "copy", "shift", "paste", false }, "the engine cannot change the settings")
			helpers.assert_eq(options.thresholds.tab, 300)
		end)
	end)
	helpers.it("give one more revision after each change", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			local first = owner.engine_options({}).revision
			owner.acquire_configuration(token)
			helpers.assert_eq(owner.engine_options({}).revision, first + 1)
			owner.apply_configuration(token, owner.configuration_snapshot(token))
			helpers.assert_eq(owner.engine_options({}).revision, first + 2)
			owner.release_configuration(token)
			helpers.assert_eq(owner.engine_options({}).revision, first + 2)
		end)
	end)
	helpers.it("are off during a change, a pause or with the pairs off", function()
		Fixture.with(nil, function(state)
			local owner, token = state.owner, {}
			owner.acquire_configuration(token)
			helpers.assert_eq(owner.engine_options({}).enabled, false)
			owner.release_configuration(token)
			state.paused = true
			helpers.assert_eq(owner.engine_options({}).enabled, false)
			state.paused = false
			helpers.assert_eq(owner.engine_options({}).enabled, true)
		end)
		Fixture.with({ text = "[category_enabled]\nkey_combinations = false\n" .. TEXT }, function(state)
			helpers.assert_eq(state.owner.engine_options({}).enabled, false)
		end)
	end)
	helpers.it("carry no chord when the chords are off or unknown", function()
		Fixture.with({ text = "[mod_combos]\nenabled = false\n" .. TEXT }, function(state)
			local options = state.owner.engine_options({})
			helpers.assert_nil(options.chords)
			helpers.assert_eq(options.chord_settings.simultaneous_threshold_ms, 100)
		end)
		Fixture.with({ undeclared = true, text = "" }, function(state)
			local options = state.owner.engine_options({})
			helpers.assert_nil(options.chords)
			helpers.assert_nil(options.chord_settings)
		end)
	end)
end)

--- Runs a body with an owner over the production ports and a manager that
--- answers from the manager's own source file.
--- @param body function Receives the state; state.answer is the manager's.
--- @param case table|nil { path, text, overrides } of an unauthentic setup.
local function with_issued(body, case)
	case = case or {}
	Fixture.with({ build = false, text = case.text, prepare = function(state)
		local ports = state
		package.loaded["settings.engine.paths"] = { config = function() return ports.route end }
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = function()
			ports.calls.read = ports.calls.read + 1
			if ports.on then ports.on("read", ports.calls.read) end
			return ports.bytes, ports.status
		end }
	end }, function(state)
		local path = case.path or package.searchpath(MANAGER, package.path)
		-- Compiled under the manager's file name: the owner trusts that source only.
		local observe = assert(loadstring("local state = ... return function(...) return state.observe(...) end", "@" .. path))(state)
		function state.observe(owner, configured)
			state.asked = { owner, configured }
			return state.answer
		end
		state.answer, state.manager = true, { managed_pair_options_current = observe }
		if case.manager ~= nil then state.manager = case.manager end
		package.loaded[MANAGER] = state.manager
		local options = state.options()
		options.files, options.route = nil, nil
		for name, value in pairs(case.overrides or {}) do options[name] = value end
		state.owner = state.module.new(options)
		state.issued = state.owner.engine_options({ tab = 300 })
		function state.current() return state.module.buffered_settings_current(state.issued) end
		body(state)
	end)
end

helpers.describe("the options a first key may wait for a chord on", function()
	helpers.it("are the very object the owner issued", function()
		with_issued(function(state)
			helpers.assert_eq(state.current(), true)
			helpers.assert_eq(state.asked, { state.owner, state.issued })
			local copy = {}
			for name, value in pairs(state.issued) do copy[name] = value end
			helpers.assert_eq(state.module.buffered_settings_current(copy), false, "a copy has no right to wait")
			helpers.assert_eq(state.module.buffered_settings_current({}), false)
		end)
	end)
	helpers.it("are not compared with the file once the manager refuses them", function()
		with_issued(function(state)
			state.answer = false
			Fixture.assert_unread(state, state.current, "refused by the manager")
		end)
	end)
	helpers.it("are never issued by a stand-in for the manager, the file or the route", function()
		local files = { read_with_status = function() return TEXT, "ok" end }
		local cases = {
			{ path = "/elsewhere/tap_hold/engine/manager.lua" },
			{ manager = false }, { manager = { managed_pair_options_current = true } }, { manager = {} },
			{ overrides = { files = files } }, { overrides = { route = function() return Fixture.PATH end } },
			{ text = "[mod_combos]\nenabled = false\n" .. TEXT },
		}
		for index, case in ipairs(cases) do
			with_issued(function(state) helpers.assert_eq(state.current(), false, "case " .. index) end, case)
		end
		with_issued(function(state)
			local observe = state.manager.managed_pair_options_current
			package.loaded[MANAGER] = setmetatable({}, { __index = { managed_pair_options_current = observe } })
			helpers.assert_eq(state.module.buffered_settings_current(state.owner.engine_options({})), false, "an inherited answer")
		end)
	end)
	local changes = {
		{ "the manager refuses", function(state) state.answer = false end },
		{ "the manager answers a vague yes", function(state) state.answer = "yes" end },
		{ "the manager fails", function(state) state.observe = function() error("lost", 0) end end },
		{ "the manager is replaced", function(state)
			package.loaded[MANAGER] = { managed_pair_options_current = state.manager.managed_pair_options_current }
		end },
		{ "the manager's answer is replaced", function(state) state.manager.managed_pair_options_current = function() return true end end },
		{ "the pairs are paused", function(state) state.paused = true end },
		{ "the file changed", function(state) state.bytes = "" end },
		{ "the options get a metatable", function(state) setmetatable(state.issued, {}) end },
		{ "an option changes", function(state) state.issued.tap_min_ms = state.issued.tap_min_ms + 1 end },
		{ "an option is added", function(state) state.issued.extra = true end },
		{ "an option is removed", function(state) state.issued.thresholds = nil end },
		{ "a tap changes", function(state) state.issued.taps[PAIR] = "paste" end },
		{ "a threshold is added", function(state) state.issued.thresholds.space = 1 end },
		{ "a threshold is removed", function(state) state.issued.thresholds.tab = nil end },
		{ "a slot table gets a metatable", function(state) setmetatable(state.issued.holds, {}) end },
		{ "a lease is held", function(state) state.owner.acquire_configuration({}) end },
		{ "the settings changed", function(state)
			local token = {}
			state.owner.acquire_configuration(token)
			state.owner.release_configuration(token)
		end },
	}
	for _, change in ipairs(changes) do
		helpers.it("lose their right when " .. change[1], function()
			with_issued(function(state)
				change[2](state)
				helpers.assert_eq(state.current(), false, "before the check")
			end)
			with_issued(function(state)
				local counts = Fixture.questions(state, state.current)
				Fixture.during(state, "read", counts.read, function() change[2](state) end)
				helpers.assert_eq(state.current(), false, "during its last read")
			end)
		end)
	end
end)
