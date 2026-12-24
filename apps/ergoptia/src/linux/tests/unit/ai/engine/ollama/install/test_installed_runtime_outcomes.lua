--- tests/unit/ai/engine/ollama/install/test_installed_runtime_outcomes.lua

--- ==============================================================================
--- MODULE: Managed Runtime Descriptor Outcomes
--- DESCRIPTION:
--- Damages one native receipt of a complete installed tree at a time and checks
--- the status and closed reason of the capture, then the drift each captured
--- field must reveal and the listeners a logical release calls.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "ai.engine.ollama.installed_runtime"
local ROOT = "/managed/ollama"
local BINARY, LIBRARIES = ROOT .. "/bin/ollama", ROOT .. "/lib/ollama"
local LIBRARY = LIBRARIES .. "/libfixture.so"

local function pack(...) return { n = select("#", ...), ... } end

--- Loads a private copy with luv given, or absent.
local function load(luv)
	local restore = helpers.keep_loaded({ "luv" })
	local preload = package.preload.luv
	package.loaded.luv = nil
	package.preload.luv = function()
		if luv == nil then error("no native binding") end
		return luv
	end
	local ok, module = pcall(helpers.fresh_module, MODULE)
	package.preload.luv = preload
	restore()
	if not ok then error(module, 0) end
	return module
end

local Runtime = load()

