--- tests/unit/updater/ui/update_check/test_changelog_guards.lua

--- ==============================================================================
--- MODULE: Versions Window Guard Tests
--- DESCRIPTION:
--- A page that changes while a fetch or an acceptance is under way, what a
--- reset forgets, and the reasons given for unusable release sources.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.changelog_world")

local CHUNK = '{"tag_name":"v1.0.0"}'
local WRITER = "core.text.engine.toml_codec.writer"

--- Retires the page at the first log line holding the text.
local function leave_at(world, text)
	world.on_log = function(line)
		if line:find(text, 1, true) then
			world.on_log = nil
			world.document.current = false
		end
	end
end

helpers.describe("versions window fetch under a changing page", function()
	helpers.it("stops at the step during which its page left", function()
		for _, text in ipairs({ "Fetching releases", "Changelog UI ready" }) do
			World.with(function(world)
				leave_at(world, text)
				world.send("ready")
				helpers.assert_eq(#world.requests, 0, text)
				helpers.assert_eq(#world.pushes, 0, text)
				if text == "Changelog UI ready" then
					helpers.assert_nil(world.logged("start", "Fetching releases"))
				end
			end)
		end
		World.with(function(world)
			leave_at(world, "Fetching releases")
			world.send("ready")
			world.document.current = true
			leave_at(world, "Fetching releases")
			helpers.assert_eq(world.bridge.start_fetch("dev"), 2)
		end)
	end)

	helpers.it("says nothing to a page that left while a channel was refused", function()
		World.with(function(world)
			world.send("ready")
			leave_at(world, "Refused a release fetch")
			world.bridge.start_fetch("nightly")
			helpers.assert_eq(#world.pushes, 0)
		end)
	end)

	helpers.it("publishes nothing when the page leaves as the answer is logged", function()
		for _, case in ipairs({
			{ "served by the GitHub API", 200, "Discarded a superseded release fetch (generation 1)." },
			{ "Releases fetched from", 200 },
		}) do
			World.with(function(world)
				world.send("ready")
				leave_at(world, case[1])
				world.respond(case[2], World.list("v1.0.0"))
				helpers.assert_eq(#world.pushes, 0, case[1])
				if case[3] then helpers.assert_true(world.logged("debug", case[3]) ~= nil) end
				world.document.current = true
				helpers.assert_eq(world.send({ action = "install_release", tag = "v1.0.0" }).phase, "failed")
			end)
		end
		World.with(function(world)
			world.send("ready")
			leave_at(world, "Release fetch ended")
			world.respond(500, "")
			world.respond(500, "")
			helpers.assert_eq(#world.pushes, 0)
		end)
	end)

	helpers.it("reads the release sources once", function()
		World.with(function(world)
			local real, reads = require(WRITER), 0
			local restore = helpers.keep_loaded({ WRITER })
			package.loaded[WRITER] = { read_classified = function(path)
				reads = reads + 1
				return real.read_classified(path)
			end }
			world.send("ready")
			world.send("refresh")
			restore()
			helpers.assert_eq(reads, 1)
		end)
	end)
end)

helpers.describe("versions window fetch under a changing page, part 2", function()
	helpers.it("gives the resolver's reason for unusable sources", function()
		World.with(function(world)
			local restore = helpers.keep_loaded({ WRITER })
			package.loaded[WRITER] = { read_classified = function() return "{}", "ok" end }
			world.send("ready")
			restore()
			helpers.assert_true(world.logged("error",
				"Release sources unavailable: updater defaults declare no valid github.owner/github.repo.") ~= nil)
		end)
	end)
end)

--- Runs `act` with the read's number at each read of the page's document.
local function on_document_read(world, act)
	local asked, real = { count = 0 }, world.host.document_owner_current
	world.host.document_owner_current = function(owner)
		asked.count = asked.count + 1
		act(asked.count)
		return real(owner)
	end
	return asked
end

local function listed(world)
	world.send("ready")
	world.respond(200, World.list("v1.0.0"))
	world.send({ action = "install_release", tag = "v1.0.0" })
	world.resolve = function() end
	world.manager.release_record = world.resolve
	return world.ports
end

helpers.describe("versions window owners", function()
	helpers.it("asks for no document of a page already gone", function()
		World.with(function(world)
			local ports = listed(world)
			local owner = ports.acceptance_owner()
			local asked = on_document_read(world, function() end)
			world.epoch = 4
			helpers.assert_eq(ports.acceptance_current(owner), false)
			helpers.assert_eq(asked.count, 0)
		end)
	end)

	helpers.it("leaves nothing admitted when the consent goes during admission", function()
		for at = 1, 4 do
			World.with(function(world)
				local ports = listed(world)
				local owner = ports.acceptance_owner()
				local asked = on_document_read(world, function(count) world.epoch = count == at and 4 or 3 end)
				local admitted = ports.accept_execution(owner, CHUNK)
				helpers.assert_eq(admitted, asked.count < at, "read " .. at)
				world.epoch, at = 3, 0
				if not admitted then
					helpers.assert_eq(ports.accept_execution(owner, CHUNK), true)
				end
			end)
		end
	end)

	helpers.it("admits nothing when the record port changes after it was captured", function()
		World.with(function(world)
			local ports = listed(world)
			local owner = ports.acceptance_owner()
			on_document_read(world, function(count)
				if count == 2 then world.manager.release_record = function() end end
			end)
			helpers.assert_eq(ports.accept_execution(owner, CHUNK), false)
		end)
	end)

	helpers.it("keeps the daemon state through a message without one", function()
		World.with(function(world)
			local ports = listed(world)
			world.bridge.on_message("hello", "text", world.context())
			helpers.assert_eq(ports.acceptance_owner().state, world.daemon)
			helpers.assert_eq(world.retired, 0, "an unknown word closes nothing")
			helpers.assert_nil(world.logged("info", "Changelog close requested."))
		end)
	end)
end)

helpers.describe("versions window owners, part 2", function()
	helpers.it("a reset forgets the page, its list, session, daemon and backup", function()
		World.with(function(world)
			local told = 0
			listed(world)
			world.bridge.set_pending_install_observer(function() told = told + 1 end)
			local get = world.bridge._http_get
			world.bridge._reset()
			helpers.assert_nil(world.bridge._config_backup)
			world.bridge._http_get = get
			local requests = #world.requests
			world.bridge.start_fetch("dev")
			helpers.assert_eq(#world.requests, requests, "no page asked since")
			world.bridge._config_backup = { owner = function() return nil end }
			helpers.assert_eq(world.send({ action = "install_release", tag = "v1.0.0" }, "none").phase, "failed")
			world.send({ action = "complete_install_restart" }, "none")
			helpers.assert_eq(world.restarts, 0)
			world.send({ action = "restore_backup" }, "none")
			helpers.assert_nil(world.ports.acceptance_owner())
			world.ports.pending_changed()
			helpers.assert_eq(told, 0)
			helpers.assert_eq(#world.created, 2)
		end)
	end)

	helpers.it("names what an observer must be", function()
		World.with(function(world)
			local ok, err = pcall(world.bridge.set_pending_install_observer, 4)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("the held-install observer must be a function", 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("versions window default ports without an answer", function()
	helpers.it("answers a request the adapter ends without a result", function()
		World.with(function(world)
			world.bridge._reset()
			local answered = 0
			package.loaded["core.network.adapters.http_client"] = { get = function(_, _, _, callback) callback() end }
			world.bridge._http_get("https://x.invalid/a", {}, 1, function() answered = answered + 1 end)
			helpers.assert_eq(answered, 1)
		end)
	end)

	helpers.it("sends an unowned payload to the window, not to a document", function()
		World.with(function(world)
			world.bridge._reset()
			local owned = 0
			world.host.eval_owned_js = function() owned = owned + 1; return true end
			helpers.assert_eq(world.bridge._push({ action = "releases" }), true)
			helpers.assert_eq(owned, 0)
			helpers.assert_eq(#world.scripts, 1)
		end)
	end)
end)

helpers.describe("versions window fetch numbers and reach", function()
	helpers.it("numbers a fetch that reaches the page, or that cannot read its sources", function()
		World.with(function(world)
			world.send("ready")
			helpers.assert_eq(world.bridge.start_fetch("dev"), 2)
			world.bridge._reset()
			world.bridge._push, world.bridge._http_get = function() return true end, function() end
			local restore = helpers.keep_loaded({ WRITER })
			package.loaded[WRITER] = { read_classified = function() return nil, "missing" end }
			world.send({ action = "complete_install_restart" })
			local number = world.bridge.start_fetch("dev")
			restore()
			helpers.assert_eq(number, 1)
		end)
	end)

	helpers.it("starts nothing when the page leaves while the sources are read", function()
		World.with(function(world)
			local real = require(WRITER)
			local restore = helpers.keep_loaded({ WRITER })
			package.loaded[WRITER] = { read_classified = function(path)
				world.document.current = false
				return real.read_classified(path)
			end }
			world.send({ action = "complete_install_restart" })
			local number = world.bridge.start_fetch("dev")
			restore()
			helpers.assert_eq(number, 1)
			helpers.assert_nil(world.logged("start", "Fetching releases"))
		end)
	end)

	helpers.it("keeps the shown list when the page is not current", function()
		World.with(function(world)
			world.send("ready")
			world.respond(200, World.list("v1.0.0"))
			world.document.current = false
			world.bridge.start_fetch("dev")
			world.document.current = true
			helpers.assert_nil(world.send({ action = "install_release", tag = "v1.0.0" }))
			helpers.assert_eq(#world.installed, 1)
		end)
	end)

	helpers.it("asks no feed and judges no answer for a page that left", function()
		World.with(function(world)
			world.send("ready")
			leave_at(world, "trying the Atom feed")
			world.respond(500, "")
			helpers.assert_eq(#world.requests, 1)
		end)
		World.with(function(world)
			world.send("ready")
			world.document.current = false
			world.respond(500, "")
			helpers.assert_nil(world.logged("info", "GitHub API release list failed"))
		end)
	end)
end)
