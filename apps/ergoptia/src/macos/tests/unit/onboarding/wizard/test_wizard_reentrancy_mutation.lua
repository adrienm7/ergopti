--- tests/unit/onboarding/wizard/test_wizard_reentrancy_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Lost And Reentered Authority
--- DESCRIPTION:
--- Plays the moments the real wizard can lose its window: a message or a close
--- while the window is still being built, raised or refused, a second wizard
--- opened inside the first, and the notices that must still lead to the reload.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.wizard_messages_mutation_fixture")
local C = require("tests.support.onboarding.wizard_commit_mutation_fixture")

local with_wizard, CONFIG = F.with_wizard, F.CONFIG

--- The deferred first deliveries of the page, by label.
local function deliveries(ctx)
	local labels = {}
	for _, work in ipairs(ctx.deferred) do labels[#labels + 1] = work.label end
	return labels
end

helpers.describe("onboarding wizard authority lost around its window", function()
	helpers.it("reads no configuration for a page whose window does not exist yet", function()
		with_wizard(function(wizard, ctx)
			ctx.files[CONFIG] = "captured"
			ctx.build = function(view)
				ctx.post({ action = "loadExistingConfig", config_dir = "", request = 1 })
				return view
			end
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(ctx.reads, {})
		end)
	end)

	helpers.it("schedules no delivery when raising the window closes it", function()
		with_wizard(function(wizard, ctx)
			local accept = false
			ctx.defer = function() if not accept then return false end end
			ctx.open()
			ctx.post({ action = "ready" })
			accept = true
			ctx.builder.force_focus = function() ctx.view.spec.on_close() end
			helpers.assert_eq(wizard.run(CONFIG), true)
			helpers.assert_eq(deliveries(ctx), {})
		end)
	end)

	for _, answer in ipairs({ "nothing", "an error" }) do
		helpers.it("obeys no message of a kept bridge after the factory answers " .. answer, function()
			with_wizard(function(wizard, ctx)
				ctx.release_error = "bridge busy"
				ctx.build = function()
					if answer == "an error" then error("factory", 0) end
					return nil
				end
				-- The native side keeps the callback it refused to release.
				helpers.assert_eq(wizard.run(CONFIG), false)
				ctx.drain()
				ctx.post({ action = "ready" })
				ctx.post({ action = "localeSelected", locale = "fr" })
				helpers.assert_eq(ctx.drain(), {})
				helpers.assert_eq(deliveries(ctx), {})
			end)
		end)
	end

	helpers.it("keeps the wizard opened while a failing one was being built alive", function()
		with_wizard(function(wizard, ctx)
			local nested
			ctx.build = function(view)
				if nested == nil then
					nested = false
					nested = wizard.run(CONFIG)
					return nil
				end
				return view
			end
			helpers.assert_eq(wizard.run(CONFIG), false)
			helpers.assert_eq(nested, true)
			ctx.post({ action = "ready" })
			helpers.assert_eq(deliveries(ctx), { "onboarding.ready" })
		end)
	end)

end)

helpers.describe("onboarding wizard authority lost during its work", function()
	helpers.it("starts one cleanup when a cancel arrives while its failure is logged", function()
		with_wizard(function(_, ctx)
			ctx.open()
			local callback = ctx.bridge.callback
			ctx.on_delete = function() error("busy", 0) end
			ctx.post({ action = "finish",
				answers = { locale = "en", config_dir = "", operations = {}, import = "bad" } })
			ctx.drain()
			local cancelled = false
			ctx.on_log = function(level)
				if level == "error" and not cancelled then
					cancelled = true
					callback({ body = { action = "cancel" } })
				end
			end
			callback({ body = { action = "cancel" } })
			helpers.assert_eq(cancelled, true)
			local deletes = 0
			for _, line in ipairs(ctx.log) do if line == "delete" then deletes = deletes + 1 end end
			helpers.assert_eq(deletes, 1)
		end)
	end)

	helpers.it("decodes into nothing once the window closed during the decoding", function()
		F.with_config(function(_, ctx)
			ctx.decode = function() ctx.view.spec.on_close(); return { from = "captured" } end
			F.load_config(ctx, "")
			helpers.assert_eq(ctx.projected, nil)
			helpers.assert_eq(ctx.lines("report "), {})
		end)
	end)

	helpers.it("keeps the reader's own diagnosis of a file it then calls absent", function()
		F.with_config(function(_, ctx)
			ctx.read_with_status = function(_, report) report("inspect"); return nil, "absent" end
			F.load_config(ctx, "/chosen")
			helpers.assert_eq(ctx.lines("configuration import failed"), { F.failure("inspect") })
			helpers.assert_eq(ctx.lines("configuration absent"), {})
		end)
	end)
end)

helpers.describe("onboarding wizard Finish follow-ups", function()
	for _, case in ipairs({
		{ "is dismissed", function(ctx) ctx.run_deferred("onboarding.notice") end },
		{ "cannot be scheduled", nil },
	}) do
		helpers.it("reloads once the refused key import notice " .. case[1], function()
			C.with_keys(function(ctx)
				ctx.save = function() return false, "disk full" end
				if not case[2] then
					ctx.defer = function(work) if work.label == "onboarding.notice" then return false end end
				end
			end)(function(ctx)
				if case[2] then
					helpers.assert_eq(ctx.lines("notify"), {}, "the reload waits for the notice")
					case[2](ctx)
				end
				helpers.assert_eq(ctx.lines("notify"), { C.DONE })
				ctx.run_deferred("onboarding.reload")
			end)
		end)
	end

	helpers.it("warns of no folder change when a refused Finish published none", function()
		C.opened(function(_, ctx)
			ctx.persist_locale = function() return false end
			C.finish(ctx)
			helpers.assert_eq(ctx.lines("configuration folder"), {})
			helpers.assert_eq(ctx.lines("previous folder and language"),
				{ "info The refused Finish left the previous folder and language in force." })
		end)
	end)
end)
