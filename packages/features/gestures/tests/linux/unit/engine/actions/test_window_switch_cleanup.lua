--- tests/unit/gestures/engine/actions/test_window_switch_cleanup.lua

--- ==============================================================================
--- MODULE: Window Switch Cleanup Debt
--- DESCRIPTION:
--- A switch is over only once its private folder is gone: a refused removal or
--- close keeps it pending and is retried, and nothing that is not the file or
--- descriptor it created is ever removed or closed.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.unit.gestures.engine.actions.window_switch_parent_rig")

local function pending(rig)
	helpers.assert_eq(rig.results, {})
	helpers.assert_true(rig.owner.has_pending())
end

local function ended(rig, value)
	helpers.assert_eq(rig.results, { value })
	helpers.assert_eq(rig.owner.has_pending(), false)
	helpers.assert_true(rig.cleared(), "the transport folder is left behind")
end

--- A switch that failed while its snapshot child ran, under one refusing call.
local function failing(change, body)
	Rig.with(nil, function(rig)
		helpers.assert_true(rig.run())
		change(rig)
		rig.finish(1, 1)
		body(rig)
	end)
end

helpers.describe("Window switch: removing its folder", function()
	--- Refuses a call on one path until `rig.fs.hooks` is cleared.
	local function refuse(rig, name, wanted, answer)
		rig.fs.hooks[name] = function(call, path, ...)
			if path == wanted then return answer() end
			return call(path, ...)
		end
	end

	for _, case in ipairs({
		{ "a file removal is refused", "fs_unlink", "request", function() return false end },
		{ "a file removal answers something else than true", "fs_unlink", "request", function() return 0 end },
		{ "a file removal raises", "fs_unlink", "request", function() error("controlled unlink") end },
		{ "a file cannot be inspected", "fs_lstat", "request", function() return nil end },
		{ "a file inspection raises", "fs_lstat", "request", function() error("controlled lstat") end },
		{ "the folder removal is refused", "fs_rmdir", nil, function() return false end },
		{ "the folder removal answers something else than true", "fs_rmdir", nil, function() return 0 end },
		{ "the folder removal raises", "fs_rmdir", nil, function() error("controlled rmdir") end },
		{ "the folder cannot be inspected", "fs_lstat", nil, function() return nil end },
		{ "the folder inspection raises", "fs_lstat", nil, function() error("controlled lstat") end },
	}) do
		helpers.it("stays pending and retries when " .. case[1], function()
			failing(function(rig)
				refuse(rig, case[2], case[3] and rig.path(case[3]) or Rig.DIRECTORY, case[4])
			end, function(rig)
				pending(rig)
				rig.tick()
				pending(rig)
				rig.fs.hooks[case[2]] = nil
				rig.tick()
				ended(rig, false)
			end)
		end)
	end

	for _, target in ipairs({ "file", "folder" }) do
		for _, field in ipairs({ "dev", "ino", "type" }) do
			helpers.it("leaves alone a " .. target .. " whose " .. field .. " is no longer its own", function()
				local path, node, kept
				failing(function(rig)
					path = target == "file" and rig.path("request") or Rig.DIRECTORY
					node = rig.fs.nodes[path]
					kept = node[field]
					node[field] = field == "type" and "link" or node[field] + 1000
				end, function(rig)
					pending(rig)
					helpers.assert_true(rig.fs.nodes[path] == node, "a foreign path was removed")
					node[field] = kept
					rig.tick()
					ended(rig, false)
				end)
			end)
		end
	end
end)

