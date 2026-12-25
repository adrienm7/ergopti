--- tests/unit/updater/engine/install/test_ownership_receipt.lua

--- ==============================================================================
--- MODULE: Complete Installation Receipt
--- DESCRIPTION:
--- A previous installation is deleted or restored only when every one of its
--- entries is proved to belong to the receipt written with it. A file that was
--- changed, added or removed, a link, or a receipt that cannot be read whole
--- keeps the folder: the user's own data is never taken for the application's.
--- ==============================================================================

local helpers = require("tests.helpers")

local Receipt = helpers.load_module("updater.engine.ownership_receipt")
local Crypto = require("core.crypto.crypto")
local uv = require("luv")

local SCHEMA_PATH = helpers.driver_root() .. "/install/ownership_schema.sh"

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local bytes = handle:read("*a")
	handle:close()
	return bytes
end

local SCHEMA_TEXT = read(SCHEMA_PATH)

local function write(path, bytes)
	local handle = assert(io.open(path, "wb"))
	handle:write(bytes)
	handle:close()
end

local function mkdirs(base, relative)
	local path = base
	for part in relative:gmatch("[^/]+") do
		path = path .. "/" .. part
		uv.fs_mkdir(path, 448)
	end
end

local function remove(path)
	local stat = uv.fs_lstat(path)
	if not stat then return end
	if stat.type ~= "directory" then return assert(uv.fs_unlink(path)) end
	local request = assert(uv.fs_scandir(path))
	while true do
		local name = uv.fs_scandir_next(request)
		if not name then break end
		remove(path .. "/" .. name)
	end
	assert(uv.fs_rmdir(path))
end

local PAYLOAD = {
	["bin/ergopti-hotstrings"] = "#!/bin/sh\n",
	["linux/ergopti_hotstrings.lua"] = "return 1\n",
	["linux/sub/deep/a.lua"] = "return 2\n",
	["_shared/core/i18n/data/locales/en.json"] = "{}\n",
}

