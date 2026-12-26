--- tests/unit/gestures/engine/actions/test_window_switch_worker_transport.lua

--- ==============================================================================
--- MODULE: Window Switch Worker Transport
--- DESCRIPTION:
--- The worker trusts only the private folder and files its parent created: their
--- identity, type and mode, named by its arguments. It refuses any other before
--- running a program, and opens them without blocking or truncating.
--- ==============================================================================

local helpers = require("tests.helpers")
local Rig = require("tests.unit.gestures.engine.actions.window_switch_worker_rig")
local Packets = require("tests.unit.gestures.engine.actions.window_switch_packets")

local Constants = require("luv").constants

local function run(stage, change)
	local rig = Rig.new(stage)
	if change then change(rig) end
	return rig, rig.run()
end

--- No permit asked for and no window touched.
local function no_action(rig)
	helpers.assert_eq(#rig.sleeps, 0)
	helpers.assert_eq(rig.ran("activate"), 0)
	helpers.assert_eq(rig.text("acknowledged"), "")
end

--- A refusal reached before any program ran.
local function refused(stage, change)
	local rig, status = run(stage, change)
	helpers.assert_eq(status, 1)
	helpers.assert_eq(#rig.commands, 0)
	return rig
end

local function records(rig, change)
	local list = {}
	for index, record in ipairs(rig.records) do list[index] = record end
	change(list)
	rig.args[9] = table.concat(list, ",")
end

helpers.describe("Window switch worker: which files it trusts", function()
	for _, case in ipairs({
		{ "one identity missing", function(rig) records(rig, function(list) list[#list] = nil end) end },
		{ "one identity too many", function(rig) records(rig, function(list) list[#list + 1] = "1:1" end) end },
		{ "a device that is not a number", function(rig) records(rig, function(list) list[3] = "x:1" end) end },
		{ "an inode that is not a number", function(rig) records(rig, function(list) list[3] = "1:x" end) end },
		{ "text before an identity", function(rig) records(rig, function(list) list[3] = "x" .. list[3] end) end },
		{ "text after an identity", function(rig) records(rig, function(list) list[3] = list[3] .. "x" end) end },
		{ "no receipt", function(rig) rig.args[9] = nil end },
		{ "no folder", function(rig) rig.args[10] = nil end },
		{ "another display", function(rig) rig.args[4] = ":112.0" end },
		{ "a reference outside the folder", function(rig) rig.args[3] = "/tmp/initial" end },
		{ "a request outside the folder", function(rig) rig.args[5] = "/tmp/request" end },
		{ "a permit outside the folder", function(rig) rig.args[6] = "/tmp/permit" end },
		{ "a digest outside the folder", function(rig) rig.args[7] = "/tmp/digest" end },
		{ "an output outside the folder", function(rig) rig.args[2] = "/tmp/initial" end },
		{ "the output of the other stage", function(rig) rig.args[2] = rig.path("acknowledged") end },
	}) do
		helpers.it("refuses " .. case[1], function() refused("snapshot", case[2]) end)
	end

	for _, case in ipairs({ { "an empty folder name", "" }, { "a folder holding a NUL byte", Rig.DIRECTORY .. "\0" } }) do
	helpers.it("refuses " .. case[1] .. " even when its files answer", function()
		refused("snapshot", function(rig)
			local folder = case[2]
			rig.fs.nodes[folder] = rig.fs.nodes[Rig.DIRECTORY]
			for _, name in ipairs(Rig.NAMES) do
				rig.fs.nodes[folder .. "/" .. name] = rig.fs.nodes[rig.path(name)]
			end
			rig.args[10] = folder
			for index, name in pairs({ [2] = "initial", [3] = "initial", [5] = "request", [6] = "permit",
				[7] = "digest" }) do
				rig.args[index] = folder .. "/" .. name
			end
		end)
	end)
	end

	helpers.it("refuses the initial record as the output of the focus stage", function()
		local rig = refused("focus", function(rig) rig.args[2] = rig.path("initial") end)
		helpers.assert_eq(rig.text("initial"), Packets.INITIAL)
	end)

	helpers.it("runs no program for a stage it does not know", function()
		refused("focus", function(rig) rig.args[1] = "close" end)
	end)
end)

helpers.describe("Window switch worker: the identities it accepts", function()
	-- Identities up to the last integer a number holds exactly.
	for _, field in ipairs({ "dev", "ino" }) do
		for _, case in ipairs({
			{ "accepts", 9007199254740991, 0 },
			{ "refuses", 9007199254740992, 1 },
		}) do
			helpers.it(case[1] .. " a " .. field .. " of " .. string.format("%.0f", case[2]), function()
				local _, status = run("snapshot", function(rig)
					local node = rig.fs.nodes[rig.path("request")]
					node[field] = case[2]
					records(rig, function(list) list[4] = string.format("%.0f:%.0f", node.dev, node.ino) end)
				end)
				helpers.assert_eq(status, case[3])
			end)
		end
	end

	for _, target in ipairs({ "folder", "file" }) do
		for _, case in ipairs({
			{ "another device", function(node) node.dev = node.dev + 1 end },
			{ "another inode", function(node) node.ino = node.ino + 1000 end },
			{ "another type", function(node) node.type = "fifo" end },
			{ "a mode others can read", function(node) node.mode = node.mode + 4 end },
		}) do
			helpers.it("refuses a " .. target .. " with " .. case[1], function()
				refused("snapshot", function(rig)
					case[2](rig.fs.nodes[target == "folder" and Rig.DIRECTORY or rig.path("request")])
				end)
			end)
		end
		helpers.it("refuses a missing " .. target, function()
			refused("snapshot", function(rig)
				rig.fs.nodes[target == "folder" and Rig.DIRECTORY or rig.path("permit")] = nil
			end)
		end)
	end
end)

helpers.describe("Window switch worker: how it opens them", function()
	helpers.it("never blocks on a file and never truncates it on open", function()
		local rig, status = run("focus")
		helpers.assert_eq(status, 0)
		local read, write = Constants.O_RDONLY + Constants.O_NONBLOCK, Constants.O_WRONLY + Constants.O_NONBLOCK
		local modes = {}
		for _, opened in ipairs(rig.fs.opens) do
			helpers.assert_true(opened.flags == read or opened.flags == write, "flags " .. tostring(opened.flags))
			modes[opened.path] = modes[opened.path] or opened.flags
		end
		helpers.assert_eq(modes[rig.path("initial")], read)
		helpers.assert_eq(modes[rig.path("request")], write)
		helpers.assert_eq(modes[rig.path("permit")], read)
		helpers.assert_eq(modes[rig.path("digest")], read)
		helpers.assert_eq(modes[rig.path("acknowledged")], write)
	end)

	--- Swaps the file at `name` for a new inode when it is about to be opened.
	local function swapped_on_open(rig, name)
		rig.fs.hooks.fs_open = function(call, path, flags, mode)
			if path == rig.path(name) then rig.fs.put(path, "file", rig.fs.nodes[path].bytes) end
			return call(path, flags, mode)
		end
	end

	helpers.it("refuses a file replaced between its check and its opening", function()
		local rig, status = run("focus", function(rig) swapped_on_open(rig, "initial") end)
		helpers.assert_eq(status, 1)
		no_action(rig)
		helpers.assert_eq(rig.fs.held(), 0, "the foreign descriptor is closed")
	end)

	helpers.it("refuses a file replaced while its descriptor was checked", function()
		local rig, status = run("focus", function(rig)
			rig.fs.hooks.fs_fstat = function(call, fd)
				local stat = call(fd)
				if rig.fs.count("fs_fstat") == 1 then rig.fs.put(rig.path("initial"), "file", Packets.INITIAL) end
				return stat
			end
		end)
		helpers.assert_eq(status, 1)
		helpers.assert_eq(rig.fs.count("fs_read"), 0)
		helpers.assert_eq(rig.fs.held(), 0)
	end)

	helpers.it("does not open a file that is no longer the one it was given", function()
		local replaced_at = nil
		local rig, status = run("focus", function(rig)
			rig.parent = function(request)
				replaced_at = replaced_at or #rig.fs.opens
				rig.fs.put(rig.path("permit"), "file", "PERMIT " .. request:match("%d") .. "\n")
				return nil
			end
		end)
		helpers.assert_eq(status, 1)
		for index = replaced_at + 1, #rig.fs.opens do
			helpers.assert_true(rig.fs.opens[index].path ~= rig.path("permit"), "the replaced permit was opened")
		end
	end)

	helpers.it("fails when a file cannot be opened", function()
		local rig, status = run("focus", function(rig) rig.fs.hooks.fs_open = function() return nil end end)
		helpers.assert_eq(status, 1)
		helpers.assert_eq(rig.fs.count("fs_fstat"), 0)
	end)
end)

helpers.describe("Window switch worker: a descriptor it cannot close", function()
	for _, case in ipairs({
		{ "the close is refused", function(rig) rig.fs.hooks.fs_close = function() return false end end },
		{ "the close answers something else than true",
			function(rig) rig.fs.hooks.fs_close = function() return 0 end end },
	}) do
		helpers.it("trusts no content when " .. case[1], function()
			local rig, status = run("focus", case[2])
			helpers.assert_eq(status, 1)
			no_action(rig)
		end)
	end

	-- The descriptor read back before closing must still be the one acquired.
	for _, case in ipairs({
		{ "device", function(stat) stat.dev = stat.dev + 1 end },
		{ "inode", function(stat) stat.ino = stat.ino + 1 end },
		{ "type", function(stat) stat.type = "fifo" end },
	}) do
		helpers.it("does not close a descriptor whose " .. case[1] .. " changed under it", function()
			local rig, status = run("focus", function(rig)
				rig.fs.hooks.fs_fstat = function(call, fd)
					local stat = call(fd)
					if rig.fs.count("fs_fstat") == 2 then case[2](stat) end
					return stat
				end
			end)
			helpers.assert_eq(status, 1)
			helpers.assert_eq(rig.fs.count("fs_close"), 0)
			no_action(rig)
		end)
	end

	for _, when in ipairs({ 1, 2 }) do
		helpers.it("fails when descriptor check " .. when .. " answers nothing", function()
			local rig, status = run("focus", function(rig)
				rig.fs.hooks.fs_fstat = function(call, fd)
					if rig.fs.count("fs_fstat") == when then return nil end
					return call(fd)
				end
			end)
			helpers.assert_eq(status, 1)
			helpers.assert_eq(rig.fs.count("fs_close"), 0)
		end)
	end
end)

helpers.describe("Window switch worker: a record it cannot trust", function()
	for _, case in ipairs({
		-- The desktop still answers as recorded: only the length can refuse it.
		{ "larger than 64 KiB", function(rig)
			local packet = Packets.sized(65537)
			rig.put_text("initial", packet)
			rig.queries = { packet, packet, packet }
		end, 1 },
		{ "of a negative size", function(rig) rig.fs.nodes[rig.path("initial")].size = -1 end, 1 },
		{ "shorter than its stated size", function(rig)
			rig.fs.nodes[rig.path("initial")].size = #Packets.INITIAL + 1
		end, 1 },
		{ "read short", function(rig)
			rig.fs.hooks.fs_read = function(call, fd, size, offset) return call(fd, size, offset):sub(1, -2) end
		end, 1 },
		{ "that the read refuses", function(rig) rig.fs.hooks.fs_read = function() return nil end end, 1 },
		{ "empty", function(rig)
			rig.put_text("initial", "")
			rig.fs.hooks.fs_read = function() error("an empty file is not read") end
		end, 1 },
	}) do
		helpers.it("refuses a record " .. case[1], function()
			local rig, status = run("focus", case[2])
			helpers.assert_eq(status, case[3])
			no_action(rig)
			helpers.assert_eq(rig.fs.held(), 0)
			if rig.fs.nodes[rig.path("initial")].size == -1 then
				helpers.assert_eq(rig.fs.count("fs_read"), 0, "a negative size was read")
			end
		end)
	end

	helpers.it("accepts a record of exactly 64 KiB", function()
		local _, status = run("focus", function(rig)
			local packet = Packets.sized(65536)
			rig.put_text("initial", packet)
			local final = packet:gsub("active\n101", "active\n102", 1):gsub("focus\n101", "focus\n102", 1)
			rig.queries = { packet, packet, final }
		end)
		helpers.assert_eq(status, 0)
	end)

	helpers.it("reads an empty permit as no answer yet", function()
		local rig, status = run("focus", function(rig)
			rig.fs.hooks.fs_read = function(call, fd, size, offset)
				assert(size > 0, "an empty file is not read")
				return call(fd, size, offset)
			end
			rig.parent = function(request, polls)
				if polls > 2 then return "PERMIT " .. request:match("%d") .. "\n" end
				return ""
			end
		end)
		helpers.assert_eq(status, 0)
		helpers.assert_eq(rig.sleeps[3] ~= nil, true)
	end)
end)

helpers.describe("Window switch worker: started from a literal driver root", function()
	for _, case in ipairs({
		{ "a direct child", { ERGOPTI_LITERAL_DIRECT = "1" }, "child-direct" },
		{ "a daemon child", { ERGOPTI_LITERAL_DAEMON = "1" }, "daemon" },
		{ "a plain child", { ERGOPTI_LITERAL_DIRECT = "0", ERGOPTI_LITERAL_DAEMON = "0" }, nil },
	}) do
		helpers.it("installs the literal module loader for " .. case[1], function()
			local rig, status = run("snapshot", function(rig)
				rig.env.ERGOPTI_LITERAL_DRIVER_ROOT = "/lit/driver"
				rig.env.ERGOPTI_LITERAL_SHARED_ROOT = "/lit/shared"
				rig.env.ERGOPTI_RUNTIME_PREFIX = "/lit/prefix"
				for name, value in pairs(case[2]) do rig.env[name] = value end
			end)
			helpers.assert_eq(status, 0)
			helpers.assert_eq(rig.loaded_loader, "/lit/driver/core/lifecycle/engine/literal_module_loader.lua")
			helpers.assert_eq(rig.installed,
				{ { n = 4, "/lit/driver", "/lit/shared", "/lit/prefix", case[3] } })
		end)
	end

	helpers.it("refuses to start without the literal shared root", function()
		local rig = Rig.new("snapshot")
		rig.env.ERGOPTI_LITERAL_DRIVER_ROOT = "/lit/driver"
		local ok, failure = pcall(rig.run)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("literal shared root", 1, true) ~= nil, tostring(failure))
		helpers.assert_eq(#rig.commands, 0)
	end)

	helpers.it("ignores an empty literal driver root", function()
		local rig, status = run("snapshot", function(rig) rig.env.ERGOPTI_LITERAL_DRIVER_ROOT = "" end)
		helpers.assert_eq(status, 0)
		helpers.assert_eq(rig.installed, {})
	end)
end)
