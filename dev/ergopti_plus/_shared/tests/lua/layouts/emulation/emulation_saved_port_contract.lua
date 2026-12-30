--- _shared/tests/lua/layouts/emulation/emulation_saved_port_contract.lua

--- ==============================================================================
--- MODULE: Saved Layout Sources Port Contract
--- DESCRIPTION:
--- Pins layouts/engine/emulation/saved_port.lua: the registry operations it
--- demands, and that a saved source becomes the emulated layout only once the
--- composer's store has answered that it holds it.
--- ==============================================================================

local SavedPort = require("layouts.engine.emulation.saved_port")

local M = {}

--- A registry whose store answers with `answer` (nil: never answers).
local function registry_with(answer, seen)
	return {
		saved_sources = function() return { "listed" } end,
		composer_settings = function() return { id = "composed" } end,
		emulate_saved_source = function(file, on_done)
			seen.files[#seen.files + 1] = file
			if answer then on_done(answer[1], answer[2], answer[3], answer[4]) end
			return true
		end,
	}
end

local function build(answer, committed)
	local seen = { files = {}, chosen = {} }
	local port = SavedPort.new(registry_with(answer, seen), function(id)
		seen.chosen[#seen.chosen + 1] = id
		return committed
	end)
	return port, seen
end

--- Builds a port from here, so a refusal that blames its caller names this file.
local function new_port(registry, choose)
	local port = SavedPort.new(registry, choose)
	return port
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("saved layout sources port (shared contract)", function()
		helpers.it("refuses a registry without the operations, or no choose", function()
			local function choose() return true end
			local seen = { files = {} }
			for _, missing in ipairs({ "saved_sources", "emulate_saved_source", "composer_settings" }) do
				local registry = registry_with(nil, seen)
				registry[missing] = nil
				local ok, failure = pcall(new_port, registry, choose)
				helpers.assert_eq(ok, false, missing)
				helpers.assert_true(tostring(failure):find("no saved layout source operations", 1, true) ~= nil, missing)
				helpers.assert_contains(tostring(failure), "emulation_saved_port_contract", "the caller is blamed")
			end
			helpers.assert_eq(pcall(SavedPort.new, "registry", choose), false)
			local ok, failure = pcall(new_port, registry_with(nil, seen), nil)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "choose is required")
			helpers.assert_contains(tostring(failure), "emulation_saved_port_contract")
			local broken = registry_with(nil, seen)
			broken.composer_settings = function() return nil, "torn defaults" end
			ok, failure = pcall(new_port, broken, choose)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(failure), "the composer settings are unreadable: torn defaults")
			helpers.assert_contains(tostring(failure), "emulation_saved_port_contract")
		end)

		helpers.it("lists the registry's saved sources under the composer's id", function()
			local port = build({ true }, true)
			helpers.assert_eq(port.composer_id, "composed")
			helpers.assert_eq(port.list()[1], "listed")
		end)

		helpers.it("chooses the stored layout only when the store and the menu commit", function()
			for _, case in ipairs({
				{ answer = { true, nil, nil, "composed" }, committed = true, result = true, chosen = 1 },
				{ answer = { true, nil, nil, "composed" }, committed = false, result = false, chosen = 1 },
				{ answer = { true, nil, nil, "composed" }, committed = "yes", result = false, chosen = 1 },
				{ answer = { false, "write", "why", "composed" }, committed = true, result = false, chosen = 0 },
				{ answer = { "yes", nil, nil, "composed" }, committed = true, result = false, chosen = 0 },
			}) do
				local port, seen = build(case.answer, case.committed)
				helpers.assert_eq(port.choose("a.toml"), case.result)
				helpers.assert_eq(seen.files[1], "a.toml")
				helpers.assert_eq(#seen.chosen, case.chosen)
				helpers.assert_eq(seen.chosen[1], case.chosen == 1 and "composed" or nil)
			end
		end)

		helpers.it("raises when the store does not answer at once", function()
			local port, seen = build(nil, true)
			local ok, failure = pcall(port.choose, "a.toml")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(failure, "saved_port: the composer's store did not answer at once")
			helpers.assert_eq(#seen.chosen, 0)
		end)
	end)
end

return M
