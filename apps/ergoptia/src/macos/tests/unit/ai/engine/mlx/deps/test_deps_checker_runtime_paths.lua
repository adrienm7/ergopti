--- tests/unit/ai/engine/mlx/deps/test_deps_checker_runtime_paths.lua

--- ==============================================================================
--- MODULE: MLX Dependency Checker Runtime Paths
--- DESCRIPTION:
--- Drives the real checker over a declared file table and environment to state
--- which folder it names as the MLX runtime, which script and import probe it
--- reads, when a runtime counts as installed or foreign, and which folders a
--- repair may delete.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.mlx_deps_world_fixture")

-- Where the module sits below its driver root, from its name.
local MODULE_SUFFIX = "/" .. ("ai.engine.local_servers.mlx_deps_checker"):gsub("%.", "/") .. ".lua"
local SCRIPT_SUFFIX = "/ai/engine/ensure-mlx-deps.sh"
-- Mach-O headers: a thin Intel executable, and a universal one of two Intel
-- slices that hold no Apple silicon code.
local INTEL = "\207\250\237\254" .. "\7\0\0\1"
local INTEL_PAIR = "\202\254\186\190" .. "\0\0\0\2"
	.. "\1\0\0\7" .. string.rep("\0", 16) .. "\0\0\0\7" .. string.rep("\0", 16)
local APPLE_SILICON = "\207\250\237\254" .. "\12\0\0\1"





-- ====================================
-- ====================================
-- ======= 1/ Fixture Utilities =======
-- ====================================
-- ====================================

--- Calls fn while Lua reports a given source for the running module.
--- @param source string|nil Chunk source, nil when the VM names none.
--- @param fn function
--- @return ... fn's results
local function loaded_from(source, fn, ...)
	local original = debug.getinfo
	debug.getinfo = function() return { source = source } end
	local results = table.pack(pcall(fn, ...))
	debug.getinfo = original
	if not results[1] then error(results[2], 0) end
	return table.unpack(results, 2, results.n)
end

--- Scopes a scenario to a checkout: no launcher, the venv beside the driver.
--- @param scenario function
--- @return function test
local function in_checkout(scenario)
	return World.scoped(function(world) world.env.ERGOPTI_CONFIG_DIR = false end, scenario)
end

--- Writes a temporary file and hands its path to a callback.
--- @param text string
--- @param callback function
local function with_file(text, callback)
	local path = os.tmpname()
	local handle = assert(io.open(path, "wb"))
	handle:write(text)
	handle:close()
	local ok, err = pcall(callback, path)
	os.remove(path)
	if not ok then error(err, 0) end
end

