--- tests/unit/diagnostics/bench/test_input_dispatch_bench.lua

--- ==============================================================================
--- MODULE: Input Dispatch Bench Unit Tests
--- DESCRIPTION:
--- Runs the bench tool linux-input-dispatch.lua in a child interpreter from a
--- synthetic driver folder: the doubles the daemon entry gets, the keys typed,
--- the figures printed and what is left behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local Spawned = require("tests.lua.platform.spawned_script")
local Fixture = require("tests.support.diagnostics.input_dispatch_bench_fixture")
local OpenHandles = require("tests.support.diagnostics.bench_open_handles")
local RepoPaths = require("core.text._generated.repo_paths")

local checkout = Spawned.checkout(helpers.driver_root(), "ergoptia.linux")
local SCRIPT = Spawned.tool(checkout, "bench/linux-input-dispatch.lua")
local REAL_SHARED = checkout .. "/" .. RepoPaths.ids["ergoptia.shared"]

-- "the quick brown fox jumps over the lazy dog " as QWERTY evdev codes.
local SENTENCE = "20 35 18 57 16 22 23 46 37 57 48 19 24 17 49 57 33 24 45 57 36 22 50 25 31 57 "
	.. "24 47 18 19 57 20 35 18 57 38 30 44 21 57 32 24 34 57"

local function dispatch(args, keys, variant, subfolder, body)
	local tree = Spawned.tree(Fixture.files(REAL_SHARED))
	local ok, failure = pcall(function()
		local focus = args[2] or "admitted"
		body(Spawned.run({
			script = SCRIPT,
			cwd = tree.root .. (subfolder or "/driver"),
			args = args,
			setup = Fixture.setup(variant, keys, focus),
		}), tree)
	end)
	tree.remove()
	assert(ok, failure)
end