--- A complete installed tree: a nested library folder, a file in it and a link.
--- @return table f nodes, fs, plan, resolver, capture()
local function fixture()
	local f = { nodes = {}, uid = 1000, ancestry = true, opened = {}, accessed = {} }
	local inode = 0
	function f.node(path, kind, mode)
		inode = inode + 1
		f.nodes[path] = { type = kind, uid = 1000, mode = mode, size = 4, dev = 7, ino = inode,
			mtime = { sec = 10, nsec = 1 }, ctime = { sec = 20, nsec = 2 } }
		return f.nodes[path]
	end
	for _, path in ipairs({ ROOT, ROOT .. "/bin", ROOT .. "/lib", LIBRARIES, LIBRARIES .. "/cuda" }) do f.node(path, "directory", 448) end
	f.node(BINARY, "file", 493)
	f.node(LIBRARY, "file", 420)
	f.node(LIBRARIES .. "/cuda/libcuda.so", "file", 420)
	local link = f.node(LIBRARIES .. "/libalias.so", "link", 511)
	link.target, link.resolved = "libfixture.so", LIBRARY
	f.fs = {
		getuid = function() return f.uid end,
		fs_lstat = function(path)
			local value = f.nodes[path]
			if value == nil then return nil, "missing", "ENOENT" end
			if type(value) ~= "table" then return value end
			local copy = {}
			for key, item in pairs(value) do
				copy[key] = type(item) == "table" and { sec = item.sec, nsec = item.nsec } or item
			end
			return copy
		end,
		fs_access = function(path, mode) f.accessed[#f.accessed + 1] = { path, mode }; return true end,
		fs_scandir = function(path)
			f.opened[#f.opened + 1] = path
			local names = {}
			for candidate, value in pairs(f.nodes) do
				local name = candidate:sub(#path + 2)
				if candidate:sub(1, #path + 1) == path .. "/" and not name:find("/", 1, true) then
					names[#names + 1] = { name, value.type }
				end
			end
			table.sort(names, function(a, b) return a[1] < b[1] end)
			return { names = names, index = 0 }
		end,
		fs_scandir_next = function(iterator)
			iterator.index = iterator.index + 1
			local row = iterator.names[iterator.index]
			if row then return row[1], row[2] end
		end,
		fs_readlink = function(path) return f.nodes[path].target end,
		fs_realpath = function(path) return f.nodes[path].resolved end,
	}
	f.plan = { directory = ROOT, executable = BINARY, libraries = LIBRARIES, uid = 1000 }
	f.resolver = { plan = function() return f.plan end, current = function() return f.ancestry end }
	function f.capture() return Runtime.capture(f.resolver, f.fs) end
	return f
end

--- Asserts one unavailable capture and its closed reason.
local function unavailable(result, reason, label)
	helpers.assert_eq(result, { status = "unavailable", reason = reason }, label)
end

helpers.describe("Managed runtime descriptor outcomes", function()
	helpers.it("(installed-runtime-outcomes) a complete tree is installed and names its files", function()
		local f = fixture()
		f.node(LIBRARIES .. "/a.so", "file", 420)
		local result = f.capture()
		helpers.assert_eq(result.status, "installed")
		helpers.assert_eq(result.runtime.files(), { BINARY, LIBRARIES .. "/a.so", LIBRARIES .. "/cuda/libcuda.so", LIBRARY })
		helpers.assert_eq(pack(result.runtime.current()), { n = 1, true })
		helpers.assert_eq(result.runtime.executable(), BINARY)
		helpers.assert_eq(f.accessed[1], { BINARY, "X" })
	end)

	helpers.it("(installed-runtime-outcomes) an incomplete resolver is refused", function()
		for label, resolver in pairs({ number = 7, plan = { current = function() end }, current = { plan = function() end } }) do
			unavailable(Runtime.capture(resolver, fixture().fs), "installed_runtime_resolver_unavailable", label)
		end
	end)

	helpers.it("(installed-runtime-outcomes) a native binding without one of its calls is refused", function()
		for _, name in ipairs({ "getuid", "fs_lstat", "fs_access", "fs_scandir", "fs_scandir_next", "fs_readlink", "fs_realpath" }) do
			local f = fixture()
			f.fs[name] = nil
			unavailable(f.capture(), "installed_runtime_native_unavailable", name)
		end
		unavailable(Runtime.capture(fixture().resolver, 7), "installed_runtime_native_unavailable", "number")
		unavailable(Runtime.capture(fixture().resolver), "installed_runtime_native_unavailable", "no luv")
		local f = fixture()
		helpers.assert_eq(load(f.fs).capture(f.resolver).status, "installed", "luv is the default binding")
	end)

	helpers.it("(installed-runtime-outcomes) an unusable plan is refused", function()
		for _, field in ipairs({ "directory", "executable", "libraries", "uid" }) do
			local f = fixture()
			f.plan[field] = nil
			unavailable(f.capture(), "installed_runtime_plan_unavailable", field)
		end
		local f = fixture()
		f.resolver.plan = function() return 7 end
		unavailable(f.capture(), "installed_runtime_plan_unavailable", "number")
		f.resolver.plan = function() error(f.plan) end
		unavailable(f.capture(), "installed_runtime_plan_unavailable", "raised")
	end)

	helpers.it("(installed-runtime-outcomes) another user or a stale ancestry is refused before the tree is read", function()
		for label, damage in pairs({
			user = function(f) f.uid = 2000 end,
			["user raised"] = function(f) f.fs.getuid = function() error(1000, 0) end end,
			ancestry = function(f) f.ancestry = false end,
			["truthy ancestry"] = function(f) f.ancestry = 1 end,
			["ancestry raised"] = function(f) f.resolver.current = function() error(true) end end,
		}) do
			local f = fixture()
			f.fs.fs_lstat = function() error("the tree must not be read") end
			damage(f)
			unavailable(f.capture(), "installed_runtime_ancestry_stale", label)
		end
	end)

	helpers.it("(installed-runtime-outcomes) missing is an absent target under a still current ancestry", function()
		local f = fixture()
		f.nodes[ROOT] = nil
		helpers.assert_eq(f.capture(), { status = "missing" })
		local lstat = f.fs.fs_lstat
		f.fs.fs_lstat = function(path) f.ancestry = false; return lstat(path) end
		unavailable(f.capture(), "absent", "the ancestry changed during the read")
		for label, read in pairs({
			raised = function() error("EIO") end,
			refused = function() return nil, "EACCES: denied", "EACCES" end,
			["a missing component of a path"] = function() return nil, "ENOTDIR", "ENOTDIR" end,
		}) do
			f = fixture()
			f.fs.fs_lstat = read
			unavailable(f.capture(), "installed_runtime_stat_refused", label)
		end
	end)
end)

helpers.describe("Managed runtime descriptor outcomes: identities", function()
	helpers.it("(installed-runtime-outcomes) every malformed or unsafe identity is refused", function()
		for label, damage in pairs({
			uid = function(n) n.uid = 0 end, mode = function(n) n.mode = "448" end, dev = function(n) n.dev = nil end,
			ino = function(n) n.ino = nil end, size = function(n) n.size = nil end, mtime = function(n) n.mtime = 7 end,
			ctime = function(n) n.ctime = 7 end, ["mtime.sec"] = function(n) n.mtime.sec = nil end,
			["mtime.nsec"] = function(n) n.mtime.nsec = nil end, ["ctime.sec"] = function(n) n.ctime.sec = "20" end,
			["ctime.nsec"] = function(n) n.ctime.nsec = "2" end, type = function(n) n.type = "fifo" end,
			["group write"] = function(n) n.mode = 448 + 16 end, ["other write"] = function(n) n.mode = 448 + 2 end,
		}) do
			for _, path in ipairs({ ROOT, BINARY, LIBRARY }) do
				local f = fixture()
				damage(f.nodes[path])
				unavailable(f.capture(), "installed_runtime_identity_refused", label .. " of " .. path)
			end
		end
		local f = fixture()
		f.nodes[ROOT] = 7
		unavailable(f.capture(), "installed_runtime_identity_refused", "no table")
	end)

	helpers.it("(installed-runtime-outcomes) read and execute bits of others are no write access", function()
		for _, mode in ipairs({ 493, 448 + 8, 448 + 4, 448 + 32, 448 + 1 }) do
			local f = fixture()
			f.nodes[ROOT].mode = mode
			helpers.assert_eq(f.capture().status, "installed", tostring(mode))
		end
	end)

	helpers.it("(installed-runtime-outcomes) a wrong or absent part of the tree is refused", function()
		for _, path in ipairs({ ROOT, ROOT .. "/bin", ROOT .. "/lib", LIBRARIES }) do
			local f = fixture()
			f.nodes[path].type = "file"
			unavailable(f.capture(), "installed_runtime_tree_invalid", path)
			f = fixture()
			if path ~= ROOT then
				f.nodes[path] = nil
				unavailable(f.capture(), "absent", path)
			end
		end
		local f = fixture()
		f.nodes[BINARY].type = "directory"
		unavailable(f.capture(), "installed_runtime_binary_invalid")
		f.nodes[BINARY] = nil
		unavailable(f.capture(), "absent")
	end)

	helpers.it("(installed-runtime-outcomes) only an acknowledged access makes the binary executable", function()
		for label, case in pairs({
			["true"] = { function() return true end, true }, zero = { function() return 0 end, true },
			["false"] = { function() return false end, false }, one = { function() return 1 end, false },
			raised = { function() error(true) end, false },
			detail = { function() return true, "EACCES" end, false },
		}) do
			local f = fixture()
			f.fs.fs_access = case[1]
			if case[2] then helpers.assert_eq(f.capture().status, "installed", label)
			else unavailable(f.capture(), "installed_runtime_binary_not_executable", label) end
		end
	end)
end)

helpers.describe("Managed runtime descriptor outcomes: listings", function()
	helpers.it("(installed-runtime-outcomes) a refused or impossible listing is never a short library tree", function()
		for label, damage in pairs({
			["step raised"] = function(f) f.fs.fs_scandir_next = function() error() end end,
			["step refused"] = function(f) f.fs.fs_scandir_next = function() return "a.so", "file", "EIO" end end,
			["end with a kind"] = function(f) f.fs.fs_scandir_next = function() return nil, "EIO" end end,
			["name that is no text"] = function(f) f.fs.fs_scandir_next = function() return 7, "file" end end,
			["dot"] = function(f) f.fs.fs_scandir_next = function() return ".", "directory" end end,
			["dot dot"] = function(f) f.fs.fs_scandir_next = function() return "..", "directory" end end,
			["slash"] = function(f) f.fs.fs_scandir_next = function() return "cuda/libcuda.so", "file" end end,
			["leading slash"] = function(f) f.fs.fs_scandir_next = function() return "/a.so", "file" end end,
			["leading zero byte"] = function(f) f.fs.fs_scandir_next = function() return "\0b", "file" end end,
			["zero byte"] = function(f) f.fs.fs_scandir_next = function() return "a\0b", "file" end end,
		}) do
			local f = fixture()
			-- Every path answers, so only the listing itself can refuse.
			local lstat = f.fs.fs_lstat
			f.fs.fs_lstat = function(path)
				if f.nodes[path] then return lstat(path) end
				return lstat(LIBRARY)
			end
			damage(f)
			local next_name = f.fs.fs_scandir_next
			local steps = 0
			f.fs.fs_scandir_next = function(iterator)
				steps = steps + 1
				if steps > 4 then return nil end
				return next_name(iterator)
			end
			unavailable(f.capture(), "installed_runtime_scan_refused", label)
		end
	end)

	helpers.it("(installed-runtime-outcomes) a nested folder that cannot be opened is not an empty one", function()
		for label, open in pairs({
			raised = function() error({ names = {}, index = 0 }) end,
			refused = function() return nil end,
		}) do
			local f = fixture()
			local scandir, step = f.fs.fs_scandir, f.fs.fs_scandir_next
			f.fs.fs_scandir = function(path) if path == LIBRARIES .. "/cuda" then return open() end return scandir(path) end
			f.fs.fs_scandir_next = function(iterator) if iterator then return step(iterator) end end
			unavailable(f.capture(), "installed_runtime_scan_refused", label)
		end
	end)

	helpers.it("(installed-runtime-outcomes) a library that is refused keeps its own reason", function()
		local f = fixture()
		f.nodes[LIBRARIES .. "/cuda/libcuda.so"].mode = 511
		unavailable(f.capture(), "installed_runtime_identity_refused")
		f = fixture()
		f.nodes[LIBRARY], f.nodes[LIBRARIES .. "/cuda/libcuda.so"] = nil, nil
		unavailable(f.capture(), "installed_runtime_libraries_empty", "links and folders are no library")
	end)

	helpers.it("(installed-runtime-outcomes) a link must be read and resolve inside the library tree", function()
		for label, damage in pairs({
			["read raised"] = function(f) f.fs.fs_readlink = function() error("libfixture.so", 0) end end,
			["no target"] = function(f) f.fs.fs_readlink = function() return nil end end,
			["resolution raised"] = function(f) f.fs.fs_realpath = function() error(LIBRARY, 0) end end,
			["no resolution"] = function(f) f.fs.fs_realpath = function() return 7 end end,
			["outside"] = function(f) f.fs.fs_realpath = function() return BINARY end end,
			["a sibling with the same prefix"] = function(f) f.fs.fs_realpath = function() return LIBRARIES .. "-old/a.so" end end,
			["the tree itself"] = function(f) f.fs.fs_realpath = function() return LIBRARIES end end,
		}) do
			local f = fixture()
			damage(f)
			unavailable(f.capture(), "installed_runtime_library_link_unavailable", label)
		end
	end)
end)

helpers.describe("Managed runtime descriptor outcomes: ancestry", function()
	helpers.it("(installed-runtime-outcomes) one stale answer at any ancestry check refuses the capture", function()
		-- Checks: before the target, then before and after each of the two inventories.
		for stale = 1, 6 do
			local f = fixture()
			local checks = 0
			f.resolver.current = function() checks = checks + 1; return checks ~= stale end
			local result = f.capture()
			if stale == 6 then helpers.assert_eq(result.status, "installed", "no sixth check")
			else unavailable(result, "installed_runtime_ancestry_stale", "check " .. stale) end
		end
	end)

	helpers.it("(installed-runtime-outcomes) a tree that changes during its own capture is refused", function()
		local f = fixture()
		local lists = 0
		local scandir = f.fs.fs_scandir
		f.fs.fs_scandir = function(path)
			if path == LIBRARIES then lists = lists + 1 end
			if lists == 2 then f.nodes[LIBRARY].size = 5 end
			return scandir(path)
		end
		unavailable(f.capture(), "installed_runtime_inventory_changed")
	end)

	helpers.it("(installed-runtime-outcomes) each captured field reveals its own drift", function()
		local alias = LIBRARIES .. "/libalias.so"
		for label, case in pairs({
			mode = { LIBRARY, function(n) n.mode = 384 end }, dev = { LIBRARY, function(n) n.dev = 8 end },
			ino = { LIBRARY, function(n) n.ino = 99 end }, size = { LIBRARY, function(n) n.size = 5 end },
			["mtime.sec"] = { LIBRARY, function(n) n.mtime.sec = 11 end }, ["mtime.nsec"] = { LIBRARY, function(n) n.mtime.nsec = 9 end },
			["ctime.sec"] = { LIBRARY, function(n) n.ctime.sec = 21 end }, ["ctime.nsec"] = { LIBRARY, function(n) n.ctime.nsec = 9 end },
			target = { alias, function(n) n.target = "cuda/../libfixture.so" end },
			resolved = { alias, function(n) n.resolved = LIBRARIES .. "/cuda/libcuda.so" end },
			type = { alias, function(n) n.type, n.mode = "file", 511 - 18 end },
			root = { ROOT, function(n) n.ctime.nsec = 9 end }, bin = { ROOT .. "/bin", function(n) n.ctime.nsec = 9 end },
			binary = { BINARY, function(n) n.ctime.nsec = 9 end }, lib = { ROOT .. "/lib", function(n) n.ctime.nsec = 9 end },
		}) do
			local f = fixture()
			local runtime = f.capture().runtime
			case[2](f.nodes[case[1]])
			helpers.assert_eq(pack(runtime.current()), { n = 2, false, "installed_runtime_inventory_changed" }, label)
			helpers.assert_eq(pack(runtime.executable()), { n = 2, nil, "installed_runtime_inventory_changed" }, label)
		end
	end)

	helpers.it("(installed-runtime-outcomes) an entry that only replaces its type is a drift", function()
		local f = fixture()
		f.nodes[LIBRARIES .. "/empty"] = f.node(LIBRARIES .. "/empty", "file", 448)
		local runtime = f.capture().runtime
		f.nodes[LIBRARIES .. "/empty"].type = "directory"
		helpers.assert_eq(runtime.current(), false)
	end)

	helpers.it("(installed-runtime-outcomes) a tree that can no longer be read says why", function()
		local f = fixture()
		local runtime = f.capture().runtime
		f.ancestry = false
		helpers.assert_eq(pack(runtime.current()), { n = 2, false, "installed_runtime_ancestry_stale" })
		f.ancestry = true
		f.node(LIBRARIES .. "/new.so", "file", 420)
		helpers.assert_eq(pack(runtime.current()), { n = 2, false, "installed_runtime_inventory_changed" }, "an added file")
		f.nodes[LIBRARIES .. "/new.so"] = nil
		helpers.assert_eq(pack(runtime.current()), { n = 1, true }, "the original tree is current again")
		f.nodes[LIBRARY] = nil
		helpers.assert_eq(pack(runtime.current()), { n = 2, false, "installed_runtime_inventory_changed" }, "a removed file")
	end)
end)

helpers.describe("Managed runtime descriptor outcomes: release", function()
	helpers.it("(installed-runtime-outcomes) a release settles once and tells every listener", function()
		local runtime = fixture().capture().runtime
		local told = {}
		helpers.assert_eq(runtime.is_settled(), false)
		helpers.assert_eq(runtime.on_settled("listener"), false)
		helpers.assert_eq(runtime.on_settled(function() told[#told + 1] = "first"; error("listener") end), true)
		runtime.on_settled(function() told[#told + 1] = "second" end)
		helpers.assert_eq(told, {})
		helpers.assert_eq(runtime.release(), true)
		helpers.assert_eq(told, { "first", "second" }, "a listener that raises does not stop the next")
		helpers.assert_eq(runtime.is_settled(), true)
		helpers.assert_eq(runtime.release(), true)
		helpers.assert_eq(#told, 2)
		helpers.assert_eq(runtime.on_settled(function() told[#told + 1] = "late" end), true)
		helpers.assert_eq(told[3], "late", "a settled descriptor answers at once")
		helpers.assert_eq(runtime.on_settled(function() error("late listener") end), true)
		helpers.assert_eq(pack(runtime.current()), { n = 2, false, "installed_runtime_descriptor_released" })
		helpers.assert_eq(pack(runtime.executable()), { n = 2, nil, "installed_runtime_descriptor_released" })
		local other = fixture().capture().runtime
		helpers.assert_eq(other.cancel(), true)
		helpers.assert_eq(other.is_settled(), true)
	end)
end)
