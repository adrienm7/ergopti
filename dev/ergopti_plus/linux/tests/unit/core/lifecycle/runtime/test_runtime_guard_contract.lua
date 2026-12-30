--- tests/unit/core/lifecycle/runtime/test_runtime_guard_contract.lua

--- ==============================================================================
--- MODULE: Runtime Guard Contract
--- DESCRIPTION:
--- What the guard reports: an invalid request and a callback failure are errors,
--- an unavailable capability is a warning, a healthy call is silent. The nominal
--- results are covered by test_runtime_guard.lua.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "core.lifecycle.engine.runtime_guard"
local SHIM = "core.logger.engine.shim"

--- Loads a private guard whose log levels are recorded.
--- @return table guard
--- @return table levels
local function load_guard()
	local levels, logger = {}, {}
	for level in pairs(helpers.make_logger_stub()) do
		-- A line under another tag is not this module's report.
		logger[level] = function(tag) levels[#levels + 1] = tag == MODULE and level or "untagged" end
	end
	local restore = helpers.keep_loaded({ SHIM })
	package.loaded[SHIM] = logger
	local ok, guard = pcall(helpers.fresh_module, MODULE)
	restore()
	if not ok then error(guard, 0) end
	return guard, levels
end

helpers.describe("runtime guard: reports", function()
	helpers.it("treats an invalid module name as an error and never requires it", function()
		for _, name in ipairs({ "", 7, false }) do
			local guard, levels = load_guard()
			helpers.assert_nil(guard.optional_require(name))
			helpers.assert_eq(levels, { "error" }, "name " .. tostring(name))
		end
	end)

	helpers.it("warns once about a missing or malformed capability", function()
		local name = "tests.__guarded_capability"
		for label, loader in pairs({ missing = false, malformed = function() return true end,
			-- A loader may raise a table, which must never pass for the module.
			raising = function() error({ reason = "refused" }) end }) do
			package.preload[name] = loader or nil
			local guard, levels = load_guard()
			local loaded = guard.optional_require(name)
			package.preload[name], package.loaded[name] = nil, nil
			helpers.assert_nil(loaded, label)
			helpers.assert_eq(levels, { "warn" }, label)
		end
	end)

	helpers.it("is silent when the capability loads and the callback succeeds", function()
		local guard, levels = load_guard()
		helpers.assert_eq(guard.optional_require("core.fs.engine.native_path"), require("core.fs.engine.native_path"))
		helpers.assert_eq({ guard.call("pump", function() return 1 end) }, { true, 1 })
		helpers.assert_eq(levels, {})
	end)

	helpers.it("refuses what is not callable without running the cleanup", function()
		local guard, levels = load_guard()
		local cleaned = false
		local ok, why = guard.call("pump", nil, function() cleaned = true end)
		helpers.assert_eq({ ok, cleaned, levels }, { false, false, { "error" } })
		helpers.assert_contains(why, "not callable")
	end)

	helpers.it("reports a failure once, and a failing cleanup once more", function()
		for label, case in pairs({
			["no cleanup"] = { nil, { "error" } },
			["clean cleanup"] = { function() end, { "error" } },
			["failing cleanup"] = { function() error("cleanup") end, { "error", "error" } },
		}) do
			local guard, levels = load_guard()
			helpers.assert_eq((guard.call("pump", function() error("primary") end, case[1])), false, label)
			helpers.assert_eq(levels, case[2], label)
		end
	end)
end)