local function facts(out)
	local found, other = {}, {}
	for line in out:gmatch("[^\n]+") do
		local name, rest = line:match("^FACT (%S+) ?(.*)$")
		if name then
			found[name] = found[name] and (found[name] .. " | " .. rest) or rest
		else
			other[#other + 1] = line
		end
	end
	return found, other
end

--- What the daemon entry sees, whatever the focus scenario.
local function assert_doubles(seen)
	helpers.assert_eq(seen.arg, "--device /dev/null --config ../common/hotstrings/data/catalogue")
	helpers.assert_eq(seen.env, "nil nil true kept")
	helpers.assert_true(seen.scratch ~= os.getenv("HOME"), "a scratch HOME")
	helpers.assert_eq(seen.config, "true every category on")
	helpers.assert_eq(seen.other, "shipped/other.toml")
	helpers.assert_eq(seen.layout, "256 257 256 258")
	helpers.assert_eq(seen.uinput, "true")
	helpers.assert_eq(seen.refused, "11")
	helpers.assert_eq(seen.secure, "1 true true insecure false insecure 1 false false")
	helpers.assert_eq(seen.window, "bench-editor/bench-field/")
	helpers.assert_eq(seen.snapshot, "bench-editor/bench-field/ bench-window bench-window bench-text-field true")
	helpers.assert_eq(seen.hook, "true intercept 0")
	helpers.assert_true(seen.stop:find("emergency stop: too hot", 1, true) ~= nil, seen.stop)
	helpers.assert_eq(seen.periodic, "")
	helpers.assert_eq(seen.idle, "tick")
	helpers.assert_eq(seen.restored, "true")
	helpers.assert_eq(seen.removed, "true")
end

helpers.describe("input dispatch bench", function()
	helpers.it("says so when its scratch home cannot be made", function()
		-- A LuaJIT built for Lua 5.2 answers nil for a command that failed.
		local refused = "local run = os.execute\n"
			.. "os.execute = function(command) if command:find('^mkdir') then return nil end return run(command) end"
		dispatch({ "10" }, 10, refused, nil, function(result)
			helpers.assert_eq(result.status, 3)
			helpers.assert_true(result.err:find("scratch home not created", 1, true) ~= nil, result.err)
		end)
	end)

	helpers.it("closes the configuration template it copies", function()
		dispatch({ "10" }, 10, OpenHandles.setup("config_template"), nil, function(result)
			helpers.assert_eq(result.status, 0, result.err)
			local _, other = facts(result.out)
			local open = {}
			for _, line in ipairs(other) do
				if line:match("^OPEN ") or line == OpenHandles.CHECKED then open[#open + 1] = line end
			end
			helpers.assert_eq(open, { OpenHandles.CHECKED })
		end)
	end)

	helpers.it("types the sentence in an admitted field and prints the key percentiles", function()
		dispatch({ "50" }, 50, nil, nil, function(result)
			helpers.assert_eq(result.status, 0, result.err)
			local seen, other = facts(result.out)
			assert_doubles(seen)
			helpers.assert_eq(other, {
				"focus=admitted keys=50 per key (down+up, ms): first=1000.000 p50=26.000 p95=49.000 max=1000.000;"
					.. " worker requests per key=2.00",
			})
			helpers.assert_eq(seen.privacy, "bench-editor/bench-field/bench-window true true | nothing true true")
			helpers.assert_eq(seen.codes, "50 " .. SENTENCE .. " 20 35")
			local down, up = "4,4,20 1,20,1 0,0,0", "4,4,20 1,20,0 0,0,0"
			helpers.assert_eq(seen.first, down .. " " .. up)
			helpers.assert_eq(seen.kill, "4242 sigterm")
			helpers.assert_eq(seen.native, "run")
		end)
	end)

	helpers.it("types in a field that is never joined, over a live worker that admits nothing", function()
		dispatch({ "10", "unjoined" }, 10, "SETTLED = true", nil, function(result)
			helpers.assert_eq(result.status, 0, result.err)
			local seen, other = facts(result.out)
			assert_doubles(seen)
			helpers.assert_eq(other, {
				"focus=unjoined keys=10 per key (down+up, ms): first=1000.000 p50=6.000 p95=1000.000 max=1000.000;"
					.. " worker requests per key=2.00",
			})
			helpers.assert_eq(seen.privacy, "nothing nil nil | nothing nil nil")
			helpers.assert_eq(seen.bare, "true true")
			helpers.assert_eq(seen.transport, "yes luajit 0 true true")
			helpers.assert_eq(seen.operation, "true true true true true")
			helpers.assert_eq(seen.frames, "ready:1:0:1000 again heartbeat:2:0:1250 again")
			-- A settled daemon is not signaled again.
			helpers.assert_eq(seen.kill, nil)
			helpers.assert_eq(seen.native, nil)
		end)
	end)

	helpers.it("types three hundred keys unless told otherwise", function()
		dispatch({}, 300, nil, nil, function(result)
			helpers.assert_eq(result.status, 0, result.err)
			local seen, other = facts(result.out)
			helpers.assert_true(other[1]:find("focus=admitted keys=300 ", 1, true) ~= nil, other[1])
			helpers.assert_true(seen.codes:find("^300 ") ~= nil, seen.codes)
		end)
	end)

end)

helpers.describe("input dispatch bench: edges and refusals", function()
	helpers.it("prints one key as every percentile", function()
		dispatch({ "1" }, 1, nil, nil, function(result)
			helpers.assert_eq(result.status, 0, result.err)
			local _, other = facts(result.out)
			helpers.assert_eq(other, {
				"focus=admitted keys=1 per key (down+up, ms): first=1000.000 p50=1000.000 p95=1000.000 max=1000.000;"
					.. " worker requests per key=2.00",
			})
		end)
	end)

	helpers.it("runs only from the driver folder, with a known focus scenario", function()
		dispatch({ "3" }, 3, nil, "", function(result)
			helpers.assert_eq(result.status, 3)
			helpers.assert_true(result.err:find("run from " .. RepoPaths.ids["ergoptia.linux"], 1, true) ~= nil,
				result.err)
		end)
		dispatch({ "3", "elsewhere" }, 3, nil, nil, function(result)
			helpers.assert_eq(result.status, 3)
			helpers.assert_true(result.err:find("focus scenario must be admitted or unjoined", 1, true) ~= nil,
				result.err)
		end)
	end)

	helpers.it("fails, leaving nothing behind, when a category cannot be enabled", function()
		dispatch({ "3" }, 3, "REFUSE_ENABLE = true", nil, function(result)
			helpers.assert_eq(result.status, 3)
			helpers.assert_true(result.err:find("every category must be enabled", 1, true) ~= nil, result.err)
			local seen = facts(result.out)
			helpers.assert_eq(seen.removed, "true")
		end)
	end)
end)
