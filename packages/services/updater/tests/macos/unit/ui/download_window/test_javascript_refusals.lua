--- tests/unit/updater/ui/download_window/test_javascript_refusals.lua

--- ==============================================================================
--- MODULE: Download Window JavaScript Refusals
--- DESCRIPTION:
--- A retired operation reaches no WebView, each failure names its category under
--- the module's own tag, and retirement needs an operation's context.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

--- Loads a fresh boundary with a recording logger.
local function with_boundary(case)
	Log.with_recorded_log({ "updater.ui.download_window.javascript" }, function(lines)
		case(require("updater.ui.download_window.javascript"), lines)
	end)
end

helpers.describe("download window JavaScript refusals", function()
	helpers.it("submits nothing for a retired operation", function()
		with_boundary(function(Boundary, lines)
			local submissions = 0
			local view = { evaluateJavaScript = function(self)
				submissions = submissions + 1
				return self
			end }
			local context = Boundary.new_context(3, "mlx_model")
			Boundary.retire(context)
			helpers.assert_eq(Boundary.execute(view, "code", context), false)
			helpers.assert_eq(submissions, 0)
			helpers.assert_eq(#lines, 0)
		end)
	end)

	for category, answer in pairs({
		["submission raised"] = function() error("native") end,
		["submission refused"] = function() return nil end,
	}) do
		helpers.it("logs the category once: " .. category, function()
			with_boundary(function(Boundary, lines)
				local context = Boundary.new_context(3, "mlx_model")
				Boundary.execute({ evaluateJavaScript = answer }, "code", context)
				Boundary.execute({ evaluateJavaScript = answer }, "code", context)
				helpers.assert_eq(lines, { { level = "error", tag = "download_window.javascript",
					text = "JavaScript " .. category
						.. " (session=3, kind=mlx_model); repeats suppressed for this operation." } })
			end)
		end)
	end

	helpers.it("needs an operation context to retire", function()
		with_boundary(function(Boundary)
			for _, context in ipairs({ false, {}, "context", { reported = "none" } }) do
				local ok, err = pcall(Boundary.retire, context or nil)
				helpers.assert_eq(ok, false)
				helpers.assert_true(tostring(err):find(
					"JavaScript retirement requires an operation diagnostic context", 1, true) ~= nil, tostring(err))
			end
		end)
	end)
end)