helpers.describe("Window switch: a switch whose folder is slow to go", function()
	helpers.it("keeps the folder of a successful switch pending until it is gone", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.finish(1)
			rig.fs.hooks.fs_rmdir = function() return false end
			rig.finish(2)
			pending(rig)
			rig.fs.hooks.fs_rmdir = nil
			rig.tick()
			ended(rig, true)
		end)
	end)

	helpers.it("judges the acknowledgment once, however often the removal is retried", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.finish(1)
			rig.fs.hooks.fs_rmdir = function() return false end
			rig.outputs.focus = "nonsense\n"
			rig.finish(2)
			rig.fs.hooks.fs_rmdir = nil
			rig.tick()
			ended(rig, true)
		end)
	end)

	helpers.it("reports a failure once a switch revoked during cleanup is removed", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.finish(1)
			rig.fs.hooks.fs_rmdir = function() return false end
			rig.finish(2)
			rig.allowed = false
			rig.fs.hooks.fs_rmdir = nil
			rig.tick()
			ended(rig, false)
		end)
	end)

	helpers.it("removes the folder of a focus child canceled after it recorded", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.finish(1)
			rig.owner.stop()
			rig.finish(2)
			ended(rig, false)
		end)
	end)
end)

helpers.describe("Window switch: closing what it created", function()
	--- Refuses the first creation's descriptor, then lets a stop retry.
	local function creation(name, answer, restore)
		Rig.with(nil, function(rig)
			rig.fs.hooks[name] = answer
			helpers.assert_eq(rig.run(), false)
			pending(rig)
			helpers.assert_eq(rig.fs.held(), 1)
			helpers.assert_eq(rig.owner.stop(), false)
			pending(rig)
			rig.fs.hooks[name] = nil
			if restore then restore(rig) end
			rig.owner.stop()
			ended(rig, false)
		end)
	end

	for _, case in ipairs({
		{ "is refused", function() return false end },
		{ "answers something else than true", function() return 0 end },
		{ "raises", function() error("controlled close") end },
	}) do
		helpers.it("retries at the next stop when a close " .. case[1], function()
			creation("fs_close", case[2])
		end)
	end

	for _, case in ipairs({
		{ "raises", function() error("controlled fstat") end },
		{ "answers no table", function() return false end },
	}) do
		helpers.it("closes nothing while its descriptor inspection " .. case[1], function()
			Rig.with(nil, function(rig)
				local calls = 0
				rig.fs.hooks.fs_fstat = function(call, fd)
					calls = calls + 1
					if calls == 1 then return call(fd) end
					return case[2]()
				end
				helpers.assert_eq(rig.run(), false)
				helpers.assert_eq(rig.fs.count("fs_close"), 0)
				pending(rig)
				rig.fs.hooks.fs_fstat = nil
				rig.owner.stop()
				ended(rig, false)
			end)
		end)
	end

	for _, field in ipairs({ "dev", "ino" }) do
		helpers.it("never closes a descriptor whose " .. field .. " is no longer its own", function()
			Rig.with(nil, function(rig)
				local calls = 0
				rig.fs.hooks.fs_fstat = function(call, fd)
					local stat = call(fd)
					calls = calls + 1
					if calls > 1 then stat[field] = stat[field] + 1 end
					return stat
				end
				helpers.assert_eq(rig.run(), false)
				rig.owner.stop()
				helpers.assert_eq(rig.fs.count("fs_close"), 0)
				pending(rig)
				rig.fs.hooks.fs_fstat = nil
				rig.owner.stop()
				ended(rig, false)
			end)
		end)
	end
end)

