--- tests/unit/core/logger/test_perf_counter_names.lua

--- ==============================================================================
--- MODULE: Performance Counter Names
--- DESCRIPTION:
--- The counters are a closed list: an undeclared name raises in the middle of a
--- hot path, and a declared one nobody writes reports nothing for ever. Every
--- name the driver writes is played against the real module, and nothing else
--- may be declared.
--- ==============================================================================

local helpers = require("tests.helpers")
local Directory = require("core.fs.engine.native_directory")

local SKIPPED = { tests = true, vendor = true, _generated = true, native = true }
-- What each call writes: a counter, or a span and how it is recorded.
local KINDS = { count = "counts", span = "spans", trace = "spans", done = "spans", record_age = "spans", record = "spans" }

--- Every production source of the driver.
--- @param folder string
--- @param found table
--- @return table
local function sources(folder, found)
	for _, entry in ipairs(assert(Directory.entries(folder))) do
		local path = Directory.join(folder, entry.name)
		if entry.kind == "directory" and not SKIPPED[entry.name] then sources(path, found)
		elseif entry.kind == "file" and entry.name:match("%.lua$") then found[#found + 1] = path end
	end
	return found
end

--- The counters and spans the driver's own calls name.
--- @return table written { counts = { name = true }, spans = { name = true } }
local function written()
	local names = { counts = {}, spans = {} }
	for _, path in ipairs(sources(helpers.driver_root(), {})) do
		local file = assert(io.open(path, "rb"))
		for line in file:lines() do
			local method, rest = line:match("Perf%.([%a_]+)%((.*)$")
			if not method then method, rest = line:match('perf_counters"%)%.([%a_]+)%((.*)$') end
			local kind = method and not line:match("^%s*%-%-") and KINDS[method]
			-- A choice between two names is on the line of its call.
			for name in kind and rest:gmatch('"(%l+%.[%l_]+)"') or function() end do names[kind][name] = true end
		end
		file:close()
	end
	return names
end

helpers.describe("the performance counters' names", function()
	helpers.it("are the ones the driver writes, each accepted by its call", function()
		local Perf = helpers.fresh_module("core.logger.engine.perf_counters")
		local names, total = written(), 0
		for name in pairs(names.counts) do Perf.count(name); total = total + 1 end
		for name in pairs(names.spans) do Perf.record(name, 1); total = total + 1 end
		helpers.assert_true(total > 20, "the driver's calls were read")
		local snapshot = Perf.snapshot()
		for name, count in pairs(snapshot.counts) do helpers.assert_eq(count, 1, name .. " is written by nobody") end
		for name, span in pairs(snapshot.spans) do helpers.assert_eq(span.n, 1, name .. " is written by nobody") end
	end)

	helpers.it("are refused in words, where the caller wrote them, when they are not declared", function()
		local Perf = helpers.fresh_module("core.logger.engine.perf_counters")
		local here = "test_perf_counter_names.lua:%d+: "
		for method, case in pairs({
			count = { {}, "unknown perf counter 'typo'" }, trace = { {}, "unknown perf span 'typo'" },
			span = { { 1 }, "unknown perf span 'typo'" }, record = { { 1 }, "unknown perf span 'typo'" },
		}) do
			local ok, message = pcall(function() Perf[method]("typo", case[1][1]); return nil end)
			helpers.assert_eq(ok, false, method)
			helpers.assert_true(message:match("^.*" .. here .. case[2] .. "$") ~= nil, method .. ": " .. message)
		end
		local ok, message = pcall(function() Perf.span("loop.idle", nil); return nil end)
		helpers.assert_true(not ok and message:match(here .. "perf span 'loop%.idle' closed without a clock%(%) stamp$") ~= nil, message)
		ok, message = pcall(function() Perf.record("loop.idle", nil); return nil end)
		helpers.assert_true(not ok and message:match(here .. "perf span 'loop%.idle' recorded without a duration$") ~= nil, message)
	end)
end)

return helpers
