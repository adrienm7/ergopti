--- _shared/tests/lua/keyboard/home_row_machine_contract.lua

--- ==============================================================================
--- MODULE: Home Row Machine Contract
--- DESCRIPTION:
--- The home row corpus replayed as a unit test, and what the machine promises
--- beyond it: the settings it refuses, what it lets go of, and what it answers
--- its host.
--- ==============================================================================

local HomeRow = require("tap_hold.engine.home_row")
local Corpus = require("tests.lua.keyboard.home_row_contract")

local DOWN, UP, REPEAT = 1, 0, 2

--- Settings with two home row keys per hand; `over` replaces fields.
local function settings_of(over)
	local settings = {
		keys = { A = "ctrl", S = "shift", J = "ctrl", K = "shift" },
		hands = { A = "left", S = "left", Q = "left", LShift = "left", J = "right", K = "right", U = "right" },
		flow = { A = true, S = true, J = true, K = true, Q = true, U = true },
		modifiers = { LShift = true }, escape = "Esc", tap_hold = true,
		one_shot = { A = true, S = true, J = true, K = true }, opposite_hand = true,
		hold_ms = 200, prior_idle_ms = 100, quick_tap_ms = 100, lone_tap_ms = 400,
	}
	for name, value in pairs(over or {}) do settings[name] = value end
	return settings
end

