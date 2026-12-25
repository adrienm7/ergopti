--- _shared/tests/lua/keyboard/home_row_contract.lua

--- ==============================================================================
--- MODULE: Home Row Modifiers Corpus Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/home_row/vectors.json through a home row machine
--- and compares what leaves at every step, in order, with the corpus. The Lua
--- drivers hand it the shared machine; the Windows suite replays the same file
--- through its AutoHotkey port and pins the same count.
--- ==============================================================================

local M = {}

-- The case count, pinned so a truncated corpus fails instead of shrinking the
-- contract. windows/tests/meta/keyboard/tap_hold/test_corpus_home_row.ahk pins it too.
M.CASE_COUNT = 48

-- How the corpus spells a key event, before the key's name.
local MARK = { down = "", up = "-", ["repeat"] = "=" }





-- =====================================
-- =====================================
-- ======= 1/ Reading the corpus =======
-- =====================================
-- =====================================

local function set_of(list)
	local set = {}
	for _, key in ipairs(list) do set[key] = true end
	return set
end

--- The settings of a case: the corpus's own, with the case's laid over them.
--- @param corpus table The decoded vectors.json.
--- @param case table One corpus case.
--- @return table settings As home_row.new takes them.
function M.settings(corpus, case)
	local settings = {}
	for name, value in pairs(corpus.settings) do settings[name] = value end
	for name, value in pairs(case.settings or {}) do
		assert(settings[name] ~= nil, tostring(case.id) .. ": no setting is named " .. tostring(name))
		settings[name] = value
	end
	for _, name in ipairs({ "flow", "modifiers", "one_shot" }) do settings[name] = set_of(settings[name]) end
	return settings
end





-- =========================
-- =========================
-- ======= 2/ Replay =======
-- =========================
-- =========================

