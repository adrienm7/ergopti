--- tests/unit/updater/engine/check/test_manager_b_native_edges.lua

--- ==============================================================================
--- MODULE: Edges of an Owned Transfer (Linux)
--- DESCRIPTION:
--- A transfer that publishes no file object, fails while publishing, cannot be
--- watched or cannot be built at all leaves nothing half owned behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.updater.native_owner_world")

local ARCHIVE = "/verified/archive"

--- Runs body with the archive component counted each time it is asked for.
local function counting_component(change, body)
	World.run({}, function(h)
		local real = package.loaded["updater.engine.archive_output"]
		local made = { 0 }
		package.loaded["updater.engine.archive_output"] = { native_artifact = function(name)
			made[1] = made[1] + 1
			return real.native_artifact(name)
		end }
		change()
		body(h, made)
	end)
end

helpers.describe("transfer answers without a file object", function()
	helpers.it("(edge-unbranded) owns no artifact for a failure or a bare path", function()
		for index, path in ipairs({ false, ARCHIVE }) do
			World.run({}, function(h)
				h.download()
				h.terminal(path or nil, not path and "offline" or nil, "download")
				h.transfer.ack()
				helpers.assert_eq(h.manager.cancel_update(), true, "case " .. index)
				helpers.assert_eq(h.retired, 0)
			end)
		end
	end)

	helpers.it("(edge-signal-once) does not signal a canceled transfer again when publication fails", function()
		World.run({}, function(h)
			h.download()
			h.manager.cancel_update()
			setmetatable(h.lines, { __newindex = function() error("the log is gone") end })
			h.terminal(nil, "stopped", "download")
			h.transfer.ack()
			setmetatable(h.lines, nil)
			helpers.assert_eq(h.transfer.cancels, 1)
		end)
	end)

	helpers.it("(edge-unwatched-cancel) cancels a transfer it cannot watch without raising", function()
		World.run({ start = function(_, held) held.object.on_settled = nil; return held.object end }, function(h)
			h.download()
			helpers.assert_eq(h.manager.cancel_update(), true)
		end)
	end)
end)

helpers.describe("component that cannot be built", function()
	helpers.it("(edge-no-allocation) asks for no artifact when a part is missing", function()
		local changes = {
			transfer = function() package.loaded["updater.engine.archive_transfer"] = {} end,
			clock = function() package.loaded["core.logger.engine.monotonic"] = { backend = function() return "luv.hrtime" end } end,
			coarse = function()
				package.loaded["core.logger.engine.monotonic"] = { has_hires = function() return false end,
					backend = function() return "luv.hrtime" end }
			end,
		}
		for name, change in pairs(changes) do
			counting_component(change, function(h, made)
				helpers.assert_eq(h.download(), false, name)
				helpers.assert_eq(made[1], 0, name)
			end)
		end
	end)

	helpers.it("(edge-next) accepts a new download once the component is back", function()
		counting_component(function() end, function(h)
			local transfer = package.loaded["updater.engine.archive_transfer"]
			package.loaded["updater.engine.archive_transfer"] = {}
			helpers.assert_eq(h.download(), false)
			package.loaded["updater.engine.archive_transfer"] = transfer
			helpers.assert_eq(h.download(), true)
		end)
	end)

	helpers.it("(edge-module-path) resolves the installation from its own source file", function()
		World.run({}, function(h)
			local given
			require("updater.engine.installer").resolve = function(path) given = path; return { kind = "standalone" } end
			h.manager.installation_kind()
			helpers.assert_true(given:match("updater/engine/manager%.lua$") ~= nil, given)
			helpers.assert_true(given:sub(1, 1) ~= "@")
		end)
	end)
end)
