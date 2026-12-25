--- tests/meta/harness/test_module_isolation.lua

--- ==============================================================================
--- MODULE: Test Module Isolation (Linux)
--- DESCRIPTION:
--- A test file must find the modules the runner loaded, whatever the file before
--- it did to package.loaded. One file once left the menu's renderer half loaded,
--- and 25 tests of five later files failed: which ones depended on the order.
--- ==============================================================================

local helpers = require("tests.helpers")
local Isolation = require("tests.lua.core_lifecycle.module_isolation")

local driver = helpers.driver_root()
local shared = driver:match("^(.*)/[^/]+$") .. "/_shared"
local VICTIM = "menu.engine.manifest_menu"

--- Runs the body with every loaded module put back at its end.
local function with_loaded_modules(body)
	local before = {}
	for name, module in pairs(package.loaded) do before[name] = module end
	local ok, err = pcall(body)
	for name in pairs(package.loaded) do package.loaded[name] = before[name] end
	for name, module in pairs(before) do package.loaded[name] = module end
	assert(ok, err)
end

helpers.describe("test module isolation", function()
	for label, poison in pairs({ ["a broken module"] = true, ["a double"] = { poisoned = true } }) do
		helpers.it("(module-isolation) drops " .. label .. " left by the previous file", function()
			with_loaded_modules(function()
				package.loaded[VICTIM] = nil
				local restore = Isolation.capture(driver, shared)
				package.loaded[VICTIM] = poison
				helpers.assert_true(rawequal(require(VICTIM), poison), "the poison reaches a later file without isolation")
				restore()
				helpers.assert_nil(package.loaded[VICTIM], "the next file loads the real module itself")
			end)
		end)
	end

	helpers.it("(module-isolation) keeps what the runner loaded, and the test library", function()
		with_loaded_modules(function()
			local kept = require("core.timing.engine.timings")
			local restore = Isolation.capture(driver, shared)
			package.loaded["core.timing.engine.timings"] = { poisoned = true }
			restore()
			helpers.assert_true(rawequal(package.loaded["core.timing.engine.timings"], kept), "the runner's own module is back")
			helpers.assert_true(rawequal(package.loaded["tests.helpers"], helpers), "the assertion counters stay")
		end)
	end)

	helpers.it("(module-isolation) a test helper starts again for each file", function()
		with_loaded_modules(function()
			local name = "tests.lua.core.runner_files"
			local kept = package.loaded[name]
			local helper = "tests.support.core.await"
			package.loaded[helper] = nil
			local restore = Isolation.capture(driver, shared)
			local first = require(helper)
			restore()
			helpers.assert_nil(package.loaded[helper], "the helper of the previous file is forgotten")
			helpers.assert_true(not rawequal(require(helper), first), "the next file loads its own")
			helpers.assert_true(rawequal(package.loaded[name], kept), "the runner's own module stays")
		end)
	end)

	helpers.it("(module-isolation) a module that declares C types answers the same when it is loaded again", function()
		with_loaded_modules(function()
			local name = "core.network.engine.openssl_digest"
			local restore = Isolation.capture(driver, shared)
			package.loaded[name] = nil
			local first = require(name)
			package.loaded[name] = nil
			local second = require(name)
			restore()
			helpers.assert_eq(rawequal(first, second), false, "the module really loaded twice")
			helpers.assert_eq(second.available, first.available)
			helpers.assert_eq(second.streaming, first.streaming)
			local ok, ffi = pcall(require, "ffi")
			if ok then
				helpers.assert_eq(pcall(ffi.cdef, "struct ergopti_isolation_probe { not a declaration };"), false)
				helpers.assert_eq(pcall(ffi.cdef, "struct ergopti_isolation_probe { not a declaration };"), false,
					"a refused declaration stays refused")
			end
		end)
	end)

	helpers.it("(module-isolation) the runner restores the modules before each file", function()
		local handle = assert(io.open(driver .. "/tests/run.lua", "rb"))
		local source = handle:read("*a")
		handle:close()
		local loader = assert(source:match("load_modules%(modules_to_run, function%(mod_name%)\n(.-)\nend%)"),
			"the runner's module loader was not found")
		helpers.assert_true(loader:match("^%s*restore_modules%(%)") ~= nil, "restoring comes before the file loads")
	end)
end)

helpers.describe("test module isolation: the state of a kept module", function()
	helpers.it("(module-isolation) the kept logger starts again as the runner set it", function()
		with_loaded_modules(function()
			local logger = require("core.logger.engine.shim")
			local level = logger.get_level()
			local restore = Isolation.capture(driver, shared)
			logger.set_level("error")
			logger.enable_repeat_collapsing()
			restore()
			helpers.assert_eq(logger.get_level(), level)
			helpers.assert_eq(logger.repeat_collapsing_enabled(), false)
		end)
	end)
end)