--- A machine whose output reads "+ctrl A -A -ctrl" ("?" after an unused
--- modifier), and whose decisions read "A letter typing 5".
local function rig(over)
	local state = { out = {}, traces = {}, layer = false, modifier = false }
	state.host = {
		emit = function(kind, name, value, detail)
			assert(kind == "key" or kind == "modifier", "kind " .. tostring(kind))
			local text
			if kind == "modifier" then
				text = (value == DOWN and "+" or "-") .. name .. (detail and "?" or "")
			else
				text = (value == UP and "-" or "") .. name
			end
			state.out[#state.out + 1] = text
		end,
		layer_active = function() return state.layer end,
		modifier_held = function() return state.modifier end,
		trace = function(key, became, why, waited)
			state.traces[#state.traces + 1] = table.concat({ key, became, why, waited }, " ")
		end,
	}
	state.machine = HomeRow.new(settings_of(over), state.host)
	function state.send(key, value, at)
		state.taken = state.machine:event(key, value, at)
		if not state.taken then state.out[#state.out + 1] = (value == UP and "-" or "") .. key end
	end
	function state.down(key, at) state.send(key, DOWN, at) end
	function state.up(key, at) state.send(key, UP, at) end
	--- What left since the last call.
	function state.left()
		local text = table.concat(state.out, " ")
		state.out = {}
		return text
	end
	function state.decisions()
		local text = table.concat(state.traces, "; ")
		state.traces = {}
		return text
	end
	return state
end

--- One refused setting or host per rule, with the whole message.
local function refusals()
	local needs = "home row modifiers need "
	local cases = {
		{ needs .. "settings and a host", "settings" },
		{ needs .. "settings and a host", "host" },
	}
	for _, name in ipairs({ "keys", "hands", "flow", "modifiers" }) do
		cases[#cases + 1] = { needs .. "the table " .. name, "setting", name, "x" }
	end
	for _, name in ipairs({ "hold_ms", "prior_idle_ms", "quick_tap_ms", "lone_tap_ms" }) do
		cases[#cases + 1] = { needs .. name .. " in whole ms", "setting", name, 1.5 }
	end
	cases[#cases + 1] = { needs .. "hold_ms in whole ms", "setting", "hold_ms", math.huge }
	cases[#cases + 1] = { needs .. "hold_ms in whole ms", "setting", "hold_ms", "200" }
	cases[#cases + 1] = { "the hand of A is left or right, not up", "setting", "hands", { A = "up" } }
	for _, name in ipairs({ "emit", "layer_active", "modifier_held" }) do
		cases[#cases + 1] = { needs .. "the host's " .. name, "function", name }
	end
	return cases
end

local function construction_cases(helpers)
	helpers.it("names the values of a key event", function()
		helpers.assert_eq({ HomeRow.UP, HomeRow.DOWN, HomeRow.REPEAT }, { 0, 1, 2 })
	end)

	helpers.it("refuses what no machine can run, naming the field at its caller", function()
		for index, case in ipairs(refusals()) do
			local settings, host = settings_of(), rig().host
			if case[2] == "settings" then settings = 3
			elseif case[2] == "host" then host = nil
			elseif case[2] == "setting" then settings[case[3]] = case[4]
			else host[case[3]] = nil end
			local ok, err = pcall(function()
				local machine = HomeRow.new(settings, host)
				return machine
			end)
			helpers.assert_eq(ok, false, "case " .. index)
			helpers.assert_true(err:match("home_row_machine_contract%.lua:%d+: (.*)$") == case[1],
				"case " .. index .. ": " .. err)
		end
		helpers.assert_true(HomeRow.new(settings_of({ hold_ms = 0 }), rig().host) ~= nil, "0 is a whole time")
	end)
end

local function decision_cases(helpers)
	helpers.it("says what each waiting key became, why and after how long", function()
		local r = rig()
		r.down("A", 1000); r.up("A", 1050)
		helpers.assert_eq(r.decisions(), "A letter released_first 50")
		r.down("A", 2000); r.down("S", 2010); r.up("S", 2020)
		helpers.assert_eq(r.decisions(), "A letter same_hand 20; S letter typing 0")
		r.up("A", 2030)
		r.down("A", 3000); r.down("Q", 3010)
		helpers.assert_eq(r.decisions(), "A letter same_hand 10")
		r.up("Q", 3020); r.up("A", 3030)
		r.down("A", 4000); r.machine:type_waiting(4010)
		helpers.assert_eq(r.decisions(), "A letter stopped 10")
		r.up("A", 4020); r.down("A", 4040)
		helpers.assert_eq(r.decisions(), "A letter quick_tap 0")
		r.up("A", 4050)
		r.layer = true; r.down("A", 5000)
		helpers.assert_eq(r.decisions(), "A modifier one_shot 0")
		r.up("A", 5010); r.down("A", 5020)
		helpers.assert_eq(r.decisions(), "A modifier one_shot_cancel 0")
	end)

	helpers.it("decides an overdue key before it reads the next event", function()
		local r = rig()
		r.down("A", 1000); r.down("Q", 1300)
		helpers.assert_eq(r.decisions(), "A modifier delay 300")
		helpers.assert_eq(r.left(), "+ctrl -ctrl? A -A Q", "the unused modifier was a letter after all")
	end)
end

local function routing_cases(helpers)
	helpers.it("waits on while a real modifier is struck, whatever its hand", function()
		local r = rig()
		r.down("A", 1000); r.down("LShift", 1010)
		helpers.assert_eq({ r.left(), r.machine:state().waiting }, { "", 2 })
	end)

	helpers.it("types a key at once when the keys are not modifiers while held", function()
		local r = rig({ tap_hold = false })
		r.down("A", 1000)
		helpers.assert_eq({ r.left(), r.machine:state().waiting }, { "A", 0 })
	end)

	helpers.it("lets either hand be a shortcut's when one hand holds nothing back", function()
		local r = rig({ opposite_hand = false })
		r.down("A", 1000); r.machine:tick(1200)
		r.down("J", 2000)
		helpers.assert_eq(r.machine:state(), { waiting = 1, holding = 1, armed = {} })
	end)

	helpers.it("types the letter of a modifier let go unused up to the lone tap delay", function()
		for _, case in ipairs({ { 400, "+ctrl -ctrl? A -A" }, { 401, "+ctrl -ctrl?" } }) do
			local r = rig()
			r.down("A", 1000); r.machine:tick(1200); r.up("A", 1000 + case[1])
			helpers.assert_eq(r.left(), case[2], "released at " .. case[1])
		end
	end)
end

local function hold_cases(helpers)
	helpers.it("keeps a modifier down until the last key holding it lets go", function()
		local r = rig({ opposite_hand = false, lone_tap_ms = 0 })
		r.down("A", 1000); r.machine:tick(1200); r.down("J", 2000); r.machine:tick(2200)
		helpers.assert_eq(r.left(), "+ctrl")
		r.up("A", 3000)
		helpers.assert_eq(r.left(), "")
		r.up("J", 3100)
		helpers.assert_eq(r.left(), "-ctrl?")
		r.modifier = true
		r.down("A", 4000)
		helpers.assert_eq(r.decisions():match("A letter modifier_held"), "A letter modifier_held",
			"nothing of this machine's is down any more")
	end)

	helpers.it("swallows the release of a key taken back as a letter", function()
		local r = rig()
		r.down("A", 1000); r.machine:tick(1200)
		r.down("Q", 1300)
		helpers.assert_eq(r.left(), "+ctrl -ctrl? A -A Q")
		r.up("Q", 1310); r.down("S", 1320)
		helpers.assert_eq(r.left(), "-Q S", "the letter taken back counts as typing")
		r.up("A", 1330)
		helpers.assert_eq(r.left(), "")
	end)

	helpers.it("counts the letter of a slow lone press as typing", function()
		for _, over in ipairs({ {}, { opposite_hand = false } }) do
			local r = rig(over)
			r.down("A", 1000); r.machine:tick(1200); r.up("A", 1300)
			helpers.assert_eq(r.left(), "+ctrl -ctrl? A -A")
			r.down("S", 1310)
			helpers.assert_eq(r.left(), "S")
		end
	end)

	helpers.it("passes a real modifier key through while a home row key holds", function()
		local r = rig()
		r.down("A", 1000); r.machine:tick(1200); r.down("LShift", 1300); r.up("LShift", 1310)
		helpers.assert_eq(r.left(), "+ctrl LShift -LShift")
		helpers.assert_eq(r.machine:close(1400), { "A" }, "a key let go of while down is swallowed")
	end)
end

local function one_shot_cases(helpers)
	helpers.it("passes Escape on when nothing is armed", function()
		local r = rig()
		r.down("A", 1000); r.machine:tick(1200); r.down("Esc", 1300)
		helpers.assert_eq(r.left(), "+ctrl Esc")
		r.up("Esc", 1310)
		helpers.assert_eq(r.left(), "-Esc")
	end)

	helpers.it("wraps nothing around a key when nothing is armed", function()
		local r = rig()
		r.down("A", 1000); r.machine:tick(1200); r.down("U", 1300); r.up("A", 1500)
		helpers.assert_eq(r.left(), "+ctrl U -ctrl")
		helpers.assert_true(r.machine:is_untouched("Q"), "the key still down changes nothing for others")
	end)

	helpers.it("keeps an armed modifier around its key until that key is up", function()
		local r = rig()
		r.down("U", 900)
		r.layer = true; r.down("S", 1000); r.up("S", 1010); r.layer = false
		r.left()
		r.down("Q", 1100); r.up("U", 1110)
		helpers.assert_eq(r.left(), "+shift Q -U")
		r.up("Q", 1120)
		helpers.assert_eq(r.left(), "-Q -shift")
		-- The wrap is over: a later hold of the same modifier is its own.
		r.down("S", 2000); r.machine:tick(2200); r.down("U", 2300); r.up("U", 2310)
		helpers.assert_eq(r.left(), "+shift U -U")
		r.machine:release_all(2400)
		helpers.assert_eq(r.left(), "-shift")
	end)

	helpers.it("leaves a release it never saw go down to the host", function()
		local r = rig()
		r.down("A", 1000); r.machine:tick(1200); r.left()
		r.up("U", 1300)
		helpers.assert_eq({ r.taken, r.left() }, { false, "-U" })
		local waiting = rig()
		waiting.down("A", 1000); waiting.up("U", 1010)
		helpers.assert_eq({ waiting.taken, waiting.left(), waiting.machine:state().waiting }, { true, "", 2 },
			"behind a waiting key it keeps its place")
	end)

	helpers.it("answers which keys the hand holds", function()
		local r = rig()
		helpers.assert_eq(r.machine:is_down("A"), false)
		r.down("A", 1000)
		helpers.assert_eq(r.machine:is_down("A"), true)
		r.up("A", 1010)
		helpers.assert_eq(r.machine:is_down("A"), false)
	end)
end

local function stop_cases(helpers)
	helpers.it("types what waits when a key goes past it, then waits again", function()
		local r = rig()
		r.down("A", 1000); r.machine:type_waiting(1010)
		helpers.assert_eq(r.left(), "A")
		r.up("A", 1020); r.down("S", 2000)
		helpers.assert_eq(r.machine:state().waiting, 1)
	end)

	helpers.it("lets go of every modifier and wrap at a stop, and swallows their releases", function()
		local r = rig({ keys = { A = "ctrl", S = "shift", L = "alt" }, one_shot = { L = true },
			hands = { A = "left", S = "left", L = "right", U = "right" } })
		r.down("A", 1000); r.machine:tick(1200); r.down("S", 2000); r.machine:tick(2200)
		r.layer = true; r.down("L", 2300); r.up("L", 2310); r.layer = false
		r.down("U", 2400); r.left()
		r.machine:release_all(2500)
		helpers.assert_eq(r.left(), "-alt -shift -ctrl", "the wrap first, then the holds, newest first")
		helpers.assert_eq(r.machine:state(), { waiting = 0, holding = 0, armed = {} })
		r.up("A", 2600); r.up("S", 2610)
		helpers.assert_eq(r.left(), "")
	end)

	helpers.it("closes for good: nothing waits again, and it names the keys to swallow", function()
		local r = rig()
		r.down("A", 1000); r.machine:tick(1200); r.down("S", 2000)
		local swallowed = r.machine:close(2050)
		table.sort(swallowed)
		helpers.assert_eq(swallowed, { "A" })
		r.down("J", 5000)
		helpers.assert_eq(r.machine:state().waiting, 0)
	end)

	helpers.it("ends only the keys the hand no longer holds", function()
		local r = rig()
		r.down("Q", 1000); r.down("U", 1001); r.down("A", 2000)
		r.machine:tick(2200); r.left()
		r.machine:reconcile(function(key) return key == "U" end, 5000)
		local ended = {}
		for text in r.left():gmatch("%S+") do ended[#ended + 1] = text end
		table.sort(ended)
		helpers.assert_eq(ended, { "-Q", "-ctrl?" })
		helpers.assert_eq({ r.machine:is_down("Q"), r.machine:is_down("U"), r.machine:is_down("A") }, { false, true, false })
	end)
end

local M = {}

--- @param helpers table The driver's test helpers.
--- @param driver string "linux" or "macos".
function M.register(helpers, driver)
	local Json = require("core.text.engine.json")
	local handle = assert(io.open(helpers.driver_root() .. "/../_shared/tests/corpus/home_row/vectors.json", "r"))
	local corpus = assert(Json.decode(handle:read("*a")))
	handle:close()
	Corpus.run(helpers, driver, corpus, HomeRow)
	helpers.describe("home row machine (" .. driver .. ") (home-row-machine)", function()
		construction_cases(helpers)
		decision_cases(helpers)
		routing_cases(helpers)
		hold_cases(helpers)
		one_shot_cases(helpers)
		stop_cases(helpers)
	end)
end

return M
