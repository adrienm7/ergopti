--- tests/unit/onboarding/wizard/test_wizard_stale_authority_mutation.lua

--- ==============================================================================
--- MODULE: Onboarding Wizard Stale Authority Edges
--- DESCRIPTION:
--- Plays the narrow moments between a page request and its answer: a window
--- closed under the folder picker, a folder resolver that loads as nothing and a
--- reopening while a refused Finish is logged.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local C = require("tests.support.onboarding.wizard_commit_mutation_fixture")
local F = require("tests.support.onboarding.wizard_messages_mutation_fixture")

local with_wizard = F.with_wizard

--- Counts the payload encodings made while body runs, restoring the codec.
local function encodings(body)
	local native, count = Json.encode, 0
	Json.encode = function(value)
		count = count + 1
		return native(value)
	end
	local ok, err = pcall(body)
	Json.encode = native
	if not ok then error(err, 0) end
	return count
end

helpers.describe("onboarding wizard publications without authority", function()
	helpers.it("never encodes the picked folder once the picker closed the window", function()
		with_wizard(function(_, ctx)
			ctx.open()
			ctx.pick = function()
				ctx.view.spec.on_close()
				return "/picked/"
			end
			helpers.assert_eq(encodings(function() ctx.post({ action = "pickConfigDir" }) end), 0)
			helpers.assert_eq(#F.scripts(ctx), 0)
		end)
	end)
end)

helpers.describe("onboarding wizard first data and sources", function()
	helpers.it("sends the page its data when the folder resolver loads as nothing", function()
		with_wizard(function(_, ctx)
			local name = "settings.ui.menu.paths"
			local previous = package.preload[name]
			package.loaded[name] = nil
			package.preload[name] = function() return false end
			local ok, err = pcall(F.ready, ctx)
			package.preload[name] = previous
			helpers.assert_eq(ok, true, tostring(err))
			local sent = F.last_script(ctx)
			helpers.assert_eq(sent.name, "initData")
			helpers.assert_eq(sent.payload.config_dir, "")
			helpers.assert_eq(sent.payload.default_config_dir, "")
		end)
	end)

	helpers.it("imports the captured source whatever its name is", function()
		with_wizard(function(_, ctx)
			ctx.open("mutated")
			F.load_config(ctx, "")
			helpers.assert_eq(ctx.reads, { "mutated" })
		end)
	end)
end)

helpers.describe("onboarding wizard reopened while a refused Finish is logged", function()
	helpers.it("takes the new destination once the previous folder is restored", function()
		C.opened(function(wizard, ctx)
			ctx.config_toml = function() return "relative/config.toml" end
			C.retain_window(ctx)
			local reopened
			ctx.on_log = function()
				local line = ctx.log[#ctx.log]
				if reopened == nil and line:find("left the previous folder", 1, true) then
					reopened = false
					reopened = wizard.run(C.ELSEWHERE)
				end
			end
			C.finish(ctx, { config_dir = "/new/" })
			helpers.assert_eq(reopened, true)
			-- The window the native side kept answers only for the folder it now holds.
			helpers.assert_eq(C.bound_to(wizard, C.CONFIG), false)
			helpers.assert_eq(C.bound_to(wizard, C.ELSEWHERE), true)
		end)
	end)
end)
