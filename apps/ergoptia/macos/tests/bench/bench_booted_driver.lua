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

local probe, max_key_bytes, max_wakeups = nil, nil, nil
for _, argument in ipairs(arg or {}) do
	local option, value = argument:match("^%-%-([%w%-]+)=(.+)$")
	if option == "probe" then probe = value
	elseif option == "max-key-bytes" then max_key_bytes = assert(tonumber(value), "--max-key-bytes must be a number")
	elseif option == "max-wakeups" then max_wakeups = assert(tonumber(value), "--max-wakeups must be a number")
	else error("unknown argument " .. argument .. " (use --probe=, --max-key-bytes=, --max-wakeups=)") end
end
assert(probe == "keystrokes" or probe == "idle", "--probe must be keystrokes or idle")
assert(max_key_bytes == nil or probe == "keystrokes", "--max-key-bytes needs --probe=keystrokes")
assert(max_wakeups == nil or probe == "idle", "--max-wakeups needs --probe=idle")
assert((os.getenv("USER") or "") ~= "", "USER must name an account: the logger's privacy identity refuses a boot without one")

local action, failures, key_bytes, wakeups = "bench_" .. probe, 0, nil, nil
dofile(driver_root .. "/tests/e2e/boot/boot_scenarios.lua").run({
	pass = function() end,
	fail = function(label, _, actual)
		failures = failures + 1
		io.stderr:write("FAIL " .. label .. ": " .. tostring(actual) .. "\n")
	end,
	skip = function(label) error("the benchmark cannot run here: " .. label) end,
}, {
	driver = driver_root, interpreter = arg[-1] or "lua5.4", scenario = SCENARIO,
	steps = { "restore_recommended", action }, architectures = { MEASURED_ARCH },
	on_output = function(step, _, output)
		if step ~= action then return end
		for line in output:gmatch("E2E_BENCH ([^\n]*)") do
			print(line)
			key_bytes = tonumber(line:match("^alloc%.keyDown .-mean=([%d.]+)")) or key_bytes
			wakeups = tonumber(line:match("^idle .-wakeups/min=([%d.]+)")) or wakeups
		end
	end,
})
assert(failures == 0, "the driver under measurement failed its scenario")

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
