--- tests/unit/updater/engine/install/test_ownership_metadata.lua

--- ==============================================================================
--- MODULE: Installation Receipt Metadata
--- DESCRIPTION:
--- A rollback folder is deleted only when the filesystem's own facts about it
--- stay exact and unchanged while it is read. A number too large to be exact, a
--- time stamp that moves, a listing that fails or names something it cannot
--- hold, and a link standing where a folder was, each keep the folder.
--- ==============================================================================

local helpers = require("tests.helpers")

local Receipt = helpers.load_module("updater.engine.ownership_receipt")
local Crypto = require("core.crypto.crypto")
local uv = require("luv")
local Tree = require("tests.support.updater.receipt_tree")

local SCHEMA_TEXT, write, mkdirs = Tree.SCHEMA_TEXT, Tree.write, Tree.mkdirs

local EXACT = 9007199254740991


local FILES = { "_shared/core/i18n/data/locales/en.json", "linux/ergopti_hotstrings.lua" }

--- An installed tree with its receipt and the current installation's schema.
local function with_tree(body, schema_text)
	Tree.scratch(function(base)
		local root, current = base .. "/old", base .. "/current"
		mkdirs(base, "current/linux/install")
		write(current .. "/linux/install/ownership_schema.sh", schema_text or SCHEMA_TEXT)
		local rows = {}
		for _, path in ipairs(FILES) do
			mkdirs(base, "old/" .. path:match("^(.*)/[^/]+$"))
			write(root .. "/" .. path, path)
			rows[#rows + 1] = Crypto.sha256(path) .. "\t" .. path .. "\n"
		end
		write(root .. "/.ergopti-owned-files", table.concat(rows))
		body(root, current)
	end)
end

local function with_native(overrides, body)
	local real = package.loaded.luv
	package.loaded.luv = setmetatable(overrides(real), { __index = real })
	local ok, failure = pcall(body)
	package.loaded.luv = real
	if not ok then error(failure, 0) end
end

--- Verifies the tree while every lstat result passes through change().
local function owned_with(change, prepare)
	local owned
	with_tree(function(root, current)
		if prepare then prepare(root) end
		local count = {}
		with_native(function(real)
			return { fs_lstat = function(path)
				local stat = real.fs_lstat(path)
				if stat then
					count[path] = (count[path] or 0) + 1
					change(stat, path:sub(#root + 1), count[path])
				end
				return stat
			end }
		end, function() owned = Receipt.verify(root, current) end)
	end)
	return owned
end

helpers.describe("installation receipt metadata", function()
	helpers.it("(receipt-exact) numbers are admitted up to the last exact one", function()
		helpers.assert_true(owned_with(function(stat) stat.ino = EXACT end) ~= nil)
		helpers.assert_nil(owned_with(function(stat) stat.ino = EXACT + 1 end))
		helpers.assert_true(owned_with(function(stat) stat.mtime = { sec = -EXACT, nsec = 0 } end) ~= nil)
	end)

	helpers.it("(receipt-exact) a digest length of one is a length", function()
		local text = SCHEMA_TEXT:gsub("OWNERSHIP_HEX_LENGTH='%d+'", "OWNERSHIP_HEX_LENGTH='1'")
		with_tree(function(_, current)
			helpers.assert_eq(assert(Receipt.read_schema(current)).hex_length, 1)
		end, text)
	end)

	helpers.it("(receipt-stamps) a file whose times move while read is not owned", function()
		for _, field in ipairs({ "mtime", "ctime" }) do
			for _, part in ipairs({ "sec", "nsec" }) do
				helpers.assert_nil(owned_with(function(stat, relative, count)
					if relative == "/" .. FILES[2] and count > 1 then
						stat[field] = { sec = stat[field].sec, nsec = stat[field].nsec }
						stat[field][part] = (stat[field][part] + 1) % 1000000000
					end
				end), field .. "." .. part)
			end
		end
	end)

	helpers.it("(receipt-stamps) neighbouring numbers cannot trade digits", function()
		helpers.assert_nil(owned_with(function(stat, relative, count)
			if relative == "/" .. FILES[2] then
				stat.dev, stat.ino = count > 1 and 12 or 1, count > 1 and 3 or 23
			end
		end))
	end)

	helpers.it("(receipt-stamps) a receipt replaced after it was read is not trusted", function()
		helpers.assert_nil(owned_with(function(stat, relative, count)
			if relative == "/.ergopti-owned-files" and count > 2 then stat.ino = stat.ino + 1 end
		end))
	end)

	helpers.it("(receipt-stamps) files whose facts cannot be read own nothing", function()
		helpers.assert_nil(owned_with(function(stat)
			if stat.type == "file" then stat.ino = -1 end
		end))
	end)
end)

--- Verifies a tree holding the empty payload folders e1/e2 and sib, while the
--- listing of one of them answers extra entries of the test's making.
local function owned_listing(folder, answer)
	local owned
	with_tree(function(root, current)
		mkdirs(root, "linux/e1/e2")
		mkdirs(root, "linux/sib")
		with_native(function(real)
			local target, sent = nil, false
			return {
				fs_scandir = function(path)
					local request = real.fs_scandir(path)
					if path == root .. folder then target = request end
					return request
				end,
				fs_scandir_next = function(request)
					if request == target and not sent then
						sent = true
						return answer()
					end
					return real.fs_scandir_next(request)
				end,
			}
		end, function() owned = Receipt.verify(root, current) end)
	end)
	return owned
end

helpers.describe("installation receipt listings", function()
	helpers.it("(receipt-listing) a name no folder can hold keeps the folder", function()
		helpers.assert_true(owned_listing("/linux/sib", function() return nil end) ~= nil)
		for folder, name in pairs({ ["/linux/sib"] = ".", ["/linux/e1/e2"] = "..", ["/linux/e1"] = "/../sib" }) do
			helpers.assert_nil(owned_listing(folder, function() return name, "directory" end), name)
		end
		-- A leading separator is the only one of this name.
		helpers.assert_nil(owned_listing("/linux/e1", function() return "/e2", "directory" end), "/e2")
	end)

	helpers.it("(receipt-listing) a failed listing is never read as an empty folder", function()
		helpers.assert_nil(owned_listing("/linux/sib", function() return nil, "EIO: i/o error", "EIO" end))
		with_tree(function(root, current)
			mkdirs(root, "linux/sib")
			write(root .. "/linux/sib/mine", "x")
			with_native(function(real)
				return {
					fs_scandir = function(path)
						if path == root .. "/linux/sib" then return nil end
						return real.fs_scandir(path)
					end,
					fs_scandir_next = function(request)
						if request == nil then return nil end
						return real.fs_scandir_next(request)
					end,
				}
			end, function() helpers.assert_nil((Receipt.verify(root, current))) end)
		end)
	end)

	helpers.it("(receipt-listing) a link standing for a payload folder is never listed", function()
		with_tree(function(root, current)
			assert(uv.fs_rename(root .. "/linux", root .. ".moved"))
			assert(uv.fs_symlink(root .. ".moved", root .. "/linux"))
			local listed = {}
			with_native(function(real)
				return { fs_scandir = function(path) listed[#listed + 1] = path; return real.fs_scandir(path) end }
			end, function() helpers.assert_nil((Receipt.verify(root, current))) end)
			for _, path in ipairs(listed) do
				helpers.assert_true(path ~= root .. "/linux", "the link was followed")
			end
		end)
	end)
end)
