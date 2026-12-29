--- tests/support/updater/manager_b_mixed_world.lua

--- ==============================================================================
--- MODULE: Installation That Changes Kind
--- DESCRIPTION:
--- The held native owners, plus an AppImage replacement the test answers, for an
--- installation whose kind is resolved anew while earlier work is still owned.
--- ==============================================================================

local helpers = require("tests.helpers")
local Native = require("tests.support.updater.native_owner_world")
local AppImage = require("tests.support.updater.manager_b_world")

local M = {}

--- Runs body over the native world with h.use(kind) and a held AppImage flow.
function M.run(body)
	Native.run({}, function(h)
		local standalone = h.manager._resolve_installation
		h.stages, h.commits, h.swapped = 0, 0, {}
		h.manager._appimage_defer = false
		h.manager._appimage_flow = {
			refusal = function() return nil end,
			stage = function(_, _, done) h.stages, h.staged_done = h.stages + 1, done; return true end,
			commit = function() h.commits = h.commits + 1; return true end,
			discard = function() if h.on_discard then h.on_discard() end end,
			cancel = function() if h.on_cancel then h.on_cancel() end end,
		}
		function h.use(kind)
			h.manager._resolve_installation = kind == "appimage" and function()
				return { kind = "appimage", launcher = AppImage.IMAGE, appimage = AppImage.IMAGE }
			end or standalone
		end
		--- Offers the release again and asks for it, as the menu row does.
		function h.update()
			h.manager._test_set_cached_release(h.release)
			return h.manager.download_update(nil, function() end)
		end
		function h.swap()
			return h.manager.install_release_archive_async(AppImage.STAGED.path, AppImage.STAGED.tag,
				function(...) h.swapped[#h.swapped + 1] = { ... } end, function() return true end)
		end
		helpers.assert_true(h.manager.get_state() == "idle")
		body(h)
	end)
end

return M
