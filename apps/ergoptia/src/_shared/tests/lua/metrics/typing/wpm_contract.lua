--- _shared/tests/lua/metrics/typing/wpm_contract.lua

--- ==============================================================================
--- MODULE: Live Typing Speed Contract
--- DESCRIPTION:
--- The speed readout's rules: when a typing burst starts and ends, which
--- characters count, how long a source keeps its color, and which physical keys
--- do what.
--- ==============================================================================

local M = {}

-- Set by register().
local helpers, env, Activity, Live, Keys, Ledger

local HOLD = 1000
local OPTS = { window_ms = 5000, min_duration_ms = 1000, idle_reset_ms = 2000, source_hold_ms = HOLD }

local function fails(message, body)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
end

--- As fails(), the error pointing at the line that made the call.
local function blames_caller(message, body)
	local ok, failure = pcall(body)
	helpers.assert_eq(ok, false, message)
	helpers.assert_true(tostring(failure):find("wpm_contract%.lua:%d+: ") ~= nil, tostring(failure))
	helpers.assert_true(tostring(failure):find(message, 1, true) ~= nil, tostring(failure))
end

local function input_of(state) return Activity.snapshot(state, {}, 0).last_input_time end
local function break_of(state) return Activity.snapshot(state, {}, 0).last_break_time end

local function burst_cases()
	helpers.it("(metrics-wpm) gives a character the time of the key that typed it, never an earlier one", function()
		local state = Activity.new(HOLD)
		helpers.assert_eq({ input_of(state), break_of(state) }, {})
		Activity.observe_key(state, nil, 1, false, 2000)
		Activity.record_input(state, 1999)
		helpers.assert_eq(input_of(state), 2)
		Activity.record_input(state, 1000)
		helpers.assert_eq(input_of(state), 2, "the clock of input never goes back")
		Activity.record_input(state, 3000)
		helpers.assert_eq(input_of(state), 3)
		Activity.record_break(state, 5000)
		Activity.record_break(state, 4000)
		helpers.assert_eq(break_of(state), 5)
	end)

	helpers.it("(metrics-wpm) ends a burst at an ending key or a shortcut and forgets the key awaiting text", function()
		for _, case in ipairs({ { "ends", false }, { nil, true }, { "neutral", true } }) do
			local state = Activity.new(HOLD)
			Activity.record_input(state, 1000)
			Activity.observe_key(state, nil, 1, false, 3000)
			Activity.observe_key(state, case[1], 2, case[2], 2000)
			helpers.assert_eq(break_of(state), 2, tostring(case[1]))
			Activity.record_input(state, 2500)
			helpers.assert_eq(input_of(state), 2.5)
		end
	end)

	helpers.it("(metrics-wpm) keeps a live burst alive on a neutral key and starts none", function()
		local state = Activity.new(HOLD)
		Activity.observe_key(state, "neutral", 1, false, 500)
		helpers.assert_nil(input_of(state), "nothing typed yet")
		Activity.record_input(state, 1000)
		Activity.observe_key(state, "neutral", 1, nil, 900)
		helpers.assert_eq(input_of(state), 1)
		Activity.observe_key(state, "neutral", 1, nil, 1500)
		helpers.assert_eq(input_of(state), 1.5)
		Activity.record_break(state, 1500)
		Activity.observe_key(state, "neutral", 1, nil, 1600)
		helpers.assert_eq(input_of(state), 1.5, "a burst ended at its last input is over")
		Activity.record_input(state, 1700)
		Activity.observe_key(state, "neutral", 1, nil, 1800)
		helpers.assert_eq(input_of(state), 1.8, "typing after a break is live again")
		Activity.observe_key(state, "other-role", 1, false, 1900)
		Activity.record_input(state, 1850)
		helpers.assert_eq(input_of(state), 1.85, "an unknown role awaits no text")
	end)
end

