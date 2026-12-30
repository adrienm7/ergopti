--- tests/unit/onboarding/permissions_flow/test_permissions_flow_guiding_mutation.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Flow, Guiding One Grant
--- DESCRIPTION:
--- Pins the request, its grace and the pane of one guided grant, and the answers
--- that arrive too late.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")
local Fixture = require("tests.support.onboarding.permissions_flow_fixture")
local with_flow = Fixture.with_flow
local line = Fixture.line
local row = Fixture.row





-- ====================================
-- ====================================
-- ======= 1/ Guiding one grant =======
-- ====================================
-- ====================================

--- The request, its grace and its refusals.
local function request_cases()
	helpers.it("waits for the request with a grace, then opens the pane once", function()
		with_flow(function(h)
			h.flow.open()
			h.clear()
			helpers.assert_eq(h.flow.grant("accessibility"), true)
			helpers.assert_eq(h.events, { "request:accessibility", "after:5", "update" })
			helpers.assert_eq(h.lines, { line("start", "Guiding the accessibility permission…"),
				line("success", "The accessibility permission is being guided.") })
			helpers.assert_eq(h.row("accessibility"), row("accessibility", "checking", true, true, false))
			h.clear()
			h.requests.accessibility(true)
			helpers.assert_eq(h.events, { "pane:accessibility", "update" })
			helpers.assert_eq(h.lines, { line("info", "macOS's accessibility request answered.") })
			helpers.assert_eq(h.row("accessibility").drag, true)
			h.clear()
			h.timer(5).fn()
			helpers.assert_eq(h.events, {})
		end)
	end)

	helpers.it("opens the pane at the end of the grace while the request is unanswered", function()
		with_flow(function(h)
			h.flow.open()
			h.flow.grant("accessibility")
			h.clear()
			h.timer(5).fn()
			helpers.assert_eq(h.events, { "pane:accessibility", "update" })
		end)
	end)

	helpers.it("warns when the request did not succeed and still opens the pane", function()
		with_flow(function(h)
			h.flow.open()
			h.flow.grant("accessibility")
			h.clear()
			h.requests.accessibility("ok", "refused")
			helpers.assert_eq(h.lines, { line("warn", "macOS's accessibility request did not succeed: refused.") })
			helpers.assert_eq(h.events, { "pane:accessibility", "update" })
		end)
	end)

	helpers.it("arms no grace for a request that answered at once", function()
		with_flow(function(h)
			h.flow.open()
			h.request_sync = true
			h.clear()
			h.flow.grant("accessibility")
			helpers.assert_eq(h.events, { "request:accessibility", "pane:accessibility", "update", "update" })
		end)
	end)

	helpers.it("opens the pane directly when the request cannot be made", function()
		for _, setup in ipairs({ { request_result = false }, { request_result = "yes" }, { request_raises = true } }) do
			with_flow(function(h)
				h.flow.open()
				for k, v in pairs(setup) do h[k] = v end
				h.clear()
				h.flow.grant("accessibility")
				helpers.assert_eq(h.events, { "request:accessibility", "pane:accessibility", "update", "update" })
				local errors = Log.level(h.lines, "error")
				helpers.assert_eq(errors[#errors], line("error",
					"macOS's accessibility request could not be made; opening its pane directly."))
			end)
		end
	end)

	helpers.it("opens the pane at once when the grace cannot be armed", function()
		for _, setup in ipairs({ { after_refused = 5 }, { after_raises = 5 } }) do
			with_flow(function(h)
				h.flow.open()
				for k, v in pairs(setup) do h[k] = v end
				h.flow.grant("accessibility")
				helpers.assert_eq(h.count("pane:accessibility"), 1)
			end)
		end
	end)
end

--- The pane, and late answers.
local function pane_cases()
	helpers.it("asks no prompt for an already granted grant or one without a prompt", function()
		with_flow(function(h)
			h.applies.driver_extension = true
			h.flow.open()
			h.answer({ accessibility = "granted" })
			h.clear()
			h.flow.grant("accessibility")
			h.flow.grant("driver_extension")
			helpers.assert_eq(h.events, { "pane:accessibility", "update", "update",
				"pane:driver_extension", "update", "update" })
		end)
	end)

	helpers.it("opens the pane again when the same grant is asked twice", function()
		with_flow(function(h)
			h.flow.open()
			h.request_sync = true
			h.flow.grant("accessibility")
			h.flow.grant("accessibility")
			helpers.assert_eq(h.count("pane:accessibility"), 2)
		end)
	end)

	helpers.it("refuses a grant that does not apply, and an unknown one", function()
		with_flow(function(h)
			h.flow.open()
			h.clear()
			helpers.assert_eq(h.flow.grant("driver_extension"), false)
			helpers.assert_eq(h.events, {})
			helpers.assert_eq(h.lines, {})
			helpers.assert_contains(Log.raised(function() h.flow.grant("camera") end), "unknown permission camera")
		end)
	end)

	helpers.it("logs a pane that could not be opened", function()
		for _, setup in ipairs({ { pane_result = false }, { pane_result = "yes" }, { pane_raises = true } }) do
			with_flow(function(h)
				h.flow.open()
				h.request_sync = true
				for k, v in pairs(setup) do h[k] = v end
				h.flow.grant("accessibility")
				local errors = Log.level(h.lines, "error")
				helpers.assert_eq(errors[#errors], line("error", "The accessibility pane could not be opened."))
			end)
		end
	end)

	helpers.it("opens no pane for a request answered after closing or in a later session", function()
		with_flow(function(h)
			h.flow.open()
			h.flow.grant("accessibility")
			local answer = h.requests.accessibility
			local grace = h.timer(5).fn
			h.flow.close("user")
			h.clear()
			answer(true)
			grace()
			helpers.assert_eq(h.events, {})
			h.flow.open()
			h.clear()
			answer(true)
			grace()
			helpers.assert_eq(h.events, {})
		end)
	end)

	helpers.it("draws nothing when a port closed the assistant meanwhile", function()
		with_flow(function(h)
			h.flow.open()
			h.request_sync = true
			local open_pane = h.ports.open_pane
			h.ports.open_pane = function(id) open_pane(id); h.flow.close("pane"); return true end
			h.clear()
			h.flow.grant("accessibility")
			helpers.assert_eq(h.count("update"), 0)
		end)
	end)
end

helpers.describe("permissions flow: guiding one grant", function()
	request_cases()
	pane_cases()
end)