helpers.describe("Window switch: descriptors it still holds", function()
	-- A descriptor first inspected only at cleanup keeps the identity it showed then.
	for _, field in ipairs({ "dev", "ino", "type" }) do
		helpers.it("holds a late-inspected descriptor to its first " .. field, function()
			Rig.with(nil, function(rig)
				rig.fs.hooks.fs_fstat = function() return nil end
				rig.fs.hooks.fs_close = function() return false end
				helpers.assert_eq(rig.run(), false)
				rig.fs.hooks.fs_fstat = nil
				rig.owner.stop()
				local closes = rig.fs.count("fs_close")
				helpers.assert_eq(closes, 1)
				rig.fs.hooks.fs_close = nil
				rig.fs.hooks.fs_fstat = function(call, fd)
					local stat = call(fd)
					stat[field] = field == "type" and "fifo" or stat[field] + 1
					return stat
				end
				rig.owner.stop()
				helpers.assert_eq(rig.fs.count("fs_close"), closes)
				rig.fs.hooks.fs_fstat = nil
				rig.owner.stop()
				helpers.assert_eq(rig.fs.held(), 0)
			end)
		end)
	end

	helpers.it("closes the descriptor of a record before reading it again", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.finish(1)
			rig.node("request").bytes = "READY 1\n"
			rig.fs.hooks.fs_close = function() return false end
			rig.tick()
			helpers.assert_eq(rig.fs.held(), 1)
			local opens = #rig.fs.opens
			rig.finish(2)
			helpers.assert_eq(#rig.fs.opens, opens)
			pending(rig)
			rig.fs.hooks.fs_close = nil
			rig.tick()
			ended(rig, false)
		end)
	end)

	helpers.it("writes no permit while an earlier permit descriptor is still held", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.finish(1)
			rig.node("request").bytes = "READY 1\n"
			local reads = 0
			rig.fs.hooks.fs_close = function(call, fd)
				reads = reads + 1
				if reads > 1 then return false end
				return call(fd)
			end
			rig.tick()
			helpers.assert_eq(rig.fs.held(), 1)
			rig.node("permit").bytes = "untouched"
			rig.owner.stop()
			helpers.assert_eq(rig.node("permit").bytes, "untouched")
		end)
	end)
end)

helpers.describe("Window switch: a set-up that fails part way", function()
	--- Lets `count` calls through, then answers for the following ones.
	local function after(rig, name, count, answer)
		local calls = 0
		rig.fs.hooks[name] = function(call, ...)
			calls = calls + 1
			if calls > count then return answer() end
			return call(...)
		end
	end

	helpers.it("answers false, without raising, when a made file cannot be inspected either", function()
		Rig.with(nil, function(rig)
			rig.fs.hooks.fs_open = function(call, path, ...)
				if path == rig.path("request") then return nil end
				return call(path, ...)
			end
			rig.fs.hooks.fs_lstat = function(call, path)
				if path == rig.path("initial") then return nil end
				return call(path)
			end
			helpers.assert_eq(rig.run(), false)
			pending(rig)
		end)
	end)

	helpers.it("starts no child when the last file cannot be closed", function()
		Rig.with(nil, function(rig)
			after(rig, "fs_close", 4, function() return false end)
			helpers.assert_eq(rig.run(), false)
			helpers.assert_eq(#rig.children, 0)
			pending(rig)
		end)
	end)

	helpers.it("is not resumed while what it made is still to be removed", function()
		Rig.with(nil, function(rig)
			rig.fs.hooks.fs_close = function() return false end
			rig.run()
			rig.owner.stop()
			helpers.assert_eq(rig.owner.set_paused(false), false)
			pending(rig)
		end)
	end)

	for file = 1, 5 do
		helpers.it("stops cleanly while file " .. file .. " of five is being made", function()
			Rig.with(nil, function(rig)
				local closes, stop = 0, nil
				rig.fs.hooks.fs_close = function(call, fd)
					closes = closes + 1
					-- Judged after the run: the owner catches what a close raises.
					if closes == file then stop = { pcall(rig.owner.stop) } end
					return call(fd)
				end
				helpers.assert_eq(rig.run(), false)
				helpers.assert_eq(stop, { true, false }, "the stop raised or claimed to be idle")
				helpers.assert_eq(#rig.children, 0)
				ended(rig, false)
			end)
		end)
	end
end)

helpers.describe("Window switch: stopped while it is being set up", function()
	for _, case in ipairs({
		{ "the folder is made", "fs_mkdtemp" },
		{ "a file is closed", "fs_close" },
	}) do
		helpers.it("starts no child and removes everything when stopped as " .. case[1], function()
			Rig.with(nil, function(rig)
				rig.fs.hooks[case[2]] = function(call, ...)
					rig.fs.hooks[case[2]] = nil
					rig.owner.stop()
					return call(...)
				end
				helpers.assert_eq(rig.run(), false)
				helpers.assert_eq(#rig.children, 0)
				ended(rig, false)
			end)
		end)
	end
end)
