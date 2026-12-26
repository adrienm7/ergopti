--- tests/unit/onboarding/permission_windows/test_permission_dialog_reentry_mutation.lua

--- ==============================================================================
--- MODULE: Permission Dialog, Reentrant Closes
--- DESCRIPTION:
--- A window the user closes while it is built or deleted: the owner's answer to
--- that close keeps its new dialog, the bridge is released once and only after
--- the native deletion returned, and a successful guide warns of nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local F = require("tests.support.onboarding.permission_dialog_mutation_fixture")

local with_dialog, opened, drain = F.with_dialog, F.opened, F.drain

--- The log lines holding a fragment.
local function lines(ctx, fragment)
	local out = {}
	for _, line in ipairs(ctx.log) do
		if tostring(line):find(fragment, 1, true) then out[#out + 1] = line end
	end
	return out
end

helpers.describe("permission dialog reentrant closes", function()
	helpers.it("keeps the dialog opened on the close of a window that then fails to build", function()
		with_dialog(function(dialog, ctx)
			local building = true
			ctx.build = function(window)
				if not building then return window end
				building = false
				window.spec.on_close()
				return nil
			end
			local spec = ctx.spec("login_items")
			spec.on_closed = function() helpers.assert_eq(dialog.show(ctx.spec("accessibility",
				{ bundle_path = F.BUNDLE })), true) end
			helpers.assert_eq(dialog.show(spec), false)
			helpers.assert_eq(dialog.is_open("accessibility"), true)
			helpers.assert_eq(#lines(ctx, "release lease1"), 1, "a released bridge is not released again")
		end)
	end)

	helpers.it("releases the bridge only once the native deletion returned", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx, "login_items")
			ctx.on_delete = function()
				window.spec.on_close()
				ctx.push("deletion returns")
			end
			helpers.assert_eq(dialog.close(), true)
			local order = {}
			for _, line in ipairs(ctx.log) do
				if line == "deletion returns" or line == "release lease1" or line == "on_closed" then
					order[#order + 1] = line
				end
			end
			helpers.assert_eq(order, { "deletion returns", "release lease1", "on_closed" })
		end)
	end)

	helpers.it("retries a refused release without deleting anything", function()
		with_dialog(function(dialog, ctx)
			local window = opened(dialog, ctx, "login_items")
			ctx.refuse.release = true
			helpers.assert_eq(dialog.close(), false)
			ctx.refuse.release = false
			drain(ctx)
			helpers.assert_eq(dialog.close(), true)
			helpers.assert_eq(window.deletes, 1)
			helpers.assert_eq(lines(ctx, "deletion raised"), {})
		end)
	end)

	helpers.it("warns of nothing when the Accessibility steps are on screen", function()
		with_dialog(function(dialog, ctx)
			dialog.guide_accessibility(F.permission(ctx), {})
			helpers.assert_eq(dialog.is_open("accessibility"), true)
			helpers.assert_eq(lines(ctx, "is not shown"), {})
		end)
	end)
end)
