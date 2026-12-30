--- tests/unit/diagnostics/adapters/test_log_export_files_behaviour.lua

--- ==============================================================================
--- MODULE: Log Export Files — listing, reading and atomic publication
--- DESCRIPTION:
--- Drives each effect over recording file system doubles: which entries are
--- listed, which folder receives the archive, and what is removed or reported
--- when any step of a read or write refuses.
--- ==============================================================================

local helpers = require("tests.helpers")

local OWNED = { "diagnostics.adapters.log_export_files", "core.fs.engine.dir" }

--- Runs `body` with a fresh adapter over scripted attributes and entries.
local function with_files(world, body)
	local previous_hs = _G.hs
	local ok, err = pcall(helpers.with_fresh_modules, OWNED, function()
		local asked = {}
		local function attributes(path)
			asked[#asked + 1] = path
			local answer = world.attributes[path]
			if answer == "throw" then error("stat refused") end
			return answer and { mode = answer } or nil
		end
		_G.hs = { fs = { symlinkAttributes = attributes, attributes = attributes } }
		package.loaded["core.fs.engine.dir"] = { try_entries_quiet = function(folder)
			world.walked = folder
			if world.list_error then return {}, false, world.list_error end
			return world.entries, true
		end }
		body(require("diagnostics.adapters.log_export_files"), asked)
	end)
	_G.hs = previous_hs
	if not ok then error(err, 0) end
end

--- Runs `body` with io.open, os.rename and os.remove replaced by recorders.
local function with_disk(fault, body)
	local calls = {}
	local native_open, native_rename, native_remove = io.open, os.rename, os.remove
	io.open = function(path, mode)
		calls[#calls + 1] = "open " .. mode .. " " .. path
		if fault == "open" then return nil, "open refused" end
		return {
			read = function(_, format)
				calls[#calls + 1] = "read " .. format
				if fault == "read throw" then error("io") end
				if fault == "read nil" then return nil end
				return "bytes"
			end,
			write = function(_, text)
				calls[#calls + 1] = "write " .. text
				if fault == "write" then return nil, "disk full" end
				return true
			end,
			flush = function()
				calls[#calls + 1] = "flush"
				if fault == "flush" then return nil end
				return true
			end,
			close = function()
				calls[#calls + 1] = "close"
				if fault == "close" then return nil end
				return true
			end,
		}
	end
	os.rename = function(from, to)
		calls[#calls + 1] = "rename " .. from .. " " .. to
		if fault == "rename" then return nil, "rename refused" end
		return true
	end
	os.remove = function(path) calls[#calls + 1] = "remove " .. path; return true end
	local ok, err = pcall(body, calls)
	io.open, os.rename, os.remove = native_open, native_rename, native_remove
	if not ok then error(err, 0) end
end

local Files = require("diagnostics.adapters.log_export_files")

helpers.describe("log export files: listing", function()
	helpers.it("lists only regular files, sorted, never the dot entries or links", function()
		local world = {
			attributes = { ["/logs"] = "directory", ["/logs/."] = "file", ["/logs/.."] = "file",
				["/logs/b.log"] = "file", ["/logs/a.log"] = "file", ["/logs/link"] = "link",
				["/logs/sub"] = "directory", ["/logs/broken"] = "throw" },
			entries = { ".", "..", "b.log", "link", "sub", "broken", "gone", "a.log" },
		}
		with_files(world, function(files, asked)
			local names, detail = files.list_regular_files("/logs///")
			helpers.assert_eq(names, { "a.log", "b.log" })
			helpers.assert_nil(detail)
			helpers.assert_eq(asked[1], "/logs")
			helpers.assert_eq(world.walked, "/logs/")
		end)
	end)

	helpers.it("answers an empty list for an absent or uninspectable folder", function()
		for _, attributes in ipairs({ {}, { ["/logs"] = "throw" } }) do
			local world = { attributes = attributes, entries = { "a" } }
			with_files(world, function(files)
				local names, detail = files.list_regular_files("/logs")
				helpers.assert_eq(names, {})
				helpers.assert_nil(detail)
				helpers.assert_nil(world.walked)
			end)
		end
	end)

	helpers.it("refuses a link or file in place of the folder", function()
		for _, mode in ipairs({ "link", "file" }) do
			local world = { attributes = { ["/logs"] = mode }, entries = {} }
			with_files(world, function(files)
				helpers.assert_eq({ files.list_regular_files("/logs/") }, { nil, "not a folder: /logs/" })
				helpers.assert_nil(world.walked)
			end)
		end
	end)

	helpers.it("names why a present folder could not be listed", function()
		local world = { attributes = { ["/logs"] = "directory" }, list_error = "denied" }
		with_files(world, function(files)
			helpers.assert_eq({ files.list_regular_files("/logs") },
				{ nil, "cannot list /logs/: denied" })
		end)
	end)
end)

helpers.describe("log export files: target folder", function()
	helpers.it("prefers Downloads, then Desktop, and only a real directory", function()
		local cases = {
			{ { ["/h/Downloads"] = "directory", ["/h/Desktop"] = "directory" }, "/h/Downloads" },
			{ { ["/h/Downloads"] = "file", ["/h/Desktop"] = "directory" }, "/h/Desktop" },
			{ { ["/h/Downloads"] = "throw", ["/h/Desktop"] = "directory" }, "/h/Desktop" },
			{ { ["/h/Desktop"] = "file" }, nil },
		}
		for _, case in ipairs(cases) do
			with_files({ attributes = case[1] }, function(files)
				helpers.assert_eq(files.target_folder("/h//"), case[2])
			end)
		end
	end)

	helpers.it("asks nothing without a home folder", function()
		with_files({ attributes = { ["/Downloads"] = "directory" } }, function(files, asked)
			helpers.assert_nil(files.target_folder(""))
			helpers.assert_nil(files.target_folder(nil))
			helpers.assert_nil(files.target_folder(4))
			helpers.assert_eq(#asked, 0)
		end)
	end)
end)

helpers.describe("log export files: reading", function()
	helpers.it("reads the whole file in binary and closes it", function()
		with_disk(nil, function(calls)
			helpers.assert_eq({ Files.read("/f") }, { "bytes" })
			helpers.assert_eq(calls, { "open rb /f", "read a", "close" })
		end)
	end)

	helpers.it("returns the open cause, or names the unreadable path after closing", function()
		with_disk("open", function()
			helpers.assert_eq({ Files.read("/f") }, { nil, "open refused" })
		end)
		for _, fault in ipairs({ "read throw", "read nil" }) do
			with_disk(fault, function(calls)
				helpers.assert_eq({ Files.read("/f") }, { nil, "cannot read /f" })
				helpers.assert_eq(calls[#calls], "close")
			end)
		end
	end)
end)

helpers.describe("log export files: atomic publication", function()
	helpers.it("writes the hidden partial, closes it, then renames it into place", function()
		with_disk(nil, function(calls)
			helpers.assert_eq({ Files.write_atomic("/d", "a.zip", "PK") }, { "/d/a.zip" })
			helpers.assert_eq(calls, { "open wb /d/.a.zip.partial", "write PK", "flush", "close",
				"rename /d/.a.zip.partial /d/a.zip" })
		end)
	end)

	helpers.it("reports a refused open without removing anything", function()
		with_disk("open", function(calls)
			helpers.assert_eq({ Files.write_atomic("/d", "a.zip", "PK") }, { nil, "open refused" })
			helpers.assert_eq(#calls, 1)
		end)
	end)

	helpers.it("removes the partial and never renames after a refused write, flush or close", function()
		for fault, cause in pairs({ write = "disk full", flush = "nil", close = "nil" }) do
			with_disk(fault, function(calls)
				helpers.assert_eq({ Files.write_atomic("/d", "a.zip", "PK") },
					{ nil, "cannot write /d/.a.zip.partial: " .. cause }, fault)
				helpers.assert_eq(calls[#calls - 1], "close", fault)
				helpers.assert_eq(calls[#calls], "remove /d/.a.zip.partial", fault)
				for _, call in ipairs(calls) do
					helpers.assert_nil(call:match("^rename"), fault)
				end
			end)
		end
	end)

	helpers.it("removes the partial and returns the cause of a refused rename", function()
		with_disk("rename", function(calls)
			helpers.assert_eq({ Files.write_atomic("/d", "a.zip", "PK") }, { nil, "rename refused" })
			helpers.assert_eq(calls[#calls], "remove /d/.a.zip.partial")
		end)
	end)
end)
