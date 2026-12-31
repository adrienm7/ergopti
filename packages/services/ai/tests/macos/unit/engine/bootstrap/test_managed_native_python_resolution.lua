--- tests/unit/ai/engine/bootstrap/test_managed_native_python_resolution.lua

--- ==============================================================================
--- MODULE: Managed Native Python Resolution
--- DESCRIPTION:
--- The resolver prefers a native system Python, hands the header probe the exact
--- private uv path otherwise, and never lets either answer past the caller's
--- original admission deadline. The clock, the system lookup, the generated
--- locator and the probe are injected; the resolver itself is real.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bootstrap_unit_fixture")

local APP = require("core.fs._generated.app_dirs").macos.support_relative
local ARM = "cpython-3.11.18-macos-aarch64-none/bin/python3.11"
local INTEL = "cpython-3.11.18-macos-x86_64-none/bin/python3.11"
local SECOND = 1e9

--- Runs a scenario against one modeled Mac.
--- @param world table { system, clock, locator, arch, home, budget, settled, probe }.
--- @param callback function fn(resolver, world); world.gets and world.cancels record the probe port.
local function with_resolver(world, callback)
	world.gets, world.cancels, world.clock_reads = {}, 0, 0
	local locator = world.locator
	if locator == nil then locator = { arm64 = ARM, x86_64 = INTEL } end
	local getenv = os.getenv
	local ok, failure = xpcall(function()
		Fixture.with_module("ai.engine.bootstrap.managed_native_python", {
			["ai.adapters.python_interpreter"] = { resolve = function() return world.system end },
			["core.lifecycle._generated.managed_python_locator"] = locator,
			["ai.adapters.native_python_probe"] = {
				get = function(...)
					world.gets[#world.gets + 1] = table.pack(...)
					return "/private/python", "probe state"
				end,
				cancel = function()
					world.cancels = world.cancels + 1
					if world.settled == nil then return true end
					return world.settled
				end,
				onSettled = function(observer) world.observer = observer; return world.accepts end,
			},
			["core.events.timer_scheduler"] = { now_ns = function()
				world.clock_reads = world.clock_reads + 1
				local clock = world.clock
				if type(clock) == "table" then clock = clock[world.clock_reads] end
				if world.clock_throws then error(5 * SECOND, 0) end
				if clock == nil and type(world.clock) ~= "table" then return 100 * SECOND end
				return clock
			end },
			["ai.engine.bootstrap.retry_generated"] = { admission_seconds = world.budget or 30 },
		}, function()
			-- The module captures `hs` when it loads.
			package.loaded["ai.engine.bootstrap.managed_native_python"] = nil
			_G.hs = nil
			if not world.no_hs then _G.hs = {} end
			if not world.no_hs and not world.no_process then _G.hs.processInfo = { arch = world.arch or "arm64" } end
			os.getenv = function(name)
				if name ~= "HOME" then return getenv(name) end
				if world.home == false then return nil end
				return world.home or "/Users/test"
			end
			callback(require("ai.engine.bootstrap.managed_native_python"), world)
		end)
	end, debug.traceback)
	os.getenv = getenv
	if not ok then error(failure, 0) end
end

--- Resolves once and returns every observable result.
local function resolve(world, remaining)
	local answer
	with_resolver(world, function(resolver) answer = table.pack(resolver.resolve(remaining)) end)
	return answer[1], answer[2], world
end

--- Asserts that no private interpreter was probed and the old probe was retired.
local function assert_refused(world, remaining, message)
	local path, state = resolve(world, remaining)
	helpers.assert_nil(path, message)
	helpers.assert_nil(state, message)
	helpers.assert_eq(#world.gets, 0, message)
	helpers.assert_eq(world.cancels, 1, message)
	world.settled = false
	local pending_path, pending_state = resolve(world, remaining)
	helpers.assert_nil(pending_path, message)
	helpers.assert_eq(pending_state, "pending", message)
end

helpers.describe("managed native Python: system interpreter first", function()
	helpers.it("returns the system interpreter and retires a private probe", function()
		local path, state, world = resolve({ system = "/usr/bin/python3" })
		helpers.assert_eq(path, "/usr/bin/python3")
		helpers.assert_nil(state)
		helpers.assert_eq(world.cancels, 1)
		helpers.assert_eq(#world.gets, 0)
	end)

	helpers.it("answers pending while the private probe still owns a child", function()
		for _, settled in ipairs({ false, 1 }) do
			local path, state = resolve({ system = "/usr/bin/python3", settled = settled })
			helpers.assert_nil(path)
			helpers.assert_eq(state, "pending")
		end
	end)

	helpers.it("drops a system answer that arrives at or after the deadline", function()
		local function at(second) return { system = "/python", clock = { 100 * SECOND, second * SECOND } } end
		helpers.assert_eq(resolve(at(129.9)), "/python")
		helpers.assert_nil(resolve(at(130)))
		helpers.assert_nil(resolve(at(131)))
		helpers.assert_nil(resolve(at(105), 5), "the caller's smaller budget sets the deadline")
		helpers.assert_eq(resolve(at(104.9), 5), "/python")
	end)

	helpers.it("drops a system answer when either clock read fails", function()
		helpers.assert_nil(resolve({ system = "/python", clock = { 100 * SECOND } }))
		helpers.assert_nil(resolve({ system = "/python", clock = { "late", 1 } }))
	end)
end)

helpers.describe("managed native Python: private probe request", function()
	helpers.it("hands the probe the exact interpreter, installation root and deadline", function()
		for arch, relative in pairs({ arm64 = ARM, x86_64 = INTEL }) do
			local path, state, world = resolve({ arch = arch }, 12)
			local root = "/Users/test/" .. APP .. "/native-bootstrap/python/"
			helpers.assert_eq(path, "/private/python")
			helpers.assert_eq(state, "probe state")
			helpers.assert_eq(world.gets, { { n = 5, root .. relative,
				root .. relative:match("^[^/]+") .. "/", arch, 12, 112.0 } })
			helpers.assert_eq(world.cancels, 0, "a launch must not cancel the probe it asks")
		end
	end)

	helpers.it("bounds the caller's budget by the admission budget", function()
		for _, case in ipairs({ { nil, 130 }, { 31, 130 }, { 30, 130 }, { 0.5, 100.5 } }) do
			local _, _, world = resolve({}, case[1])
			helpers.assert_eq(world.gets[1][5], case[2] + 0.0)
			helpers.assert_eq(world.gets[1][4], case[1])
		end
	end)

	helpers.it("accepts a clock that starts at zero", function()
		local _, _, world = resolve({ clock = 0 })
		helpers.assert_eq(world.gets[1][5], 30.0)
	end)

	helpers.it("removes the trailing slashes of HOME", function()
		local _, _, world = resolve({ home = "/Users/test//" })
		helpers.assert_eq(world.gets[1][1], "/Users/test/" .. APP .. "/native-bootstrap/python/" .. ARM)
	end)
end)

helpers.describe("managed native Python: refusals", function()
	helpers.it("refuses an unusable clock", function()
		assert_refused({ clock_throws = true }, nil, "a thrown value is no clock")
		for _, clock in ipairs({ -1, 0 / 0, math.huge, "5" }) do
			assert_refused({ clock = clock }, nil, "clock " .. tostring(clock))
		end
		assert_refused({ clock = { nil } }, nil, "missing clock")
	end)

	helpers.it("refuses an unusable remaining budget", function()
		for _, remaining in ipairs({ 0, -1, 0 / 0, math.huge, "5", false }) do
			assert_refused({}, remaining, "remaining " .. tostring(remaining))
		end
	end)

	helpers.it("refuses an unusable admission budget even when the caller has one", function()
		for _, budget in ipairs({ 0, -1, math.huge, "30" }) do
			assert_refused({ budget = budget }, 5, "budget " .. tostring(budget))
		end
	end)

	helpers.it("refuses a HOME that is absent, relative or holds a NUL", function()
		for _, home in ipairs({ false, "", "Users/test", "/Users/\0test", "x\0" }) do
			assert_refused({ home = home }, nil, "home " .. tostring(home))
		end
	end)

	helpers.it("refuses an unknown or unreadable architecture", function()
		assert_refused({ arch = "ppc64" })
		assert_refused({ no_process = true })
		assert_refused({ no_hs = true })
	end)

	helpers.it("refuses a generated locator of another shape", function()
		local bad = {
			["not a table"] = true,
			["empty"] = {},
			["one architecture"] = { arm64 = ARM },
			["another architecture"] = { arm64 = ARM, ppc64 = INTEL },
			["a third architecture"] = { arm64 = ARM, x86_64 = INTEL, ppc64 = INTEL },
			["a missing path"] = { arm64 = ARM, x86_64 = false },
			["a numeric path"] = { arm64 = ARM, x86_64 = 3 },
			["swapped families"] = { arm64 = INTEL, x86_64 = ARM },
			["a path before the family"] = { arm64 = "x/" .. ARM, x86_64 = INTEL },
			["a path after the binary"] = { arm64 = ARM .. "/x", x86_64 = INTEL },
			["a parent traversal"] = { arm64 = "../python3.11", x86_64 = INTEL },
		}
		for label, locator in pairs(bad) do assert_refused({ locator = locator }, nil, label) end
	end)
end)

helpers.describe("managed native Python: probe retirement", function()
	helpers.it("reports the probe's own cancellation result", function()
		for _, settled in ipairs({ true, false }) do
			with_resolver({ settled = settled }, function(resolver, world)
				helpers.assert_eq(resolver.cancel(), settled)
				helpers.assert_eq(world.cancels, 1)
			end)
		end
	end)

	helpers.it("registers the caller's observer and reports its admission", function()
		for _, accepts in ipairs({ true, false }) do
			with_resolver({ accepts = accepts }, function(resolver, world)
				local observer = function() end
				helpers.assert_eq(resolver.onSettled(observer), accepts)
				helpers.assert_eq(world.observer, observer)
			end)
		end
	end)
end)
