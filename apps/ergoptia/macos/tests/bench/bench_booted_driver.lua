--- tests/bench/bench_booted_driver.lua

--- ==============================================================================
--- MODULE: macOS Booted Driver Benchmark
--- DESCRIPTION:
--- Boots the real init.lua of a staged application with the recommended preset,
--- through the installed-application scenario harness (tests/e2e/boot), then runs
--- one probe (tests/bench/probe_*.lua) on the live driver and prints its figures.
---
--- USAGE (from the driver root; USER must name an account, as on a Mac):
---     USER=tester lua5.4 tests/bench/bench_booted_driver.lua --probe=keystrokes
---     USER=tester lua5.4 tests/bench/bench_booted_driver.lua --probe=idle
---     USER=tester lua5.4 tests/bench/bench_booted_driver.lua --probe=journey
---     USER=tester lua5.4 tests/bench/bench_booted_driver.lua --probe=startup --runs=20
---     ... --probe=keystrokes --max-key-bytes=20000   # fails above this mean
---     ... --probe=idle --max-wakeups=400             # fails above this rate
---
--- FEATURES & RATIONALE:
--- 1. Everything a user has on is on: the recommended preset registers the whole
---    catalogue and starts every event tap, which no unit-level benchmark does.
--- 2. Native calls are doubles, so the times are Lua work only. The bytes
---    allocated per key and the wake-ups per idle minute do not depend on the
---    machine: they are the gated figures.
--- 3. A boot or a key that logs an ERROR or raises fails the run instead of
---    looking fast.
--- ==============================================================================

local self_path = debug.getinfo(1, "S").source:gsub("^@", "")
local driver_root = self_path:match("^(.*)/tests/bench/bench_booted_driver%.lua$") or "."
-- The harness derives the repository from an absolute driver path.
if driver_root == "." then driver_root = assert(os.getenv("PWD"), "run from the driver root")
elseif driver_root:sub(1, 1) ~= "/" then driver_root = assert(os.getenv("PWD")) .. "/" .. driver_root:gsub("^%./", "") end
package.path = driver_root .. "/../_shared/?.lua;" .. driver_root .. "/../_shared/?/init.lua;" .. package.path

-- The scenario whose first step switches the recommended preset on.
local SCENARIO = "the recommended preset imported from the menu"
local MEASURED_ARCH = "arm64"

-- One boot takes about two seconds: enough samples for a median in half a minute.
local DEFAULT_RUNS = 12
local PROBES = { keystrokes = true, idle = true, journey = true, startup = true }

local probe, max_key_bytes, max_wakeups, runs = nil, nil, nil, nil
for _, argument in ipairs(arg or {}) do
	local option, value = argument:match("^%-%-([%w%-]+)=(.+)$")
	if option == "probe" then probe = value
	elseif option == "max-key-bytes" then max_key_bytes = assert(tonumber(value), "--max-key-bytes must be a number")
	elseif option == "max-wakeups" then max_wakeups = assert(tonumber(value), "--max-wakeups must be a number")
	elseif option == "runs" then runs = assert(tonumber(value), "--runs must be a number")
	else error("unknown argument " .. argument .. " (use --probe=, --runs=, --max-key-bytes=, --max-wakeups=)") end
end
assert(PROBES[probe], "--probe must be keystrokes, idle, journey or startup")
assert(runs == nil or probe == "startup", "--runs needs --probe=startup")
assert(max_key_bytes == nil or probe == "keystrokes", "--max-key-bytes needs --probe=keystrokes")
assert(max_wakeups == nil or probe == "idle", "--max-wakeups needs --probe=idle")
assert((os.getenv("USER") or "") ~= "", "USER must name an account: the logger's privacy identity refuses a boot without one")

local action, failures, key_bytes, wakeups = "bench_" .. probe, 0, nil, nil
local steps, boots = { "restore_recommended" }, { startup = {}, reload = {}, quit = {} }
for _ = 1, probe == "startup" and (runs or DEFAULT_RUNS) or 1 do steps[#steps + 1] = action end
dofile(driver_root .. "/tests/e2e/boot/boot_scenarios.lua").run({
	pass = function() end,
	fail = function(label, _, actual)
		failures = failures + 1
		io.stderr:write("FAIL " .. label .. ": " .. tostring(actual) .. "\n")
	end,
	skip = function(label) error("the benchmark cannot run here: " .. label) end,
}, {
	driver = driver_root, interpreter = arg[-1] or "lua5.4", scenario = SCENARIO,
	steps = steps, architectures = { MEASURED_ARCH }, keep_settings = true,
	on_output = function(step, _, output)
		if step ~= action then return end
		for line in output:gmatch("E2E_BENCH ([^\n]*)") do
			local boot, first_key, quit = line:match("^sample boot=([%d.]+) first_key=([%d.]+) quit=([%d.]+)")
			if boot then
				boots.startup[#boots.startup + 1] = boot + first_key
				boots.reload[#boots.reload + 1] = quit + boot + first_key
				boots.quit[#boots.quit + 1] = tonumber(quit)
			else
				print(line)
			end
			key_bytes = tonumber(line:match("^alloc%.keyDown .-mean=([%d.]+)")) or key_bytes
			wakeups = tonumber(line:match("^idle .-wakeups/min=([%d.]+)")) or wakeups
		end
	end,
})
assert(failures == 0, "the driver under measurement failed its scenario")

if probe == "startup" then
	local Machine = dofile(driver_root .. "/tests/bench/probe_typing_machine.lua")
	local printer = { report = print }
	Machine.report_distribution(printer, "startup_first_key_ms", "ms", 1, boots.startup)
	Machine.report_distribution(printer, "reload_first_key_ms", "ms", 1, boots.reload)
	Machine.report_distribution(printer, "  of which quit", "ms", 1, boots.quit)
end

--- Fails the run when a figure exceeds its budget.
--- @param budget number|nil Nil when the caller gave none.
--- @param measured number|nil
--- @param unit string
local function gate(budget, measured, unit)
	if not budget then return end
	assert(measured, "the probe reported no " .. unit)
	if measured > budget then
		io.stderr:write(string.format("FAIL: %.0f %s, the budget is %.0f.\n", measured, unit, budget))
		os.exit(1)
	end
	print(string.format("Budget held: %.0f of %.0f %s.", measured, budget, unit))
end
gate(max_key_bytes, key_bytes, "bytes allocated per key-down")
gate(max_wakeups, wakeups, "wake-ups per idle minute")
