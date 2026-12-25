--- tests/unit/updater/engine/install/test_release_install_steps.lua

--- ==============================================================================
--- MODULE: Versions Window Install Steps
--- DESCRIPTION:
--- Each step of an install the user clicked runs only after the one before it
--- succeeded, and the page and the log are told where it stopped and why.
--- ==============================================================================

local helpers = require("tests.helpers")
local Install = helpers.load_module("updater.engine.release_install")
local World = require("tests.support.updater.install_session")
local world = World.world

local function failed(reason, tag) return { tag = tag or "v2", phase = "failed", reason_key = reason } end

helpers.describe("install session construction", function()
	helpers.it("(versions-install) refuses a missing or odd port by name", function()
		local ports = world().ports
		local function refused(changed, value, text)
			local given = {}
			for name, port in pairs(ports) do given[name] = port end
			given[changed] = value
			local ok, reason = pcall(Install.new, given)
			helpers.assert_eq(ok, false, changed)
			helpers.assert_contains(reason, text)
		end
		for _, name in ipairs({ "blocked", "find_release", "backup", "resolve_asset", "download", "restart", "report" }) do
			refused(name, 7, "release_install needs the " .. name .. " port")
		end
		refused("install", 7, "sync install port is invalid")
		refused("install_async", 7, "async install port is invalid")
		refused("install", nil, "needs an install or async install port")
		refused("accept_execution", 7, "execution admission port is invalid")
		refused("logger", 7, "release_install needs a logger")
		local ok, reason = pcall(Install.new, 7)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "release_install needs its ports")
	end)

	helpers.it("(versions-install) logs under its own name when the host gives none", function()
		local w = world({ log = false })
		w.session.install(nil)
		helpers.assert_contains(w.logs[1], "error release_install ")
	end)

	helpers.it("(versions-install) names each stop with the page's key", function()
		helpers.assert_eq({ Install.REASON.unexpected, Install.REASON.download, Install.REASON.install },
			{ "changelog_window.install_error_unexpected", "changelog_window.install_error_download",
				"changelog_window.install_error_install" })
		helpers.assert_eq({ Install.download_reason("signature"), Install.download_reason("signature", true),
			Install.download_reason("verify"), Install.download_reason("verify", true), Install.download_reason("download", true) },
			{ Install.REASON.signature, Install.REASON.feed_signature, Install.REASON.verify,
				Install.REASON.feed_signature, Install.REASON.download })
	end)
end)

