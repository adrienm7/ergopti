--- tests/unit/updater/engine/check/test_manager_b_swap.lua

--- ==============================================================================
--- MODULE: AppImage Swap Outcome (Linux)
--- DESCRIPTION:
--- What the updater says and remembers once the AppImage swap ended, or could
--- not be scheduled.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.manager_b_world")

local function swap(h)
	return h.manager.install_release_archive_async(World.STAGED.path, World.STAGED.tag, function() end,
		function() return true end)
end

helpers.describe("AppImage swap outcome", function()
	helpers.it("(swap-said) names the file it replaces and the version", function()
		local h, m = World.boot()
		m._appimage_defer = false
		h.download()
		helpers.assert_eq(swap(h), true)
		helpers.assert_true(h.said("start Replacing the AppImage " .. World.IMAGE .. " with v2.0.0"))
	end)

	helpers.it("(swap-spent) forgets the archive and release it installed", function()
		local h, m = World.boot()
		m._appimage_defer = false
		h.download()
		swap(h)
		helpers.assert_eq(m.install_release_archive(World.STAGED.path, "v2.0.0"), false)
		helpers.assert_true(h.said("its archive was not verified for that release"))
	end)

	helpers.it("(swap-failed) ends idle when no offer is cached", function()
		local h, m = World.boot()
		m._appimage_defer = false
		m._appimage_flow.commit = function() return false, "read only" end
		h.download()
		swap(h)
		helpers.assert_eq(m.get_state(), "idle")
	end)

	helpers.it("(swap-unscheduled) keeps the cached offer when the swap cannot be scheduled", function()
		local timer = { HAS_ASYNC = true }
		function timer.after() return { armed = false } end
		function timer.cancel() return true end
		local h, m = World.boot({}, { timer = timer })
		m._test_set_cached_release(World.RELEASE)
		h.download()
		helpers.assert_eq(swap(h), false)
		helpers.assert_eq({ m.get_state(), h.count("commit") }, { "available", 0 })
	end)
end)
