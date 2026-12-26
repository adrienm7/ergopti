--- tests/unit/core/fs/adapters/legacy_folder_migration/test_legacy_folder_migration_native_ports.lua

--- ==============================================================================
--- MODULE: macOS Legacy Folder Migration Native Ports
--- DESCRIPTION:
--- The ports own every effect of the boot migration on the user's folders. Each
--- one is driven here against recorded native calls, so a refusal at any step
--- returns its exact cause, undoes the reservation it made and never reports a
--- success. The end-to-end cases live in test_legacy_folder_migration.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local Migration = require("core.fs.adapters.legacy_folder_migration")

--- Runs the ports over scripted natives. Every native call is recorded with its
--- arguments; an unscripted call answers nil, as a native refusal does.
--- @param script table { modes, links, answers, dir, open }.
--- @param body function Receives the ports and the recorded calls.
local function with_natives(script, body)
	local calls = {}
	local function native(name)
		return function(...)
			local line = { name }
			for index = 1, select("#", ...) do line[#line + 1] = tostring((select(index, ...))) end
			calls[#calls + 1] = table.concat(line, " ")
			local answer = (script.answers or {})[name]
			if answer == nil then return nil end
			if type(answer) == "function" then return answer(...) end
			return table.unpack(answer, 1, answer.n or #answer)
		end
	end
	local saved = { fs = hs.fs, rename = os.rename, remove = os.remove, open = io.open }
	hs.fs = {
		attributes = function(path, field)
			local value = (script.modes or {})[path]
			if field == "mode" and type(value) == "table" then return value.mode end
			return value
		end,
		symlinkAttributes = function(path, field)
			assert(field == "mode", "the link probe asks for the mode only")
			return (script.links or {})[path]
		end,
		dir = script.dir, mkdir = native("mkdir"), rmdir = native("rmdir"), link = native("link"),
	}
	os.rename, os.remove = native("rename"), native("remove")
	if script.open then io.open = script.open end
	local ok, err = xpcall(function() body(Migration.native_ports(), calls) end, debug.traceback)
	hs.fs, os.rename, os.remove, io.open = saved.fs, saved.rename, saved.remove, saved.open
	if not ok then error(err, 0) end
end

--- An hs.fs.dir double with the real shape: an iterator that needs its state.
--- @param names table Entry names.
--- @return function dir
local function directory(names)
	return function(path)
		local state = { path = path, index = 0 }
		return function(received)
			assert(received == state, "directory metatable expected")
			state.index = state.index + 1
			return names[state.index]
		end, state
	end
end

--- Packs every returned value, so a second value is compared too.
local function all(...) return table.pack(...) end

helpers.describe("legacy folder migration native ports", function()
	helpers.it("exists sees the entry itself, a dangling link included", function()
		with_natives({ links = { ["/link"] = "link", ["/dir"] = "directory" } }, function(ports)
			helpers.assert_eq(ports.exists("/link"), true)
			helpers.assert_eq(ports.exists("/dir"), true)
			helpers.assert_eq(ports.exists("/absent"), false)
		end)
	end)

	helpers.it("list returns every entry in order without the two dot entries", function()
		with_natives({ modes = { ["/old"] = "directory" }, dir = directory({ ".", "b", "..", ".hidden", "a", "..." }) },
			function(ports)
				helpers.assert_eq(all(ports.list("/old")), { { "b", ".hidden", "a", "..." }, n = 1 })
			end)
	end)

	helpers.it("list refuses what is not a folder and returns the native cause of a raise", function()
		for _, mode in ipairs({ "file", false }) do
			with_natives({ modes = { ["/old"] = mode or nil }, dir = directory({ "a" }) }, function(ports)
				helpers.assert_eq(all(ports.list("/old")), { nil, "not a folder", n = 2 })
			end)
		end
		with_natives({ modes = { ["/old"] = "directory" }, dir = function() error("Permission denied", 0) end },
			function(ports)
				helpers.assert_eq(all(ports.list("/old")), { nil, "Permission denied", n = 2 })
			end)
	end)
end)

helpers.describe("legacy folder migration rename port", function()
	helpers.it("rename moves a folder over the destination it reserved", function()
		with_natives({ links = { ["/a"] = "directory" }, answers = { mkdir = { true }, rename = { true } } },
			function(ports, calls)
				helpers.assert_eq(all(ports.rename("/a", "/b")), { true, n = 1 })
				helpers.assert_eq(calls, { "mkdir /b", "rename /a /b" }, "no other native effect")
			end)
	end)

	helpers.it("rename never touches a folder whose destination cannot be reserved", function()
		for _, case in ipairs({ { { nil, "File exists", n = 2 }, "File exists" }, { { nil, n = 1 }, "destination exists" } }) do
			with_natives({ links = { ["/a"] = "directory" }, answers = { mkdir = case[1], rename = { true } } },
				function(ports, calls)
					helpers.assert_eq(all(ports.rename("/a", "/b")), { nil, case[2], n = 2 })
					helpers.assert_eq(calls, { "mkdir /b" })
				end)
		end
	end)

	helpers.it("rename removes its empty reservation when the folder move is refused", function()
		with_natives({ links = { ["/a"] = "directory" },
			answers = { mkdir = { true }, rename = { nil, "Directory not empty", n = 2 }, rmdir = { true } } },
			function(ports, calls)
				helpers.assert_eq(all(ports.rename("/a", "/b")), { nil, "Directory not empty", n = 2 })
				helpers.assert_eq(calls, { "mkdir /b", "rename /a /b", "rmdir /b" })
			end)
	end)

	helpers.it("rename hard links a file, then unlinks the old name", function()
		for _, mode in ipairs({ "file", "link" }) do
			with_natives({ links = { ["/a"] = mode }, answers = { link = { true }, remove = { true } } },
				function(ports, calls)
					helpers.assert_eq(all(ports.rename("/a", "/b")), { true, n = 1 }, mode)
					helpers.assert_eq(calls, { "link /a /b false", "remove /a" }, "a hard link, never a symbolic one")
				end)
		end
	end)

	helpers.it("rename keeps the old file when the link is refused", function()
		for _, case in ipairs({ { { nil, "File exists", n = 2 }, "File exists" }, { { nil, n = 1 }, "hard link refused" },
			{ { false }, "hard link refused" } }) do
			with_natives({ links = { ["/a"] = "file" }, answers = { link = case[1], remove = { true } } },
				function(ports, calls)
					helpers.assert_eq(all(ports.rename("/a", "/b")), { nil, case[2], n = 2 })
					helpers.assert_eq(calls, { "link /a /b false" }, "nothing is unlinked")
				end)
		end
	end)

	helpers.it("rename takes its link back when the old name cannot be unlinked", function()
		with_natives({ links = { ["/a"] = "file" }, answers = { link = { true }, remove = function(path)
			if path == "/a" then return nil, "Operation not permitted" end
			return true
		end } }, function(ports, calls)
			helpers.assert_eq(all(ports.rename("/a", "/b")), { nil, "Operation not permitted", n = 2 })
			helpers.assert_eq(calls, { "link /a /b false", "remove /a", "remove /b" }, "one name is left: the old one")
		end)
	end)
end)

helpers.describe("legacy folder migration folder ports", function()
	helpers.it("make_dir creates only the missing levels, outermost first", function()
		with_natives({ modes = { ["/a"] = "directory" }, answers = { mkdir = { true } } }, function(ports, calls)
			helpers.assert_eq(ports.make_dir("/a/b/c/"), true)
			helpers.assert_eq(calls, { "mkdir /a/b", "mkdir /a/b/c" })
		end)
		with_natives({ modes = { ["/a"] = "directory", ["/a/b"] = "directory" } }, function(ports, calls)
			helpers.assert_eq(ports.make_dir("/a/b"), true)
			helpers.assert_eq(calls, {}, "an existing chain needs no native call")
		end)
	end)

	helpers.it("make_dir stops at the first refused or blocked level", function()
		with_natives({ modes = { ["/a"] = "directory" } }, function(ports, calls)
			helpers.assert_eq(ports.make_dir("/a/b/c"), false)
			helpers.assert_eq(calls, { "mkdir /a/b" }, "nothing below the refused level")
		end)
		with_natives({ modes = { ["/a"] = "directory", ["/a/b"] = "file" }, answers = { mkdir = { true } } },
			function(ports, calls)
				helpers.assert_eq(ports.make_dir("/a/b/c"), false, "a file is in the way")
				helpers.assert_eq(calls, {})
			end)
	end)

	helpers.it("remove_empty_dir, replace and remove succeed only on a native true", function()
		local ports_calls = {
			{ "remove_empty_dir", "rmdir", { "/a" }, "rmdir /a" },
			{ "replace", "rename", { "/a", "/b" }, "rename /a /b" },
			{ "remove", "remove", { "/a" }, "remove /a" },
		}
		for _, case in ipairs(ports_calls) do
			for _, answer in ipairs({ { { true }, true }, { { nil, "refused", n = 2 }, false }, { { false }, false } }) do
				with_natives({ answers = { [case[2]] = answer[1] } }, function(ports, calls)
					helpers.assert_eq(all(ports[case[1]](table.unpack(case[3]))), { answer[2], n = 1 }, case[1])
					helpers.assert_eq(calls, { case[4] })
				end)
			end
		end
	end)

	helpers.it("same_object needs both entries with one device and one inode", function()
		local object = { dev = 7, ino = 42 }
		for _, case in ipairs({
			{ object, { dev = 7, ino = 42 }, true, "same object" },
			{ object, { dev = 7, ino = 43 }, false, "another inode" },
			{ object, { dev = 8, ino = 42 }, false, "the same inode number on another device" },
			{ object, nil, false, "absent right" },
			{ nil, object, false, "absent left" },
			{ nil, nil, false, "both absent" },
		}) do
			with_natives({ modes = { ["/l"] = case[1], ["/r"] = case[2] } }, function(ports)
				helpers.assert_eq(ports.same_object("/l", "/r"), case[3], case[4])
			end)
		end
	end)
end)

helpers.describe("legacy folder migration text ports", function()
	helpers.it("read returns the whole file, closes it, and answers nil without one", function()
		local opened, closed = {}, 0
		with_natives({ open = function(path, mode)
			opened[#opened + 1] = path .. " " .. mode
			if path == "/absent" then return nil, "No such file" end
			return {
				read = function(_, format) assert(format == "*a", "the whole text is read"); return "a\nb\n" end,
				close = function() closed = closed + 1; return true end,
			}
		end }, function(ports)
			helpers.assert_eq(ports.read("/present"), "a\nb\n")
			helpers.assert_eq(closed, 1, "the handle is closed once")
			helpers.assert_nil(ports.read("/absent"))
			helpers.assert_eq(opened, { "/present rb", "/absent rb" })
		end)
	end)

	helpers.it("write succeeds only when the write and the close both commit", function()
		for _, case in ipairs({
			{ written = true, closed = true, expected = true },
			{ written = false, closed = true, expected = false },
			{ written = true, closed = false, expected = false },
		}) do
			local events = {}
			with_natives({ open = function(path, mode)
				events[#events + 1] = "open " .. path .. " " .. mode
				local file = {}
				function file:write(text)
					events[#events + 1] = "write " .. text
					if case.written then return self end
					return nil, "No space left on device"
				end
				function file:close()
					events[#events + 1] = "close"
					if case.closed then return true end
					return nil, "No space left on device"
				end
				return file
			end }, function(ports)
				-- A refused close answers nil, which the core reads as a refusal.
				helpers.assert_eq(ports.write("/stage", "text") or false, case.expected)
				helpers.assert_eq(events, { "open /stage wb", "write text", "close" }, "the handle is always closed")
			end)
		end
		with_natives({ open = function() return nil, "Permission denied" end }, function(ports)
			helpers.assert_eq(ports.write("/stage", "text"), false, "an unopened file is a refusal")
		end)
	end)
end)

return true
