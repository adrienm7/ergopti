--- tests/unit/gestures/engine/actions/test_window_switch_permits.lua

--- ==============================================================================
--- MODULE: Window Switch Permits And Records
--- DESCRIPTION:
--- While the focus child runs, its parent answers each request with one permit,
--- only while the switch still holds, and reads and writes nothing but the
--- private files it created.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.unit.gestures.engine.actions.window_switch_parent_rig")
local Packets = require("tests.unit.gestures.engine.actions.window_switch_packets")
local Constants = require("luv").constants

--- A switch whose focus child is running.
local function focusing(body)
	Rig.with(nil, function(rig)
		helpers.assert_true(rig.run())
		rig.finish(1)
		body(rig, rig.children[2])
	end)
end

local function ask(rig, text)
	rig.node("request").bytes = text
	rig.tick()
end

helpers.describe("Window switch: permits for the focus child", function()
	helpers.it("answers each phase once, and never an earlier one again", function()
		focusing(function(rig, child)
			ask(rig, "")
			helpers.assert_eq(rig.node("permit").bytes, "")
			helpers.assert_eq(child.terminated, 0)
			ask(rig, "READY 1\n")
			helpers.assert_eq(rig.node("permit").bytes, "PERMIT 1\n")
			rig.node("permit").bytes = "seen"
			rig.tick()
			helpers.assert_eq(rig.node("permit").bytes, "seen")
			ask(rig, "READY 2\n")
			helpers.assert_eq(rig.node("permit").bytes, "PERMIT 2\n")
			rig.node("permit").bytes = "seen"
			ask(rig, "READY 1\n")
			helpers.assert_eq(rig.node("permit").bytes, "seen")
			helpers.assert_eq(child.terminated, 0)
		end)
	end)

	helpers.it("writes the permit whole over a longer earlier answer", function()
		focusing(function(rig)
			rig.node("permit").bytes = "something much longer than a permit\n"
			ask(rig, "READY 1\n")
			helpers.assert_eq(rig.node("permit").bytes, "PERMIT 1\n")
		end)
	end)

	for _, request in ipairs({ "READY 3\n", "READY 0\n", "READY 1", "xREADY 1\n", "READY 1\nx",
		string.rep("R", 65) }) do
		helpers.it("stops the child for the request " .. string.format("%q", request), function()
			focusing(function(rig, child)
				ask(rig, request)
				helpers.assert_eq(rig.node("permit").bytes, "")
				helpers.assert_eq(child.terminated, 1)
			end)
		end)
	end

	helpers.it("asks nothing of the snapshot child", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			ask(rig, "nonsense")
			helpers.assert_eq(rig.children[1].terminated, 0)
			helpers.assert_eq(rig.node("permit").bytes, "")
		end)
	end)
end)

helpers.describe("Window switch: a permit taken back", function()
	for _, case in ipairs({
		{ "the binding is revoked", function(rig) rig.allowed = false end },
		{ "the display changes", function(rig) rig.source = ":112.0" end },
	}) do
		helpers.it("withdraws the permit and stops the child once " .. case[1], function()
			focusing(function(rig, child)
				case[2](rig)
				ask(rig, "READY 1\n")
				helpers.assert_eq(rig.node("permit").bytes, "REVOKED\n")
				helpers.assert_eq(child.terminated, 1)
			end)
		end)
	end

	helpers.it("writes no permit when the binding is revoked while the request is read", function()
		focusing(function(rig, child)
			rig.fs.hooks.fs_read = function(call, ...)
				rig.allowed = false
				return call(...)
			end
			ask(rig, "READY 1\n")
			helpers.assert_eq(rig.node("permit").bytes, "")
			helpers.assert_eq(child.terminated, 1)
		end)
	end)

	helpers.it("takes a permit back when the binding is revoked while it is written", function()
		focusing(function(rig, child)
			rig.fs.hooks.fs_ftruncate = function(call, ...)
				rig.allowed = false
				return call(...)
			end
			ask(rig, "READY 1\n")
			helpers.assert_eq(rig.node("permit").bytes, "REVOKED\n")
			helpers.assert_eq(child.terminated, 1)
		end)
	end)
end)

