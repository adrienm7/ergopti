--- tests/unit/keyboard/test_clipboard_picture.lua

--- A picture on the pasteboard (clipboard/adapters/picture.lua): its file first, then
--- itself, and one file at most in the temporary folder.
local helpers = require("tests.helpers")

local PICTURE = "clipboard.adapters.picture"

--- Runs body(copy, world) over a pasteboard and a disk in memory.
local function with_picture(body)
	local world = { board = {}, disk = {}, temporary = function() return "/private/user/T/" end }
	local modules = {
		[PICTURE] = false,
		["core.fs.adapters.file_system"] = {
			exists = function(path) return world.disk[path] ~= nil end,
			delete = function(path) world.disk[path] = nil end,
			write = function(path, bytes)
				if world.full then return false end
				world.disk[path] = bytes
				return true
			end,
		},
	}
	local saved, pasteboard, fs = {}, hs.pasteboard, hs.fs
	for name, module in pairs(modules) do
		saved[name] = package.loaded[name] or false
		package.loaded[name] = module or nil
	end
	hs.fs = { temporaryDirectory = function() return world.temporary() end }
	hs.pasteboard = { writeDataForUTI = function(name, data, add)
		if world.refused == name then return false end
		if not add then world.board = {} end
		world.board[#world.board + 1] = { name, data }
		return true
	end }
	local ok, detail = xpcall(function() body(require(PICTURE).copy, world) end, debug.traceback)
	hs.pasteboard, hs.fs = pasteboard, fs
	for name, module in pairs(saved) do package.loaded[name] = module or nil end
	if not ok then error(detail, 0) end
end

--- The only file of the disk.
local function only_file(world)
	local path, bytes = next(world.disk)
	helpers.assert_nil(next(world.disk, path), "one file at most")
	return path, bytes
end

helpers.describe("a picture on the pasteboard (gif-search)", function()
	helpers.it("offers the file, then the picture, and keeps the last file alone", function()
		with_picture(function(copy, world)
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), true)
			helpers.assert_eq(copy("two", "png", "ergopti-picture"), true)
			local path, bytes = only_file(world)
			helpers.assert_eq(path, "/private/user/T/ergopti-picture.png", "in the folder macOS names, whatever TMPDIR says")
			helpers.assert_eq(bytes, "two")
			helpers.assert_eq(world.board, { { "public.file-url", "file://" .. path }, { "public.png", "two" } })
		end)
	end)

	helpers.it("is copied as a file when the pasteboard takes no picture, and not at all without its file", function()
		with_picture(function(copy, world)
			world.refused = "com.compuserve.gif"
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), true)
			helpers.assert_eq(#world.board, 1)
			world.refused = "public.file-url"
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), false)
			world.refused, world.full = nil, true
			helpers.assert_eq(copy("one", "gif", "ergopti-picture"), false)
		end)
	end)

	helpers.it("is not copied, and raises nothing, when macOS names no temporary folder", function()
		with_picture(function(copy, world)
			for _, temporary in ipairs({ function() return nil end, function() return "T/" end, function() error("no folder") end }) do
				world.temporary = temporary
				helpers.assert_eq(copy("one", "gif", "ergopti-picture"), false)
			end
			helpers.assert_eq({ world.board, world.disk }, { {}, {} })
		end)
	end)
end)
