--- tests/unit/core/fs/engine/test_native_directory.lua

--- ==============================================================================
--- MODULE: Native Directory Listing
--- DESCRIPTION:
--- The hotstring packs, the log purge and the source watchers believe this
--- listing: an entry lost, a link followed or a refusal read as "empty" would
--- hide a pack or delete the wrong file. Real trees prove the common answers, a
--- replaced libuv the refusals a healthy file system never gives.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")
local MODULE = "core.fs.engine.native_directory"
local Directory = require(MODULE)

--- Runs a body in its own folder, then removes the folder.
--- @param body function Receives the folder.
local function with_folder(body)
	local dir = assert(uv.fs_mkdtemp(uv.os_tmpdir() .. "/ergopti-dir-XXXXXX"))
	local ok, err = pcall(body, dir)
	assert(os.execute(helpers.program("rm") .. " -rf '" .. dir .. "'"))
	if not ok then error(err, 0) end
end

--- Creates an empty file.
--- @param path string
local function touch(path) assert(assert(io.open(path, "wb")):close()) end

--- Loads the listing over a replaced libuv.
--- @param value any What require("luv") answers, or nil to make it raise.
--- @return table
local function load_over(value)
	local loaded, preload = package.loaded.luv, package.preload.luv
	package.loaded.luv = value
	if value == nil then package.preload.luv = function() error("no luv in this fixture") end end
	local ok, result = pcall(helpers.fresh_module, MODULE)
	package.loaded.luv, package.preload.luv = loaded, preload
	if not ok then error(result, 0) end
	return result
end

