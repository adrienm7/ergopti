--- tests/unit/keyboard/engine/rule_modules/test_recommended_keys_import.lua

--- ==============================================================================
--- MODULE: Bindings And Their Shipped Recommendation
--- DESCRIPTION:
--- What a key's binding holds, how one field changes it, and what the first-run
--- wizard may import over it: never over the user's own setting, and each
--- refusal says why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Binding = require("keyboard.engine.runtime.key_binding")
local Defaults = require("keyboard.engine.runtime.defaults")
local Recommended = require("keyboard.engine.runtime.recommended_keys")

local DANCE = { "tap_action_2", "tap_action_3", "tap_action_4", "tap_action_5", "hold_after_taps_1", "hold_after_taps_2",
	"hold_after_taps_3", "hold_after_taps_4" }

--- Runs a body with these shipped keys: a dance, a pair and one with nothing.
local function with_shipped(body)
	local kept = Defaults.tap_hold
	Defaults.tap_hold = { danced = { "copy", "shift", tap_action_2 = "cut" }, plain = { "tab", "ctrl" }, empty = { "none", "none" } }
	local ok, err = pcall(body)
	Defaults.tap_hold = kept
	if not ok then error(err, 0) end
end

local function binding_cases()
	helpers.it("has a tap, a hold, the dance slots, then its delay", function()
		local actions = { "tap", "hold", table.unpack(DANCE) }
		helpers.assert_eq(Binding.action_fields(), actions)
		actions[#actions + 1] = "timeout_ms"
		helpers.assert_eq(Binding.fields(), actions)
		for _, field in ipairs(actions) do
			helpers.assert_eq(Binding.is_dance_field(field), field:find("%d$") ~= nil, field)
		end
	end)

	helpers.it("copies its own fields only, a missing tap or hold as none", function()
		local source = { tap = "copy", tap_action_3 = "cut", timeout_ms = 250, other = 1 }
		local copy = Binding.copy(source)
		helpers.assert_eq(copy, { tap = "copy", hold = "none", tap_action_3 = "cut", timeout_ms = 250 })
		helpers.assert_true(copy ~= source and source.hold == nil)
		helpers.assert_eq({ Binding.copy(nil), Binding.copy({ hold = "alt" }) }, { { tap = "none", hold = "none" }, { tap = "none", hold = "alt" } })
		helpers.assert_eq(Binding.cleared(source), { tap = "none", hold = "none", timeout_ms = 250 })
		helpers.assert_eq(Binding.cleared(nil), { tap = "none", hold = "none" })
	end)

	helpers.it("tells what it runs", function()
		for _, case in ipairs({
			{ nil, false, false, false }, { "text", false, false, false }, { { tap = "none", hold = "none", timeout_ms = 3 }, false, false, false },
			{ { tap = "copy" }, true, true, false }, { { hold = "alt" }, true, false, false },
			{ { hold_after_taps_4 = "alt" }, true, true, true }, { { tap_action_2 = "none" }, false, false, false },
		}) do
			helpers.assert_eq({ Binding.is_bound(case[1]), Binding.claims_tap(case[1]), Binding.has_dance(case[1]) },
				{ case[2], case[3], case[4] }, helpers.inspect(case[1]))
		end
		helpers.assert_eq({ Binding.action({ tap = "copy" }, "tap"), Binding.action({}, "tap"), Binding.action(nil, "tap") }, { "copy", "none", "none" })
		helpers.assert_eq({ Binding.same_actions({ tap = "copy", timeout_ms = 1 }, { tap = "copy", hold = "none" }),
			Binding.same_actions({ tap = "copy" }, { tap = "copy", tap_action_5 = "cut" }) }, { true, false })
	end)

	helpers.it("rounds a delay to the nearest millisecond, halves up, never to none (global-delay-fraction)", function()
		for _, case in ipairs({ { 300.5, 301 }, { 300.4, 300 }, { 0.2, 1 }, { 1.4, 1 }, { 300, 300 }, { 0, 0 }, { -1.5, -1.5 },
			{ "300.5", "300.5" }, { math.huge, math.huge } }) do
			helpers.assert_eq(Binding.whole_ms(case[1]), case[2])
		end
		helpers.assert_eq({ math.type(Binding.whole_ms(300.5)), Binding.whole_ms(nil) }, { "integer" })
		local nan = Binding.whole_ms(0 / 0)
		helpers.assert_true(nan ~= nan)
	end)

	helpers.it("recommends what is shipped, nothing for a key without a preset", function()
		with_shipped(function()
			helpers.assert_eq({ Binding.recommended("danced"), Binding.recommended("plain"), Binding.recommended("nose") },
				{ { tap = "copy", hold = "shift", tap_action_2 = "cut" }, { tap = "tab", hold = "ctrl" }, { tap = "none", hold = "none" } })
		end)
	end)

	helpers.it("drops a shipped dance with the tap or hold it goes with, never the user's", function()
		with_shipped(function()
			local shipped = Binding.recommended("danced")
			helpers.assert_eq(Binding.with("danced", shipped, "tap", "paste"), { tap = "paste", hold = "shift" })
			helpers.assert_eq(Binding.with("danced", shipped, "hold", "alt"), { tap = "copy", hold = "alt" })
			helpers.assert_eq(Binding.with("danced", shipped, "tap", "copy"), shipped)
			helpers.assert_eq(Binding.with("danced", shipped, "timeout_ms", 300),
				{ tap = "copy", hold = "shift", tap_action_2 = "cut", timeout_ms = 300 })
			local own = { tap = "copy", hold = "shift", tap_action_2 = "cut", tap_action_3 = "paste" }
			helpers.assert_eq(Binding.with("danced", own, "tap", "tab"), { tap = "tab", hold = "shift", tap_action_2 = "cut", tap_action_3 = "paste" })
			helpers.assert_eq(own.tap, "copy", "the binding in force is not edited")
			helpers.assert_eq(Binding.with("plain", nil, "hold_after_taps_1", "alt"), { tap = "none", hold = "none", hold_after_taps_1 = "alt" })
			helpers.assert_eq(Binding.with("danced", shipped, "tap_action_2", "none"), { tap = "copy", hold = "shift" })
			helpers.assert_eq(Binding.with("danced", shipped, "tap", "none"), { tap = "none", hold = "shift" })
		end)
	end)
end

local function import_cases()
	helpers.it("tells the shipped preset from the user's own setting", function()
		with_shipped(function()
			for _, case in ipairs({ { "plain", nil, nil }, { "plain", {}, nil }, { "plain", { tap = "tab", hold = "ctrl" }, "recommended" },
				{ "plain", { tap = "tab", hold = "ctrl", timeout_ms = 200 }, "customised" }, { "plain", { timeout_ms = 200 }, "customised" },
				{ "plain", { tap = "tab" }, "customised" }, { "nose", { tap = "tab" }, "customised" } }) do
				helpers.assert_eq({ Recommended.state(case[1], case[2]) }, { case[3] }, helpers.inspect(case))
			end
		end)
	end)

	local KEYS = { { id = "danced" }, { id = "plain" }, { id = "empty" } }
	helpers.it("answers the recommendation of each key it may import", function()
		with_shipped(function()
			helpers.assert_eq({ Recommended.bindings({ "danced", "plain" }, KEYS, { plain = { tap = "tab", hold = "ctrl" }, empty = { tap = "a" } }) },
				{ { danced = { tap = "copy", hold = "shift", tap_action_2 = "cut" }, plain = { tap = "tab", hold = "ctrl" } } })
		end)
	end)

	for name, case in pairs({
		["no list"] = { "plain", "no key to import" }, ["an empty list"] = { {}, "no key to import" },
		["an unknown key"] = { { "plain", "nose" }, "unknown tap-hold key 'nose'" },
		["a key that is no text"] = { { 3 }, "unknown tap-hold key '3'" },
		["a key named twice"] = { { "plain", "plain" }, "'plain' is imported twice" },
		["a key without a recommendation"] = { { "empty" }, "the shipped defaults recommend nothing for 'empty'" },
		["a key the user set"] = { { "danced", "plain" }, "'plain' holds the user's own setting", { plain = { tap = "copy" } } },
	}) do
		helpers.it("refuses the whole import for " .. name, function()
			with_shipped(function()
				helpers.assert_eq(table.pack(Recommended.bindings(case[1], KEYS, case[3] or {})), { nil, case[2], n = 2 })
			end)
		end)
	end

	helpers.it("knows no key without a catalogue", function()
		helpers.assert_eq({ Recommended.bindings({ "plain" }, nil, {}) }, { nil, "unknown tap-hold key 'plain'" })
	end)

	helpers.it("writes copies of the imported keys and turns Tap-Holds on", function()
		local bindings = { plain = { tap = "tab", hold = "ctrl" } }
		local other = { tap = "a", hold = "none" }
		local candidate = { tap_holds_enabled = false, tap_hold_config = { plain = { tap = "x" }, other = other } }
		Recommended.apply(candidate, bindings)
		helpers.assert_eq(candidate, { tap_holds_enabled = true, tap_hold_config = { plain = { tap = "tab", hold = "ctrl" }, other = other } })
		helpers.assert_true(candidate.tap_hold_config.plain ~= bindings.plain)
	end)
end

helpers.describe("Key binding (recommended-keys-import)", binding_cases)
helpers.describe("Recommended keys (recommended-keys-import)", import_cases)