--- Makes the upward search answer one path and records what it was asked.
--- @param answer string|nil
--- @return table requests
local function search_answers(answer)
	local requests = {}
	package.loaded["core.fs.engine.paths"].find_from_configdir = function(...)
		requests[#requests + 1] = { ... }
		return answer
	end
	return requests
end

--- Gives the runtime's interpreter a Mach-O header.
--- @param head string|nil
--- @param native string|nil Processor of this Mac, arm64 by default.
local function interpreter_header(head, native)
	package.loaded["ai.adapters.python_interpreter"]._set_deps({
		read_head = function(path) return path == World.PYTHON and head or nil end,
		realpath = function(path) return path end,
		getenv = function() return nil end,
		select_link_target = function() return nil end,
		process_arch = function() return native or "arm64" end,
	})
end





-- ======================================
-- ======================================
-- ======= 2/ Runtime Folder Name =======
-- ======================================
-- ======================================

helpers.describe("The MLX runtime folder", function()
	helpers.it("sits beside the driver that holds the module in a checkout", in_checkout(function(_, checker)
		helpers.assert_eq(checker.venv_dir(), helpers.driver_root() .. ".venv")
		helpers.assert_eq(loaded_from("@/Drivers/Mine" .. MODULE_SUFFIX, checker.venv_dir), "/Drivers/Mine/.venv")
	end))

	helpers.it("reads a chunk name that carries no file mark", in_checkout(function(_, checker)
		helpers.assert_eq(loaded_from("/Drivers/Mine" .. MODULE_SUFFIX, checker.venv_dir), "/Drivers/Mine/.venv")
	end))

	helpers.it("cannot be named from another module, an unnamed chunk or the disk root", in_checkout(function(_, checker)
		for _, source in ipairs({ "@/Drivers/Mine/ai/engine/other.lua", "@" .. MODULE_SUFFIX, "" }) do
			helpers.assert_nil(loaded_from(source, checker.venv_dir), "source: " .. source)
		end
		helpers.assert_nil(loaded_from(nil, checker.venv_dir))
	end))

	helpers.it("cannot be named once the driver folder is gone", in_checkout(function(world, checker)
		world.files["/Drivers/Mine"] = false
		helpers.assert_nil(loaded_from("@/Drivers/Mine" .. MODULE_SUFFIX, checker.venv_dir))
	end))

	helpers.it("moves to Application Support under the launcher only", World.scoped(function(world, checker)
		helpers.assert_eq(checker.venv_dir(), World.VENV)
		world.env.ERGOPTI_CONFIG_DIR = ""
		helpers.assert_eq(checker.venv_dir(), helpers.driver_root() .. ".venv",
			"an empty variable is what a shell exports for an unset one")
	end))

	helpers.it("cannot be named under the launcher without an absolute home", World.scoped(function(world, checker)
		for _, home in ipairs({ false, "", "Users/fixture" }) do
			world.env.HOME = home
			helpers.assert_nil(checker.venv_dir(), "home: " .. tostring(home))
		end
	end))

	helpers.it("survives an environment that cannot be read", World.scoped(function(_, checker)
		local original = os.getenv
		local refused
		os.getenv = function(name)
			if name == refused then error("environment refused") end
			return original(name)
		end
		refused = "ERGOPTI_CONFIG_DIR"
		local without_launcher = table.pack(pcall(checker.venv_dir))
		refused = "HOME"
		local without_home = table.pack(pcall(checker.venv_dir))
		os.getenv = original
		helpers.assert_eq(without_launcher, { true, helpers.driver_root() .. ".venv", n = 2 })
		helpers.assert_eq(without_home, { true, nil, n = 2 })
	end))
end)





-- ===================================
-- ===================================
-- ======= 3/ Script And Probe =======
-- ===================================
-- ===================================

helpers.describe("The MLX bootstrap script", function()
	helpers.it("is the one beside the module, without any search", World.scoped(function(world, checker)
		local requests = search_answers("/elsewhere" .. SCRIPT_SUFFIX)
		local task = World.start(world, checker)
		helpers.assert_contains(task.command(), helpers.driver_root():sub(1, -2) .. SCRIPT_SUFFIX)
		helpers.assert_eq(#requests, 0)
	end))

	helpers.it("is searched upward from the configuration when the module holds none", World.scoped(function(world, checker)
		world.files["/Drivers/Mine" .. SCRIPT_SUFFIX] = false
		local requests = search_answers("/found" .. SCRIPT_SUFFIX)
		loaded_from("@/Drivers/Mine" .. MODULE_SUFFIX, checker.install_for_selection)
		helpers.assert_eq(requests, { { "ai/engine/ensure-mlx-deps.sh", 12 } })
		helpers.assert_contains(world.task().command(), "/found" .. SCRIPT_SUFFIX)
		helpers.assert_contains(world.task().command(), "PROJECT_ROOT='\\''/found'\\''")
	end))

	helpers.it("is searched too when the module's own folder is unknown", World.scoped(function(world, checker)
		search_answers("/found" .. SCRIPT_SUFFIX)
		loaded_from("=stdin", checker.install_for_selection)
		helpers.assert_contains(world.task().command(), "/found" .. SCRIPT_SUFFIX)
	end))
end)

helpers.describe("The import probe read from the MLX bootstrap script", function()
	--- Reads the probe of a script found by the search only.
	local function probe_of(checker, path)
		search_answers(path)
		return loaded_from("=stdin", pcall, checker.import_probe)
	end

	helpers.it("is the statement the script declares, read once and closed", World.scoped(function(_, checker)
		with_file('#!/bin/bash\n# MLX_IMPORT_PROBE="import wrong"\nMLX_IMPORT_PROBE="import a_1.b; import c"\n', function(path)
			local opened = {}
			local open = io.open
			io.open = function(...)
				local handle, err = open(...)
				opened[#opened + 1] = handle
				return handle, err
			end
			local ok, probe = probe_of(checker, path)
			local again = checker.import_probe()
			io.open = open
			helpers.assert_eq({ ok, probe }, { true, "import a_1.b; import c" })
			helpers.assert_eq(again, probe)
			helpers.assert_eq(#opened, 1, "the script is read once")
			helpers.assert_eq(io.type(opened[1]), "closed file")
		end)
	end))

	helpers.it("is refused when the script declares none the menu may embed", World.scoped(function(_, checker)
		for _, text in ipairs({
			"#!/bin/bash\nexit 0\n",
			'#!/bin/bash\n MLX_IMPORT_PROBE="import a"\n',
			'#!/bin/bash\nMLX_IMPORT_PROBE="print(1)"\n',
			'#!/bin/bash\nMLX_IMPORT_PROBE="import a\'; reboot"\n',
			'#!/bin/bash\nMLX_IMPORT_PROBE="run; import a"\n',
		}) do
			with_file(text, function(path)
				local ok, reason = probe_of(checker, path)
				helpers.assert_eq(ok, false, text)
				helpers.assert_contains(reason, "declares no usable MLX_IMPORT_PROBE")
			end)
		end
	end))

	helpers.it("names a script that cannot be found, opened or read", World.scoped(function(_, checker)
		local ok, reason = probe_of(checker, nil)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "ensure-mlx-deps.sh cannot be resolved")
		ok, reason = probe_of(checker, "/nonexistent/ensure-mlx-deps.sh")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "/nonexistent/ensure-mlx-deps.sh")
		-- A folder opens for reading on POSIX, then answers no text.
		local open = io.open
		io.open = function() return { read = function() return nil, "Is a directory" end, close = function() return true end } end
		ok, reason = probe_of(checker, "/folder")
		io.open = open
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, "declares no usable MLX_IMPORT_PROBE")
	end))
end)





-- ====================================
-- ====================================
-- ======= 4/ Installed Runtime =======
-- ====================================
-- ====================================

helpers.describe("An installed MLX runtime", function()
	helpers.it("needs both its interpreter and its fingerprint, as files", World.scoped(function(world, checker)
		for _, case in ipairs({
			{ "file", "file", true }, { "file", false, false }, { false, "file", false },
			{ "directory", "file", false }, { "file", "directory", false },
		}) do
			world.files[World.PYTHON], world.files[World.FINGERPRINT] = case[1], case[2]
			helpers.assert_eq({ checker.runtime_installed() }, { case[3], World.PYTHON },
				tostring(case[1]) .. "/" .. tostring(case[2]))
		end
	end))

	helpers.it("reads as absent when the disk refuses the probe", World.scoped(function(world, checker)
		world.install_runtime()
		for _, path in ipairs({ World.PYTHON, World.FINGERPRINT }) do
			world.unreadable = path
			helpers.assert_eq({ checker.runtime_installed() }, { false, World.PYTHON })
		end
	end))

	helpers.it("has no interpreter path when its folder cannot be named", World.scoped(function(world, checker)
		world.env.HOME = false
		helpers.assert_eq(table.pack(checker.runtime_installed()), { false, nil, n = 2 })
	end))

	helpers.it("stays absent while a failed probe flags it broken", World.scoped(function(world, checker)
		world.install_runtime()
		helpers.assert_true(checker.invalidate_runtime())
		helpers.assert_eq({ checker.runtime_installed() }, { false, World.PYTHON },
			"both files are still on disk")
	end))
end)

helpers.describe("An MLX runtime built for another processor", function()
	helpers.it("is named with its interpreter and processors", World.scoped(function(_, checker)
		interpreter_header(INTEL)
		helpers.assert_eq(checker.foreign_interpreter_cause(), {
			kind = "venv_not_native", path = World.PYTHON, archs = "x86_64", repairable = true,
			line = World.PYTHON .. " [x86_64]",
		})
		interpreter_header(INTEL_PAIR)
		helpers.assert_eq(checker.foreign_interpreter_cause().archs, "x86_64+i386")
	end))

	helpers.it("is never claimed of a native, absent or undecidable interpreter", World.scoped(function(world, checker)
		interpreter_header(APPLE_SILICON)
		helpers.assert_nil(checker.foreign_interpreter_cause(), "native")
		interpreter_header(nil)
		helpers.assert_nil(checker.foreign_interpreter_cause(), "absent")
		interpreter_header(INTEL, "riscv64")
		helpers.assert_nil(checker.foreign_interpreter_cause(), "this Mac's processor is unknown")
		interpreter_header(INTEL)
		world.env.HOME = false
		helpers.assert_nil(checker.foreign_interpreter_cause(), "no folder")
	end))
end)





-- ===================================
-- ===================================
-- ======= 5/ Deletable Folder =======
-- ===================================
-- ===================================

helpers.describe("The folder an MLX repair may delete", function()
	helpers.it("is Ergopti's own venv, present or not", World.scoped(function(world, checker)
		for _, mode in ipairs({ "directory", false }) do
			world.files[World.VENV] = mode
			helpers.assert_eq(table.pack(checker.owned_venv_dir()), { World.VENV, n = 1 })
		end
		world.env.ERGOPTI_CONFIG_DIR = false
		helpers.assert_eq(checker.owned_venv_dir(), helpers.driver_root() .. ".venv")
	end))

	helpers.it("is never a link, a file or an unreadable entry", World.scoped(function(world, checker)
		world.files[World.VENV] = "file"
		helpers.assert_eq(table.pack(checker.owned_venv_dir()), { nil, "not a folder", n = 2 })
		world.files[World.VENV] = "directory"
		world.links[World.VENV] = true
		helpers.assert_eq(table.pack(checker.owned_venv_dir()), { nil, "symbolic link", n = 2 })
		world.unreadable = World.VENV
		helpers.assert_eq(table.pack(checker.owned_venv_dir()), { nil, "link state unreadable", n = 2 })
	end))

	helpers.it("is never reached through a relative segment", World.scoped(function(world, checker)
		for home, refusal in pairs({ ["/Users/./me"] = true, ["/Users/../me"] = true, ["/Users/...me/.hid"] = false }) do
			world.env.HOME = home
			local owned, reason = checker.owned_venv_dir()
			helpers.assert_eq(reason, refusal and "relative segment" or nil, home)
			helpers.assert_eq(owned == nil, refusal, home)
		end
	end))

	helpers.it("needs an absolute path that ends in the venv's own name", World.scoped(function(world, checker)
		world.env.HOME = false
		helpers.assert_eq(table.pack(checker.owned_venv_dir()), { nil, "unnamed folder", n = 2 })
		-- venv_dir() derives nothing else today; the guard is what keeps a later
		-- layout from handing the repair a folder Ergopti does not own.
		checker.venv_dir = function() return "driver/.venv" end
		helpers.assert_eq(table.pack(checker.owned_venv_dir()), { nil, "unnamed folder", n = 2 })
		checker.venv_dir = function() return "/Users/fixture/Documents" end
		helpers.assert_eq(table.pack(checker.owned_venv_dir()), { nil, "unexpected folder name", n = 2 })
	end))
end)
