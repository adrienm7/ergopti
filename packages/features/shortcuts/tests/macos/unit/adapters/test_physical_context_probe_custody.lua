--- tests/unit/shortcuts/adapters/test_physical_context_probe_custody.lua

--- ==============================================================================
--- MODULE: Physical context probe custody (macOS)
--- DESCRIPTION:
--- A probe is taken only from a complete native API, and it stops answering as
--- soon as any part of that API, or the global holding it, is replaced.
--- ==============================================================================

local helpers = require("tests.helpers")
local Probe = require("shortcuts.adapters.physical_context_probe")

local function native()
	return { application = { frontmostApplication = function() return "app" end },
		window = { focusedWindow = function() return "window" end },
		axuielement = { applicationElementForPID = function(pid) return pid end } }
end

local function with_hs(value, body)
	local previous = rawget(_G, "hs")
	rawset(_G, "hs", value)
	local ok, reason = pcall(body)
	rawset(_G, "hs", previous)
	if not ok then error(reason, 0) end
end

helpers.describe("physical context probe", function()
	helpers.it("(probe-custody) refuses an incomplete native API", function()
		local partial = native()
		partial.window = nil
		local wrong = native()
		wrong.axuielement.applicationElementForPID = "not a function"
		for _, value in ipairs({ false, {}, partial, wrong }) do
			with_hs(value or nil, function()
				local ok, reason = pcall(Probe.snapshot)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(reason):find("Physical native context API unavailable", 1, true) ~= nil,
					tostring(reason))
			end)
		end
	end)

	helpers.it("(probe-custody) refuses the result of a read during which its API changed", function()
		local value = native()
		value.window.focusedWindow = function()
			value.window.focusedWindow = function() return "other" end
			return "stale"
		end
		with_hs(value, function()
			local ok, reason = pcall(Probe.snapshot().focused_window)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(reason):find("Physical native context API changed", 1, true) ~= nil,
				tostring(reason))
		end)
	end)

	helpers.it("(probe-custody) stops answering once the global hs is replaced", function()
		local first, reads = native(), 0
		first.application.frontmostApplication = function() reads = reads + 1 end
		with_hs(first, function()
			local probe = Probe.snapshot()
			helpers.assert_eq(probe.current(), true)
			helpers.assert_eq(probe.application_element(12), 12)
			rawset(_G, "hs", native())
			helpers.assert_eq(probe.current(), false)
			local ok, reason = pcall(probe.frontmost_application)
			helpers.assert_eq(ok, false)
			helpers.assert_eq(reads, 0, "the retained native reader is not called for a changed API")
			helpers.assert_true(tostring(reason):find("Physical native context API changed", 1, true) ~= nil,
				tostring(reason))
		end)
	end)
end)
