--- tests/unit/core/ui/tooltip/test_preview_newer_call.lua

--- ==============================================================================
--- MODULE: Preview Calls Inside Another Call (Linux)
--- DESCRIPTION:
--- A cancelled timer, a settled debt, a policy lookup or a native call may bring
--- in a newer preview before the older call ended. The older call then stops: it
--- neither draws over the newer rows nor hides, covers or destroys them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.core.ui.preview_fixture")

local candidate, show, owe = Fixture.candidate, Fixture.show, Fixture.owe

helpers.describe("preview surface: the newer call wins", function()
	--- The calls that settle a debt first, each with what it must not do after.
	local AFTER_SETTLING = {
		show = function(preview, state) return show(preview, state, "older") end,
		redraw = function(preview) return preview.redraw() end,
		note_covered = function(preview) return preview.note_covered() end,
		destroy = function(preview) return preview.destroy() end,
	}

	helpers.it("shown while a debt was settled, it is neither replaced, covered nor destroyed", function()
		for name, call in pairs(AFTER_SETTLING) do
			local hidden = nil
			Fixture.run({ init = { on_hidden = function() hidden() end } }, function(preview, state)
				owe(preview, state)
				state.hide = function() return true end
				hidden = function() show(preview, state, "newer") end
				helpers.assert_eq(call(preview, state), false, name)
				helpers.assert_eq({ #state.shows, state.destroys }, { 2, 0 }, name)
				helpers.assert_eq(preview.showing_rows()[1].text, "newer", name)
			end)
		end
	end)

	helpers.it("shown while an old lifetime was cancelled, it stays", function()
		for name, call in pairs({ show = AFTER_SETTLING.show,
			["show of nothing"] = function(preview) return preview.show({}, "star") end, hide = function(preview) return preview.hide() end,
			note_covered = AFTER_SETTLING.note_covered, destroy = AFTER_SETTLING.destroy }) do
			Fixture.run(nil, function(preview, state)
				show(preview, state, "one")
				state.hooks.cancel = function() show(preview, state, "newer") end
				helpers.assert_true(call(preview, state) ~= true, name)
				helpers.assert_eq({ #state.shows, state.hides, state.destroys }, { 2, 0, 0 }, name)
				helpers.assert_eq(preview.showing_rows()[1].text, "newer", name)
			end)
		end
	end)

	helpers.it("shown while the older one was prepared, it is not drawn over", function()
		Fixture.run(nil, function(preview, state)
			state.hooks.resolve = function() show(preview, state, "newer") end
			helpers.assert_eq(show(preview, state, "older"), false)
			helpers.assert_eq({ #state.shows, preview.showing_rows()[1].text }, { 1, "newer" })
		end)
	end)

	helpers.it("shown while the window was destroyed, it keeps the observers", function()
		local expired = 0
		Fixture.run({ init = { on_expire = function() expired = expired + 1 end } }, function(preview, state)
			state.hooks.destroy = function() show(preview, state, "newer") end
			helpers.assert_eq(preview.destroy(), false)
			state.timers[1].fn()
			helpers.assert_eq(expired, 1)
		end)
	end)

	helpers.it("draws nothing without a style, a renderer or a row, and hides the old rows for the last", function()
		Fixture.run({ init = false }, function(preview, state)
			helpers.assert_eq(preview.init(), nil)
			helpers.assert_eq(Fixture.logged(state, "error"), 1, "a preview without a style is reported")
			helpers.assert_eq(show(preview, state, "one"), false)
			helpers.assert_nil(preview.build_rows({ candidate("one") }, { kind = "star" })[1].accent)
			preview.init({ style = Fixture.STYLE, config = state.config })
			helpers.assert_eq(Fixture.logged(state, "error"), 1)
			state.available = false
			helpers.assert_eq({ show(preview, state, "one"), #state.shows, preview.render_revision() }, { false, 0, 0 })
			state.available = true
			helpers.assert_eq(show(preview, state, "one"), true)
			helpers.assert_eq(preview.show({}, "star"), false)
			helpers.assert_eq({ #state.shows, state.hides, preview.is_showing() }, { 1, 1, false })
		end)
	end)
end)