helpers.describe("install sequence", function()
	helpers.it("(versions-install) backs up, downloads, installs and restarts", function()
		local w = world()
		helpers.assert_eq(w.run(), true)
		helpers.assert_eq(table.concat(w.calls, " "), "blocked backup resolve download install restart")
		helpers.assert_eq(w.phases(), "backing_up downloading installing restarting")
		for index = 2, 4 do helpers.assert_eq(w.reports[index].backup_path, "/backup") end
		helpers.assert_true(w.said("start tag Installing v2 from the Versions window (channel main)"))
		helpers.assert_true(w.said("success tag Release v2 installed; restarting on it."))
	end)

	helpers.it("(versions-install) refuses a request without a tag", function()
		for _, tag in ipairs({ 7, "" }) do
			local w = world()
			helpers.assert_eq(w.session.install(tag), false)
			helpers.assert_eq({ #w.reports, #w.calls }, { 0, 0 })
			helpers.assert_true(w.said("error tag Refused an install request without a release tag."))
		end
	end)

	helpers.it("(versions-install) refuses a second install while one runs, on its owner", function()
		local w = world({ failure_owner = function() return "owner-1" end })
		w.session.install("v2")
		helpers.assert_eq(w.session.busy(), true)
		helpers.assert_eq(w.session.install("v3"), false)
		helpers.assert_eq({ w.last(), w.owners[#w.reports] }, { failed(Install.REASON.busy, "v3"), "owner-1" })
		helpers.assert_true(w.said("warn tag Refused to install v3 while v2 is being installed."))
		helpers.assert_eq(w.count("backup"), 1)
	end)

	helpers.it("(versions-install) refuses a build that cannot install", function()
		local w = world({ blocked = function() return "source_run" end })
		helpers.assert_eq(w.session.install("v2"), false)
		helpers.assert_eq({ w.last(), w.count("backup") }, { failed(Install.REASON.unexpected), 0 })
		helpers.assert_true(w.said("error tag Refused to install v2: this build cannot install a release (source_run)."))
	end)

	helpers.it("(versions-install) says why the clicked release cannot be installed", function()
		for _, case in ipairs({
			{ Install.REASON.no_details, "warn tag Refused to install v2: the window's list came from the Atom feed" },
			{ Install.REASON.system, "warn tag Refused to install v2: it needs a newer system than this one." },
			{ Install.REASON.feed_not_newest, "warn tag Refused to install v2: from the Atom feed only" },
			{ nil, "error tag Refused to install v2: it is not in the release list", Install.REASON.unknown_release },
		}) do
			local w = world({ find_release = function() return nil, case[1] end })
			helpers.assert_eq(w.session.install("v2"), false)
			helpers.assert_eq(w.last(), failed(case[3] or case[1]))
			helpers.assert_true(w.said(case[2]), case[2])
			helpers.assert_eq(w.count("backup"), 0)
		end
	end)

	helpers.it("(versions-install) downloads nothing without a backup", function()
		for _, case in ipairs({ { function() return nil, "disk full" end, "disk full" },
			{ function() error("read only") end, "read only" } }) do
			local w = world({ backup = case[1] })
			helpers.assert_eq(w.session.install("v2"), false)
			helpers.assert_eq(w.last(), failed(Install.REASON.backup))
			helpers.assert_eq({ w.count("resolve"), w.count("download"), w.session.busy() }, { 0, 0, false })
			helpers.assert_true(w.said("error tag Install of v2 refused: the configuration backup failed"))
			helpers.assert_true(w.said(case[2]), case[2])
		end
	end)

	helpers.it("(versions-install) stops without this system's asset, keeping the backup", function()
		for _, case in ipairs({ { function() return nil end, Install.REASON.no_asset, "has no asset for this system" },
			{ function() error("bad list") end, Install.REASON.unexpected, "the release asset resolver failed" } }) do
			local w = world({ resolve_asset = case[1] })
			helpers.assert_eq(w.session.install("v2"), false)
			helpers.assert_eq({ w.last().reason_key, w.last().backup_path, w.count("download") }, { case[2], "/backup", 0 })
			helpers.assert_true(w.said(case[3]), case[3])
		end
	end)
end)

helpers.describe("install download", function()
	helpers.it("(versions-download) a download that cannot start fails and ignores what follows", function()
		for _, case in ipairs({ { false, "(refused)" }, { "raise", "no socket" } }) do
			local done, progress
			local w = world({ download = function(_, _, on_done, _, on_progress)
				done, progress = on_done, on_progress
				on_done("/early")
				if case[1] == "raise" then error("no socket") end
				return false
			end })
			helpers.assert_eq(w.session.install("v2"), false)
			local shown = #w.reports
			done("/late")
			progress(1, 2)
			helpers.assert_eq({ w.last().reason_key, #w.reports, w.count("install") }, { Install.REASON.download, shown, 0 })
			helpers.assert_true(w.said("the download could not start"))
			helpers.assert_true(w.said(case[2]), case[2])
		end
	end)

	helpers.it("(versions-download) a failed or unverified download installs nothing", function()
		for _, case in ipairs({ { Install.REASON.verify, Install.REASON.verify, "digest differs" },
			{ Install.REASON.signature, Install.REASON.signature }, { Install.REASON.feed_signature, Install.REASON.feed_signature },
			{ Install.REASON.install, Install.REASON.download }, { "odd", Install.REASON.download } }) do
			local w = world()
			w.run("v2", nil, case[1], case[3])
			helpers.assert_eq({ w.last().reason_key, w.count("install") }, { case[2], 0 })
			helpers.assert_true(w.said("error tag Install of v2 stopped before installing: " .. (case[3] or case[1])))
		end
	end)

	helpers.it("(versions-download) the first outcome of a download wins", function()
		local w = world({ download = function(_, _, done)
			done("/file")
			done(nil, "late")
			return true
		end })
		helpers.assert_eq(w.session.install("v2"), true)
		helpers.assert_eq(w.phases(), "backing_up downloading installing restarting")
		local again = world()
		again.run()
		again.done(nil, "late")
		helpers.assert_eq(again.phases(), "backing_up downloading installing restarting")
	end)

	helpers.it("(versions-progress) the page counts whole received bytes until the download ends", function()
		local w = world()
		w.session.install("v2")
		local shown = #w.reports
		for _, done in ipairs({ -1, 0.5, "1" }) do w.progress(done, 10) end
		helpers.assert_eq(#w.reports, shown)
		w.progress(3, 4)
		helpers.assert_eq(w.last().bytes_done, 3)
		w.progress(0, 1)
		helpers.assert_eq(w.last(), { tag = "v2", phase = "downloading", backup_path = "/backup", bytes_done = 0,
			bytes_total = 1 })
		for _, total in ipairs({ 0, -1, 1.5, "9" }) do
			w.progress(2, total)
			helpers.assert_eq({ w.last().bytes_done, w.last().bytes_total }, { 2 }, tostring(total))
		end
		w.done("/file")
		shown = #w.reports
		w.progress(3, 4)
		helpers.assert_eq(#w.reports, shown)
	end)
end)

helpers.describe("install step", function()
	helpers.it("(versions-install-step) a refused install restarts nothing", function()
		for _, case in ipairs({ { function() return false, Install.REASON.signature, "bad seal" end,
			Install.REASON.signature, "bad seal" },
			{ function() return false, "odd" end, Install.REASON.unexpected, "odd" },
			{ function() return "yes" end, Install.REASON.install, "failed" },
			{ function() error("no space") end, Install.REASON.install, "no space" } }) do
			local w = world({ install = case[1] })
			w.run()
			helpers.assert_eq({ w.last().reason_key, w.count("restart"), w.session.busy() }, { case[2], 0, false })
			helpers.assert_true(w.said("error tag Install of v2 failed:"))
			helpers.assert_true(w.said(case[3]), case[3])
		end
	end)

	helpers.it("(versions-install-async) restarts only on the completion of an admitted install", function()
		local complete
		local w = world({ install = false, install_async = function(_, _, _, done) complete = done; return true end })
		w.run()
		helpers.assert_eq({ w.last().phase, w.count("restart") }, { "installing", 0 })
		complete(true)
		complete(false, "late")
		helpers.assert_eq({ w.last().phase, w.count("restart") }, { "restarting", 1 })
	end)

	helpers.it("(versions-install-async) an immediate completion counts once the install is admitted", function()
		local w = world({ install = false, install_async = function(_, _, _, done)
			done(false, Install.REASON.download, "why", World.RECEIPT)
			done(true)
			return true
		end })
		w.ports.failure_contract = function() return World.contract(w) end
		w.run()
		helpers.assert_eq({ w.last().reason_key, w.count("restart") }, { Install.REASON.download, 0 })
		helpers.assert_eq(w.receipts, { World.RECEIPT })
		helpers.assert_true(w.said("error tag Install of v2 failed: why."))
	end)

	helpers.it("(versions-install-async) a refused admission installs nothing, whatever it completed", function()
		for _, case in ipairs({ { false, "failed: refused." }, { "raise", "no worker" } }) do
			local complete
			local w = world({ install = false, install_async = function(_, _, _, done)
				complete = done
				done(true)
				if case[1] == "raise" then error("no worker") end
				return false
			end })
			w.run()
			local shown = #w.reports
			complete(true)
			helpers.assert_eq({ w.last().reason_key, w.count("restart"), #w.reports }, { Install.REASON.install, 0, shown })
			helpers.assert_true(w.said(case[2]), case[2])
		end
	end)
end)
