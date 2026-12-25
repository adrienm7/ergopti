--- tests/unit/core/lifecycle/startup/test_literal_module_loader.lua

--- ==============================================================================
--- MODULE: Literal Module Loader Contract
--- DESCRIPTION:
--- Which file each entry point loads for a module, in which order, below a
--- folder whose name holds the template characters `;` and `?`, and what a
--- broken Lua or native module reports. The searchers are installed in a
--- private list and the native loader is a double. The real AppDir is covered
--- by test_literal_appdir.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.literal_module_loader"
local NATIVE_FLAG = "ERGOPTI_LITERAL_NATIVE_MODULES"

--- Runs a case below a temporary folder over private searchers.
--- @param callback function (world): { root, driver, shared, runtime, native_flag, write, fresh, install, searchers, originals }
local function with_world(callback)
	local uv = require("luv")
	local scratch = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/erg-literal-XXXXXX"))
	local root = scratch .. "/a;b?c"
	local world = { root = root, driver = root .. "/driver", shared = root .. "/shared", runtime = root .. "/runtime",
		originals = {} }
	for index = 1, 4 do world.originals[index] = function() return "host " .. index end end
	world.searchers = { unpack(world.originals) }
	--- Writes one file below the root, creating its folders.
	function world.write(relative, text)
		local path = root .. "/" .. relative
		assert(os.execute("mkdir -p -- '" .. path:match("^(.*)/") .. "'"))
		local file = assert(io.open(path, "wb"))
		assert(file:write(text or ""))
		assert(file:close())
		return path
	end
	local restore, getenv = helpers.keep_loaded({ MODULE }), os.getenv
	local loaders, loadlib = package.loaders, package.loadlib
	--- Loads a private module through the process's own searchers.
	function world.fresh()
		local private = package.loaders
		package.loaders = loaders
		local ok, module = pcall(helpers.fresh_module, MODULE)
		package.loaders = private
		if not ok then error(module, 0) end
		return module
	end
	--- Installs a private loader in one entry order.
	function world.install(mode, runtime)
		return world.fresh().install(world.driver, world.shared, runtime, mode)
	end
	package.loaded[MODULE], package.loaders = nil, world.searchers
	os.getenv = function(name) if name == NATIVE_FLAG then return world.native_flag end return getenv(name) end
	local ok, detail = pcall(callback, world)
	package.loaders, package.loadlib, os.getenv = loaders, loadlib, getenv
	restore()
	assert(os.execute("rm -rf -- '" .. scratch .. "'"))
	if not ok then error(detail, 0) end
end