local function unwritable(change)
	focusing(function(rig, child)
		change(rig)
		ask(rig, "READY 1\n")
		helpers.assert_eq(child.terminated, 1)
	end)
end

--- Replaces one native answer, only for calls on the permit file.
local function on_permit(rig, name, answer)
	local open = nil
	rig.fs.hooks.fs_open = function(call, path, flags, mode)
		local fd = call(path, flags, mode)
		if path == rig.path("permit") then
			open = fd
			if name == "fs_open" then rig.fs.fds[fd] = nil; return answer() end
		end
		return fd
	end
	if name ~= "fs_open" then
		rig.fs.hooks[name] = function(call, fd, ...)
			if fd == open then return answer(call, fd, ...) end
			return call(fd, ...)
		end
	end
end

helpers.describe("Window switch: a permit that cannot be written", function()
	for _, case in ipairs({
		{ "the write is short", "fs_write", function(call, ...) return call(...) - 1 end },
		{ "the write raises", "fs_write", function() error("controlled write refusal") end },
		{ "the truncation is refused", "fs_ftruncate", function() return false end },
		{ "the truncation answers something else than true", "fs_ftruncate", function() return 0 end },
		{ "it cannot be closed", "fs_close", function() return false end },
		{ "its descriptor cannot be inspected", "fs_fstat", function() return nil end },
	}) do
		helpers.it("stops the child when " .. case[1], function()
			unwritable(function(rig) on_permit(rig, case[2], case[3]) end)
		end)
	end

	helpers.it("stops the child and still removes everything when the permit cannot be opened", function()
		focusing(function(rig, child)
			on_permit(rig, "fs_open", function() return nil end)
			ask(rig, "READY 1\n")
			helpers.assert_eq(child.terminated, 1)
			rig.finish(2)
			helpers.assert_eq(rig.results, { false })
			helpers.assert_true(rig.cleared())
		end)
	end)

	helpers.it("closes the permit a refused close left open before removing the folder", function()
		focusing(function(rig)
			on_permit(rig, "fs_close", function() return false end)
			ask(rig, "READY 1\n")
			rig.finish(2)
			helpers.assert_eq(rig.owner.has_pending(), true)
			rig.fs.hooks.fs_close = nil
			rig.tick()
			helpers.assert_eq(rig.results, { false })
			helpers.assert_true(rig.cleared(), "a descriptor is left open")
		end)
	end)

	helpers.it("does not close a permit descriptor that changed while it was written", function()
		focusing(function(rig, child)
			local inspections = 0
			on_permit(rig, "fs_fstat", function(call, fd)
				inspections = inspections + 1
				local stat = call(fd)
				if inspections > 1 then stat.ino = stat.ino + 1 end
				return stat
			end)
			ask(rig, "READY 1\n")
			helpers.assert_eq(child.terminated, 1)
			helpers.assert_eq(rig.fs.held(), 1)
		end)
	end)
end)

helpers.describe("Window switch: a permit file that was swapped", function()
	for _, field in ipairs({ "type", "dev", "ino" }) do
		helpers.it("writes nothing into a file of another " .. field .. " opened under the permit name", function()
			focusing(function(rig, child)
				on_permit(rig, "fs_fstat", function(call, fd)
					local stat = call(fd)
					stat[field] = field == "type" and "fifo" or stat[field] + 1
					return stat
				end)
				ask(rig, "READY 1\n")
				helpers.assert_eq(rig.node("permit").bytes, "")
				helpers.assert_eq(child.terminated, 1)
			end)
		end)

		helpers.it("opens no permit whose name now holds another " .. field, function()
			focusing(function(rig, child)
				local node = rig.node("permit")
				node[field] = field == "type" and "fifo" or node[field] + 1000
				local opens = #rig.fs.opens
				ask(rig, "READY 1\n")
				for index = opens + 1, #rig.fs.opens do
					helpers.assert_true(rig.fs.opens[index].path ~= rig.path("permit"), "it was opened")
				end
				helpers.assert_eq(child.terminated, 1)
				helpers.assert_eq(node.bytes, "")
			end)
		end)
	end
end)

