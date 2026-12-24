--- tests/unit/core/lifecycle/bytecode/test_bytecode_tree.lua

--- ==============================================================================
--- MODULE: Bytecode Tree Contract
--- DESCRIPTION:
--- The file half of the installed-tree bytecode package: what one compilation
--- leaves on disk, that a refused step leaves neither a stage nor an open file,
--- and which modules the installed searcher answers, passes on or refuses. The
--- fallbacks of a tampered package are covered by test_bytecode_package.lua.
--- ==============================================================================

local helpers = require("tests.helpers")
local uv = require("luv")

local MODULE = "core.lifecycle.engine.bytecode_package"
local DIGEST = string.rep("a", 64)

--- Writes a file, creating its folders.
--- @param path string
--- @param text string
local function write(path, text)
	assert(os.execute("mkdir -p -- '" .. path:match("^(.*)/") .. "'"))
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

--- Reads a whole file.
--- @param path string
--- @return string|nil
local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

--- Runs a case over a real tree whose three modules answer their own name.
--- @param callback function (world): { root, package, live, sources, compile, handles }
local function with_tree(callback)
	local root = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/erg-bytecode-XXXXXX"))
	root = assert(uv.fs_realpath(root))
	local world = { root = root, live = root .. "/.bytecode", package = helpers.fresh_module(MODULE), handles = {},
		stage = root .. "/.bytecode." .. uv.os_getpid() .. ".tmp" }
	write(root .. "/linux/install/ownership_schema.sh", read(helpers.driver_root() .. "/install/ownership_schema.sh"))
	write(root .. "/.ergopti-owned-files", "")
	write(root .. "/_shared/core/i18n/data/locales/en.json", "{}\n")
	write(root .. "/linux/zeta.lua", "return 'zeta'\n")
	write(root .. "/linux/runtime_tool.lua", "return 'runtime_tool'\n")
	write(root .. "/_shared/alpha.lua", "return 'alpha'\n")
	world.sources = {
		{ relative = "linux/zeta.lua", digest = DIGEST }, { relative = "linux/runtime_tool.lua", digest = DIGEST },
		{ relative = "_shared/alpha.lua", digest = DIGEST },
	}
	function world.compile() return world.package.compile(root, world.sources) end
	local native = io.open
	-- Every file the package opens is kept, to prove that it was closed.
	io.open = function(...)
		if world.open then
			local handled, handle = world.open(...)
			if handled then return handle end
		end
		local handle, detail, code = native(...)
		if handle then world.handles[#world.handles + 1] = handle end
		return handle, detail, code
	end
	local ok, detail = pcall(callback, world)
	io.open = native
	assert(os.execute("rm -rf -- '" .. root .. "'"))
	if not ok then error(detail, 0) end
end

--- How many recorded files are still open.
--- @param world table
--- @return number
local function still_open(world)
	local count = 0
	for _, handle in ipairs(world.handles) do if io.type(handle) == "file" then count = count + 1 end end
	return count
end

--- Installs the package over a private searcher list and the tree's own path.
--- @param world table
--- @param callback function (searcher, searchers, used)
local function with_installed(world, callback)
	local saved, driver = package.path, world.root .. "/linux"
	package.path = driver .. "/?.lua;" .. driver .. "/../_shared/?.lua;" .. driver .. "/runtime/?.lua;" .. world.root .. "/?.lua"
	local searchers = { "preload", "source" }
	local ok, detail = pcall(function()
		local used = world.package.install(driver, { searchers = searchers })
		callback(searchers[2], searchers, used)
	end)
	package.path = saved
	if not ok then error(detail, 0) end
end

helpers.describe("bytecode compiler: success", function()
	helpers.it("publishes the sorted chunks of the sources, readable by every user", function()
		with_tree(function(world)
			write(world.root .. "/linux/beta.lua", "return 'beta'\n")
			table.insert(world.sources, 3, { relative = "linux/beta.lua", digest = DIGEST })
			helpers.assert_eq({ world.compile() }, { true })
			helpers.assert_eq(still_open(world), 0)
			helpers.assert_nil(uv.fs_stat(world.stage), "the stage took the published name")
			local plan = assert(world.package.parse(read(world.live .. "/manifest"), world.root, world.package.runtime(), 64))
			local bundle = read(world.live .. "/bundle")
			helpers.assert_eq({ plan.count, plan.size }, { 4, #bundle })
			local order = {}
			for relative, offset in pairs(plan.offsets) do
				order[#order + 1] = { offset, relative }
				helpers.assert_eq(loadstring(bundle:sub(offset + 1, offset + plan.lengths[relative]))(), relative:match("([%w_]+)%.lua$"))
			end
			table.sort(order, function(a, b) return a[1] < b[1] end)
			for index, row in ipairs(order) do order[index] = row[2] end
			helpers.assert_eq(order, { "_shared/alpha.lua", "linux/beta.lua", "linux/runtime_tool.lua", "linux/zeta.lua" },
				"one tree always gives one bundle")
		end)
	end)

	helpers.it("asks for a folder others may enter, and replaces the previous package", function()
		with_tree(function(world)
			write(world.live .. "/bundle", "old")
			write(world.live .. "/manifest", "old")
			local restore, declared, made = helpers.keep_loaded({ "ffi" }), "", nil
			local real = require("ffi")
			package.loaded.ffi = { abi = real.abi, cdef = function(text)
				declared = declared .. text
				-- A declaration another module already made raises: the next ones still count.
				error("attempt to redefine")
			end, C = {
				mkdir = function(path, mode)
					assert(declared:find("int mkdir(", 1, true), "mkdir was not declared")
					made = { path, mode }
					return uv.fs_mkdir(path, mode) and 0 or -1
				end,
				rmdir = function(path)
					assert(declared:find("int rmdir(", 1, true), "rmdir was not declared")
					return uv.fs_rmdir(path) and 0 or -1
				end,
				getpid = function()
					assert(declared:find("int getpid(", 1, true), "getpid was not declared")
					return 4321
				end,
			} }
			local ok, compiled = pcall(world.compile)
			restore()
			helpers.assert_eq({ ok, compiled }, { true, true })
			helpers.assert_eq(made, { world.root .. "/.bytecode.4321.tmp", tonumber("755", 8) })
			helpers.assert_true(read(world.live .. "/bundle") ~= "old" and read(world.live .. "/manifest") ~= "old")
		end)
	end)
end)

helpers.describe("bytecode compiler: refusals", function()
	--- Asserts one refusal that leaves the previous package, no stage and no open file.
	--- @param label string
	--- @param reason string
	--- @param prepare function (world)
	local function refuses(label, reason, prepare)
		with_tree(function(world)
			write(world.live .. "/bundle", "old")
			prepare(world)
			local ok, detail = world.compile()
			world.open = nil
			helpers.assert_eq(ok, false, label)
			helpers.assert_contains(detail, reason, label)
			helpers.assert_eq({ read(world.live .. "/bundle"), uv.fs_stat(world.stage) == nil, still_open(world) },
				{ "old", true, 0 }, label)
		end)
	end

	helpers.it("leaves the previous package when a step fails", function()
		refuses("schema", "no ownership schema", function(world) os.remove(world.root .. "/linux/install/ownership_schema.sh") end)
		refuses("bundle", "cannot write the bytecode bundle", function(world)
			world.open = function(path) return path == world.stage .. "/bundle", nil end
		end)
		refuses("manifest", "cannot write the bytecode manifest", function(world)
			world.open = function(path) return path == world.stage .. "/manifest", nil end
		end)
		refuses("syntax", "cannot compile linux/zeta.lua: ", function(world) write(world.root .. "/linux/zeta.lua", "return return") end)
		refuses("absent source", "cannot compile linux/none.lua", function(world) world.sources[1].relative = "linux/none.lua" end)
		refuses("foreign source", "cannot compile other/zeta.lua", function(world) world.sources[1].relative = "other/zeta.lua" end)
		refuses("unsafe name", "cannot compile linux/ze ta.lua", function(world)
			write(world.root .. "/linux/ze ta.lua", "return 1")
			world.sources[1].relative = "linux/ze ta.lua"
		end)
		refuses("shared tree", "cannot compile _shared/alpha.lua", function(world)
			os.remove(world.root .. "/_shared/core/i18n/data/locales/en.json")
		end)
		refuses("digest", "cannot compile linux/zeta.lua", function(world) world.sources[1].digest = DIGEST .. "a" end)
	end)
end)

helpers.describe("bytecode compiler: stage and publication", function()
	helpers.it("closes and removes a manifest it could not write", function()
		with_tree(function(world)
			local closes = 0
			world.open = function(path)
				if path ~= world.stage .. "/manifest" then return false end
				return true, { write = function() return nil, "disk full" end, close = function() closes = closes + 1 end }
			end
			local ok, detail = world.compile()
			helpers.assert_eq({ ok, detail, closes }, { false, "cannot write the bytecode manifest", 1 })
			helpers.assert_nil(uv.fs_stat(world.stage))
		end)
	end)

	helpers.it("never writes into a stage that already exists", function()
		with_tree(function(world)
			write(world.stage .. "/bundle", "foreign")
			local ok, detail = world.compile()
			helpers.assert_eq({ ok, detail }, { false, "cannot create " .. world.stage })
			helpers.assert_eq(read(world.stage .. "/bundle"), "foreign")
		end)
	end)

	helpers.it("leaves no package rather than a stale one when the publication fails", function()
		with_tree(function(world)
			write(world.live .. "/bundle", "old")
			local native = os.rename
			os.rename = function() return nil, "cross-device" end
			local called, ok, detail = pcall(world.compile)
			os.rename = native
			helpers.assert_eq({ called, ok, detail }, { true, false, "cannot publish the bytecode package: cross-device" })
			helpers.assert_eq({ uv.fs_stat(world.live) == nil, uv.fs_stat(world.stage) == nil }, { true, true })
		end)
	end)

	helpers.it("needs an absolute root and at least one source", function()
		local Package = helpers.fresh_module(MODULE)
		for _, case in ipairs({ { nil, { {} }, "root must be absolute" }, { "tree", { {} }, "root must be absolute" },
			{ "/tree", nil, "no source" }, { "/tree", {}, "no source" } }) do
			local ok, detail = pcall(Package.compile, case[1], case[2])
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, case[3])
		end
	end)
end)

helpers.describe("bytecode searcher", function()
	helpers.it("answers application modules, counts them, and passes on the others", function()
		with_tree(function(world)
			write(world.root .. "/linux/runtime/library.lua", "return 'library'\n")
			write(world.root .. "/foreign.lua", "return 'foreign'\n")
			assert(world.compile())
			with_installed(world, function(search, searchers, used)
				helpers.assert_eq({ used, #searchers, searchers[1], searchers[3] }, { true, 3, "preload", "source" })
				helpers.assert_eq(world.package.state(), { used = true, loaded = 0, chunks = 3 })
				for name, path in pairs({ zeta = "/linux/zeta.lua", alpha = "/linux/../_shared/alpha.lua",
					runtime_tool = "/linux/runtime_tool.lua" }) do
					local chunk, filename = search(name)
					helpers.assert_eq({ chunk(), filename }, { name, world.root .. path })
				end
				for name, message in pairs({ absent = "\n\tno bytecode for absent", foreign = "\n\tnot an application module: foreign",
					library = "\n\ta private runtime module: library" }) do
					helpers.assert_eq(search(name), message)
				end
				helpers.assert_eq(world.package.state(), { used = true, loaded = 3, chunks = 3 })
				local lines = {}
				world.package.report(function(fmt, ...)
					lines[#lines + 1] = { "info", ... }
					helpers.assert_eq(select(2, fmt:format(...):gsub("%f[%d]3%f[%D]", "")), 2, "both counts are written")
				end, function() lines[#lines + 1] = "warn" end)
				helpers.assert_eq(lines, { { "info", 3, 3 } })
			end)
		end)
	end)

	helpers.it("raises when the trusted bundle no longer holds what it declared", function()
		for label, case in pairs({
			["refused seek"] = { false, function(length) return string.rep("x", length) end, "bundle seek failed" },
			["no bytes"] = { true, function() return nil end, "bundle read failed for linux/zeta.lua" },
			["short read"] = { true, function(length) return string.rep("x", length - 1) end, "bundle read failed for linux/zeta.lua" },
			corrupted = { true, function(length) return string.rep("\27", length) end, "bytecode_package: linux/zeta.lua: " },
		}) do
			with_tree(function(world)
				assert(world.compile())
				local size = #read(world.live .. "/bundle")
				world.open = function(path)
					if path ~= world.live .. "/bundle" then return false end
					return true, { seek = function(_, whence, offset)
						if whence == "end" then return size end
						return case[1] and offset or nil
					end, read = function(_, length) return case[2](length) end, close = function() end }
				end
				with_installed(world, function(search)
					local ok, detail = pcall(search, "zeta")
					helpers.assert_eq({ ok, world.package.state().loaded }, { false, 0 }, label)
					helpers.assert_contains(detail, case[3], label)
					helpers.assert_true(label ~= "corrupted" or detail:find(case[3], 1, true) == 1, "the text is for the user, without a position")
				end)
			end)
		end
	end)

	helpers.it("names a module the package lacks and the way to repair the tree", function()
		with_tree(function(world)
			assert(world.compile())
			write(world.root .. "/linux/added.lua", "return 1")
			with_installed(world, function(search)
				local ok, detail = pcall(search, "added")
				helpers.assert_eq({ ok, detail }, { false, "bytecode_package: linux/added.lua is not in the installed tree's bytecode package;"
					.. " the tree changed after installation: reinstall or update" })
			end)
		end)
	end)
end)

helpers.describe("bytecode searcher: decision", function()
	helpers.it("joins the process's own searchers by default", function()
		with_tree(function(world)
			assert(world.compile())
			local loaders, private = package.loaders, { "preload", "source" }
			package.loaders = private
			local ok, used = pcall(world.package.install, world.root .. "/linux")
			package.loaders = loaders
			helpers.assert_eq({ ok, used, #private, type(private[2]) }, { true, true, 3, "function" })
		end)
	end)

	helpers.it("closes what it read when it falls back, and says why", function()
		for label, case in pairs({
			size = { function(world) write(world.live .. "/bundle", "short") end, "the bytecode bundle holds 5 bytes, not " },
			manifest = { function(world) write(world.live .. "/manifest", "short") end, "manifest is partial" },
		}) do
			with_tree(function(world)
				assert(world.compile())
				case[1](world)
				local searchers = {}
				helpers.assert_eq(world.package.install(world.root .. "/linux", { searchers = searchers }), false, label)
				helpers.assert_contains(world.package.state().detail, case[2], label)
				helpers.assert_eq({ #searchers, still_open(world), world.package.state().used }, { 0, 0, false }, label)
				local lines = {}
				world.package.report(function() lines[#lines + 1] = "info" end, function(_, detail) lines[#lines + 1] = detail end)
				helpers.assert_eq(lines, { world.package.state().detail }, label)
			end)
		end
	end)

	helpers.it("reads no bytecode without an installed tree, and says nothing", function()
		with_tree(function(world)
			assert(world.compile())
			for label, prepare in pairs({
				spelling = function() return world.root .. "/linux/" end, relative = function() return "opt/linux" end,
				root = function() return "/linux" end,
				receipt = function() os.remove(world.root .. "/.ergopti-owned-files"); return world.root .. "/linux" end,
			}) do
				world.package._reset_for_test()
				helpers.assert_eq(world.package.install(prepare(), { searchers = {} }), false, label)
				helpers.assert_eq(world.package.state(), { used = false, loaded = 0, chunks = 0 }, label)
				world.package.report(error, error)
			end
			helpers.assert_eq(still_open(world), 0)
		end)
	end)

	helpers.it("decides once, for a named driver folder", function()
		local Package = helpers.fresh_module(MODULE)
		helpers.assert_eq(Package.state(), { used = false, loaded = 0, chunks = 0 }, "nothing is decided yet")
		for _, directory in ipairs({ "", 7 }) do
			local ok, detail = pcall(Package.install, directory)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(detail, "driver directory is required")
		end
		helpers.assert_eq(Package.install("."), false)
		local ok, detail = pcall(Package.install, ".")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(detail, "taken once")
	end)
end)
