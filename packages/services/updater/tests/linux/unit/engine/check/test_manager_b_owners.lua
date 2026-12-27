--- tests/unit/updater/engine/check/test_manager_b_owners.lua

--- ==============================================================================
--- MODULE: One Owner at a Time (Linux)
--- DESCRIPTION:
--- While a transfer, an install or a channel change is owned, the installation
--- may resolve to another kind: no second download or swap starts, and nothing
--- retires the archive an install is reading.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.manager_b_mixed_world")
local AppImage = require("tests.support.updater.manager_b_world")

helpers.describe("AppImage download admission", function()
	helpers.it("(admit-running) refuses a second AppImage download while one runs", function()
		World.run(function(h)
			h.use("appimage")
			helpers.assert_eq(h.update(), true)
			helpers.assert_eq(h.update(), false)
			helpers.assert_eq(h.stages, 1)
		end)
	end)

	helpers.it("(admit-native) refuses both kinds of download while a transfer is held", function()
		for _, kind in ipairs({ "appimage", "standalone" }) do
			World.run(function(h)
				h.download()
				h.use(kind)
				helpers.assert_eq(h.update(), false, kind)
				helpers.assert_eq({ h.stages, h.dispatches, #h.answers }, { 0, 1, 0 })
			end)
		end
	end)

	helpers.it("(admit-install) refuses both kinds of download during an install", function()
		for _, kind in ipairs({ "appimage", "standalone" }) do
			World.run(function(h)
				h.verify()
				helpers.assert_eq(h.install(), true)
				h.use(kind)
				local answers = 0
				h.manager._test_set_cached_release(h.release)
				helpers.assert_eq(h.manager.download_update(nil, function() answers = answers + 1 end), false, kind)
				helpers.assert_eq({ h.stages, h.dispatches, answers, h.retired }, { 0, 1, 0, 0 })
			end)
		end
	end)
end)

helpers.describe("AppImage swap admission", function()
	helpers.it("(swap-transfer) does not swap while a transfer is held", function()
		World.run(function(h)
			h.use("appimage")
			h.update()
			h.use("standalone")
			helpers.assert_eq(h.update(), true)
			h.staged_done(AppImage.STAGED)
			h.use("appimage")
			helpers.assert_eq(h.swap(), false)
			helpers.assert_eq(h.commits, 0)
		end)
	end)

	helpers.it("(swap-install) does not swap while another install runs", function()
		World.run(function(h)
			h.use("appimage")
			h.update()
			h.use("standalone")
			helpers.assert_eq(h.update(), true)
			h.terminal("/verified/archive", nil, nil, nil, h.brand)
			h.transfer.ack()
			helpers.assert_eq(h.install(), true)
			h.staged_done(AppImage.STAGED)
			h.use("appimage")
			helpers.assert_eq(h.swap(), false)
			helpers.assert_eq(h.commits, 0)
		end)
	end)

	helpers.it("(swap-channel) does not swap during a channel change", function()
		World.run(function(h)
			h.use("appimage")
			h.update()
			local asked
			h.on_cancel = function()
				h.staged_done(AppImage.STAGED)
				asked = h.swap()
			end
			h.manager.set_channel(h.manager.get_channel() == "dev" and "main" or "dev")
			helpers.assert_eq({ asked, h.commits }, { false, 0 })
		end)
	end)

	helpers.it("(swap-unresolved) refuses when the installation resolves to nothing", function()
		World.run(function(h)
			h.use("appimage")
			h.update()
			h.staged_done(AppImage.STAGED)
			h.manager._resolve_installation = function() return nil end
			helpers.assert_eq(h.swap(), false)
			helpers.assert_eq(h.commits, 0)
		end)
	end)
end)

helpers.describe("verified archive during an install", function()
	helpers.it("(retire-install) keeps the archive an install accepted meanwhile", function()
		World.run(function(h)
			h.verify()
			h.use("appimage")
			h.manager.download_release(h.release)
			h.staged_done(AppImage.STAGED)
			h.closed = true
			local accepted
			h.on_discard = function()
				h.use("standalone")
				accepted = h.install()
			end
			helpers.assert_eq(h.manager.clear_cached_release(), false)
			helpers.assert_eq({ accepted, h.retired, h.installs, h.manager.get_state() }, { true, 0, 1, "installing" })
		end)
	end)

	helpers.it("(retire-spent) asks a retired archive nothing more", function()
		World.run(function(h)
			h.verify()
			h.closed = true
			helpers.assert_eq(h.manager.cancel_update(), true)
			helpers.assert_eq(h.manager.clear_cached_release(), true)
			helpers.assert_eq(h.retired, 1)
		end)
	end)
end)

helpers.describe("channel change while something moves", function()
	helpers.it("(change-install) installs nothing while the channel changes", function()
		World.run(function(h)
			h.verify()
			h.use("appimage")
			h.manager.download_release(h.release)
			local accepted
			h.on_cancel = function()
				h.use("standalone")
				accepted = h.install()
			end
			h.manager.set_channel(h.manager.get_channel() == "dev" and "main" or "dev")
			helpers.assert_eq({ accepted, h.installs }, { false, 0 })
		end)
	end)

	helpers.it("(change-offer) keeps an offer that appeared during the change", function()
		World.run(function(h)
			h.use("appimage")
			h.update()
			local before, newer = h.manager.get_channel(), { tag = "v9.0.0" }
			h.on_cancel = function() h.manager._test_set_cached_release(newer) end
			helpers.assert_eq(h.manager.set_channel(before == "dev" and "main" or "dev"), false)
			helpers.assert_eq({ h.manager.get_channel(), h.persisted }, { before, 0 })
			helpers.assert_true(h.manager.get_cached_release() == newer)
		end)
	end)
end)
