--- tests/unit/diagnostics/bench/test_hot_path_bench.lua

--- ==============================================================================
--- MODULE: Hot Path Bench Unit Tests
--- DESCRIPTION:
--- Runs the bench tool linux-hot-path.lua in a child interpreter over a synthetic
--- checkout with test-owned loop, reader, hook, engine, codec and clocks: what
--- it drives and the figures it prints.
--- ==============================================================================

local helpers = require("tests.helpers")
local Spawned = require("tests.lua.platform.spawned_script")
local Fixture = require("tests.support.diagnostics.hot_path_bench_fixture")
local OpenHandles = require("tests.support.diagnostics.bench_open_handles")

local checkout = Spawned.checkout(helpers.driver_root(), "ergoptia.linux")
local SCRIPT = Spawned.tool(checkout, "bench/linux-hot-path.lua")

local tree = nil
local function probe(variant, samples)
	tree = tree or Spawned.tree(Fixture.files())
	return Spawned.run({ script = SCRIPT, args = { tree.root, samples }, setup = Fixture.setup(variant) })
end

local function lines(out, prefix)
	local found = {}
	for line in out:gmatch("[^\n]+") do
		if (line:match("^FACT ") ~= nil) == (prefix ~= nil) then
			local rest = prefix and line:match("^FACT " .. prefix .. " (.*)$") or (not prefix and line)
			if rest then found[#found + 1] = rest end
		end
	end
	return found
end

local function row(name, value, unit) return string.format("%-34s %12.3f %s", name, value, unit) end

local LOOP_ROWS = {
	row("idle loop: onIdle calls / s", 12.5, "calls/s"),
	row("idle loop: CPU of one core", 4000000, "%"),
}
local WAIT_ROWS = {
	row("idle loop + input wait: ticks / s", 12.5, "ticks/s"),
	row("idle loop + input wait: CPU of one core", 4000000, "%"),
}
local REST_ROWS = {
	row("key path (no engine): CPU / event", 4000000, "us"),
	row("key path (no engine): allocated / event", 400, "bytes"),
	row("key path (no engine): forks", 7, "count"),
	row("key path + tap-hold: CPU / event", 14000000, "us"),
	row("key path + tap-hold: allocated / event", 1400, "bytes"),
	row("key path + tap-hold: forks", 14, "count"),
	row("startup: migrations.toml decode", 4000000, "ms"),
	row("startup: shipped hotstring packs parse", 40000000, "ms"),
}

local function joined(...)
	local all = {}
	for _, rows in ipairs({ ... }) do
		for _, line in ipairs(rows) do all[#all + 1] = line end
	end
	return all
end

helpers.describe("hot path bench: its files", function()
	helpers.it("closes every file of the checkout it reads", function()
		tree = tree or Spawned.tree(Fixture.files())
		local result = Spawned.run({
			script = SCRIPT,
			args = { tree.root, "1" },
			setup = Fixture.setup("") .. "\n" .. OpenHandles.setup(tree.root),
		})
		helpers.assert_eq(result.status, 0, result.err)
		local open = {}
		for line in result.out:gmatch("[^\n]+") do
			if line:match("^OPEN ") or line == OpenHandles.CHECKED then open[#open + 1] = line end
		end
		helpers.assert_eq(open, { OpenHandles.CHECKED })
	end)
end)

helpers.describe("hot path bench", function()
	helpers.it("prints the medians of seven samples of every section", function()
		local result = probe("")
		helpers.assert_eq(result.status, 0, result.err)
		helpers.assert_eq(lines(result.out), joined(LOOP_ROWS, WAIT_ROWS, REST_ROWS))
		-- The idle loop runs for 400 ms, the one that waits for input for a second.
		helpers.assert_eq(lines(result.out, "loop"), {
			"0.25 bare 4", "0.25 bare 8", "0.25 bare 2", "0.25 bare 10", "0.25 bare 5", "0.25 bare 3", "0.25 bare 16",
			"0.25 wait 10", "0.25 wait 20", "0.25 wait 5", "0.25 wait 25", "0.25 wait 13", "0.25 wait 7", "0.25 wait 40",
		})
		helpers.assert_eq(lines(result.out, "reader"),
			{ "open fifo kbd", "close kbd", "waited 120", "leftover no" })
		helpers.assert_eq(lines(result.out, "utf8"), { "installed" })
		local drives = lines(result.out, "drive")
		helpers.assert_eq(#drives, 14)
		-- 250 letters, down then up, forty milliseconds apart.
		local typed = "500 1:48:1:40 1:48:0:60 1:46:1:80 1:36:1:9960 1:37:1:10000 1:37:0:10020 true"
		for index = 1, 7 do helpers.assert_eq(drives[index], "bare " .. typed) end
		for index = 8, 14 do helpers.assert_eq(drives[index], "engine " .. typed) end
		helpers.assert_eq(lines(result.out, "letters"), { "30,48,46,32,18,33,34,35,23,36,37,38" })
		-- Each sample loads the loop afresh.
		helpers.assert_eq(lines(result.out, "loads"), { "14" })
		local engines = lines(result.out, "engine")
		helpers.assert_eq(#engines, 7)
		helpers.assert_eq(engines[1],
			"0 0 2000 caps_lock=enter/ctrl/0.15 left_shift=/shift/0.15")
		helpers.assert_eq(lines(result.out, "remapper"), { "7 set 7 cleared" })
		helpers.assert_eq(lines(result.out, "heap"), { "14 collect 14 stop 14 restart" })
		-- Every sample decodes the registry and parses each shipped pack, though the
		-- checkout sits under a folder whose name holds a quote and a space.
		helpers.assert_eq(lines(result.out, "parsed"), { "7 [registry]", "7 [pack a]", "7 [pack b]" })
	end)

	helpers.it("takes the number of samples from its second argument", function()
		local result = probe("", "1")
		helpers.assert_eq(result.status, 0, result.err)
		helpers.assert_eq(lines(result.out, "loop"), { "0.25 bare 4", "0.25 wait 10" })
		helpers.assert_eq(lines(result.out)[1], row("idle loop: onIdle calls / s", 10, "calls/s"))
		helpers.assert_eq(#lines(result.out, "drive"), 2)
	end)

	helpers.it("skips the input wait section on a tree or a host without it", function()
		for _, variant in ipairs({ "NO_WAIT = true", "NO_FFI = true", "NO_OPEN = true" }) do
			local result = probe(variant)
			helpers.assert_eq(result.status, 0, variant .. result.err)
			helpers.assert_eq(lines(result.out), joined(LOOP_ROWS, REST_ROWS), variant)
			local reader = lines(result.out, "reader")
			helpers.assert_eq(reader[#reader], "leftover no", variant)
			helpers.assert_eq(#lines(result.out, "loop"), 7, variant)
		end
	end)

	helpers.it("runs on an interpreter whose UTF-8 library needs no shim", function()
		local result = probe("NO_SHIM = true", "1")
		helpers.assert_eq(result.status, 0, result.err)
		helpers.assert_eq(lines(result.out, "utf8"), {})
	end)

	helpers.it("needs the checkout to measure", function()
		local result = Spawned.run({ script = SCRIPT, setup = Fixture.setup("") })
		helpers.assert_eq(result.status, 3)
		helpers.assert_true(result.err:find("repository root required", 1, true) ~= nil, result.err)
		tree.remove()
		tree = nil
	end)
end)