--- Builds the host a case runs on: it records what leaves and why.
local function host_of(HomeRow, seen)
	local host = { layer = false, modifier = false }
	function host.emit(kind, name, value, detail)
		local spelled = name
		if kind == "modifier" then
			spelled = (value == HomeRow.DOWN and "+" or "-") .. name .. (detail and "?" or "")
		elseif value == HomeRow.UP then
			spelled = "-" .. name
		end
		seen.out[#seen.out + 1] = spelled
	end
	function host.layer_active() return host.layer end
	function host.modifier_held() return host.modifier end
	function host.trace(_, _, why) seen.why = seen.why or why end
	return host
end

--- Runs one step on a machine.
local function run(HomeRow, machine, host, seen, step)
	local op, argument = step[1]:match("^(%S+)%s*(%S*)$")
	local at_ms = step[2]
	local values = { down = HomeRow.DOWN, up = HomeRow.UP, ["repeat"] = HomeRow.REPEAT }
	if values[op] then
		seen.untouched = not machine:event(argument, values[op], at_ms)
		if seen.untouched then seen.out[#seen.out + 1] = MARK[op] .. argument end
	elseif op == "tick" or op == "pointer" or op == "release_all" or op == "type_waiting" then
		machine[op](machine, at_ms)
	elseif op == "reconcile" then
		machine:reconcile(function() return false end, at_ms)
	else
		assert(host[op] ~= nil and (argument == "on" or argument == "off"), "no op is named " .. step[1])
		host[op] = argument == "on"
	end
end

local function check_options(helpers, machine, seen, options, where)
	if options.deadline ~= nil then
		-- JSON has no nil a decoder keeps: "none" is no deadline.
		helpers.assert_eq(machine:deadline() or "none", options.deadline, where .. ": deadline")
	end
	if options.why ~= nil then helpers.assert_eq(seen.why, options.why, where .. ": why") end
	if options.untouched ~= nil then helpers.assert_eq(seen.untouched, options.untouched, where .. ": untouched") end
	if options.armed ~= nil then
		helpers.assert_eq(table.concat(machine:state().armed, " "), options.armed, where .. ": armed")
	end
end

--- Replays one case and asserts each step.
local function replay_case(helpers, corpus, case, HomeRow)
	local seen = { out = {} }
	local host = host_of(HomeRow, seen)
	local machine = HomeRow.new(M.settings(corpus, case), host)
	local last = -math.huge
	helpers.assert_true(#case.steps > 0, case.id .. ": no step")
	for index, step in ipairs(case.steps) do
		local where = string.format("%s step %d (%s at %d)", case.id, index, step[1], step[2])
		helpers.assert_true(step[2] >= last, where .. ": goes back in time")
		last = step[2]
		seen.out, seen.why, seen.untouched = {}, nil, nil
		run(HomeRow, machine, host, seen, step)
		helpers.assert_eq(table.concat(seen.out, " "), step[3], where .. ": out")
		check_options(helpers, machine, seen, step[4] or {}, where)
	end
end

--- Whatever is struck, whenever: every key that went down goes up, no modifier
--- stays, and the letters keep the order they were struck in.
local function replay_random(helpers, corpus, HomeRow, seed)
	local keys = { "KeyA", "KeyS", "KeyF", "KeyJ", "KeyK", "KeyR", "KeyU", "Space" }
	local state = seed
	local function draw(limit)
		state = (state * 16807) % 2147483647
		return state % limit + 1
	end
	local modifiers, down, struck = {}, {}, {}
	local host = {
		layer_active = function() return false end, modifier_held = function() return false end,
		emit = function(kind, name, value, detail)
			if kind == "modifier" then
				modifiers[name] = value == HomeRow.DOWN or nil
			else
				helpers.assert_true((down[name] == true) == (value == HomeRow.UP), "seed " .. seed .. ": " .. name .. " unbalanced")
				down[name] = value == HomeRow.DOWN or nil
				if value == HomeRow.DOWN then
					helpers.assert_true(detail > (struck[#struck] or 0), "seed " .. seed .. ": press " .. detail .. " overtook " .. tostring(struck[#struck]))
					struck[#struck + 1] = detail
				end
			end
		end,
	}
	local machine = HomeRow.new(M.settings(corpus, { id = "random", settings = { prior_idle_ms = 60 } }), host)
	local at_ms, hand = 0, {}
	local function send(key, value, ref)
		if not machine:event(key, value, at_ms, ref) then host.emit("key", key, value, ref) end
	end
	for press = 1, 200 do
		at_ms = at_ms + draw(90)
		if machine:deadline() and machine:deadline() <= at_ms then machine:tick(at_ms) end
		local key = keys[draw(#keys)]
		if hand[key] then
			hand[key] = nil
			send(key, HomeRow.UP)
		else
			hand[key] = true
			send(key, HomeRow.DOWN, press)
		end
	end
	for key in pairs(hand) do
		at_ms = at_ms + 1
		send(key, HomeRow.UP)
	end
	helpers.assert_nil(next(modifiers), "seed " .. seed .. ": a modifier stays down")
	helpers.assert_nil(next(down), "seed " .. seed .. ": a key stays down")
	helpers.assert_nil(machine:deadline(), "seed " .. seed .. ": a key still waits")
	helpers.assert_true(#struck > 0, "seed " .. seed .. ": nothing was typed")
end

--- Replays both home row corpora of a driver: this one and the settings'.
--- @param helpers table Driver test helpers.
--- @param driver string "linux" or "macos".
function M.run_all(helpers, driver)
	local Codec, Json = require("core.text.engine.toml_codec"), require("core.text.engine.json")
	local function read_shared(path)
		local handle = assert(io.open(helpers.driver_root() .. "/../_shared/" .. path, "r"))
		local text = handle:read("*a")
		handle:close()
		return text
	end
	local function corpus(name)
		return assert(Json.decode(read_shared("tests/corpus/home_row/" .. name)), name .. " does not decode")
	end
	M.run(helpers, driver, corpus("vectors.json"), require("tap_hold.engine.home_row"))
	require("tests.lua.keyboard.home_row_settings_contract").run(helpers, corpus("settings.json"),
		Codec.decode(read_shared("tap_hold/data/home_row.toml")), Codec.decode)
end

--- Declares one test per case, the pinned case count and the random replay.
--- @param helpers table Driver test helpers.
--- @param driver string "linux" or "macos", for the suite title.
--- @param corpus table The decoded vectors.json.
--- @param HomeRow table The machine's module.
function M.run(helpers, driver, corpus, HomeRow)
	helpers.describe("home row corpus (" .. driver .. ")", function()
		helpers.it("holds the pinned number of cases", function()
			helpers.assert_eq(#corpus.cases, M.CASE_COUNT, "vectors.json changed size: update CASE_COUNT with the corpus")
		end)
		local seen = {}
		for _, case in ipairs(corpus.cases) do
			helpers.it("(home-row-vector) " .. tostring(case.id), function()
				helpers.assert_true(not seen[case.id], tostring(case.id) .. " is listed twice")
				seen[case.id] = true
				replay_case(helpers, corpus, case, HomeRow)
			end)
		end
		helpers.it("(home-row-balance) no stream leaves a key or a modifier down", function()
			for seed = 1, 200 do replay_random(helpers, corpus, HomeRow, seed) end
		end)
		helpers.it("refuses settings it cannot run", function()
			local settings = M.settings(corpus, { id = "refused" })
			settings.hold_ms = -1
			helpers.assert_throws(function() HomeRow.new(settings, host_of(HomeRow, {})) end)
		end)
	end)
end

return M
