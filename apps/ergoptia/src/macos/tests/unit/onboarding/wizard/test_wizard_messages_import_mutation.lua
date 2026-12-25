--- tests/unit/onboarding/wizard/test_wizard_messages_import_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Message Behaviour Tests, import
--- DESCRIPTION:
--- Posts page messages to the real wizard over recording fakes and compares
--- every payload it publishes back: the first data of the page, live locale
--- previews, the folder picker, the existing-configuration import and the
--- scheduling of the first delivery.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.wizard_messages_mutation_fixture")

local Json = F.Json
local scripts = F.scripts
local last_script = F.last_script
local stages = F.stages
local load_config = F.load_config
local with_config = F.with_config
local failure = F.failure

local function onboarding_existing_configuration_cases_2()
	for _, case in ipairs({
		{ "the reader raises", function() error("native") end, "dependency" },
		{ "the read is refused", function() return nil, "failed" end, "read" },
		{ "the read answers no text", function() return 4, "ok" end, "read" },
		{ "a refused read carries text", function() return "chosen", "unsafe" end, "read" },
	}) do
		helpers.it("sends nothing when " .. case[1], function()
			with_config(function(_, ctx)
				ctx.read_with_status = case[2]
				load_config(ctx, "/chosen")
				helpers.assert_eq(ctx.lines("configuration import failed"), { failure(case[3]) })
				helpers.assert_eq(#scripts(ctx), 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ "the decoder raises", function(ctx) ctx.decode = function() error("syntax") end end, "decode" },
		{ "the decoder answers no table", function(ctx) ctx.decode = function() return 4 end end, "decode" },
		{ "the projection raises", function(ctx) ctx.project = function() error("bad") end end, "answers" },
		{ "the remap settings are unreadable", function(ctx) ctx.report = function() return nil end end, "answers" },
	}) do
		helpers.it("sends nothing when " .. case[1], function()
			with_config(function(_, ctx)
				case[2](ctx)
				load_config(ctx, "/chosen")
				helpers.assert_eq(ctx.lines("configuration import failed"), { failure(case[3]) })
				helpers.assert_eq(#scripts(ctx), 0)
			end)
		end)
	end

	for label, stage in pairs(stages) do
		for _, loss in ipairs({ "closed window", "moved source" }) do
			helpers.it("stays silent after a " .. loss .. " during " .. label, function()
				with_config(function(wizard, ctx)
					local lost, after = false, {}
					stage(ctx, function()
						lost = true
						ctx.drain()
						if loss == "closed window" then ctx.view.spec.on_close()
						else wizard.run("/moved/hammerspoon/config.toml") end
					end)
					load_config(ctx, "")
					helpers.assert_eq(lost, true)
					-- Nothing further is asked of the remap owner or the catalogue.
					helpers.assert_eq(ctx.lines("report "), {})
					if label == "the read" or label == "the decoding" then helpers.assert_eq(ctx.projected, nil) end
					helpers.assert_eq(#scripts(ctx), 0)
					helpers.assert_eq(ctx.lines("error"), {})
					helpers.assert_eq(ctx.lines("absent"), {})
				end)
			end)
		end
	end

	helpers.it("logs no remap failure once the captured source is gone", function()
		with_config(function(_, ctx)
			ctx.report = function() ctx.view.spec.on_close(); return nil, "unsafe" end
			load_config(ctx, "")
			helpers.assert_eq(ctx.lines("error"), {})
		end)
	end)

	helpers.it("decodes nothing once the window closed during the read", function()
		with_config(function(_, ctx)
			local decodes = 0
			ctx.decode = function() decodes = decodes + 1; return {} end
			ctx.read_with_status = function() ctx.view.spec.on_close(); return "text", "ok" end
			load_config(ctx, "")
			helpers.assert_eq(decodes, 0)
		end)
	end)
end

local function onboarding_existing_configuration_cases_3()
	helpers.it("still answers a chosen folder when the captured source moves", function()
		with_config(function(wizard, ctx)
			ctx.read_with_status = function()
				wizard.run("/moved/hammerspoon/config.toml")
				return "chosen", "ok"
			end
			load_config(ctx, "/chosen")
			helpers.assert_eq(last_script(ctx).name, "applyCurrentValues")
		end)
	end)

	helpers.it("sends nothing for an empty field whose source moves at encoding", function()
		with_config(function(wizard, ctx)
			local native = Json.encode
			Json.encode = function(value)
				wizard.run("/moved/hammerspoon/config.toml")
				return native(value)
			end
			local ran, err = pcall(load_config, ctx, "")
			Json.encode = native
			helpers.assert_eq(ran, true, tostring(err))
			helpers.assert_eq(#scripts(ctx), 0)
		end)
	end)
end

helpers.describe("onboarding existing configuration", function()
	onboarding_existing_configuration_cases_2()
	onboarding_existing_configuration_cases_3()
end)
