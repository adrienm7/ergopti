--- tests/unit/core/network/adapters/probes/test_installer_probes.lua

--- ==============================================================================
--- MODULE: Installer Probe Children
--- DESCRIPTION:
--- The installer starts core/network/adapters/runtime_probe.lua and
--- core/network/adapters/digest_probe.lua as plain LuaJIT children and reads
--- their output and exit status. Each script runs here in
--- process, over doubles of the process ports it touches:
--- 1. a packaged AppDir path that Lua's search templates cannot hold goes
---    through the literal loader, for these two and for the lookup child,
---    core/network/adapters/system_proxy_probe.lua;
--- 2. the runtime probe prints one closed receipt and exits with its verdict;
--- 3. the digest probe admits only its own installed copy and a complete
---    OpenSSL 3.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local run = require("tests.support.core.network.probe_script").run

local RUNTIME, JSON = "core.network.adapters.native_proxy_runtime", "core.text.engine.json"
local ROOT = helpers.driver_root()

--- The environment of a packaged AppDir launch.
local function packaged(overrides)
	local env = { ERGOPTI_LITERAL_DRIVER_ROOT = "/App?;Dir/linux", ERGOPTI_LITERAL_SHARED_ROOT = "/App?;Dir/_shared",
		ERGOPTI_RUNTIME_PREFIX = "/App?;Dir/usr" }
	for key, value in pairs(overrides or {}) do env[key] = value or nil end
	return env
end

