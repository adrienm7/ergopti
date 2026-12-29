--- tests/unit/updater/ui/update_check/test_review_changelog.lua

--- ==============================================================================
--- MODULE: Versions Window Lineage Tests
--- DESCRIPTION:
--- A fetch, a failure owner, a release resolver and a restore hook that answer
--- out of contract, and the probes a page that left must not receive.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.updater.ui.update_check.changelog_world")

local CHUNK = '{"tag_name":"v1.0.0"}'

--- A callable table: not a function, yet pcall would run it.
local function callable(body)
	return setmetatable({}, { __call = function(_, ...) return body(...) end })
end

--- Counts the calls of one host method.
local function counted(world, name)
	local probe, count = world.host[name], { value = 0 }
	world.host[name] = function(...)
		count.value = count.value + 1
		return probe(...)
	end
	return count
end

--- Opens the page on a fetched list and creates the install session.
local function installing(world)
	world.daemon.restart_after_update = function() return true end
	world.host.get_daemon_state = function() return world.daemon end
	world.send("ready")
	world.respond(200, World.list("v1.0.0"))
	world.send({ action = "install_release", tag = "v1.0.0" })
	return world.ports
end

helpers.describe("versions window fetch of a page that left", function()
	helpers.it("probes no document for the answer of a superseded fetch", function()
		World.with(function(world)
			world.send("ready")
			world.bridge.start_fetch("dev")
			local probes = counted(world, "document_owner_current")
			world.respond(500, "", nil, 1)
			helpers.assert_eq(probes.value, 0)
		end)
	end)

	helpers.it("requests nothing through a document probe that is no longer a function", function()
		World.with(function(world)
			world.send("ready")
			local before = #world.requests
			world.host.document_owner_current = callable(function() return true end)
			world.bridge.start_fetch("dev")
			helpers.assert_eq(#world.requests, before)
		end)
	end)

	helpers.it("keeps the list of the fetch that replaced a failed one", function()
		World.with(function(world)
			world.daemon.restart_after_update = function() return true end
			world.send("ready")
			world.on_log = function(line)
				if not line:find("Release fetch ended", 1, true) then return end
				world.on_log = nil
				world.bridge.start_fetch("dev")
				world.respond(200, World.list("v1.0.0"))
			end
			world.respond(500, "", nil, 1)
			world.respond(500, "", nil, 2)
			helpers.assert_nil(world.send({ action = "install_release", tag = "v1.0.0" }))
			helpers.assert_eq(#world.installed, 1)
		end)
	end)
end)

helpers.describe("versions window failure owner", function()
	helpers.it("is refused without a probe while it lacks a part", function()
		for _, part in ipairs({ "pause", "document", "state" }) do
			World.with(function(world)
				local ports = installing(world)
				local owner = ports.failure_owner()
				owner[part] = nil
				if part == "pause" then world.daemon.is_paused = nil end
				local probes = counted(world, "current_epoch")
				helpers.assert_eq(ports.failure_current(owner), false, part)
				helpers.assert_eq(probes.value, 0, part)
			end)
		end
		World.with(function(world)
			helpers.assert_eq(installing(world).failure_current(nil), false)
		end)
	end)

	helpers.it("takes no asset from the value a resolver raised", function()
		World.with(function(world)
			local ports = installing(world)
			world.manager.release_record = function()
				error({ tag = "v1.0.0", download_url = "https://x.invalid/a", checksum_url = "https://x.invalid/s" })
			end
			local owner = ports.failure_owner()
			helpers.assert_true(ports.accept_execution(owner, CHUNK))
			helpers.assert_nil(ports.resolve_asset(CHUNK, owner))
		end)
	end)
end)

helpers.describe("versions window restore", function()
	helpers.it("promises no restart from a hook that is not a function", function()
		World.with(function(world)
			local runs = 0
			world.daemon.restart = callable(function() runs = runs + 1; return true end)
			world.backup = { restore = function() return true end,
				create = function() end, latest = function() end }
			world.send("ready")
			local answer = world.send({ action = "restore_backup", id = "1" })
			helpers.assert_eq(answer.phase, "failed")
			helpers.assert_eq(runs, 0)
		end)
	end)
end)