helpers.describe("Window switch: a record the parent cannot trust", function()
	--- The snapshot child answered, but its record is refused: no focus child.
	local function refused(change)
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			change(rig, rig.node("initial"))
			rig.finish(1)
			helpers.assert_eq(#rig.children, 1)
		end)
	end

	for _, case in ipairs({
		{ "others can read it", function(_, node) node.mode = 33188 end },
		{ "it is over 64 KiB", function(_, node) node.bytes = Packets.sized(65537) end },
		{ "its size is negative", function(_, node) node.size = -1 end },
		{ "it is read short", function(rig)
			rig.fs.hooks.fs_read = function(call, ...) return call(...):sub(1, -2) end
		end },
		{ "the read answers nothing", function(rig) rig.fs.hooks.fs_read = function() return nil end end },
		{ "the read raises", function(rig) rig.fs.hooks.fs_read = function() error("controlled") end end },
		{ "it is shorter than its stated size", function(_, node) node.size = #node.bytes + 1 end },
		{ "its descriptor cannot be inspected", function(rig) rig.fs.hooks.fs_fstat = function() return nil end end },
	}) do
		helpers.it("starts no focus child when " .. case[1], function() refused(case[2]) end)
	end

	for _, field in ipairs({ "type", "dev", "ino" }) do
		helpers.it("reads nothing from a descriptor of another " .. field, function()
			refused(function(rig)
				rig.fs.hooks.fs_fstat = function(call, fd)
					local stat = call(fd)
					stat[field] = field == "type" and "fifo" or stat[field] + 1
					return stat
				end
			end)
		end)

		helpers.it("opens no record whose name now holds another " .. field, function()
			Rig.with(nil, function(rig)
				helpers.assert_true(rig.run())
				local node = rig.node("initial")
				node[field] = field == "type" and "fifo" or node[field] + 1000
				local opens = #rig.fs.opens
				rig.finish(1)
				helpers.assert_eq(#rig.fs.opens, opens)
				helpers.assert_eq(#rig.children, 1)
			end)
		end)
	end
end)

helpers.describe("Window switch: how it reads its records", function()
	helpers.it("ends the switch and removes everything when the record cannot be opened", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.fs.hooks.fs_open = function() return nil end
			rig.finish(1)
			helpers.assert_eq(rig.results, { false })
			helpers.assert_true(rig.cleared())
		end)
	end)

	helpers.it("does not close a record descriptor that changed while it was read", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			local inspections = 0
			rig.fs.hooks.fs_fstat = function(call, fd)
				inspections = inspections + 1
				local stat = call(fd)
				if inspections > 1 then stat.ino = stat.ino + 1 end
				return stat
			end
			rig.finish(1)
			helpers.assert_eq(#rig.children, 1)
			helpers.assert_eq(rig.fs.held(), 1)
		end)
	end)

	helpers.it("takes a record of exactly 64 KiB", function()
		Rig.with(nil, function(rig)
			rig.outputs.snapshot = Packets.sized(65536)
			helpers.assert_true(rig.run())
			rig.finish(1)
			helpers.assert_eq(#rig.children, 2)
		end)
	end)

	helpers.it("opens its records without blocking", function()
		Rig.with(nil, function(rig)
			helpers.assert_true(rig.run())
			rig.finish(1)
			ask(rig, "READY 1\n")
			rig.finish(2)
			local read, write = Constants.O_RDONLY + Constants.O_NONBLOCK, Constants.O_RDWR + Constants.O_NONBLOCK
			local seen = {}
			for _, opened in ipairs(rig.fs.opens) do
				if opened.flags ~= "wx" then seen[opened.path .. " " .. opened.flags] = true end
			end
			helpers.assert_eq(seen, {
				[rig.path("initial") .. " " .. read] = true,
				[rig.path("request") .. " " .. read] = true,
				[rig.path("permit") .. " " .. write] = true,
				[rig.path("acknowledged") .. " " .. read] = true,
			})
		end)
	end)
end)