helpers.describe("installer probes: the packaged launch", function()
	for _, name in ipairs({ "runtime_probe", "digest_probe", "system_proxy_probe", "ui/ui/dialog_host",
		"process/adapters/sqlite_process_worker" }) do
		helpers.it("(installer-probes) " .. name .. " installs the literal loader for its launch mode", function()
			local modes = {
				{ {}, nil }, { { ERGOPTI_LITERAL_DIRECT = "1" }, "child-direct" }, { { ERGOPTI_LITERAL_DAEMON = "1" }, "daemon" },
				{ { ERGOPTI_LITERAL_DIRECT = "1", ERGOPTI_LITERAL_DAEMON = "1" }, "child-direct" },
				{ { ERGOPTI_LITERAL_DIRECT = "0", ERGOPTI_LITERAL_DAEMON = "0" }, nil },
			}
			for index, case in ipairs(modes) do
				local outcome = run(name, { env = packaged(case[1]) })
				helpers.assert_eq(outcome.loader, "/App?;Dir/linux/core/lifecycle/engine/literal_module_loader.lua")
				helpers.assert_eq(#outcome.installs, 1)
				local install = outcome.installs[1]
				helpers.assert_eq({ install[1], install[2], install[3] }, { "/App?;Dir/linux", "/App?;Dir/_shared", "/App?;Dir/usr" })
				helpers.assert_eq(install[4], case[2], "mode " .. index)
			end
			for _, value in ipairs({ false, "" }) do
				helpers.assert_eq(run(name, { env = packaged({ ERGOPTI_LITERAL_DRIVER_ROOT = value }) }).installs, {},
					"an ordinary launch installs nothing")
			end
			local broken = run(name, { env = packaged({ ERGOPTI_LITERAL_SHARED_ROOT = false }) })
			helpers.assert_contains(broken.error, "literal shared root unavailable")
			helpers.assert_eq(broken.installs, {})
		end)
	end
end)

helpers.describe("installer probes: the network runtime receipt", function()
	local UNAVAILABLE = '{"ok":false,"error":"proxy-runtime-unavailable"}\n'

	--- Runs the probe over a scripted inspection.
	local function probe(inspect, config)
		config = config or {}
		config.arguments = config.arguments or { "/shared root" }
		config.modules = config.modules or { [RUNTIME] = { inspect = inspect } }
		return run("runtime_probe", config)
	end

	helpers.it("(installer-probes) prints the inspection and exits with its verdict", function()
		for _, case in ipairs({ { true, 0 }, { false, 1 }, { "true", 1 } }) do
			local receipt = { ok = case[1], marker = "kept" }
			local outcome = probe(function() return receipt end)
			helpers.assert_eq(outcome.output:sub(-1), "\n")
			helpers.assert_eq(Json.decode(outcome.output), receipt)
			helpers.assert_eq(outcome.flushed, outcome.output, "the receipt is flushed before the exit")
			helpers.assert_eq(outcome.exit, case[2])
		end
	end)

	helpers.it("(installer-probes) resolves modules from its own source, then the shared root", function()
		local outcome = probe(function() return { ok = true } end)
		helpers.assert_eq(outcome.path, ROOT .. "/?.lua;/shared root/?.lua;" .. package.path)
		helpers.assert_eq(outcome.prepends, {})
		local literal = probe(function() return { ok = true } end, { env = packaged() })
		helpers.assert_eq(literal.prepends, { { { ROOT, ".lua" }, { "/shared root", ".lua" } } })
		helpers.assert_eq(literal.path, package.path)
		helpers.assert_eq(literal.exit, 0)
	end)

	helpers.it("(installer-probes) answers a closed refusal whatever fails", function()
		local raising = probe(function() error("PRIVATE") end)
		helpers.assert_eq(Json.decode(raising.output), { ok = false, error = "proxy-native-unavailable" })
		helpers.assert_eq(raising.exit, 1)
		local cases = {
			{ arguments = {} }, { arguments = { "relative" } }, { arguments = { "/shared", "extra" } },
			{ chunkname = "@core/network/adapters/runtime_probe.lua" },
			{ modules = { [RUNTIME] = { inspect = function() return { ok = true } end }, [JSON] = false } },
		}
		for index, config in ipairs(cases) do
			local outcome = probe(function() return { ok = true } end, config)
			helpers.assert_eq(outcome.output, UNAVAILABLE, "case " .. index)
			helpers.assert_eq(outcome.exit, 1, "case " .. index)
		end
	end)
end)

helpers.describe("installer probes: the archive digest runtime", function()
	local SYMBOLS = { "EVP_MD_CTX_new", "EVP_MD_CTX_free", "EVP_sha256", "EVP_DigestInit_ex", "EVP_DigestUpdate", "EVP_DigestFinal_ex" }
	local INSTALLED = { archive_digest_runtime = { schema_version = 1, soname = "libcrypto.so.3" } }

	--- Runs the digest probe over a scripted catalogue and libcrypto.
	--- @param config table { projected, missing, arguments, chunkname, globals }
	local function probe(config)
		local seen = { loads = {} }
		local symbols = {}
		for _, name in ipairs(SYMBOLS) do symbols[name] = name ~= config.missing or nil end
		local real = require("ffi")
		config.globals = config.globals or {}
		config.globals.dofile = function(path) seen.catalogue = path; return config.projected == nil and INSTALLED or config.projected end
		config.modules = { ffi = {
			cdef = function(text) real.cdef(text) end,
			load = function(name) seen.loads[#seen.loads + 1] = name; return symbols end,
		} }
		config.arguments = config.arguments or { ROOT }
		return run("digest_probe", config), seen, real
	end

	helpers.it("(installer-probes) admits a complete OpenSSL 3 and says so once", function()
		local outcome, seen, real = probe({})
		helpers.assert_nil(outcome.error)
		helpers.assert_eq(seen.catalogue, ROOT .. "/_generated/native_runtime.lua")
		helpers.assert_eq(seen.loads, { "libcrypto.so.3" })
		helpers.assert_true(pcall(real.typeof, "EVP_MD_CTX *"), "the EVP types are declared")
		helpers.assert_contains(outcome.output, "Native OpenSSL3 descriptor and EVP symbols admitted")
	end)

	helpers.it("(installer-probes) refuses each missing EVP symbol", function()
		for _, name in ipairs(SYMBOLS) do
			local outcome = probe({ missing = name })
			helpers.assert_contains(outcome.error or "", "Required OpenSSL3 EVP symbol unavailable", name)
			helpers.assert_eq(outcome.output, "", name)
		end
	end)

	helpers.it("(installer-probes) refuses another copy, another system or another descriptor", function()
		local descriptor = "Generated digest runtime descriptor unavailable"
		local cases = {
			{ { arguments = {} }, "Exact installed driver root required" },
			{ { arguments = { "relative" }, chunkname = "@relative/core/network/adapters/digest_probe.lua" }, "Absolute installed driver root required" },
			{ { arguments = { "/another" } }, "Exact native probe owner required" },
			{ { globals = { jit = { os = "OSX" } } }, "Actual Linux LuaJIT required" },
			{ { globals = { jit = "Linux" } }, "Actual Linux LuaJIT required" },
			{ { projected = "none" }, descriptor }, { { projected = {} }, descriptor },
			{ { projected = { archive_digest_runtime = "none" } }, descriptor },
			{ { projected = setmetatable({}, { __index = INSTALLED }) }, descriptor },
			{ { projected = { archive_digest_runtime = { schema_version = 2, soname = "libcrypto.so.3" } } }, descriptor },
			{ { projected = { archive_digest_runtime = { schema_version = 1, soname = "libcrypto.so.1.1" } } }, descriptor },
			{ { projected = { archive_digest_runtime = { schema_version = 1 } } }, descriptor },
		}
		for index, case in ipairs(cases) do
			local outcome, seen = probe(case[1])
			helpers.assert_contains(outcome.error or "", case[2], "case " .. index)
			helpers.assert_eq(seen.loads, {}, "no library is opened, case " .. index)
		end
	end)
end)

return helpers
