--- tests/unit/updater/engine/check/test_manager_native_install.lua

--- ==============================================================================
--- MODULE: Owned Archive Install (Linux)
--- DESCRIPTION:
--- Only the archive this updater verified, for that very release, is installed;
--- the caller learns the outcome once, when the installer has really ended.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

--- A verified download, then body.
local function verified(options, body)
	World.run(options, function(h)
		h.verify()
		body(h)
	end)
end

local function not_installed(h, ...)
	helpers.assert_eq(h.install(...), false)
	helpers.assert_eq({ h.installs, #h.installed, h.manager.get_state() }, { 0, 0, "available" })
end

helpers.describe("owned install admission", function()
	helpers.it("(install-identity) refuses another path, tag or caller", function()
		verified({}, function(h)
			not_installed(h, "/other", "v1.2.3")
			not_installed(h, "/verified/archive", "v9")
			helpers.assert_eq(h.manager.install_release_archive_async("/verified/archive", "v1.2.3", nil,
				function() return true end), false)
			helpers.assert_eq(h.manager.install_release_archive_async("/verified/archive", "v1.2.3", function() end), false)
			for _, admission in ipairs({ function() return false end, function() return "yes" end,
				function() error("page gone") end }) do
				not_installed(h, nil, nil, admission)
			end
			helpers.assert_eq(h.reservations, 0)
			helpers.assert_eq(h.install(), true)
		end)
		World.run({}, function(h)
			helpers.assert_eq(h.install(), false)
		end)
	end)

	helpers.it("(install-standalone) refuses any installation it may not replace", function()
		verified({}, function(h)
			for _, resolve in ipairs({ function() return { kind = "package" } end, function() return "standalone" end,
				function() error("unknown") end }) do
				h.manager._resolve_installation = resolve
				not_installed(h)
			end
			h.manager._resolve_installation = nil
			not_installed(h)
		end)
	end)

	helpers.it("(install-reserve) releases the request the archive refuses", function()
		for index, begin in ipairs({ function() return nil end, function() error("no reader") end }) do
			verified({ begin = begin }, function(h)
				not_installed(h)
				not_installed(h)
				helpers.assert_eq(h.reservations, 2, "case " .. index)
			end)
		end
	end)

	helpers.it("(install-hands) hands the installer the captured installation and version", function()
		verified({}, function(h)
			helpers.assert_eq(h.install(), true)
			helpers.assert_eq(h.manager.get_state(), "installing")
			helpers.assert_eq(h.install_request.context,
				{ kind = "standalone", install_root = "/owned/lib", parent = "/owned", wrapper = "/owned/bin" })
			helpers.assert_eq(h.install_request.expected_version, "v1.2.3")
			helpers.assert_eq(h.install_request.reservation ~= nil, true)
			h.paused = true
			helpers.assert_eq(h.execution(), true, "an accepted install outlives a later pause")
			helpers.assert_eq(h.install(), false)
			helpers.assert_eq(h.download(), false)
			helpers.assert_eq(h.manager.cancel_update(), true)
			helpers.assert_eq(h.installer.cancels, 0, "an accepted install is not cancelled")
			helpers.assert_eq(h.manager.set_channel("dev"), false)
			helpers.assert_eq(h.manager.clear_cached_release(), false)
			helpers.assert_eq(h.manager.init({}), false)
		end)
	end)
end)

helpers.describe("owned install outcome", function()
	helpers.it("(install-done) answers once after the installer ended and remembers the new launcher", function()
		verified({}, function(h)
			h.install()
			h.install_done(true, nil, "receipt")
			helpers.assert_eq({ #h.installed, h.manager.get_state() }, { 0, "installing" })
			h.install_done(false, "late")
			h.installer.ack()
			h.installer.ack()
			helpers.assert_eq(h.installed, { { true, nil, "receipt" } })
			helpers.assert_eq({ h.manager.get_state(), h.manager.installed_launcher(), h.manager.installed_root() },
				{ "idle", "/owned/bin", "/owned/lib" })
			helpers.assert_eq(h.install(), false, "the archive is spent")
		end)
	end)

	helpers.it("(install-failed) keeps the offer after a failed install", function()
		verified({}, function(h)
			h.install()
			h.install_done(false, "disk full")
			h.installer.ack()
			helpers.assert_eq(h.installed, { { false, "disk full", nil } })
			helpers.assert_eq({ h.manager.get_state(), h.manager.installed_launcher() }, { "available" })
			helpers.assert_eq(h.install(), true)
		end)
	end)

	helpers.it("(install-unknown) stays installing when the installer cannot be watched", function()
		local installs = {
			function() error("half started") end, function() return nil end,
			function(_, held) held.object.on_settled = function() return false end; return held.object end,
			function(_, held) held.object.on_settled = function() error("no") end; return held.object end,
			function(_, held) held.object.is_settled = nil; return held.object end,
		}
		for index, install in ipairs(installs) do
			verified({ install = install }, function(h)
				helpers.assert_eq(h.install(), false, "case " .. index)
				h.install_done(true)
				h.installer.ack()
				helpers.assert_eq({ #h.installed, h.manager.get_state() }, { 0, "installing" })
				helpers.assert_eq(h.install(), false)
				helpers.assert_eq(h.installs, 1)
			end)
		end
		verified({ install = function(_, held)
			held.object.on_settled = function() return false end
			return held.object
		end }, function(h)
			h.install()
			helpers.assert_eq(h.installer.cancels, 1)
		end)
	end)

	helpers.it("(install-probe) does not answer while the installer says it still runs", function()
		verified({}, function(h)
			h.install()
			h.install_done(true)
			for _, listener in ipairs(h.installer.listeners) do listener() end
			h.installer.probe = function() error("cannot tell") end
			h.installer.ack()
			helpers.assert_eq(#h.installed, 0)
		end)
	end)
end)

helpers.describe("verified archive disposal", function()
	helpers.it("(dispose-cancel) cancelling forgets the verified archive once it is gone", function()
		verified({}, function(h)
			helpers.assert_eq(h.manager.cancel_update(), false, "the file is not proven gone")
			h.closed = true
			helpers.assert_eq(h.manager.cancel_update(), true)
			helpers.assert_eq(h.manager.get_state(), "idle")
			helpers.assert_eq(h.install(), false)
		end)
	end)

	helpers.it("(dispose-channel) keeps the channel until the old archive is gone", function()
		verified({}, function(h)
			local wanted = h.manager.get_channel() == "dev" and "main" or "dev"
			helpers.assert_eq(h.manager.set_channel(wanted), false)
			helpers.assert_eq(h.manager.clear_cached_release(), false)
			helpers.assert_eq(h.persisted, 0)
			h.closed = true
			helpers.assert_eq(h.manager.set_channel(wanted), true)
			helpers.assert_eq({ h.manager.get_channel(), h.manager.get_state(), h.persisted }, { wanted, "idle", 1 })
			helpers.assert_eq(h.install(), false)
		end)
	end)

	helpers.it("(dispose-busy) waits for a running download before clearing", function()
		World.run({}, function(h)
			h.download()
			helpers.assert_eq(h.manager.clear_cached_release(), false)
			helpers.assert_eq(h.manager.set_channel(h.manager.get_channel() == "dev" and "main" or "dev"), false)
			helpers.assert_eq(h.persisted, 0)
			helpers.assert_eq(h.transfer.cancels, 1)
			helpers.assert_true(h.said("error Cached release cannot clear while updater ownership is live."))
			helpers.assert_eq(h.manager.init({}), false)
		end)
	end)

	helpers.it("(dispose-pathname) never installs an owned archive by its path", function()
		verified({}, function(h)
			helpers.assert_eq(h.manager.install_update("/verified/archive"), false)
			helpers.assert_eq(h.manager.install_release_archive("/verified/archive", "v1.2.3"), false)
			helpers.assert_eq(h.installs, 0)
		end)
	end)
end)