local function modifier_cases()
	helpers.it("(metrics-wpm) ends a burst on a modifier tapped alone only", function()
		local function tapped(between)
			local state = Activity.new(HOLD)
			Activity.observe_key(state, "modifier", "ctrl", false, 100)
			if between then between(state) end
			Activity.observe_release(state, "ctrl", 200)
			return break_of(state)
		end
		helpers.assert_eq(tapped(), 0.2)
		helpers.assert_nil(tapped(function(state) Activity.observe_key(state, "level", "shift", false, 150) end))
		helpers.assert_nil(tapped(function(state) Activity.record_input(state, 150) end))
		helpers.assert_eq(tapped(function(state) Activity.record_break(state, 150) end), 0.15)
		local state = Activity.new(HOLD)
		Activity.observe_key(state, "modifier", "ctrl", false, 100)
		Activity.observe_release(state, "alt", 200)
		Activity.observe_release(state, nil, 200)
		helpers.assert_nil(break_of(state))
		helpers.assert_nil(input_of(state), "a modifier types nothing")
		local untouched = Activity.new(HOLD)
		Activity.observe_release(untouched, nil, 200)
		helpers.assert_nil(break_of(untouched))
	end)

	helpers.it("(metrics-wpm) lets a level modifier type on, even inside a shortcut", function()
		local state = Activity.new(HOLD)
		Activity.observe_key(state, "level", "altgr", true, 100)
		helpers.assert_nil(break_of(state))
		Activity.record_input(state, 90)
		helpers.assert_eq(input_of(state), 0.09, "and awaits no text of its own")
	end)

	helpers.it("(metrics-wpm) holds each source and variant for its own time", function()
		fails("WPM activity requires its hold duration", function() Activity.new(0) end)
		fails("WPM activity requires its hold duration", function() Activity.new("5") end)
		helpers.assert_type(Activity.new(1).holds, "table")
		local twins = Activity.new(HOLD)
		Activity.mark_source(twins, "ab", "c", 0)
		Activity.mark_source(twins, "a", "bc", 0)
		helpers.assert_eq(#Activity.snapshot(twins, {}, 0).source_holds, 2, "two sources, not one")
		local state = Activity.new(HOLD)
		Activity.mark_source(state, "hotstring", "magic", 0)
		Activity.mark_source(state, "hotstring", "", 100)
		Activity.mark_source(state, "llm", 5, 500)
		local function held(at)
			local out = {}
			for _, hold in ipairs(Activity.snapshot(state, {}, at).source_holds) do
				out[#out + 1] = hold.source .. "/" .. hold.variant .. "@" .. math.floor(hold.time * 1000 + 0.5)
			end
			table.sort(out)
			return out
		end
		helpers.assert_eq(held(999), { "hotstring/hotstring@100", "hotstring/magic@0", "llm/llm@500" })
		helpers.assert_eq(held(1000), { "hotstring/hotstring@100", "llm/llm@500" })
		helpers.assert_eq(held(1500), {})
		Activity.mark_source(state, "llm", nil, 2000)
		Activity.mark_source(state, "macro", nil, 4000)
		helpers.assert_eq(held(2000), { "macro/macro@4000" }, "marking a source drops the expired ones")
	end)
end

local function speed_cases()
	helpers.it("(metrics-wpm) refuses a tracker without its three durations", function()
		blames_caller("live_wpm.new requires its timings", function() Live.new(nil) end)
		for _, key in ipairs({ "window_ms", "min_duration_ms", "idle_reset_ms" }) do
			for _, bad in ipairs({ 0, "5", false }) do
				local opts = {}
				for name, value in pairs(OPTS) do opts[name] = value end
				opts[key] = bad
				blames_caller("live_wpm.new: " .. key .. " must be a positive number", function() Live.new(opts) end)
			end
		end
	end)

	helpers.it("(metrics-wpm) counts the characters still in the window, over a minimum duration", function()
		local tracker = Live.new(OPTS)
		helpers.assert_eq(Live.stats(tracker, 0).wpm, 0)
		Live.record(tracker, 1, 0)
		helpers.assert_eq(Live.stats(tracker, 0).wpm, 0, "one character has no speed")
		Live.record(tracker, "9.7", 0)
		helpers.assert_eq(Live.stats(tracker, 0).wpm, 120)
		helpers.assert_eq(Live.stats(tracker, 2000).wpm, 60)
		helpers.assert_eq(Live.stats(tracker, 2001).wpm, 0, "idle after its delay")
		for _, nothing in ipairs({ 0, -3, 0.5, "x" }) do Live.record(tracker, nothing, 4000) end
		Live.record(tracker, nil, 4000)
		helpers.assert_eq(Live.stats(tracker, 4000).wpm, 0, "nothing typed revives nothing")
		Live.record(tracker, 10, 5000)
		helpers.assert_eq(Live.stats(tracker, 5000).wpm, 48, "20 characters over 5 s")
		helpers.assert_eq(Live.stats(tracker, 5001).wpm, 120, "the first ten left the window")
	end)

	helpers.it("(metrics-wpm) forgets what left the window as it records, one stamp at a time", function()
		local tracker = Live.new(OPTS)
		Live.record(tracker, 1, 0)
		Live.record(tracker, 2, 6000)
		helpers.assert_eq(tracker.stamps, { 6000, 6000 })
		local one = Live.new({ window_ms = 1, min_duration_ms = 1, idle_reset_ms = 1, source_hold_ms = 1 })
		Live.record(one, 1, 0)
		helpers.assert_eq(#one.stamps, 1)
	end)

	helpers.it("(metrics-wpm) measures from the oldest character still in the window", function()
		local tracker = Live.new(OPTS)
		Live.record(tracker, 1, 0)
		Live.record(tracker, 5, 3000)
		helpers.assert_eq(Live.stats(tracker, 4000).wpm, 18)
	end)

	helpers.it("(metrics-wpm) rounds the speed to the nearest whole word", function()
		local tracker = Live.new(OPTS)
		Live.record(tracker, 2, 0)
		helpers.assert_eq(Live.stats(tracker, 1070).wpm, 22)
		helpers.assert_eq(Live.stats(tracker, 1100).wpm, 22)
		helpers.assert_eq(Live.stats(tracker, 1130).wpm, 21)
	end)
end

local function erasure_cases()
	helpers.it("(metrics-wpm) takes back the newest characters typed up to the erasure", function()
		local tracker = Live.new(OPTS)
		Live.record(tracker, 3, 100)
		Live.record(tracker, 2, 200)
		Live.record(tracker, 1, 300)
		Live.retract(tracker, "2.9", 200)
		helpers.assert_eq(tracker.stamps, { 100, 100, 100, 300 })
		Live.retract(tracker, nil, 300)
		Live.retract(tracker, -1, 300)
		helpers.assert_eq(#tracker.stamps, 4)
		Live.retract(tracker, 9, 100)
		helpers.assert_eq(tracker.stamps, { 300 })
	end)

	helpers.it("(metrics-wpm) names where the last text came from", function()
		local tracker = Live.new(OPTS)
		local function source(at)
			local stats = Live.stats(tracker, at or 0)
			return { stats.source, stats.source_variant, stats.source_time, #stats.source_holds }
		end
		helpers.assert_eq(source(), { "none", "none", 0, 0 })
		Live.mark_source(tracker, "", "x", 500)
		Live.mark_source(tracker, 5, "x", 500)
		helpers.assert_eq(source(), { "none", "none", 0, 0 })
		Live.mark_source(tracker, "hotstring", "magic", 500)
		helpers.assert_eq(source(500), { "hotstring", "magic", 0.5, 1 })
		for _, variant in ipairs({ "", 5 }) do
			Live.mark_source(tracker, "llm", variant, 700)
			helpers.assert_eq({ source(700)[1], source(700)[2] }, { "llm", "llm" })
		end
	end)

	helpers.it("(metrics-wpm) hands the keys it observes to the burst", function()
		local tracker = Live.new(OPTS)
		Live.observe_key(tracker, "modifier", "ctrl", false, 100)
		Live.observe_release(tracker, "ctrl", 200)
		helpers.assert_eq(Live.stats(tracker, 200).last_break_time, 0.2)
		Live.record_input(tracker, 300)
		Live.record_break(tracker, 400)
		local stats = Live.stats(tracker, 400)
		helpers.assert_eq({ stats.last_input_time, stats.last_break_time }, { 0.3, 0.4 })
	end)
end

local REGISTRY = { keys = {
	Escape = { group = "function", evdev = 1, hs = 53 },
	KeyA = { group = "letters", evdev = 30, hs = 0 },
	ControlLeft = { group = "modifiers", evdev = 29, hs = 59 },
	Tab = { group = "function", evdev = 15 },
	AltRight = { group = "modifiers", evdev = 100, hs = 61 },
	ShiftLeft = { group = "modifiers", hs = 56 },
	Broken = "not a record",
} }

local BURST = {
	ending_groups = { "function" }, modifier_codes = { "ControlLeft", "AltRight" }, neutral_codes = { "Tab" },
	level_codes = { "ShiftLeft" }, hs_level_codes = { "AltRight" },
}

local function key_cases()
	helpers.it("(metrics-wpm) gives each native code the role its key has", function()
		helpers.assert_eq(Keys.index(REGISTRY, BURST, "evdev"),
			{ [1] = "ends", [15] = "neutral", [29] = "modifier", [100] = "modifier" })
		helpers.assert_eq(Keys.index(REGISTRY, BURST, "hs"),
			{ [53] = "ends", [59] = "modifier", [61] = "level", [56] = "level" })
		helpers.assert_eq(Keys.index(REGISTRY, {}, "evdev"), {})
		blames_caller("typing_keys.index: the physical-key registry is missing its keys", function() Keys.index(nil, BURST, "evdev") end)
		blames_caller("typing_keys.index: the physical-key registry is missing its keys", function() Keys.index({}, BURST, "evdev") end)
		blames_caller("typing_keys.index: [typing_burst] is missing", function() Keys.index(REGISTRY, nil, "evdev") end)
		for _, code in ipairs({ "Nowhere", "Broken" }) do
			blames_caller("typing_keys.index: [typing_burst].neutral_codes names an unknown key " .. code,
				function() Keys.index(REGISTRY, { neutral_codes = { code } }, "evdev") end)
		end
	end)

	helpers.it("(metrics-wpm) corrects a role with what the live keymap makes of the key", function()
		for _, case in ipairs({
			{ "modifier", nil, "modifier" }, { "ends", "shift", "level" }, { nil, "altgr", "level" },
			{ "level", "ctrl", "modifier" }, { nil, "alt", "modifier" }, { nil, "meta", "modifier" },
			{ "modifier", false, nil }, { "level", false, nil }, { "ends", false, "ends" }, { "neutral", false, "neutral" },
		}) do
			helpers.assert_eq(Keys.keymap_role(case[1], case[2]), case[3], tostring(case[1]) .. "/" .. tostring(case[2]))
		end
	end)
end

local function read_file(path)
	local handle = io.open(path, "rb")
	if not handle then return nil end
	local text = handle:read("*a")
	handle:close()
	return text
end

local function file_cases()
	helpers.it("(metrics-wpm) builds a driver's index once from the shared files", function()
		Keys._reset()
		local reads = 0
		local ports = { shared = env.shared, read = function(path) reads = reads + 1 return read_file(path) end }
		local index, err, fresh = Keys.native_index("evdev", ports)
		helpers.assert_type(index, "table", tostring(err))
		helpers.assert_eq({ err, fresh }, { [2] = false })
		helpers.assert_eq(index[1], "ends", "Escape ends a burst")
		local before = reads
		local again = { Keys.native_index("evdev", ports) }
		helpers.assert_eq({ rawequal(again[1], index), again[3], reads }, { true, false, before })
		Keys._reset()
		Keys.native_index("evdev", ports)
		helpers.assert_true(reads > before, "a reset reads the files again")
		Keys._reset()
	end)

	helpers.it("(metrics-wpm) says once why the index cannot be built", function()
		fails("typing_keys.native_index needs the driver's shared and read ports", function() Keys.native_index("evdev") end)
		fails("typing_keys.native_index needs the driver's shared and read ports",
			function() Keys.native_index("evdev", { shared = env.shared }) end)
		fails("typing_keys.native_index needs the driver's shared and read ports",
			function() Keys.native_index("evdev", { read = read_file }) end)
		for name, read in pairs({
			["wpm_widget"] = function() return nil end,
			["physical_keys.json"] = function(path) if path:find("physical_keys", 1, true) then return nil end return read_file(path) end,
		}) do
			Keys._reset()
			local index, err, fresh = Keys.native_index("hs", { shared = env.shared, read = read })
			helpers.assert_eq({ index, fresh }, { [2] = true }, name)
			helpers.assert_true(err:find(name, 1, true) ~= nil, err)
			helpers.assert_eq({ Keys.native_index("hs", { shared = env.shared, read = read }) }, { [3] = false }, name)
		end
		Keys._reset()
	end)
end

local function ledger_cases()
	helpers.it("(metrics-wpm) gives the reason as it is, with no source position", function()
		local Model = require("metrics.engine.wpm_widget_model")
		local codec = require("core.text.engine.toml_codec")
		local canon_path = env.shared("metrics/data/wpm_widget/constants.toml")
		local _, expected = Model.load(canon_path, codec.decode, function() return nil end)
		Keys._reset()
		local _, err = Keys.native_index("hs", { shared = env.shared, read = function() return nil end })
		helpers.assert_eq(err, expected)
		Keys._reset()
		local keys_path = env.shared("layouts/data/keycodes/physical_keys.json")
		_, err = Keys.native_index("hs", { shared = env.shared, read = function(path)
			if path == keys_path then return nil end
			return read_file(path)
		end })
		helpers.assert_eq(err, "cannot open " .. keys_path)
		Keys._reset()
	end)

	helpers.it("(metrics-wpm) logs an unusable ledger under its module, with the reason", function()
		local Logger = require("core.logger.engine.shim")
		local saved, logged, asked = Logger.error, {}, nil
		Logger.error = function(module, message, ...) logged[#logged + 1] = { module, message:format(...) } end
		Ledger._reset()
		local ok, failure = pcall(Ledger.get, function() return nil end, function(rel) asked = rel return "nowhere.toml" end)
		Logger.error = saved
		helpers.assert_true(ok, tostring(failure))
		helpers.assert_eq(asked, "dictionary/data/constants.toml")
		helpers.assert_eq(#logged, 1)
		helpers.assert_eq(logged[1][1], "metrics.engine.wpm.ledger")
		helpers.assert_true(logged[1][2]:find("cannot open nowhere.toml", 1, true) ~= nil, logged[1][2])
	end)

	helpers.it("(metrics-wpm) reads the dictionary ledger once, and none when it cannot", function()
		Ledger._reset()
		local reads, content = 0, nil
		local function read() reads = reads + 1 return content end
		fails("wpm.ledger.get needs the driver's file reader", function() Ledger.get(nil, env.shared) end)
		fails("wpm.ledger.get needs the driver's shared-path resolver", function() Ledger.get(read) end)
		helpers.assert_nil(Ledger.get(read, env.shared))
		helpers.assert_nil(Ledger.get(read, env.shared))
		helpers.assert_eq(reads, 2, "a failure is tried again")
		content = "[ledger]\ncategory = \"a\"\ncorrection_section = \"b\"\ncompletion_section = \"c\"\n"
		local ledger = Ledger.get(read, env.shared)
		helpers.assert_eq(ledger, { category = "a", correction_section = "b", completion_section = "c" })
		helpers.assert_eq(rawequal(Ledger.get(read, env.shared), ledger), true)
		helpers.assert_eq(reads, 3)
		Ledger._reset()
		content = nil
		helpers.assert_nil(Ledger.get(read, env.shared), "a reset reads again")
		Ledger._reset()
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
--- @param test_env table { shared = resolver of a path under _shared }
function M.register(test_helpers, test_env)
	helpers, env = test_helpers, test_env
	Activity = require("metrics.engine.wpm.activity")
	Live = require("metrics.engine.wpm.live_wpm")
	Keys = require("metrics.engine.wpm.typing_keys")
	Ledger = require("metrics.engine.wpm.ledger")
	helpers.describe("live typing speed (metrics-wpm)", function()
		burst_cases()
		modifier_cases()
		speed_cases()
		erasure_cases()
		key_cases()
		file_cases()
		ledger_cases()
	end)
end

return M
