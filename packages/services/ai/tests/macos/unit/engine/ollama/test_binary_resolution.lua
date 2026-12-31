--- tests/unit/ai/engine/ollama/test_binary_resolution.lua

--- ==============================================================================
--- MODULE: Ollama Executable Resolver Tests
--- DESCRIPTION:
--- Drives ai/engine/ollama/binary.lua with a modeled home folder, filesystem
--- and runtime metadata hint: only an executable regular file at an absolute
--- path is selected, a pending hint is told apart from an absent runtime, and
--- the pinned version comes from the shared contract or raises.
--- ==============================================================================

local helpers = require("tests.helpers")

local CANDIDATE = "/Users/u/Library/runtime/ollama"
local BUDGETS = { admission = 3, idle = 4, retirement = 5 }

--- Runs a scenario over a fresh resolver.
--- @param world table { home, hint, state, attributes, fs, contract, status }
--- @param scenario function Receives (Binary, seen).
local function with_binary(world, scenario)
	helpers.with_stub_scope({ "ai.engine.ollama.binary", "ai.adapters.managed_ollama_hint",
		"core.fs.adapters.file_system" }, function()
		local seen = { asked = {}, read = {} }
		package.loaded["ai.adapters.managed_ollama_hint"] = { get = function(directory, driver)
			seen.asked[#seen.asked + 1] = { directory = directory, driver = driver }
			return world.hint, world.state
		end }
		package.loaded["core.fs.adapters.file_system"] = { read_with_status = function(path)
			seen.read[#seen.read + 1] = path
			return world.contract, world.status or "ok"
		end }
		local fs = world.fs
		if fs == nil then
			fs = { attributes = function(path)
				if world.raise_attributes then error("stat refused") end
				if path == CANDIDATE or path == world.candidate then return world.attributes end
				return nil
			end }
		end
		local getenv = os.getenv
		local home = world.home
		if home == nil then home = "/Users/u//" end
		os.getenv = function(name) if name == "HOME" then return home or nil end return getenv(name) end
		local outcome = table.pack(xpcall(function()
			scenario(helpers.load_with_stubs("ai.engine.ollama.binary", { fs = fs }), seen)
		end, debug.traceback))
		os.getenv = getenv
		if not outcome[1] then error(outcome[2], 0) end
	end)
end

local function hint(candidate) return { candidate = candidate or CANDIDATE, budgets = BUDGETS } end
local EXECUTABLE = { mode = "file", permissions = "rwxr-xr-x" }

helpers.describe("Ollama executable resolver", function()
	helpers.it("selects an executable hinted file and passes its budgets on", function()
		with_binary({ hint = hint(), attributes = EXECUTABLE }, function(Binary)
			local path, budgets, state = Binary.native_candidate()
			helpers.assert_eq(path, CANDIDATE)
			helpers.assert_eq(budgets, BUDGETS)
			helpers.assert_nil(state)
			local resolved, reason, source = Binary.resolve()
			helpers.assert_eq(resolved, CANDIDATE)
			helpers.assert_nil(reason)
			helpers.assert_eq(source, "native_managed")
		end)
	end)

	helpers.it("asks for the metadata of its own install folder under HOME, from the driver root", function()
		with_binary({}, function(Binary, seen)
			local Dirs = require("core.fs._generated.app_dirs")
			local expected = "/Users/u/" .. Dirs.macos.support_relative .. "/ollama-native-http"
			helpers.assert_eq(Binary.native_managed_install_dir(), expected, "trailing slashes of HOME are dropped")
			Binary.native_candidate()
			helpers.assert_eq(seen.asked[1].directory, expected)
			helpers.assert_eq(seen.asked[1].driver .. "/", helpers.driver_root())
		end)
	end)

	helpers.it("issue-122: tells an installed file without reading its metadata", function()
		local file = "/Users/u/" .. require("core.fs._generated.app_dirs").macos.support_relative .. "/ollama-native-http/ollama"
		with_binary({ candidate = file, attributes = EXECUTABLE }, function(Binary, seen)
			helpers.assert_eq(Binary.has_installed_file(), true)
			helpers.assert_eq(#seen.asked, 0, "no metadata read, so no process")
		end)
		with_binary({ candidate = file, attributes = nil }, function(Binary)
			helpers.assert_eq(Binary.has_installed_file(), false)
		end)
		with_binary({ candidate = file, attributes = EXECUTABLE, home = false }, function(Binary)
			helpers.assert_eq(Binary.has_installed_file(), false, "no HOME, no install folder")
		end)
	end)

	for _, case in ipairs({ { "relative", "Users/u" }, { "empty", "" }, { "absent", false } }) do
		helpers.it("names no install folder and asks no metadata with a " .. case[1] .. " HOME", function()
			with_binary({ home = case[2], hint = hint(), attributes = EXECUTABLE }, function(Binary, seen)
				helpers.assert_nil(Binary.native_managed_install_dir())
				helpers.assert_nil(Binary.native_candidate())
				helpers.assert_eq(#seen.asked, 0)
			end)
		end)
	end

	for _, case in ipairs({
		{ "a directory", { mode = "directory", permissions = "rwxr-xr-x" } },
		{ "a file without the execute bit", { mode = "file", permissions = "rw-r--r--" } },
		{ "a file without readable permissions", { mode = "file" } },
		{ "a missing file", false },
	}) do
		helpers.it("refuses " .. case[1] .. " but keeps the hinted budgets", function()
			with_binary({ hint = hint(), attributes = case[2] or nil }, function(Binary)
				local path, budgets = Binary.native_candidate()
				helpers.assert_nil(path)
				helpers.assert_eq(budgets, BUDGETS)
				local resolved, reason, source = Binary.resolve()
				helpers.assert_nil(resolved)
				helpers.assert_eq(reason, "The app's own Ollama runtime is not installed")
				helpers.assert_nil(source)
			end)
		end)
	end

	for _, candidate in ipairs({ "relative/ollama", "", 7 }) do
		helpers.it("never stats or selects the hinted candidate " .. tostring(candidate), function()
			with_binary({ hint = hint(candidate), candidate = candidate, attributes = EXECUTABLE }, function(Binary)
				helpers.assert_nil((Binary.native_candidate()))
			end)
		end)
	end
end)

helpers.describe("Ollama executable resolver without a verdict", function()
	helpers.it("selects nothing when the file cannot be inspected", function()
		with_binary({ hint = hint(), raise_attributes = true }, function(Binary)
			helpers.assert_nil((Binary.native_candidate()))
		end)
		-- No attributes function, then no filesystem module at all
		for _, fs in ipairs({ {}, false }) do
			with_binary({ hint = hint(), fs = fs }, function(Binary)
				helpers.assert_nil((Binary.native_candidate()))
			end)
		end
	end)

	helpers.it("tells a pending metadata read from a runtime that is not installed", function()
		with_binary({ state = "pending" }, function(Binary)
			local path, budgets, state = Binary.native_candidate()
			helpers.assert_nil(path)
			helpers.assert_nil(budgets)
			helpers.assert_eq(state, "pending")
			local resolved, reason, source = Binary.resolve()
			helpers.assert_nil(resolved)
			helpers.assert_eq(reason, "managed runtime metadata is pending")
			helpers.assert_nil(source)
		end)
		with_binary({ state = "absent" }, function(Binary)
			local _, reason = Binary.resolve()
			helpers.assert_eq(reason, "The app's own Ollama runtime is not installed")
		end)
	end)
end)

--- The resolver's own source, run as if it were installed somewhere else.
local function relocated()
	local path = assert(package.searchpath("ai.engine.ollama.binary", package.path))
	local file = assert(io.open(path, "rb"))
	local source = file:read("*a")
	file:close()
	return assert(load(source, "@/elsewhere/binary.lua"))()
end

helpers.describe("Ollama resolver outside a driver tree", function()
	helpers.it("asks no runtime metadata without a driver root", function()
		with_binary({ hint = hint(), attributes = EXECUTABLE }, function(_, seen)
			helpers.assert_nil(relocated().native_candidate())
			helpers.assert_eq(#seen.asked, 0)
		end)
	end)

	helpers.it("names the missing driver root instead of reading a contract", function()
		with_binary({ contract = '{"version":"1.2.3"}' }, function(_, seen)
			local ok, err = pcall(relocated().pinned_version)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "driver root unavailable")
			helpers.assert_eq(#seen.read, 0)
		end)
	end)
end)

helpers.describe("Ollama pinned version", function()
	helpers.it("reads the version of the shared runtime contract", function()
		with_binary({ contract = '{"version":"1.22.333"}' }, function(Binary, seen)
			helpers.assert_eq(Binary.pinned_version(), "1.22.333")
			helpers.assert_eq(seen.read[1],
				helpers.driver_root():gsub("/$", "") .. "/../common/ai/data/managed_ollama_runtime.json")
		end)
	end)

	for _, case in ipairs({
		{ "an unreadable file", '{"version":"1.2.3"}', "missing", "unreadable" },
		{ "no text", nil, "ok", "unreadable" },
		{ "no version", '{"name":"ollama"}', "ok", "names no version" },
		{ "a numeric version", '{"version":1}', "ok", "names no version" },
		{ "a two-part version", '{"version":"1.2"}', "ok", "names no version" },
		{ "a suffixed version", '{"version":"1.2.3-rc1"}', "ok", "names no version" },
		{ "a prefixed version", '{"version":"v1.2.3"}', "ok", "names no version" },
		{ "a JSON scalar", '"1.2.3"', "ok", "names no version" },
	}) do
		helpers.it("raises on a contract with " .. case[1], function()
			with_binary({ contract = case[2], status = case[3] }, function(Binary)
				local ok, err = pcall(Binary.pinned_version)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(err), case[4])
			end)
		end)
	end
end)
