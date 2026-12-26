--- tests/unit/keyboard/tap_hold/test_engine_roll_origins.lua

--- ==============================================================================
--- MODULE: Undecided Keys And Their Origins (Linux)
--- DESCRIPTION:
--- A key still undecided holds back what is typed over it. With the hook's
--- capture installed, each held-back press keeps the window it was struck in,
--- leaves in its own acknowledged step, and nothing leaves once that window is
--- no longer the current one.
--- ==============================================================================

local helpers = require("tests.helpers")

local Engine = require("tap_hold.engine.engine")

local UP, DOWN, REPEAT = 0, 1, 2
local CAPS, A, B = 58, 30, 48

local function engine(over)
	local options = { keys = { caps_lock = { tap_action = "caps_lock", hold_modifier = "ctrl", time_activation_seconds = 0.2 } },
		roll_keys = { "caps_lock" }, tap_min_ms = 50, lone_tap_max_ms = 0, one_shot_timeout_ms = 2000,
		key_text = function() end, plan_text = function() end, one_shot_result = function() end }
	for name, value in pairs(over or {}) do options[name] = value end
	return Engine.new(options)
end

local function spell(rows)
	if rows == nil then return "pass" end
	local out = {}
	for _, row in ipairs(rows) do out[#out + 1] = row.code .. ({ [UP] = "^", [DOWN] = "v", [REPEAT] = "r" })[row.value] end
	return table.concat(out, " ")
end

--- A capture port: one token per struck key; `lost[code]` marks its window gone.
local function ports()
	local port = { tokens = {}, lost = {}, taken = 0 }
	port.capture = function(code, at_ms)
		local token = { code = code, at_ms = at_ms }
		port.tokens[#port.tokens + 1] = token
		return token
	end
	port.current = function(token) return not port.lost[token.code] end
	return port
end

local function installed()
	local e, port = engine(), ports()
	helpers.assert_eq(e:set_roll_origin_capture(port.capture, port.current), true)
	return e, port
end

--- "rows | origin code" per journal step.
local function steps(journal)
	local out = {}
	for _, step in ipairs(journal or {}) do out[#out + 1] = spell(step.rows) .. " of " .. tostring(step.origin and step.origin.code) end
	return out
end

local function install_cases()
	helpers.it("takes both ports, and only while the engine holds nothing", function()
		local port = ports()
		for _, pair in ipairs({ { nil, port.current }, { port.capture, nil }, { "c", port.current }, { port.capture, 3 } }) do
			helpers.assert_eq(engine():set_roll_origin_capture(pair[1], pair[2]), false)
		end
		for _, field in ipairs({ "held", "key_refs", "layer_keys", "instant_down", "native_keys", "passed_down",
			"physical_down", "one_shot_keys", "one_shot_swallowed", "sticky_keys" }) do
			local e = engine()
			e[field][A] = 1
			helpers.assert_eq(e:set_roll_origin_capture(port.capture, port.current), false, field)
		end
		for _, field in ipairs({ "undecided", "one_shot_until", "sticky" }) do
			local e = engine()
			e[field] = 1
			helpers.assert_eq(e:set_roll_origin_capture(port.capture, port.current), false, field)
		end
	end)

	helpers.it("retires each origin once, by its own token", function()
		local e, port = installed()
		helpers.assert_eq({ e:commit_roll_origin({}), e:take_roll_origins() }, { false, {} })
		e:process(CAPS, DOWN, 1000)
		e:process(A, DOWN, 1010)
		local first, second = port.tokens[1], port.tokens[2]
		helpers.assert_eq(e:set_roll_origin_capture(port.capture, port.current), false, "busy")
		helpers.assert_eq({ e:commit_roll_origin({}) }, { false })
		helpers.assert_eq({ e:commit_roll_origin(first) }, { true, false })
		helpers.assert_eq({ e:commit_roll_origin(first) }, { false })
		helpers.assert_eq({ e:commit_roll_origin(second) }, { true, true })
		e:process(A, UP, 1020)
		local left = e:take_roll_origins()
		helpers.assert_eq(e:take_roll_origins(), {})
		helpers.assert_true(#left == 0 or left[1].code ~= nil)
	end)

	helpers.it("types the key itself when its window cannot be captured", function()
		for _, capture in ipairs({ function() return nil end, function() return "token" end, function() error("gone") end }) do
			local e = engine()
			e:set_roll_origin_capture(capture, function() return true end)
			helpers.assert_eq({ spell((e:process(CAPS, DOWN, 1000))), e.undecided, spell((e:process(CAPS, UP, 1100))) },
				{ "pass", nil, "pass" })
		end
	end)
end

local function decision_cases()
	helpers.it("sends its own tap and each held-back key as separate steps", function()
		local e, port = installed()
		e:process(CAPS, DOWN, 1000)
		e:process(A, DOWN, 1010)
		local rows, tap, binding, journal = e:process(CAPS, UP, 1100)
		helpers.assert_eq({ spell(rows), tap, binding }, { "58v 58^ 30v", nil, nil })
		helpers.assert_eq(steps(journal), { "58v 58^ of 58", "30v of 30" })
		helpers.assert_eq(#port.tokens, 2)
	end)

	helpers.it("sends the hold, the key struck and let go, and its release, in that order", function()
		local e = installed()
		e:process(CAPS, DOWN, 1000)
		e:process(A, DOWN, 1010)
		helpers.assert_eq(spell((e:process(A, REPEAT, 1020))), "")
		local rows, _, _, journal = e:process(A, UP, 1030)
		helpers.assert_eq(spell(rows), "29v 30v 30^")
		helpers.assert_eq(steps(journal), { "29v of 58", "30v of 30", "30^ of 30" })
		helpers.assert_eq(spell((e:process(CAPS, UP, 1100))), "29^")
	end)

	helpers.it("takes a second struck key as typing rolling on: the tap, then both", function()
		local e = installed()
		e:process(CAPS, DOWN, 1000)
		e:process(A, DOWN, 1010)
		local rows, _, _, journal = e:process(B, DOWN, 1020)
		helpers.assert_eq(spell(rows), "58v 58^ 30v 48v")
		helpers.assert_eq(#journal, 3)
		helpers.assert_eq(spell((e:process(CAPS, UP, 1100))), "")
	end)

	helpers.it("sends nothing once the window of the roll key or of a held-back key is gone", function()
		for _, gone in ipairs({ CAPS, A }) do
			local e, port = installed()
			e:process(CAPS, DOWN, 1000)
			e:process(A, DOWN, 1010)
			port.lost[gone] = true
			local rows, tap, binding, journal = e:process(CAPS, UP, 1100)
			helpers.assert_eq({ spell(rows), tap, binding, journal }, { "", nil, nil, { refused = true } }, tostring(gone))
			helpers.assert_eq(next(e.key_refs), nil)
		end
		local e, port = installed()
		e:process(CAPS, DOWN, 1000)
		e:process(A, DOWN, 1010)
		port.lost[CAPS] = true
		local rows, _, _, journal = e:process(A, UP, 1030)
		helpers.assert_eq({ spell(rows), journal }, { "", { refused = true } })
		helpers.assert_eq(e:tick(2000), { { roll_journal = { refused = true } } })
	end)

end

local function late_cases()
	helpers.it("refuses a struck key whose window cannot be captured", function()
		local e = engine()
		local fail = false
		e:set_roll_origin_capture(function(code) if not fail then return { code = code } end end, function() return true end)
		e:process(CAPS, DOWN, 1000)
		fail = true
		local rows, tap, binding, journal = e:process(A, DOWN, 1010)
		helpers.assert_eq({ spell(rows), tap, binding, journal }, { "", nil, nil, { refused = true } })
	end)

	helpers.it("becomes its hold past the threshold, as one journal the hook replays", function()
		local e = installed()
		e:process(CAPS, DOWN, 1000)
		e:process(A, DOWN, 1010)
		helpers.assert_eq(e:tick(1200), {})
		local rows = e:tick(1201)
		helpers.assert_eq(#rows, 1)
		helpers.assert_eq(steps(rows[1].roll_journal), { "29v of 58", "30v of 30" })
		local pure = engine()
		pure:process(CAPS, DOWN, 1000)
		pure:process(A, DOWN, 1010)
		local out = pure:tick(1201)
		helpers.assert_eq({ spell(out), out[1].owner, out[2].owner }, { "29v 30v", CAPS, CAPS })
	end)

	helpers.it("types no tap for a key clicked over while undecided, only what was held back", function()
		local e = engine()
		e:process(CAPS, DOWN, 1000)
		e:activity()
		helpers.assert_eq(spell((e:process(CAPS, UP, 1100))), "")
	end)

	helpers.it("leaves the keys held before it their own releases", function()
		local e = engine()
		helpers.assert_eq(spell((e:process(B, DOWN, 900))), "pass")
		e:process(CAPS, DOWN, 1000)
		helpers.assert_eq({ spell((e:process(B, REPEAT, 1010))), spell((e:process(B, UP, 1020))) }, { "pass", "pass" })
		helpers.assert_eq(e.undecided, CAPS)
		helpers.assert_eq(spell((e:process(CAPS, UP, 1100))), "58v 58^", "a key around it is typing: still a tap")
		helpers.assert_eq(next(e.key_refs), nil)
	end)
end

helpers.describe("undecided keys: capture (engine-roll-origins)", install_cases)
helpers.describe("undecided keys: decisions (engine-roll-origins)", decision_cases)
helpers.describe("undecided keys: late events (engine-roll-origins)", late_cases)
