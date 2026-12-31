--- tests/unit/updater/engine/check/test_manager_repeated_calls.lua

--- ==============================================================================
--- MODULE: Repeated And Nested Updater Calls (Linux)
--- DESCRIPTION:
--- An answer given twice, a call made from inside an installation or a removal,
--- and a folder sweep that fails: none publishes, installs or deletes too much.
--- ==============================================================================

local helpers = require("tests.helpers")
local Transport = require("tests.support.updater.release_transport")
local World = require("tests.support.updater.native_owner_world")

--- A transport whose operation keeps its listener apart, for the test to call.
local function unlistened()
	local listeners = {}
	local h = Transport.boot({ shape = { on_settled = function(_, listener)
		listeners[#listeners + 1] = listener
		return true
	end } })
	return h, listeners
end

helpers.describe("an answer announced twice", function()
	for name, start in pairs({
		list = function(h) return h.fetch() end,
		feed = function(h)
			local answers = {}
			h.manager._fetch_feed(function(...) answers[#answers + 1] = { ... } end)
			return answers
		end,
	}) do
		helpers.it("(repeat-" .. name .. ") waits for the end of the process, not for a second announcement", function()
			local h, listeners = unlistened()
			local answers = start(h)
			local request = h.last()
			request.callback()
			request.result, request.settled = { ok = true, status = 200, body = "[]" }, true
			request.callback()
			helpers.assert_eq(#answers, 0)
			listeners[1]()
			helpers.assert_eq(#answers, 1)
		end)
	end
end)

--- Verifies a real temporary file by its path alone, the installer answering through install.
local function with_archive(install, body)
	local path = os.tmpname()
	World.run({}, function(h)
		h.download()
		h.terminal(path)
		h.transfer.ack()
		require("updater.engine.installer").install = function() return install(h, path) end
		body(h, path)
	end)
	os.remove(path)
end

helpers.describe("a call made during another one", function()
	helpers.it("(cancel-installing) leaves the archive an installation is reading", function()
		local seen
		with_archive(function(h, path)
			local answer = h.manager.cancel_update()
			local handle = io.open(path, "r")
			if handle then handle:close() end
			seen = { answer, handle ~= nil, h.manager.get_state() }
			return true
		end, function(h, path)
			helpers.assert_eq(h.manager.install_release_archive(path, "v1.2.3"), true)
			helpers.assert_eq(seen, { true, true, "installing" })
		end)
	end)

	helpers.it("(install-transferring) installs no earlier archive while another one is transferred", function()
		local installs = 0
		with_archive(function() installs = installs + 1; return true end, function(h, path)
			helpers.assert_eq(h.download(), true)
			helpers.assert_eq(h.manager.install_release_archive(path, "v1.2.3"), false)
			helpers.assert_eq({ installs, h.manager.get_state() }, { 0, "downloading" })
		end)
	end)

	helpers.it("(retire-changed) transfers nothing for a release changed while the earlier archive is removed", function()
		World.run({ on_retire = function(h) h.release.tag = "v9" end }, function(h)
			h.verify()
			h.closed = true
			helpers.assert_eq(h.download(), false)
			helpers.assert_eq({ h.dispatches, h.answers[2][2] }, { 1, "previous native archive retirement refused" })
		end)
	end)
end)

helpers.describe("a refused or failing step", function()
	helpers.it("(execution-shape) answers nothing to a download whose permission is no function", function()
		World.run({}, function(h)
			helpers.assert_eq(h.download(nil, "yes"), false)
			helpers.assert_eq({ #h.answers, h.dispatches, h.manager.get_state() }, { 0, 0, "idle" })
		end)
	end)

	helpers.it("(sweep-failed) starts all the same and says the sweep failed", function()
		World.run({}, function(h)
			local Abandoned = require("updater.engine.archive_abandoned")
			local sweep = Abandoned.sweep
			Abandoned.sweep = function() error("the folder is gone", 0) end
			local passed, problem = pcall(h.manager.init, { config_path = "/nonexistent/config.toml" })
			Abandoned.sweep = sweep
			helpers.assert_true(passed, tostring(problem))
			helpers.assert_true(h.said("warn Abandoned archive sweep failed: the folder is gone"))
			h.manager.stop_background_checks()
		end)
	end)

	helpers.it("(sweep-quiet) says nothing of a sweep that worked", function()
		World.run({}, function(h) helpers.assert_true(not h.said("Abandoned archive sweep failed")) end)
	end)
end)
