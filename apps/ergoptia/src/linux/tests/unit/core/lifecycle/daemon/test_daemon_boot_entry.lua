--- tests/unit/core/lifecycle/daemon/test_daemon_boot_entry.lua

--- ==============================================================================
--- MODULE: Where The Daemon Finds Its Modules
--- DESCRIPTION:
--- The entry point run by a real child interpreter, from the folders a user or
--- a package starts it from: what `--help` leaves loaded and exported shows
--- which trees it reads, and whether a folder name holding `;` or `?` works.
--- ==============================================================================

local helpers = require("tests.helpers")
-- The file of the engine module, under the driver folder.
local ENGINE_FILE = "/" .. ("hotstrings.engine.engine"):gsub("%.", "/") .. ".lua"
local uv = require("luv")


local ROOTS = { "ERGOPTI_LITERAL_DRIVER_ROOT", "ERGOPTI_LITERAL_SHARED_ROOT", "ERGOPTI_LITERAL_DIRECT",
	"ERGOPTI_LITERAL_DAEMON", "ERGOPTI_LITERAL_NATIVE_MODULES" }

-- Runs the entry with `--help` and writes what it left behind to a file.
local PROBE = [==[
local entry, out = arg[1], arg[2]
local ffi = require("ffi")
pcall(ffi.cdef, "char *getenv(const char *);")
local seen = { jit = {}, gc = {} }
local start, collect, native_exit = jit.opt.start, collectgarbage, os.exit
jit.opt.start = function(...) seen.jit[#seen.jit + 1] = table.concat({ ... }, " "); return start(...) end
collectgarbage = function(option, ...) seen.gc[#seen.gc + 1] = option; return collect(option, ...) end
os.exit = function(code)
	local file = assert(io.open(out, "wb"))
	local function put(key, value) if value ~= nil then file:write(key, "=", tostring(value), "\n") end end
	for _, name in ipairs({ ROOTS }) do
		local value = ffi.C.getenv(name)
		if value ~= nil then put(name, ffi.string(value)) end
	end
	put("exit", code)
	put("path", package.path)
	put("jit", table.concat(seen.jit, "|"))
	put("gc", table.concat(seen.gc, "|"))
	local loader = package.loaded["core.lifecycle.engine.literal_module_loader"]
	for _, name in ipairs({ "engine", "probe_runtime" }) do
		if loader then put("literal_" .. name, loader.searchpath(name, "")) end
	end
	local known = { "ergopti_hotstrings", "engine", "core.text.engine.utils_core", "dictionary.engine" }
	for _, name in ipairs(known) do
		put("find_" .. name, (loader or package).searchpath(name, package.path))
	end
	local bytecode = package.loaded["core.lifecycle.engine.bytecode_package"]
	if bytecode then put("bytecode_again", pcall(bytecode.install, "/probe/linux")) end
	file:close()
	native_exit(code)
end
arg = { [0] = entry, "--help" }
assert(loadfile(entry))()
]==]

local function quote(text) return "'" .. text:gsub("'", "'\\''") .. "'" end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	assert(file:write(text))
	assert(file:close())
end

local function mkdir(path) assert(uv.fs_mkdir(path, 448)) end

--- Runs one case in a fresh folder, removed afterwards.
local function in_scratch(body)
	local scratch = assert(uv.fs_mkdtemp((os.getenv("TMPDIR") or "/tmp") .. "/erg-entry-XXXXXX"))
	scratch = assert(uv.fs_realpath(scratch))
	local entry = assert(package.searchpath("ergopti_hotstrings", package.path))
	local world = { scratch = scratch, driver = assert(uv.fs_realpath(entry)):match("^(.*)/") }
	world.shared = assert(uv.fs_realpath(world.driver .. "/../common"))
	write(scratch .. "/probe.lua", (PROBE:gsub("ROOTS }", function()
		return '"' .. table.concat(ROOTS, '", "') .. '" }'
	end)))
	local ok, detail = pcall(body, world)
	os.execute("rm -rf -- " .. quote(scratch))
	if not ok then error(detail, 0) end
end

--- A package's layout under a folder: the driver's files, the shared tree inside
--- them, and an unrelated `_shared` folder beside them.
local function installed(world, name)
	local root = world.scratch .. "/" .. name
	mkdir(root)
	mkdir(root .. "/app")
	mkdir(root .. "/_shared")
	local listing = assert(uv.fs_scandir(world.driver))
	while true do
		local child = uv.fs_scandir_next(listing)
		if not child then break end
		assert(uv.fs_symlink(world.driver .. "/" .. child, root .. "/app/" .. child))
	end
	assert(uv.fs_symlink(world.shared, root .. "/app/_shared"))
	return root .. "/app"
end

--- Starts `luajit <entry> --help` in a folder, which `before` may change first.
--- @return table report The probe's keys, plus `stderr`.
local function run(world, cwd, entry, env, before)
	local out, errors = world.scratch .. "/report", world.scratch .. "/stderr"
	os.remove(out)
	local words = { "cd " .. quote(cwd), before or "", "&& unset LUA_PATH", table.concat(ROOTS, " "), "ERGOPTI_RUNTIME_PREFIX", "&&" }
	for name, value in pairs(env or {}) do words[#words + 1] = name .. "=" .. quote(value) end
	for _, word in ipairs({ assert(uv.exepath()), world.scratch .. "/probe.lua", entry, out }) do
		words[#words + 1] = quote(word)
	end
	os.execute(table.concat(words, " ") .. " >/dev/null 2>" .. quote(errors))
	local report = {}
	local file = io.open(out, "rb")
	for line in (file and file:read("*a") or ""):gmatch("[^\n]+") do
		local key, value = line:match("^([^=]+)=(.*)$")
		report[key] = value
	end
	if file then file:close() end
	local captured = assert(io.open(errors, "rb"))
	report.stderr = captured:read("*a")
	captured:close()
	return report
end

--- A start that took the ordinary search path.
local function assert_plain(report, label)
	helpers.assert_eq(report.exit, "0", label .. ": " .. report.stderr)
	for _, name in ipairs(ROOTS) do helpers.assert_eq(report[name], nil, label .. " " .. name) end
end

--- A start that reads its modules by literal folder names.
local function assert_literal(world, report, driver, label)
	helpers.assert_eq(report.exit, "0", label .. ": " .. report.stderr)
	helpers.assert_eq(report.ERGOPTI_LITERAL_DRIVER_ROOT, driver, label)
	helpers.assert_eq(report.ERGOPTI_LITERAL_DAEMON, "1", label)
	helpers.assert_eq(uv.fs_realpath(report.ERGOPTI_LITERAL_SHARED_ROOT), world.shared, label)
	helpers.assert_eq(uv.fs_realpath(report.literal_engine or ""), world.driver .. ENGINE_FILE, label)
end

helpers.describe("the folder the daemon is started from", function()
	helpers.it("finds its own trees from any working folder and spelling", function()
		in_scratch(function(world)
			for label, case in pairs({
				["absolute, elsewhere"] = { world.scratch, world.driver .. "/ergopti_hotstrings.lua" },
				["bare name"] = { world.driver, "ergopti_hotstrings.lua" },
				["dot name"] = { world.driver, "./ergopti_hotstrings.lua" },
			}) do
				local report = run(world, case[1], case[2])
				assert_plain(report, label)
				for name, file in pairs({
					ergopti_hotstrings = world.driver .. "/ergopti_hotstrings.lua",
					engine = world.driver .. ENGINE_FILE,
					["core.text.engine.utils_core"] = world.shared .. "/core/text/engine/utils_core.lua",
					["dictionary.engine"] = world.shared .. "/dictionary/engine/init.lua",
				}) do
					local found = report["find_" .. name]
					helpers.assert_true(found ~= nil, label .. " " .. name)
					if found:sub(1, 1) ~= "/" then found = case[1] .. "/" .. found end
					helpers.assert_eq(uv.fs_realpath(found), file, label .. " " .. name)
				end
				if label ~= "absolute, elsewhere" then
					helpers.assert_eq(report.find_engine:sub(1, 2), "./", label .. " keeps a plain folder as spelled")
				end
			end
		end)
	end)

	helpers.it("says that the working folder is gone rather than crash", function()
		in_scratch(function(world)
			local gone = world.scratch .. "/gone"
			mkdir(gone)
			installed(world, "pkg")
			local report = run(world, gone, "../pkg/app/ergopti_hotstrings.lua", nil, "&& rmdir " .. quote(gone))
			helpers.assert_true(report.exit ~= "0")
			helpers.assert_contains(report.stderr, "Daemon boot failed: cannot resolve the working folder; was it deleted?")
		end)
	end)

	helpers.it("prepares the interpreter before it loads a module", function()
		in_scratch(function(world)
			local report = run(world, world.scratch, world.driver .. "/ergopti_hotstrings.lua")
			assert_plain(report, "start")
			helpers.assert_eq(report.jit, "maxtrace=8000 maxmcode=16384", "room for the daemon's traces")
			helpers.assert_eq(report.gc, "stop", "no collection while the modules load")
			helpers.assert_eq(report.bytecode_again, "false", "the bytecode decision is already taken")
		end)
	end)

	helpers.it("reads an installed tree's own shared folder, not an unrelated one beside it", function()
		in_scratch(function(world)
			local app = installed(world, "pkg")
			local report = run(world, world.scratch, app .. "/ergopti_hotstrings.lua")
			assert_plain(report, "installed")
			helpers.assert_eq(uv.fs_realpath(report["find_core.text.engine.utils_core"] or ""),
				world.shared .. "/core/text/engine/utils_core.lua")
		end)
	end)

	helpers.it("names the shared file it misses when the package came without its shared folder", function()
		in_scratch(function(world)
			local app = installed(world, "pkg")
			assert(uv.fs_unlink(app .. "/_shared"))
			local report = run(world, world.scratch, app .. "/ergopti_hotstrings.lua")
			helpers.assert_true(report.exit ~= "0")
			helpers.assert_contains(report.stderr, "/core/lifecycle/engine/entry_guard.lua")
		end)
	end)
end)

helpers.describe("a folder whose name holds template characters", function()
	for _, name in ipairs({ "a;b", "q?z" }) do
		helpers.it("loads by literal names from " .. name .. ", however it is spelled", function()
			in_scratch(function(world)
				local app = installed(world, name)
				for label, case in pairs({
					absolute = { world.scratch, app .. "/ergopti_hotstrings.lua", app },
					["from inside"] = { app, "ergopti_hotstrings.lua", app .. "/." },
					["from above"] = { world.scratch, name .. "/app/ergopti_hotstrings.lua", app },
				}) do
					local report = run(world, case[1], case[2])
					assert_literal(world, report, case[3], label)
					helpers.assert_eq(report.ERGOPTI_LITERAL_DIRECT, "1", label)
					helpers.assert_eq(report.ERGOPTI_LITERAL_SHARED_ROOT:sub(1, 1), "/", label)
				end
			end)
		end)
	end

	helpers.it("treats an empty root variable as none", function()
		in_scratch(function(world)
			local app = installed(world, "a;b")
			local env = { ERGOPTI_LITERAL_DRIVER_ROOT = "" }
			local report = run(world, world.scratch, app .. "/ergopti_hotstrings.lua", env)
			assert_literal(world, report, app, "weird folder")
			report = run(world, app, "ergopti_hotstrings.lua", env)
			assert_literal(world, report, app .. "/.", "from inside")
			local plain = run(world, world.scratch, world.driver .. "/ergopti_hotstrings.lua", env)
			helpers.assert_eq(plain.exit, "0", plain.stderr)
		end)
	end)
end)

helpers.describe("the literal roots a launcher exports", function()
	local function runtime(world)
		for _, part in ipairs({ "/rt", "/rt/share", "/rt/share/lua", "/rt/share/lua/5.1" }) do mkdir(world.scratch .. part) end
		write(world.scratch .. "/rt/share/lua/5.1/probe_runtime.lua", "return true")
		return world.scratch .. "/rt"
	end

	helpers.it("uses the launcher's roots and runtime when they name this entry", function()
		in_scratch(function(world)
			local report = run(world, world.scratch, world.driver .. "/ergopti_hotstrings.lua", {
				ERGOPTI_LITERAL_DRIVER_ROOT = world.driver, ERGOPTI_LITERAL_SHARED_ROOT = world.shared,
				ERGOPTI_RUNTIME_PREFIX = runtime(world) })
			assert_literal(world, report, world.driver, "launcher")
			helpers.assert_eq(report.literal_probe_runtime, world.scratch .. "/rt/share/lua/5.1/probe_runtime.lua")
			helpers.assert_eq(report.ERGOPTI_LITERAL_DIRECT, nil)
		end)
	end)

	helpers.it("searches no private runtime when started directly", function()
		in_scratch(function(world)
			local app = installed(world, "a;b")
			local report = run(world, world.scratch, app .. "/ergopti_hotstrings.lua",
				{ ERGOPTI_RUNTIME_PREFIX = runtime(world) })
			assert_literal(world, report, app, "direct")
			helpers.assert_eq(report.literal_probe_runtime, nil)
		end)
	end)

	-- native_modules_env.sh admits a package's native modules on its own; the
	-- roots come from another script, so a start may carry only the admission.
	helpers.it("keeps the native modules its caller admitted when no root is named", function()
		in_scratch(function(world)
			for _, app in ipairs({ world.driver, installed(world, "a;b") }) do
				local report = run(world, world.scratch, app .. "/ergopti_hotstrings.lua",
					{ ERGOPTI_LITERAL_NATIVE_MODULES = "1" })
				helpers.assert_eq(report.exit, "0", report.stderr)
				helpers.assert_eq(report.ERGOPTI_LITERAL_NATIVE_MODULES, "1", app)
			end
		end)
	end)

	helpers.it("refuses a driver root whose shared root is missing", function()
		in_scratch(function(world)
			local report = run(world, world.scratch, world.driver .. "/ergopti_hotstrings.lua",
				{ ERGOPTI_LITERAL_DRIVER_ROOT = world.driver })
			helpers.assert_true(report.exit ~= "0")
			helpers.assert_true(report.stderr:find("literal shared root unavailable", 1, true) ~= nil, report.stderr)
		end)
	end)

	helpers.it("clears every root another checkout left in the environment", function()
		in_scratch(function(world)
			for _, stale in ipairs({ "/nonexistent-checkout", "mutated", world.scratch }) do
				local env = {}
				for _, name in ipairs(ROOTS) do env[name] = world.scratch end
				env.ERGOPTI_LITERAL_DRIVER_ROOT = stale
				assert_plain(run(world, world.scratch, world.driver .. "/ergopti_hotstrings.lua", env), stale)
			end
		end)
	end)
end)

return helpers