--- A libuv that lists one folder in the given batches and records its close.
--- @param batches table Each readdir answer: a batch, or { refused = { message, code } }.
--- @param overrides table|nil Native functions to replace.
--- @return table listing
--- @return table state { closed = n, lstat = paths asked }
local function scripted(batches, overrides)
	local state = { closed = 0, lstat = {}, index = 0 }
	local port = {
		fs_opendir = function(_, callback, count)
			helpers.assert_nil(callback, "a callback would make the call asynchronous")
			helpers.assert_true(count > 0)
			return "dir"
		end,
		fs_readdir = function(dir)
			helpers.assert_eq(dir, "dir")
			state.index = state.index + 1
			local batch = batches[state.index]
			if batch and batch.refused then return nil, batch.refused[1], batch.refused[2] end
			return batch
		end,
		fs_closedir = function(dir)
			helpers.assert_eq(dir, "dir")
			state.closed = state.closed + 1
			return true
		end,
		fs_lstat = function(path) state.lstat[#state.lstat + 1] = path; return { type = "file" } end,
		fs_stat = function() return { type = "file" } end,
	}
	for name, value in pairs(overrides or {}) do port[name] = value end
	return load_over(port), state
end

helpers.describe("native directory: what a path is", function()
	helpers.it("names the kind of an entry itself, and of what a link leads to", function()
		with_folder(function(dir)
			touch(dir .. "/file")
			assert(uv.fs_mkdir(dir .. "/folder", 448))
			for name, target in pairs({ to_file = "file", to_folder = "folder", dangling = "none" }) do
				assert(uv.fs_symlink(dir .. "/" .. target, dir .. "/" .. name))
			end
			assert(os.execute(helpers.program("mkfifo") .. " '" .. dir .. "/pipe'"))
			for name, kinds in pairs({
				file = { "file", "file" }, folder = { "directory", "directory" }, pipe = { "other", "other" },
				to_file = { "link", "file" }, to_folder = { "link", "directory" },
			}) do
				helpers.assert_eq({ Directory.kind(dir .. "/" .. name), Directory.target_kind(dir .. "/" .. name) }, kinds, name)
				helpers.assert_eq(Directory.stat(dir .. "/" .. name).kind, kinds[1], name)
			end
			helpers.assert_eq(Directory.kind(dir .. "/dangling"), "link")
			for _, answer in ipairs({ { Directory.target_kind(dir .. "/dangling") }, { Directory.kind(dir .. "/none") },
				{ Directory.stat(dir .. "/none") } }) do
				helpers.assert_nil(answer[1])
				helpers.assert_contains(answer[2], "ENOENT")
				helpers.assert_eq(answer[3], "ENOENT")
			end
		end)
	end)

	helpers.it("refuses a path no file can have before asking the kernel", function()
		for _, path in ipairs({ "", 12, false, "\0/tmp", "/tmp\0x" }) do
			for _, name in ipairs({ "stat", "kind", "target_kind", "entries" }) do
				local answer, message, code = Directory[name](path)
				helpers.assert_nil(answer, name)
				helpers.assert_contains(message, "invalid")
				helpers.assert_eq(code, "EINVAL", name)
			end
		end
	end)

	helpers.it("gives the modification time with its fraction", function()
		with_folder(function(dir)
			touch(dir .. "/file")
			assert(uv.fs_utime(dir .. "/file", 1700000000.25, 1700000000.25))
			helpers.assert_eq(Directory.stat(dir .. "/file").modified, 1700000000.25)
		end)
		-- Near the epoch a double keeps every nanosecond.
		local listing = scripted({}, { fs_lstat = function() return { type = "file", mtime = { sec = 2, nsec = 500000000 } } end })
		helpers.assert_eq(listing.stat("/x").modified, 2.5)
	end)

	helpers.it("gives no modification time when the backend reports half of one", function()
		for _, mtime in ipairs({ false, "now", { sec = 5 }, { nsec = 5 }, { sec = "5", nsec = 5 } }) do
			local listing = scripted({}, { fs_lstat = function() return { type = "file", mtime = mtime } end })
			helpers.assert_eq(listing.stat("/x"), { kind = "file" })
		end
	end)

	helpers.it("identifies a physical folder, never a link to one", function()
		with_folder(function(dir)
			assert(uv.fs_symlink(dir, dir .. "/link"))
			local stat = assert(uv.fs_stat(dir))
			helpers.assert_eq(Directory.directory_identity(dir), { dev = stat.dev, ino = stat.ino })
			helpers.assert_eq({ Directory.directory_identity(dir .. "/link") }, { nil, "directory identity unavailable" })
			local identity, message = Directory.directory_identity(dir .. "/none")
			helpers.assert_nil(identity)
			helpers.assert_contains(message, "ENOENT")
		end)
	end)

	helpers.it("identifies nothing from half an identity", function()
		for _, stat in ipairs({ { type = "directory", dev = 1 }, { type = "directory", ino = 1 }, { type = "directory", dev = 1, ino = "2" } }) do
			local listing = scripted({}, { fs_lstat = function() return stat end })
			helpers.assert_nil((listing.directory_identity("/x")))
		end
	end)
end)

helpers.describe("native directory: a listing", function()
	helpers.it("composes a child path the way find prints it", function()
		for parent, path in pairs({ ["d"] = "d/x", ["d/"] = "d/x", ["d//"] = "d//x", ["/"] = "/x", ["/a/b"] = "/a/b/x" }) do
			helpers.assert_eq(Directory.join(parent, "x"), path)
		end
	end)

	helpers.it("lists every entry of a large folder once", function()
		with_folder(function(dir)
			local expected = {}
			for index = 1, 200 do
				expected[index] = string.format("f%03d", index)
				touch(dir .. "/" .. expected[index])
			end
			local names = {}
			for index, entry in ipairs(assert(Directory.entries(dir))) do
				helpers.assert_eq(entry.kind, "file")
				names[index] = entry.name
			end
			table.sort(names)
			helpers.assert_eq(names, expected)
		end)
	end)

	helpers.it("keeps the kernel's order and drops the folder and its parent", function()
		local listing, state = scripted({
			{ { name = "z", type = "file" }, { name = ".", type = "directory" }, { name = "a", type = "directory" } },
			{ { name = "..", type = "directory" }, { name = "...", type = "link" }, { name = "m", type = "socket" } },
		})
		helpers.assert_eq({ listing.entries("/x") }, { { { name = "z", kind = "file" }, { name = "a", kind = "directory" },
			{ name = "...", kind = "link" }, { name = "m", kind = "other" } } })
		helpers.assert_eq(state.lstat, {}, "the directory entry already names the kind")
		helpers.assert_eq(state.closed, 1)
	end)

	helpers.it("asks lstat for the kind a file system leaves unknown", function()
		local kinds = { ["/x/a"] = "directory", ["/x/b"] = "link" }
		local listing = scripted({ { { name = "a", type = "unknown" }, { name = "b" }, { name = "gone" } } }, {
			fs_lstat = function(path)
				if not kinds[path] then return nil, "ENOENT: gone", "ENOENT" end
				return { type = kinds[path] }
			end })
		helpers.assert_eq(listing.entries("/x"), { { name = "a", kind = "directory" }, { name = "b", kind = "link" },
			{ name = "gone", kind = "other" } })
	end)

	helpers.it("refuses the whole listing on any refusal but an absent entry", function()
		local entry = { { name = "a" } }
		for name, case in pairs({
			opendir = { {}, { fs_opendir = function() return nil, "opendir refused", "EACCES" end }, 0 },
			readdir = { { entry, { refused = { "readdir refused", "EIO" } } }, {}, 1 },
			lstat = { { entry }, { fs_lstat = function() return nil, "lstat refused", "EACCES" end }, 1 },
		}) do
			local listing, state = scripted(case[1], case[2])
			local code = name == "readdir" and "EIO" or "EACCES"
			helpers.assert_eq({ listing.entries("/x") }, { nil, name .. " refused", code })
			helpers.assert_eq(state.closed, case[3], name .. ": an opened folder is closed")
		end
	end)

	helpers.it("refuses a listing whose folder did not close", function()
		local entry = { { name = "a", type = "file" } }
		for _, case in ipairs({ { "closing failed", "EIO" }, { nil, nil } }) do
			local listing = scripted({ entry }, { fs_closedir = function() return nil, case[1], case[2] end })
			helpers.assert_eq({ listing.entries("/x") }, { nil, case[1] or "closedir refused", case[2] })
		end
	end)

	helpers.it("raises on a name no entry can carry, once the folder is closed", function()
		for _, entry in ipairs({ { name = "" }, { name = "a/b" }, { name = "a\0b" }, { name = 7 }, {}, "a" }) do
			local listing, state = scripted({ { entry } })
			local ok, err = pcall(listing.entries, "/x/y")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(err, "native_directory: the native listing of /x/y returned an invalid entry name")
			helpers.assert_eq(state.closed, 1)
		end
	end)

	helpers.it("gives the visible names, none for a folder that cannot be read", function()
		local listing = scripted({ { { name = ".hidden", type = "file" }, { name = "b", type = "file" }, { name = "a.b", type = "directory" } } })
		helpers.assert_eq(listing.visible_names("/x"), { "b", "a.b" })
		helpers.assert_eq(Directory.visible_names("/nonexistent/ergopti"), {})
	end)
end)

helpers.describe("native directory: a walk", function()
	--- Walks a real tree and gives what was visited, sorted by path.
	--- @param root string
	--- @param max_depth number|nil
	--- @return table visited Lines "depth kind relative path".
	local function visited(root, max_depth)
		local lines, seen = {}, {}
		Directory.walk(root, max_depth, function(path, kind, depth)
			local parent = path:match("^(.*)/[^/]*$")
			helpers.assert_true(depth == 0 or seen[parent], "a folder comes before what it holds")
			seen[path] = true
			lines[#lines + 1] = depth .. " " .. kind .. " " .. path:sub(#root + 1)
		end)
		table.sort(lines)
		return lines
	end

	helpers.it("visits a folder before its content, to the asked depth, and follows no link", function()
		with_folder(function(dir)
			assert(uv.fs_mkdir(dir .. "/a", 448))
			assert(uv.fs_mkdir(dir .. "/a/b", 448))
			touch(dir .. "/a/b/deep")
			assert(uv.fs_symlink(dir .. "/a", dir .. "/link"))
			local root, first = "0 directory ", { "1 directory /a", "1 link /link" }
			helpers.assert_eq(visited(dir, 0), { root })
			helpers.assert_eq(visited(dir, 1), { root, first[1], first[2] })
			helpers.assert_eq(visited(dir, 2), { root, first[1], first[2], "2 directory /a/b" })
			helpers.assert_eq(visited(dir), { root, first[1], first[2], "2 directory /a/b", "3 file /a/b/deep" })
			helpers.assert_eq(visited(dir .. "/link"), { "0 link " }, "a root that is a link is not entered")
		end)
	end)

	helpers.it("reports a folder it cannot list and goes on with the next one", function()
		local opened = {}
		local listing = scripted({ { { name = "shut", type = "directory" }, { name = "last", type = "file" } } }, {
			fs_lstat = function() return { type = "directory" } end,
			fs_opendir = function(path)
				opened[#opened + 1] = path
				if path == "/x/shut" then return nil, "refused", "EACCES" end
				return "dir"
			end })
		local paths, errors = {}, {}
		local function visit(path) paths[#paths + 1] = path end
		listing.walk("/x", nil, visit, function(...) errors[#errors + 1] = { ... } end)
		helpers.assert_eq(paths, { "/x", "/x/shut", "/x/last" })
		helpers.assert_eq(errors, { { "/x/shut", "refused", "EACCES" } })
		listing.walk("/x/shut", nil, visit)
		helpers.assert_eq(paths[4], "/x/shut", "a walk without an error callback goes on too")
	end)

	helpers.it("reports a root that cannot be inspected and visits nothing", function()
		local errors, visits = {}, 0
		local function visit() visits = visits + 1 end
		Directory.walk("/nonexistent/ergopti", nil, visit, function(path, message, code)
			helpers.assert_contains(message, "ENOENT")
			errors[#errors + 1] = path .. " " .. code
		end)
		Directory.walk("/nonexistent/ergopti", nil, visit)
		helpers.assert_eq(errors, { "/nonexistent/ergopti ENOENT" })
		helpers.assert_eq(visits, 0)
	end)

	helpers.it("blames its caller for a missing root or visitor", function()
		local function visit() end
		for _, case in ipairs({ { nil, visit, "path" }, { 12, visit, "path" }, { "", visit, "path" }, { "/tmp\0x", visit, "path" }, { "/tmp", nil, "visit" } }) do
			local ok, err = pcall(function() Directory.walk(case[1], 0, case[2]) end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "test_native_directory.lua")
			helpers.assert_contains(err, "needs a " .. (case[3] == "path" and "nonempty path" or "visit function"))
		end
	end)
end)

helpers.describe("native directory: a runtime without libuv", function()
	helpers.it("loads, then raises at the caller instead of answering an empty folder", function()
		local complete = {}
		for _, name in ipairs({ "fs_opendir", "fs_readdir", "fs_closedir", "fs_lstat", "fs_stat" }) do complete[name] = uv[name] end
		helpers.assert_eq(load_over(complete).kind("/"), "directory", "the reference backend answers")
		local backends = { false, "luv" }
		for name in pairs(complete) do
			local partial = {}
			for other, call in pairs(complete) do if other ~= name then partial[other] = call end end
			backends[#backends + 1] = partial
		end
		for _, backend in ipairs(backends) do
			local listing = load_over(backend or nil)
			local ok, err = pcall(function() local stat = listing.stat("/"); return stat end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "test_native_directory.lua")
			helpers.assert_contains(err, "is required")
		end
	end)
end)
