--- tests/unit/onboarding/test_onboarding_late_callback_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Late And Reentrant Callbacks
--- DESCRIPTION:
--- Callbacks that arrive from inside another one: a Login Items close or poll
--- while its guide is ending, a second Accessibility poll inside the first,
--- and a tccutil whose start really launches the process.
--- ==============================================================================

local helpers = require("tests.helpers")
local Guide = require("tests.support.onboarding.login_items_guide_mutation_fixture")
local Wait = require("tests.support.onboarding.accessibility_wait_mutation_fixture")

local with_guide, tick, drain = Guide.with_guide, Guide.tick, Guide.drain

helpers.describe("Login Items guide reentered while ending", function()
	helpers.it("ends once when the dialog closes itself while refusing to show", function()
		with_guide(function(guide, ctx)
			ctx.show = function(spec) spec.on_closed(); return false end
			helpers.assert_eq(guide.reopen(ctx.remap), false)
			helpers.assert_eq(ctx.lines_of("cancel"), { "cancel" })
		end)
	end)

	helpers.it("closes the steps once when a poll fires during their close", function()
		with_guide(function(guide, ctx)
			Guide.started(guide, ctx)
			ctx.tap_holds = false
			local closes = 0
			ctx.close = function()
				closes = closes + 1
				if closes == 1 then tick(ctx) end
				return true
			end
			tick(ctx)
			helpers.assert_eq(closes, 1)
			helpers.assert_eq(guide.is_active(), false)
		end)
	end)
end)

helpers.describe("Accessibility wait reentered", function()
	helpers.it("continues once when a poll runs inside the trust query of another", function()
		Wait.with_wait(function(h)
			helpers.assert_eq(h.wait.start(h.opts), true)
			if h.reset_done then h.reset_done(true) end
			h.clear()
			local entered = false
			h.permission.is_trusted = function()
				if not entered then
					entered = true
					h.tick()
				end
				return true
			end
			h.tick()
			local deferred = 0
			for _, event in ipairs(h.events) do
				if event == "defer" then deferred = deferred + 1 end
			end
			helpers.assert_eq(deferred, 1, table.concat(h.events, " "))
		end)
	end)
end)

helpers.describe("tccutil launch", function()
	helpers.it("launches tccutil and reports its exit", function()
		local modules = { "onboarding.adapters.tcc_grant", "core.process.adapters.shell_runner" }
		helpers.with_fresh_modules(modules, function()
			local saved = rawget(_G, "hs")
			_G.hs = { processInfo = { bundleID = "org.example.runtime" } }
			local launches = 0
			package.loaded["core.process.adapters.shell_runner"] = {
				spawn = function(_, _, done)
					-- A process that was never started is settled: nothing is running.
					return {
						start = function() launches = launches + 1; done(0, "", ""); return true end,
						isSettled = function() return true end,
						onSettled = function() return true end,
					}
				end,
			}
			local answers = {}
			local ok, started = pcall(require("onboarding.adapters.tcc_grant").reset, "Accessibility",
				"org.example.runtime", function(granted) answers[#answers + 1] = granted end)
			_G.hs = saved
			helpers.assert_true(ok, tostring(started))
			helpers.assert_eq(started, true)
			helpers.assert_eq(launches, 1)
			helpers.assert_eq(answers, { true })
		end)
	end)
end)
