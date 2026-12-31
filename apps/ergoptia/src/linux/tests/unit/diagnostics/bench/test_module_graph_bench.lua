--- tests/unit/diagnostics/bench/test_module_graph_bench.lua

--- ==============================================================================
--- MODULE: Module Graph Bench Unit Tests
--- DESCRIPTION:
--- Runs the bench tool linux-module-graph.lua in child interpreters: its measured
--- child over a synthetic driver with fake clocks, its parent over scripted
--- samples, and both together on a synthetic checkout.
--- ==============================================================================

local helpers = require("tests.helpers")
local Spawned = require("tests.lua.platform.spawned_script")
local Fixture = require("tests.support.diagnostics.module_graph_bench_fixture")
local OpenHandles = require("tests.support.diagnostics.bench_open_handles")
local RepoPaths = require("core.text._generated.repo_paths")

local checkout = Spawned.checkout(helpers.driver_root(), "ergoptia.linux")
local SCRIPT = Spawned.tool(checkout, "bench/linux-module-graph.lua")
local DRIVER = RepoPaths.ids["ergoptia.linux"]

--- Runs a case over a synthetic tree, removed afterwards.
local function with_tree(files, body)
	local tree = Spawned.tree(files)
	local ok, failure = pcall(body, tree)
	tree.remove()
	assert(ok, failure)
end

local function measured(entry, body)
	with_tree(Fixture.driver(entry), function(tree)
		body(Spawned.run({
			script = SCRIPT,
			cwd = tree.root .. "/" .. DRIVER,
			args = { "unused root", "1", "--module-graph-child" },
			setup = Fixture.CHILD_SETUP,
		}))
	end)
end

local function sampled(args, setup, body, arg0)
	with_tree(Fixture.driver(Fixture.ENTRY), function(tree)
		local result = Spawned.run({
			script = SCRIPT,
			cwd = tree.root,
			arg0 = arg0,
			args = { tree.root, unpack(args) },
			setup = setup .. "\n" .. Fixture.PARENT_SETUP,
		})
		body(result, tree)
	end)
end

local function row(label, value, unit) return string.format("%-42s %12.1f %s", label, value, unit) end

