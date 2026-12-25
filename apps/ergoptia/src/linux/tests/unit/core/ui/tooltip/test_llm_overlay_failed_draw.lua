--- tests/unit/core/ui/tooltip/test_llm_overlay_failed_draw.lua

--- ==============================================================================
--- MODULE: Suggestion Overlay After A Failed Draw
--- DESCRIPTION:
--- A draw revoked while it ran and then failing left the overlay believing it was
--- still drawing: init and destroy were refused from then on. A visible preview
--- that cannot redraw itself was hidden, although the surface was its own.
--- ==============================================================================

local helpers = require("tests.helpers")
local OVERLAY = "core.ui.ui.tooltip.llm"

helpers.describe("llm overlay: a failed draw", function()
	helpers.it("a draw that is revoked and then fails must not lock init and destroy", function()
		local restore = helpers.keep_loaded({ OVERLAY })
		local ok, err = pcall(function()
			package.loaded[OVERLAY] = nil
			local overlay = require(OVERLAY)
			local options = { style = {}, renderer = { show = function() return true end, hide = function() return true end },
				anchor_provider = function() overlay.revoke_presentation(); error("anchor lost") end }
			overlay.init(options)
			helpers.assert_eq(overlay.show({ { to_type = "a" } }), false)
			helpers.assert_eq({ overlay.init(options), overlay.destroy() }, { true, true })
		end)
		restore()
		if not ok then error(err, 0) end
	end)

	helpers.it("a visible companion that cannot redraw must not be hidden for the overlay", function()
		local restore, hides = helpers.keep_loaded({ OVERLAY }), 0
		local ok, err = pcall(function()
			package.loaded[OVERLAY] = nil
			local overlay = require(OVERLAY)
			overlay.init({ style = {}, renderer = { show = function() return false end,
				hide = function() hides = hides + 1; return true end }, companion = { showing = function() return true end } })
			overlay.show({ { to_type = "a" } })
			helpers.assert_eq(hides, 0)
		end)
		restore()
		if not ok then error(err, 0) end
	end)
end)
