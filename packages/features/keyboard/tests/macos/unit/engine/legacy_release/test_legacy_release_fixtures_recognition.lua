--- tests/unit/keyboard/engine/legacy_release/test_legacy_release_fixtures_recognition.lua

--- ==============================================================================
--- MODULE: Telling the Older Releases Apart
--- DESCRIPTION:
--- The same settings replayed in every release: a deployed graph is recognized
--- as its own release's, with the letters where the layout puts them, and as no
--- other release's unless both deployed exactly the same.
--- ==============================================================================

local helpers  = require("tests.helpers")
local Releases = require("keyboard.engine.runtime.legacy_release_fixtures")
local Replay   = require("tests.unit.keyboard.engine.legacy_release.release_world")

-- What each release deployed while not paused: two in a row share a graph when
-- the newer one changed only its paused rules, or only how it compared outputs.
local GRAPH = {
	["v0.0.0-dev.1-v0.0.0-dev.44"] = 1, ["v0.0.0-dev.45-v0.0.0-dev.64"] = 1,
	["v0.0.0-dev.65"] = 2, ["v0.0.0-dev.66-v0.0.0-dev.68"] = 2,
	["v0.0.0-dev.69-v0.0.0-dev.70"] = 3, ["v0.0.0-dev.71"] = 3,
	["v0.0.0-dev.72-v0.0.0-dev.74"] = 4, ["v0.0.0-dev.75-v0.0.0-dev.107"] = 5,
}

--- Puts the one letter of the replayed settings on a key, as a layout did.
--- @param rules table Rules of one release.
--- @param key any Physical key.
--- @return table rules The same ones.
local function typed_on(rules, key)
	local tab = rules[#rules - 1].manipulators[1]
	helpers.assert_eq(tab.to_if_alone[1].modifiers, { "left_shift" })
	tab.to_if_alone[1].key_code = key
	return rules
end

helpers.describe("the same settings in every older release", function()
	for _, symmetric in ipairs({ false, true }) do
		helpers.it("are told apart, halves " .. (symmetric and "alike" or "apart"), function()
			local releases = Replay.every_release(Replay.state(), symmetric)
			for _, deployed in ipairs(Replay.every_release(Replay.state(), symmetric)) do
				typed_on(deployed.rules, "slash")
				for _, release in ipairs(releases) do
					helpers.assert_eq(Releases.graph_equal(deployed.rules, release.rules),
						GRAPH[deployed.id] == GRAPH[release.id], deployed.id .. " against " .. release.id)
				end
			end
		end)
	end

	helpers.it("are nobody's with a letter on a key that types none", function()
		local releases = Replay.every_release(Replay.state(), false)
		for index, deployed in ipairs(Replay.every_release(Replay.state(), false)) do
			helpers.assert_eq(Releases.graph_equal(typed_on(deployed.rules, "f1"), releases[index].rules), false, deployed.id)
		end
	end)

	helpers.it("held Shift for a one-shot under every other modifier", function()
		for _, built in ipairs(Replay.every_release(Replay.state(), false)) do
			local command = built.rules[#built.rules - 2].manipulators
			local held = {}
			for index = 1, #command - 1 do
				held[index] = command[index].conditions[1].name
				helpers.assert_eq(command[index].to[2].key_code, "left_shift", built.id)
			end
			helpers.assert_eq(held, { "ke_held_right_command", "ke_held_left_control", "ke_held_left_option",
				"ke_held_left_shift", "ke_held_right_shift", "ke_held_fn", "ke_held_caps_lock" }, built.id)
			helpers.assert_eq(command[#command].to_if_alone, { { key_code = "f1" } }, built.id)
		end
	end)

	helpers.it("has its script-control rules recognized, and none of its other ones", function()
		local context, recognized = Replay.context(), 0
		for _, built in ipairs(Replay.every_release(Replay.state(), false)) do
			for _, rule in ipairs(built.rules) do
				local control = rule.description:sub(1, 14) == "Script control"
				helpers.assert_eq(Releases.is_exact_release_control_rule(rule, context), control, rule.description)
				if control then recognized = recognized + 1 end
			end
		end
		helpers.assert_eq(recognized, 2 * #Releases.release_metadata())
		helpers.assert_eq(Releases.selects_sticky_companions("sticky_shift"), true)
		helpers.assert_eq(Releases.selects_sticky_companions("escape"), false)
	end)
end)