--- Builds an installed tree with its receipt, and the active installation
--- holding the schema, both in one scratch folder.
local function with_tree(body)
	local base = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/receipt.XXXXXX"))
	local root, current = base .. "/old", base .. "/current"
	mkdirs(base, "old")
	mkdirs(base, "current/linux/install")
	write(current .. "/linux/install/ownership_schema.sh", SCHEMA_TEXT)
	local rows = {}
	for path, bytes in pairs(PAYLOAD) do
		mkdirs(root, (path:match("^(.*)/[^/]+$")))
		write(root .. "/" .. path, bytes)
		rows[#rows + 1] = Crypto.sha256(bytes) .. "\t" .. path .. "\n"
	end
	table.sort(rows)
	rows[#rows + 1] = Crypto.sha256("external") .. "\t@wrapper\n"
	write(root .. "/.ergopti-owned-files", table.concat(rows))
	local ok, failure = pcall(body, root, current, rows)
	remove(base)
	if not ok then error(failure, 0) end
end

local function identity(path)
	local stat = assert(uv.fs_lstat(path))
	return string.format("%.0f:%.0f", stat.dev, stat.ino)
end

local function schema_of(change)
	local text = change(SCHEMA_TEXT)
	local schema, reason
	with_tree(function(_, current)
		write(current .. "/linux/install/ownership_schema.sh", text)
		schema, reason = Receipt.read_schema(current)
	end)
	return schema, reason
end

local function assign(key, value)
	return function(text)
		local changed, count = text:gsub("OWNERSHIP_" .. key .. "='[^']*'", function()
			return "OWNERSHIP_" .. key .. "='" .. value .. "'"
		end)
		assert(count == 1, key)
		return changed
	end
end

local function fixed_schema()
	return assert(schema_of(function(text) return text end))
end

--- Runs a body with the native filesystem replaced for the module's calls.
local function with_native(native, body)
	local real = package.loaded.luv
	package.loaded.luv = native(real)
	local ok, failure = pcall(body)
	package.loaded.luv = real
	if not ok then error(failure, 0) end
end

local function native_over(overrides)
	return function(real)
		return setmetatable(overrides(real), { __index = real })
	end
end

helpers.describe("installation receipt schema", function()
	helpers.it("(receipt-schema) reads the shipped assignments", function()
		local schema = fixed_schema()
		helpers.assert_eq(schema.hex_length, 64)
		helpers.assert_eq(schema.MANIFEST, ".ergopti-owned-files")
		helpers.assert_eq(schema.external["@wrapper"], true)
		helpers.assert_eq(schema.external["@login"], true)
		helpers.assert_nil(schema.external["@other"])
		-- A final line without its newline is still read.
		helpers.assert_true(schema_of(function(text) return (text:gsub("\n$", "")) end) ~= nil)
	end)

	helpers.it("(receipt-schema) refuses a schema that is not exactly the writer's", function()
		local cases = {
			{ function(t) return t .. "\0" end, "ownership schema unavailable" },
			{ function(t) return (t:gsub("\n", "\r\n", 1)) end, "ownership schema unavailable" },
			{ function(t) return t .. "OWNERSHIP_OTHER='x'\n" end, "ownership schema is malformed" },
			{ function(t) return t .. "OWNERSHIP_MANIFEST='.x'\n" end, "ownership schema is malformed" },
			{ function(t) return t .. "echo done\n" end, "ownership schema is malformed" },
			{ function(t) return (t:gsub("OWNERSHIP_UNIT[^\n]*\n", ""):gsub("OWNERSHIP_LAUNCHER[^\n]*\n", "")) end,
				"ownership schema is incomplete" },
			{ assign("HEX_LENGTH", "0"), "ownership digest length is invalid" },
			{ assign("HEX_LENGTH", "-4"), "ownership digest length is invalid" },
			{ assign("HEX_LENGTH", "1.5"), "ownership digest length is invalid" },
			{ assign("HEX_LENGTH", "many"), "ownership digest length is invalid" },
		}
		for _, key in ipairs({ "MANIFEST", "DRIVER_TREE", "SHARED_TREE", "DERIVED_TREE" }) do
			for _, value in ipairs({ ".", "..", "a/b", "", "a b" }) do
				cases[#cases + 1] = { assign(key, value), "ownership schema component is invalid" }
			end
		end
		for _, change in ipairs({
			assign("DRIVER_TREE", "_shared"), assign("DERIVED_TREE", "linux"),
			assign("DERIVED_TREE", "_shared"), assign("DERIVED_TREE", ".ergopti-owned-files"),
		}) do
			cases[#cases + 1] = { change, "ownership tree roots overlap" }
		end
		for _, key in ipairs({ "LAUNCHER", "DRIVER_SENTINEL", "SHARED_SENTINEL" }) do
			for _, value in ipairs({ "", "/a", "a/", "a//b", "./a", "a/..", "a\\b", "a\tb" }) do
				cases[#cases + 1] = { assign(key, value), "ownership schema path is invalid" }
			end
		end
		for _, value in ipairs({ "Unit", "a1", "unit unit" }) do
			cases[#cases + 1] = { assign("EXTERNAL_RECORDS", value), "ownership external record is invalid" }
		end
		for index, case in ipairs(cases) do
			local schema, reason = schema_of(case[1])
			helpers.assert_nil(schema, "case " .. index)
			helpers.assert_eq(reason, case[2], "case " .. index)
		end
		with_tree(function(_, current)
			helpers.assert_eq({ Receipt.read_schema(current .. "/absent") }, { nil, "ownership schema unavailable" })
		end)
	end)
end)

helpers.describe("installation receipt rows", function()
	local digest = Crypto.sha256("x")
	local function row(path, value) return (value or digest) .. "\t" .. path .. "\n" end
	local SENTINELS = row("linux/ergopti_hotstrings.lua") .. row("_shared/core/i18n/data/locales/en.json")

	helpers.it("(receipt-rows) lists files, their folders and the external records", function()
		local schema = fixed_schema()
		local record = assert(Receipt.parse(SENTINELS .. row("linux/a/b/c") .. row("bin/ergopti-hotstrings")
			.. row("@unit"), schema))
		helpers.assert_eq(record.files["linux/a/b/c"], digest)
		helpers.assert_eq(record.files["bin/ergopti-hotstrings"], digest)
		helpers.assert_eq(record.directories["linux/a/b"], true)
		helpers.assert_eq(record.directories["linux"], true)
		helpers.assert_eq(record.directories["_shared/core/i18n/data"], true)
		helpers.assert_eq(record.external, { digest .. "\t@unit\n" })
		helpers.assert_nil(record.files["@unit"])
	end)

	helpers.it("(receipt-rows) a receipt that is not whole or leaves the payload is refused", function()
		local schema = fixed_schema()
		local function refused(bytes, reason)
			local record, why = Receipt.parse(bytes, schema)
			helpers.assert_nil(record, tostring(bytes))
			helpers.assert_eq(why, reason, tostring(bytes))
		end
		local whole = "ownership receipt is not complete LF text"
		refused(nil, whole)
		refused("", whole)
		refused(SENTINELS:sub(1, -2), whole)
		refused(SENTINELS .. "\0\n", whole)
		refused(SENTINELS .. "\r\n", whole)
		local invalid = "ownership receipt has an invalid or duplicate row"
		for _, bad in ipairs({ "text\n", row("linux/a", digest:sub(2)), row("linux/a", digest .. "a"),
			row("linux/a", digest:upper()), row("/linux/a"), row("linux/../a"), row("linux/a\tb"),
			row("linux/ergopti_hotstrings.lua") }) do
			refused(SENTINELS .. bad, invalid)
		end
		for _, path in ipairs({ "etc/passwd", "linuxx/a", "_sharedx/a", "linux", "@unknown",
			"bin/ergopti-hotstrings.bak" }) do
			refused(SENTINELS .. row(path), "ownership receipt path escapes payload roots")
		end
		local lacks = "ownership receipt lacks installation sentinels"
		refused(row("linux/ergopti_hotstrings.lua"), lacks)
		refused(row("_shared/core/i18n/data/locales/en.json"), lacks)
	end)
end)

helpers.describe("installation receipt of a tree", function()
	helpers.it("(receipt-tree) an unchanged installation is owned, by its identity", function()
		with_tree(function(root, current)
			helpers.assert_eq(Receipt.verify(root, current), identity(root))
			-- Compiled after the receipt, and empty folders inside the payload.
			mkdirs(root, ".bytecode/x")
			write(root .. "/.bytecode/x/y", "z")
			mkdirs(root, "linux/sub/empty/more")
			mkdirs(root, "_shared/empty")
			helpers.assert_eq(Receipt.verify(root, current), identity(root))
		end)
	end)

	helpers.it("(receipt-tree) any change, addition or removal keeps the folder", function()
		local changes = {
			function(root) write(root .. "/linux/sub/deep/a.lua", "return 3\n") end,
			function(root) write(root .. "/linux/sub/notes.txt", "mine") end,
			function(root) write(root .. "/notes.txt", "mine") end,
			function(root) mkdirs(root, "mine") end,
			function(root) mkdirs(root, "bin/mine") end,
			function(root) mkdirs(root, "linux/empty"); write(root .. "/linux/empty/mine", "x") end,
			function(root) assert(uv.fs_symlink("/etc", root .. "/linux/link")) end,
			function(root) assert(uv.fs_unlink(root .. "/linux/sub/deep/a.lua")) end,
			function(root)
				assert(uv.fs_unlink(root .. "/linux/sub/deep/a.lua"))
				assert(uv.fs_symlink("/etc/hostname", root .. "/linux/sub/deep/a.lua"))
			end,
			function(root) write(root .. "/.bytecode", "not a folder") end,
		}
		for index, change in ipairs(changes) do
			with_tree(function(root, current)
				change(root)
				local owned, reason = Receipt.verify(root, current)
				helpers.assert_nil(owned, "change " .. index)
				helpers.assert_eq(reason, index == 8 and "backup payload is incomplete"
					or "backup tree is modified, unowned or ambiguous", "change " .. index)
			end)
		end
	end)

	helpers.it("(receipt-tree) without a schema, a receipt or a real folder nothing is owned", function()
		with_tree(function(root, current)
			helpers.assert_eq({ Receipt.verify(root, root) }, { nil, "ownership schema unavailable" })
			assert(uv.fs_symlink(root, root .. ".link"))
			local owned = Receipt.verify(root .. ".link", current)
			helpers.assert_nil(owned)
			assert(uv.fs_unlink(root .. ".link"))
			assert(uv.fs_unlink(root .. "/.ergopti-owned-files"))
			helpers.assert_eq({ Receipt.verify(root, current) },
				{ nil, "ownership receipt is not complete LF text" })
		end)
	end)

	helpers.it("(receipt-native) metadata that cannot be read refuses", function()
		local unavailable = { nil, "native ownership metadata unavailable" }
		for _, name in ipairs({ "fs_lstat", "fs_scandir", "fs_scandir_next" }) do
			with_native(function(real)
				local copy = {}
				for key, value in pairs(real) do copy[key] = value end
				copy[name] = nil
				return copy
			end, function()
				helpers.assert_eq({ Receipt.verify("/x", "/y") }, unavailable, name)
			end)
		end
		with_native(function() return true end, function()
			helpers.assert_eq({ Receipt.verify("/x", "/y") }, unavailable)
		end)
	end)
end)

helpers.describe("installation receipt of a tree", function()
	helpers.it("(receipt-native) an entry that changes or lies while read is not owned", function()
		local function refused(overrides, label)
			with_tree(function(root, current)
				with_native(native_over(function(real) return overrides(real, root) end), function()
					helpers.assert_nil((Receipt.verify(root, current)), label)
				end)
			end)
		end
		for _, key in ipairs({ "dev", "ino", "mode", "size", "mtime", "ctime" }) do
			for _, value in ipairs({ -1, 1.5, 2 ^ 60, "1" }) do
				if not (value == -1 and (key == "mtime" or key == "ctime")) then
					refused(function(real)
						return { fs_lstat = function(path)
							local stat = real.fs_lstat(path)
							stat[key] = value
							return stat
						end }
					end, key .. "=" .. tostring(value))
				end
			end
		end
		for _, broken in ipairs({ { sec = 1.5, nsec = 0 }, { sec = 0, nsec = -1 }, { sec = 0, nsec = 1000000000 },
			{ sec = 2 ^ 60, nsec = 0 }, { sec = -2 ^ 60, nsec = 0 } }) do
			refused(function(real)
				return { fs_lstat = function(path)
					local stat = real.fs_lstat(path)
					stat.mtime = broken
					return stat
				end }
			end, "stamp " .. broken.sec .. "/" .. broken.nsec)
		end
		refused(function() return { fs_lstat = function() error("no access") end } end, "lstat raises")
		refused(function() return { fs_scandir = function() return nil end } end, "listing refused")
		refused(function() return { fs_scandir_next = function() return nil, "EIO" end } end, "listing fails")
		for _, name in ipairs({ ".", "..", "a/b" }) do
			refused(function(real)
				local sent = false
				return { fs_scandir_next = function(request)
					if sent then return real.fs_scandir_next(request) end
					sent = true
					return name
				end }
			end, "entry " .. name)
		end
		for _, target in ipairs({ "/linux/sub/deep/a.lua", "/linux/sub", "", "/.ergopti-owned-files" }) do
			refused(function(real, root)
				local seen = 0
				return { fs_lstat = function(path)
					local stat = real.fs_lstat(path)
					if path == root .. target then
						seen = seen + 1
						if seen > 1 then stat.ino = stat.ino + 1 end
					end
					return stat
				end }
			end, "changed " .. target)
		end
	end)

	helpers.it("(receipt-native) stamps before the epoch are ordinary stamps", function()
		with_tree(function(root, current)
			with_native(native_over(function(real)
				return { fs_lstat = function(path)
					local stat = real.fs_lstat(path)
					stat.mtime = { sec = -5, nsec = 999999999 }
					return stat
				end }
			end), function()
				helpers.assert_eq(Receipt.verify(root, current), identity(root))
			end)
		end)
	end)
end)

helpers.describe("current installation receipt", function()
	helpers.it("(receipt-current) reads a regular receipt, tells absence from failure", function()
		with_tree(function(root, _, rows)
			local path = root .. "/.ergopti-owned-files"
			helpers.assert_eq({ Receipt.read_current(path) }, { table.concat(rows), "ok" })
			helpers.assert_eq({ Receipt.read_current(root .. "/none") }, { nil, "absent" })
			helpers.assert_eq({ Receipt.read_current(root) }, { nil, "error" })
			assert(uv.fs_symlink(path, root .. "/link"))
			helpers.assert_eq({ Receipt.read_current(root .. "/link") }, { nil, "error" })
		end)
	end)

	helpers.it("(receipt-current) a native failure is never read as absence", function()
		local function status(native)
			local result
			with_tree(function(root)
				with_native(native, function()
					result = { Receipt.read_current(root .. "/.ergopti-owned-files") }
				end)
			end)
			return result
		end
		local failed = { nil, "error" }
		helpers.assert_eq(status(function() return true end), failed)
		helpers.assert_eq(status(function() return {} end), failed)
		helpers.assert_eq(status(native_over(function()
			return { fs_lstat = function() error("x") end }
		end)), failed)
		helpers.assert_eq(status(native_over(function()
			return { fs_lstat = function() return nil, "denied", "EACCES" end }
		end)), failed)
		helpers.assert_eq(status(native_over(function(real)
			local calls = 0
			return { fs_lstat = function(path)
				calls = calls + 1
				local stat = real.fs_lstat(path)
				if calls > 2 then stat.ino = stat.ino + 1 end
				return stat
			end }
		end)), failed)
	end)
end)