local function lines(text, pattern)
	local found = {}
	for line in text:gmatch("[^\n]+") do
		local match = line:match(pattern)
		if match then found[#found + 1] = match end
	end
	return found
end

helpers.describe("module graph bench: the measured child", function()
	helpers.it("closes every module file it reads", function()
		with_tree(Fixture.driver(Fixture.ENTRY), function(tree)
			local result = Spawned.run({
				script = SCRIPT,
				cwd = tree.root .. "/" .. DRIVER,
				args = { "unused root", "1", "--module-graph-child" },
				setup = Fixture.CHILD_SETUP .. "\n" .. OpenHandles.setup(".lua"),
			})
			helpers.assert_eq(result.status, 0, result.err)
			helpers.assert_eq(lines(result.out, "^OPEN (.*)$"), {})
			helpers.assert_eq(lines(result.out, "^(" .. OpenHandles.CHECKED .. ")$"), { OpenHandles.CHECKED })
		end)
	end)

	helpers.it("charges each module its own CPU and counts sources, forks and compile costs", function()
		measured(Fixture.ENTRY, function(result)
			helpers.assert_eq(result.status, 0, result.err)
			local loaded = lines(result.out, "^LOADED (%d+)$")[1]
			local bytes = lines(result.out, "^BYTES (%d+)$")[1]
			-- Seven modules required, six of them from files; two forks; the entry
			-- spends 1 ms itself; compiling costs 2 ms a file, loading bytecode 0.5.
			helpers.assert_eq(lines(result.out, "^MODULE_GRAPH totals (.*)$"), {
				string.format("%s 19 %s 2 104.000 1040.000 36.000 9.000", loaded, bytes),
			})
			local modules = {
				"inner 3.000", "deep 6.000", "middle 2.000", "outer 5.000", "leaf 4.000", "built_in 0.000",
				"answering 0.000",
			}
			-- The chain is listed innermost first, after the leaf and the built-in.
			for depth = Fixture.CHAIN, 1, -1 do
				table.insert(modules, #modules, string.format("chain%d %d.000", depth, depth))
			end
			helpers.assert_eq(lines(result.out, "^MODULE_GRAPH module (.*)$"), modules)
			helpers.assert_eq(lines(result.out, "^FIRST (.*)$"), { "an answer" })
			helpers.assert_eq(lines(result.out, "^REFUSED (.*)$"), { "broken on purpose" })
			helpers.assert_eq(lines(result.out, "^ARGV (.*)$"), { "ergopti_hotstrings.lua --help" })
			helpers.assert_eq(lines(result.out, "^ANSWERS (.*)$"), { "a pipe 7 inner" })
		end)
	end)

	helpers.it("stops when the clock cannot be read", function()
		with_tree(Fixture.driver(Fixture.ENTRY), function(tree)
			local result = Spawned.run({
				script = SCRIPT,
				cwd = tree.root .. "/" .. DRIVER,
				args = { "unused root", "1", "--module-graph-child" },
				setup = "REFUSING = true\n" .. Fixture.CHILD_SETUP,
			})
			helpers.assert_eq(result.status, 3)
			helpers.assert_true(result.err:find("clock_gettime refused", 1, true) ~= nil, result.err)
		end)
	end)

	helpers.it("refuses an entry that returns without ending the process", function()
		measured("return true", function(result)
			helpers.assert_eq(result.status, 3)
			helpers.assert_true(result.err:find("--help returned without exiting", 1, true) ~= nil, result.err)
		end)
	end)
end)

helpers.describe("module graph bench: the parent", function()
	helpers.it("prints the medians of seven samples and the fifteen heaviest modules", function()
		sampled({}, "", function(result)
			helpers.assert_eq(result.status, 0, result.err)
			local expected = {
				row("package.loaded at --help exit", 104, "modules"),
				row("modules required", 204, "modules"),
				row("Lua source of those modules", 4000, "KB"),
				row("forks before exit", 404, "count"),
				row("process CPU to exit", 504, "ms"),
				row("wall to exit (noisy)", 604, "ms"),
				row("compile the same sources alone", 704, "ms CPU"),
				row("load their bytecode instead (debug info kept)", 804, "ms CPU"),
				"heaviest modules (exclusive CPU, load and top-level work):",
			}
			for rank = 1, 15 do
				expected[#expected + 1] = row(string.format("  module_%02d", 18 - rank), (18 - rank) * 10 + 4, "ms CPU")
			end
			helpers.assert_eq(lines(result.out, "^(.*)$"), expected)
			helpers.assert_eq(lines(result.err, "^(SAMPLES .*)$"), { "SAMPLES 7 closed 7" })
			helpers.assert_eq(lines(result.err, "^HOME (.*)$"), { "present during samples, removed after" })
		end)
	end)

	helpers.it("takes the number of samples and lists fewer than fifteen modules", function()
		sampled({ "1" }, "MODULES = 2 CREATED = true", function(result)
			helpers.assert_eq(result.status, 0, result.err)
			local out = lines(result.out, "^(.*)$")
			helpers.assert_eq(out[1], row("package.loaded at --help exit", 103, "modules"))
			helpers.assert_eq(#out, 11)
			helpers.assert_eq(lines(result.err, "^(SAMPLES .*)$"), { "SAMPLES 1 closed 1" })
		end)
	end)

	helpers.it("ranks modules that cost the same without refusing them", function()
		sampled({ "1" }, "TIED = true MODULES = 40", function(result)
			helpers.assert_eq(result.status, 0, result.err)
			helpers.assert_eq(#lines(result.out, "(module_%d+%s+0%.0 ms CPU)"), 15)
		end)
	end)

end)

helpers.describe("module graph bench: the parent's refusals and real sample", function()
	helpers.it("stops when a sample never ends or its HOME cannot be made", function()
		sampled({}, "SILENT = true", function(result)
			helpers.assert_eq(result.status, 3)
			helpers.assert_true(result.err:find("the child never reached os.exit", 1, true) ~= nil, result.err)
		end)
		sampled({}, "CREATED = 256", function(result)
			helpers.assert_eq(result.status, 3)
			helpers.assert_true(result.err:find("could not create the throwaway HOME", 1, true) ~= nil, result.err)
		end)
	end)

	helpers.it("stops when the folder it runs from is gone", function()
		local setup = "local gone = os.tmpname() os.remove(gone) local made = os.execute('mkdir ' .. gone) assert(made == 0 or made == true)\n"
			.. "local ffi = require('ffi') ffi.cdef('int chdir(const char *path);')\n"
			.. "assert(ffi.C.chdir(gone) == 0) os.execute('rmdir ' .. gone)"
		local result = Spawned.run({ script = SCRIPT, arg0 = "bench.lua", args = { "unused root", "1" }, setup = setup })
		helpers.assert_eq(result.status, 3)
		helpers.assert_true(result.err:find("getcwd refused", 1, true) ~= nil, result.err)
	end)

	helpers.it("stops when the folder it runs from is longer than it reads", function()
		-- A folder of 4,096 bytes leaves no room for the end of its name: getcwd refuses.
		local setup = table.concat({
			"local base = os.tmpname() os.remove(base) assert(os.execute('mkdir ' .. base))",
			"io.stdout:write('BASE ', base, '\\n')",
			"local ffi = require('ffi') ffi.cdef('int chdir(const char *path);')",
			"assert(ffi.C.chdir(base) == 0)",
			"local left = 4096 - #base",
			"while left > 0 do",
			"	local step = math.min(200, left - 1)",
			"	if left - step - 1 == 1 then step = step - 1 end",
			"	local name = string.rep('d', step)",
			"	assert(os.execute('mkdir ' .. name))",
			"	assert(ffi.C.chdir(name) == 0)",
			"	left = left - step - 1",
			"end",
		}, "\n")
		local result = Spawned.run({ script = SCRIPT, arg0 = "bench.lua", args = { "unused root", "1" }, setup = setup })
		local base = result.out:match("BASE (%S+)")
		helpers.assert_true(base ~= nil, result.out)
		os.execute("rm -rf '" .. base .. "'")
		helpers.assert_eq(result.status, 3)
		helpers.assert_true(result.err:find("getcwd refused", 1, true) ~= nil, result.err)
	end)

	helpers.it("needs the checkout to measure", function()
		local result = Spawned.run({ script = SCRIPT })
		helpers.assert_eq(result.status, 3)
		helpers.assert_true(result.err:find("repository root required", 1, true) ~= nil, result.err)
	end)

	helpers.it("samples the real entry under a throwaway HOME, by a relative or absolute path", function()
		for _, relative in ipairs({ false, true }) do
			with_tree(Fixture.driver(Fixture.OBSERVING_ENTRY), function(tree)
				local arg0 = SCRIPT
				if relative then
					arg0 = "bench.lua"
					assert(os.execute("ln -s " .. Spawned.quote(SCRIPT) .. " " .. Spawned.quote(tree.root .. "/bench.lua")))
				end
				local result = Spawned.run({
					script = SCRIPT, cwd = tree.root, arg0 = arg0, args = { tree.root, "1" },
					setup = relative and Fixture.WITHOUT_USER or Fixture.WITH_XDG,
				})
				helpers.assert_eq(result.status, 0, result.err)
				helpers.assert_true(result.out:find("forks before exit", 1, true) ~= nil, result.out)
				helpers.assert_eq(result.err, "", "the child's error stream is read with its figures")
				local handle = assert(io.open(tree.root .. "/observed", "rb"))
				local seen = handle:read("*a")
				handle:close()
				local home = seen:match("HOME=([^\n]*)")
				helpers.assert_true(home ~= nil and home ~= os.getenv("HOME"), seen)
				local status = os.execute("test -e " .. Spawned.quote(home))
				helpers.assert_eq(status == 0 or status == true, false, "the HOME is removed")
				helpers.assert_eq((seen:gsub("HOME=[^\n]*\n", "", 1)),
					"USER=" .. (relative and "bench" or os.getenv("USER") or "bench") .. "\nXDG=\nARG=--help\n")
			end)
		end
	end)
end)
