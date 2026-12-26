--- tests/unit/layouts/engine/test_probe_leftovers_outcome.lua

--- ==============================================================================
--- MODULE: Outcome of the Probe Leftovers Cleanup
--- DESCRIPTION:
--- The cleanup of the probe layouts hands a reason to its caller only when the
--- input-source list could not be edited.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Removes one leftover over an edit of the input-source list with a fixed answer.
--- @param edited boolean
--- @param reason string|nil
--- @return table answer { ok, removed, err }
local function cleanup(edited, reason)
	local name = "layouts.engine.probe_leftovers"
	local saved, answers = package.loaded[name], {}
	package.loaded[name] = nil
	local ran, failure = pcall(function()
		local Leftovers = require(name)
		Leftovers.init({
			layouts_dir = "/layouts", marker_path = "/marker",
			list_dir = function() return { "EPProbeKeep.keylayout" }, true, nil end,
			kind = function(path) return path ~= "/marker" and "file" or nil end,
			remove = function() return true end,
			disable_prefix = function(_, _, on_done) on_done(edited, "", reason); return true end,
		})
		Leftovers.run(function(...)
			answers[#answers + 1] = { ok = (...), removed = select(2, ...), err = select(3, ...) }
		end)
	end)
	package.loaded[name] = saved
	if not ran then error(failure, 0) end
	helpers.assert_eq(#answers, 1)
	return answers[1]
end

helpers.describe("probe leftovers cleanup: what its caller is told", function()
	helpers.it("gives no reason once everything is removed (lua-success-errors)", function()
		helpers.assert_eq(cleanup(true, "retried"), { ok = true, removed = { "EPProbeKeep.keylayout" } })
	end)

	helpers.it("gives the reason of a refused edit (lua-success-errors)", function()
		helpers.assert_eq(cleanup(false, "process_failed"),
			{ ok = false, removed = { "EPProbeKeep.keylayout" }, err = "process_failed" })
	end)
end)
