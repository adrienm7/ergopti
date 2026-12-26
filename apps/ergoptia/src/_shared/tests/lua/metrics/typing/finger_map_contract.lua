--- _shared/tests/lua/metrics/typing/finger_map_contract.lua

--- ==============================================================================
--- MODULE: Finger Map Contract
--- DESCRIPTION:
--- The character-to-finger lookup over a small catalogue: both layouts, both
--- cases, and each way the catalogue can be missing, read once.
--- ==============================================================================

local M = {}

local CATALOGUE = { keys = {
	{ qwerty = "q", azerty = "a", finger = "pinky", hand = "left" },
	{ qwerty = "j", azerty = "j", finger = "index" },
	{ qwerty = "1", azerty = "&", finger = "ring", hand = "right" },
	{ qwerty = "", azerty = "", finger = "thumb", hand = "left" },
	{ qwerty = 5, azerty = 5, finger = "thumb", hand = "left" },
	{ qwerty = "x", azerty = "x", hand = "left" },
} }

--- Registers the contract with a driver's test helpers.
--- @param helpers table Test helpers of the driver suite.
function M.register(helpers)
	local FingerMap = require("metrics.engine.finger_map")

	--- A load over one file content, and what the ports were asked.
	local function load(layout, content, decoded)
		local seen = { reads = {}, texts = {} }
		local lookup = FingerMap.load(layout, function(path)
			seen.reads[#seen.reads + 1] = path
			return content
		end, function(text)
			seen.texts[#seen.texts + 1] = text
			if decoded == "raise" then error("bad json") end
			return decoded or CATALOGUE
		end, "catalogue.json")
		return lookup, seen
	end

	helpers.describe("finger map (metrics-fingers)", function()
		helpers.it("(metrics-fingers) maps each character of the asked layout, in both cases", function()
			FingerMap._reset()
			local azerty = load("azerty", "{}")
			helpers.assert_eq(azerty, {
				a = { finger = "pinky", hand = "left" }, A = { finger = "pinky", hand = "left" },
				j = { finger = "index", hand = "unknown" }, J = { finger = "index", hand = "unknown" },
				["&"] = { finger = "ring", hand = "right" },
			})
			local qwerty = load("dvorak", "{}")
			helpers.assert_eq(qwerty.q.finger, "pinky", "an unknown layout reads the qwerty column")
			helpers.assert_eq(qwerty.a, nil)
			helpers.assert_eq({ FingerMap.finger_of(azerty, "a"), FingerMap.hand_of(azerty, "&") }, { "pinky", "right" })
			FingerMap._reset()
		end)

		helpers.it("(metrics-fingers) answers unknown rather than nothing", function()
			helpers.assert_eq(FingerMap.UNKNOWN, "unknown")
			for _, call in ipairs({ FingerMap.finger_of, FingerMap.hand_of }) do
				helpers.assert_eq(call(nil, "a"), "unknown")
				helpers.assert_eq(call("text", "a"), "unknown")
				helpers.assert_eq(call({ a = { finger = "f", hand = "h" } }, nil), "unknown")
				helpers.assert_eq(call({ [5] = { finger = "f", hand = "h" } }, 5), "unknown")
				helpers.assert_eq(call({}, "a"), "unknown")
				helpers.assert_eq(call({ a = {} }, "a"), "unknown")
			end
		end)

		helpers.it("(metrics-fingers) reads the catalogue once and skips its byte order mark", function()
			FingerMap._reset()
			local lookup, seen = load("azerty", "\239\187\191{body}")
			helpers.assert_eq(seen.reads, { "catalogue.json" })
			helpers.assert_eq(seen.texts, { "{body}" })
			local again, second = load("azerty", "{}")
			helpers.assert_true(again == lookup)
			helpers.assert_eq(second.reads, {})
			FingerMap._reset()
			helpers.assert_eq(select(2, load("azerty", "{body}")).texts, { "{body}" })
			FingerMap._reset()
		end)

		helpers.it("(metrics-fingers) remembers a catalogue it could not use", function()
			for name, case in pairs({ absent = {}, empty = { "" }, number = { 5 }, raising = { "x", "raise" },
				text = { "x", "not a table" }, number_document = { "x", 5 }, keyless = { "x", {} } }) do
				FingerMap._reset()
				helpers.assert_nil((load("azerty", case[1], case[2])), name)
				local again, seen = load("azerty", "{}")
				helpers.assert_nil(again, name)
				helpers.assert_eq(seen.reads, {}, name .. " is not read again")
			end
			FingerMap._reset()
			helpers.assert_nil(FingerMap.load("azerty", nil, print, "p"))
			helpers.assert_nil(FingerMap.load("azerty", print, nil, "p"))
			helpers.assert_true(load("azerty", "{}") ~= nil, "a missing port is not remembered")
			FingerMap._reset()
		end)
	end)
end

return M