helpers.describe("literal module loader: search order", function()
	local DRIVER, DRIVER_INIT = "driver/m/n.lua", "driver/m/n/init.lua"
	local ENGINE = "driver/hotstrings/engine/m/n.lua"
	local SHARED, SHARED_INIT = "shared/m/n.lua", "shared/m/n/init.lua"
	local RUNTIME, RUNTIME_INIT = "runtime/share/lua/5.1/m/n.lua", "runtime/share/lua/5.1/m/n/init.lua"
	local BASE = { DRIVER, DRIVER_INIT, SHARED, SHARED_INIT, RUNTIME, RUNTIME_INIT }

	helpers.it("follows the templates of each entry point", function()
		for label, case in pairs({
			["no mode"] = { nil, BASE }, base = { "base", BASE },
			daemon = { "daemon", { DRIVER, ENGINE, SHARED, SHARED_INIT, DRIVER_INIT, RUNTIME, RUNTIME_INIT } },
			direct = { "direct", { DRIVER, ENGINE, SHARED, SHARED_INIT } },
			["child-direct"] = { "child-direct", { DRIVER, ENGINE, SHARED, SHARED_INIT } },
		}) do
			with_world(function(world)
				for _, relative in ipairs({ DRIVER, DRIVER_INIT, ENGINE, SHARED, SHARED_INIT, RUNTIME, RUNTIME_INIT }) do
					world.write(relative)
				end
				local loader, order = world.install(case[1], world.runtime), {}
				-- Removing each answer uncovers the next one.
				for _ = 1, 8 do
					local found = loader.searchpath("m.n", "")
					if not found then break end
					order[#order + 1] = found:sub(#world.root + 2)
					assert(os.remove(found))
				end
				helpers.assert_eq(order, case[2], label)
			end)
		end
	end)

	helpers.it("probes no runtime folder without a runtime", function()
		for _, runtime in ipairs({ "", false }) do
			with_world(function(world)
				local loader = world.install("base", runtime or nil)
				local native, probed = io.open, {}
				io.open = function(path) probed[#probed + 1] = path; return nil end
				local ok, detail = pcall(function() loader.searchpath("m", ""); world.searchers[4]("m") end)
				io.open = native
				helpers.assert_eq(ok, true, tostring(detail))
				helpers.assert_eq(probed, { world.driver .. "/m.lua", world.driver .. "/m/init.lua",
					world.shared .. "/m.lua", world.shared .. "/m/init.lua" })
			end)
		end
	end)

	helpers.it("searches a child's own folders first, in the given order", function()
		with_world(function(world)
			local loader = world.install("base")
			world.write("driver/p.lua")
			local second = world.write("second/p.lua")
			local first = world.write("first/p/init.lua")
			loader.prepend({ { world.root .. "/first", "/init.lua" }, { world.root .. "/second", ".lua" } })
			helpers.assert_eq(loader.searchpath("p", ""), first)
			assert(os.remove(first))
			helpers.assert_eq(loader.searchpath("p", ""), second)
			for _, entry in ipairs({ { 7, ".lua" }, { "/x", 7 }, { "/x" } }) do
				helpers.assert_eq(pcall(loader.prepend, { entry }), false)
			end
		end)
	end)

	helpers.it("falls back to the host's path for other modules, and closes what it probes", function()
		with_world(function(world)
			local loader = world.install("base")
			local host = require("luv").fs_mkdtemp("/tmp/erg-literal-host-XXXXXX")
			local file = assert(io.open(host .. "/other.lua", "wb"))
			file:close()
			local found = loader.searchpath("other", host .. "/?.lua")
			os.remove(host .. "/other.lua")
			os.remove(host)
			helpers.assert_eq(found, host .. "/other.lua")
			local native, closes = io.open, 0
			io.open = function() return { close = function() closes = closes + 1 end } end
			local ok, answer = pcall(loader.searchpath, "any", "")
			io.open = native
			helpers.assert_eq({ ok, answer, closes }, { true, world.driver .. "/any.lua", 1 })
		end)
	end)
end)

helpers.describe("literal module loader: installation", function()
	helpers.it("precedes each host searcher of its kind", function()
		with_world(function(world)
			local loader = world.install("base")
			local list, host = world.searchers, world.originals
			helpers.assert_eq(#list, 7)
			helpers.assert_true(list[1] == host[1] and list[3] == host[2] and list[5] == host[3] and list[7] == host[4],
				"preload, then the application's Lua, native and root searchers before the host's")
			helpers.assert_true(package.loaded[MODULE] == loader, "require() answers the installed loader")
		end)
	end)

	helpers.it("installs once per process", function()
		with_world(function(world)
			local first = world.install("base")
			package.loaded[MODULE] = nil
			local candidate = world.fresh()
			package.loaded[MODULE] = first
			helpers.assert_true(candidate.install(world.driver, world.shared) == first)
			helpers.assert_eq(#world.searchers, 7)
		end)
	end)

	helpers.it("refuses missing roots and a host without searchers", function()
		with_world(function(world)
			for _, roots in ipairs({ { nil, "/s" }, { "", "/s" }, { "/d", nil }, { "/d", "" }, { 7, "/s" }, { "/d", 7 } }) do
				helpers.assert_eq(pcall(world.fresh().install, roots[1], roots[2]), false)
			end
			helpers.assert_eq({ #world.searchers, package.loaded[MODULE] }, { 4, nil })
			local loader, searchers = world.fresh(), package.searchers
			package.loaders, package.searchers = nil, nil
			local ok, detail = pcall(loader.install, "/d", "/s")
			package.searchers = world.searchers
			local named = pcall(loader.install, "/d", "/s")
			package.searchers = searchers
			helpers.assert_eq({ ok, named, #world.searchers }, { false, true, 7 }, "Lua 5.2 names the list searchers")
			helpers.assert_contains(detail, "searchers unavailable")
		end)
	end)
end)

helpers.describe("literal module loader: Lua modules", function()
	helpers.it("loads, reports a syntax error with its file, and passes on what it does not hold", function()
		with_world(function(world)
			world.install("base")
			world.write("driver/good.lua", "return 'loaded'")
			local broken = world.write("driver/broken.lua", "return return")
			helpers.assert_eq(world.searchers[2]("good")(), "loaded")
			local ok, detail = pcall(world.searchers[2], "broken")
			helpers.assert_eq(ok, false)
			helpers.assert_eq(detail:find("error loading module 'broken' from file '" .. broken .. "':\n\t", 1, true), 1)
			helpers.assert_contains(detail, "broken.lua:1:")
			helpers.assert_eq(world.searchers[2]("absent"), "\n\tno application Lua file for absent")
		end)
	end)
end)

helpers.describe("literal module loader: native modules", function()
	--- Records the native loads of a case and answers them in one way.
	--- @param answer table { loader, message, stage }
	--- @return table calls { { path, symbol } }
	local function loading(answer)
		local calls = {}
		package.loadlib = function(path, symbol)
			calls[#calls + 1] = { path, symbol }
			return answer[1], answer[2], answer[3]
		end
		return calls
	end
	local function loader() end

	helpers.it("prefers the runtime's folder, then the admitted driver folder", function()
		with_world(function(world)
			world.native_flag = "1"
			world.install("base", world.runtime)
			local calls = loading({ loader })
			local driver = world.write("driver/native_modules/x/y.so")
			helpers.assert_true(world.searchers[4]("x.y") == loader)
			local runtime = world.write("runtime/lib/lua/5.1/x/y.so")
			helpers.assert_true(world.searchers[4]("x.y") == loader)
			helpers.assert_eq(calls, { { driver, "luaopen_x_y" }, { runtime, "luaopen_x_y" } })
		end)
	end)

	helpers.it("ignores a folder that was not admitted to this entry", function()
		for label, case in pairs({ ["no flag"] = { nil, "base", "driver/native_modules/x.so" },
			["other flag"] = { "0", "base", "driver/native_modules/x.so" },
			direct = { nil, "direct", "runtime/lib/lua/5.1/x.so" }, child = { nil, "child-direct", "runtime/lib/lua/5.1/x.so" } }) do
			with_world(function(world)
				world.native_flag = case[1]
				world.write(case[3])
				world.install(case[2], world.runtime)
				local calls = loading({ loader })
				helpers.assert_eq({ world.searchers[4]("x"), #calls }, { "\n\tno application native file for x", 0 }, label)
			end)
		end
	end)

	helpers.it("names the symbol after the part that follows a hyphen", function()
		with_world(function(world)
			world.install("base", world.runtime)
			local calls = loading({ loader })
			world.write("runtime/lib/lua/5.1/v1-x/y.so")
			world.searchers[4]("v1-x.y")
			helpers.assert_eq(calls[1][2], "luaopen_x_y")
		end)
	end)

	helpers.it("finds a submodule inside its root library", function()
		with_world(function(world)
			world.install("base", world.runtime)
			local path = world.write("runtime/lib/lua/5.1/x.so")
			local calls = loading({ loader })
			helpers.assert_true(world.searchers[6]("x.y.z") == loader)
			helpers.assert_eq(calls, { { path, "luaopen_x_y_z" } })
			helpers.assert_eq({ world.searchers[6]("x"), #calls }, { "", 1 }, "a root module is no submodule")
			loading({ nil, "undefined symbol", "init" })
			helpers.assert_eq(world.searchers[6]("x.y"), "\n\tno module 'x.y' in file '" .. path .. "'")
		end)
	end)

	helpers.it("raises for a library that cannot be loaded", function()
		with_world(function(world)
			world.install("base", world.runtime)
			local path = world.write("runtime/lib/lua/5.1/x.so")
			for index, case in ipairs({ { 4, "x", "init" }, { 4, "x", "open" }, { 6, "x.y", "open" } }) do
				loading({ nil, "bad ELF", case[3] })
				local ok, detail = pcall(world.searchers[case[1]], case[2])
				helpers.assert_eq({ ok, detail }, { false, "error loading module '" .. case[2] .. "' from file '" .. path .. "':\n\tbad ELF" }, index)
			end
		end)
	end)
end)
