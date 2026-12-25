--- tests/unit/settings/migration/test_legacy_folder_ports_mutation.lua

--- ==============================================================================
--- MODULE: Legacy Folder Migration Native Ports
--- DESCRIPTION:
--- Runs each native effect of the Linux migration on a private scratch folder,
--- its refusals included, then with libuv absent or older: a port that answers
--- wrongly here moves, hides or truncates the user's files.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")

local MODULE = "settings.engine.migration.legacy_folder_migration"

--- The native ports of a module loaded over one libuv (false: none installed).
local function ports_over(luv)
	return helpers.load_module_with_dependency(MODULE, "luv", luv).native_ports()
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- Runs a case in a scratch folder whose name needs quoting.
local function in_scratch(fn)
	local root = os.tmpname()
	os.remove(root)
	local dir = root .. "/it's a $folder"
	assert(uv.fs_mkdir(root, 448))
	assert(uv.fs_mkdir(dir, 448))
	local ok, err = pcall(fn, dir)
	os.execute("rm -rf -- '" .. root .. "'")
	if not ok then error(err, 0) end
end

--- Runs fn with os.execute answering `result`; returns fn's result and the commands.
local function with_execute(result, fn)
	local execute, commands = os.execute, {}
	os.execute = function(command) commands[#commands + 1] = command; return result end
	local ok, answer = pcall(fn)
	os.execute = execute
	if not ok then error(answer, 0) end
	return answer, commands
end

--- Runs fn while the files io.open gives out for writing are wrapped by `wrap`.
local function with_open(wrap, fn)
	local open = io.open
	io.open = function(path, mode)
		local file, why = open(path, mode)
		if file and mode == "wb" then return wrap(file) end
		return file, why
	end
	local ok, answer = pcall(fn)
	io.open = open
	if not ok then error(answer, 0) end
	return answer
end





-- ==========================
-- ==========================
-- ======= 1/ Entries =======
-- ==========================
-- ==========================

helpers.describe("legacy folder ports: entries", function()
	helpers.it("sees every entry itself, with libuv or with the shell", function()
		in_scratch(function(dir)
			write(dir .. "/file", "x")
			assert(uv.fs_symlink(dir .. "/nowhere", dir .. "/dangling"))
			for name, luv in pairs({ libuv = uv, none = false, old = { fs_scandir = uv.fs_scandir } }) do
				local exists = ports_over(luv).exists
				helpers.assert_eq({ exists(dir), exists(dir .. "/file"), exists(dir .. "/dangling"), exists(dir .. "/absent") },
					{ true, true, true, false }, name)
			end
		end)
	end)

	helpers.it("starts no process at boot for what libuv answers", function()
		in_scratch(function(dir)
			local ports = ports_over(uv)
			local answers, commands = with_execute(256, function()
				return { ports.exists(dir), ports.exists(dir .. "/absent"), ports.make_dir(dir) }
			end)
			helpers.assert_eq({ answers, commands }, { { true, false, true }, {} })
		end)
	end)

	helpers.it("accepts both os.execute conventions for success and nothing else", function()
		local exists = ports_over(false).exists
		for _, case in ipairs({ { true, true }, { 0, true }, { 1, false }, { 256, false }, { false, false } }) do
			local answer, commands = with_execute(case[1], function() return exists("/a'b") end)
			helpers.assert_eq(answer, case[2], tostring(case[1]))
			helpers.assert_eq(commands, { "test -e '/a'\\''b' || test -L '/a'\\''b'" })
		end
	end)

	helpers.it("recognises one folder reached by two names, and no other pair", function()
		in_scratch(function(dir)
			assert(uv.fs_mkdir(dir .. "/new", 448))
			assert(uv.fs_mkdir(dir .. "/other", 448))
			assert(uv.fs_symlink(dir .. "/new", dir .. "/link"))
			local same = ports_over(uv).same_object
			helpers.assert_eq(same(dir .. "/link", dir .. "/new"), true)
			helpers.assert_eq(same(dir .. "/other", dir .. "/new"), false)
			helpers.assert_eq(same(dir .. "/absent", dir .. "/new"), false)
			helpers.assert_eq(same(dir .. "/new", dir .. "/absent"), false)
			helpers.assert_eq(same(dir .. "/absent", dir .. "/gone"), false)
			helpers.assert_eq(ports_over(false).same_object(dir .. "/link", dir .. "/new"), false, "unknown without libuv")
		end)
	end)

	helpers.it("needs both the device and the inode to agree", function()
		local stats = { a = { dev = 1, ino = 7 }, b = { dev = 2, ino = 7 }, c = { dev = 1, ino = 8 }, d = { dev = 1, ino = 7 } }
		local same = ports_over({ fs_stat = function(path) return stats[path] end }).same_object
		helpers.assert_eq({ same("a", "b"), same("a", "c"), same("a", "d") }, { false, false, true })
	end)
end)





-- ==========================
-- ==========================
-- ======= 2/ Folders =======
-- ==========================
-- ==========================

helpers.describe("legacy folder ports: folders", function()
	helpers.it("lists the names of a folder, and says why it cannot", function()
		in_scratch(function(dir)
			for _, name in ipairs({ "b", "a\nz", ".hidden" }) do write(dir .. "/" .. name, "") end
			local list = ports_over(uv).list
			local names = list(dir)
			table.sort(names)
			helpers.assert_eq(names, { ".hidden", "a\nz", "b" })
			assert(uv.fs_mkdir(dir .. "/empty", 448))
			helpers.assert_eq({ list(dir .. "/empty") }, { {} })
			local none, why = list(dir .. "/absent")
			helpers.assert_eq(none, nil)
			helpers.assert_contains(why, "ENOENT")
			none, why = ports_over(false).list(dir)
			helpers.assert_eq(none, nil, "never read as an empty folder")
			helpers.assert_eq(why, "libuv (luv) is unavailable")
		end)
	end)

	helpers.it("refuses a listing cut short by a read error", function()
		local left = { "a", "b" }
		local list = ports_over({
			fs_scandir = function(dir) return { dir = dir } end,
			fs_scandir_next = function(request)
				assert(request.dir == "/d", "the request that was opened")
				local name = table.remove(left, 1)
				if name then return name, "file" end
				return nil, "EIO: i/o error"
			end,
		}).list
		helpers.assert_eq({ (list("/d")) }, {}, "a partial listing is no listing")
		left = {}
		helpers.assert_eq(select(2, list("/d")), "EIO: i/o error")
	end)

	helpers.it("creates a folder with its parents, and keeps one already there", function()
		in_scratch(function(dir)
			write(dir .. "/file", "x")
			for name, luv in pairs({ libuv = uv, none = false, old = { fs_lstat = uv.fs_lstat } }) do
				local make_dir = ports_over(luv).make_dir
				helpers.assert_eq({ make_dir(dir), make_dir(dir .. "/" .. name .. "/b"), make_dir(dir .. "/file") },
					{ true, true, false }, name)
				helpers.assert_eq(uv.fs_stat(dir .. "/" .. name .. "/b").type, "directory", name)
			end
			helpers.assert_eq(read(dir .. "/file"), "x")
		end)
		local answer, commands = with_execute(256, function() return ports_over(uv).make_dir("/absent folder/x") end)
		helpers.assert_eq(answer, false)
		helpers.assert_eq(commands, { helpers.program("mkdir") .. " -p -- '/absent folder/x' 2>/dev/null" })
	end)

	helpers.it("removes an empty folder only", function()
		in_scratch(function(dir)
			assert(uv.fs_mkdir(dir .. "/empty", 448))
			assert(uv.fs_mkdir(dir .. "/full", 448))
			write(dir .. "/full/data", "x")
			local remove = ports_over(uv).remove_empty_dir
			helpers.assert_eq({ remove(dir .. "/empty"), remove(dir .. "/full"), remove(dir .. "/absent") },
				{ true, false, false })
			helpers.assert_eq(uv.fs_stat(dir .. "/empty"), nil)
			helpers.assert_eq(read(dir .. "/full/data"), "x")
		end)
		local _, commands = with_execute(0, function() return ports_over(uv).remove_empty_dir("/a b") end)
		helpers.assert_eq(commands, { helpers.program("rmdir") .. " -- '/a b' 2>/dev/null" })
	end)

	helpers.it("renames without ever replacing", function()
		in_scratch(function(dir)
			write(dir .. "/old", "OLD")
			write(dir .. "/taken", "NEW")
			local rename = ports_over(uv).rename
			helpers.assert_eq({ rename(dir .. "/old", dir .. "/taken") }, { false, "EEXIST" })
			helpers.assert_eq({ read(dir .. "/old"), read(dir .. "/taken") }, { "OLD", "NEW" })
			helpers.assert_eq((rename(dir .. "/old", dir .. "/free")), true)
			helpers.assert_eq({ (read(dir .. "/old")) }, {})
			helpers.assert_eq(read(dir .. "/free"), "OLD")
		end)
	end)
end)





-- ================================
-- ================================
-- ======= 3/ File contents =======
-- ================================
-- ================================

helpers.describe("legacy folder ports: file contents", function()
	helpers.it("reads the exact bytes, and nothing for an absent file", function()
		in_scratch(function(dir)
			write(dir .. "/file", "a\r\n\0b\n")
			local ports = ports_over(uv)
			helpers.assert_eq(ports.read(dir .. "/file"), "a\r\n\0b\n")
			helpers.assert_eq(ports.read(dir .. "/absent"), nil)
		end)
	end)

	helpers.it("replaces a file whole and leaves no stage", function()
		in_scratch(function(dir)
			write(dir .. "/file", "a longer previous text")
			local ports = ports_over(uv)
			helpers.assert_eq(ports.write(dir .. "/file", "new\r\n\0"), true)
			helpers.assert_eq(ports.write(dir .. "/created", ""), true)
			helpers.assert_eq({ read(dir .. "/file"), read(dir .. "/created") }, { "new\r\n\0", "" })
			local names = ports.list(dir)
			table.sort(names)
			helpers.assert_eq(names, { "created", "file" })
		end)
	end)

	helpers.it("goes through its stage, so a reader never sees half a file", function()
		in_scratch(function(dir)
			write(dir .. "/file", "old")
			local during, stages
			with_open(function(file)
				stages = ports_over(uv).list(dir)
				return { write = function(_, text) return file:write(text) end,
					close = function() local closed = file:close(); during = read(dir .. "/file"); return closed end }
			end, function() return ports_over(uv).write(dir .. "/file", "new") end)
			table.sort(stages)
			helpers.assert_eq(stages, { "file", "file.migration-stage" }, "beside the file, on its volume")
			helpers.assert_eq(during, "old", "the file is untouched until the new text is complete")
			helpers.assert_eq(read(dir .. "/file"), "new")
		end)
	end)

	helpers.it("keeps the file and removes the stage after each refusal", function()
		in_scratch(function(dir)
			local ports = ports_over(uv)
			helpers.assert_eq(ports.write(dir .. "/absent/file", "new"), false, "no folder for the stage")
			local cases = {
				write = function(file) return { write = function() return nil, "ENOSPC" end,
					close = function() return file:close() end } end,
				close = function(file) return { write = function(_, text) file:write(text); return file end,
					close = function() file:close(); return nil, "ENOSPC" end } end,
			}
			for name, wrap in pairs(cases) do
				write(dir .. "/file", "old")
				helpers.assert_eq(with_open(wrap, function() return ports.write(dir .. "/file", "new") end), false, name)
				helpers.assert_eq(read(dir .. "/file"), "old", name)
				helpers.assert_eq(ports.list(dir), { "file" }, name)
			end
			-- A folder holding data at the target refuses the final rename.
			os.remove(dir .. "/file")
			assert(uv.fs_mkdir(dir .. "/taken", 448))
			write(dir .. "/taken/data", "x")
			helpers.assert_eq(ports.write(dir .. "/taken", "new"), false)
			helpers.assert_eq(ports.list(dir), { "taken" })
			helpers.assert_eq(read(dir .. "/taken/data"), "x")
		end)
	end)
end)
