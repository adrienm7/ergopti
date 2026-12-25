--- tests/unit/diagnostics/engine/reports/test_snapshot_mutants.lua

--- ==============================================================================
--- MODULE: Diagnostic Snapshot Probe Edges (Linux)
--- DESCRIPTION:
--- Exact meminfo keys, an empty quoted value, the architecture without a JIT,
--- the default folders and probes, and the tag of the commit warning.
--- ==============================================================================

local helpers = require("tests.helpers")
local Doubles = require("tests.support.diagnostics.module_doubles")
local Tagged = require("tests.support.diagnostics.tagged_logger")

local MODULE = "diagnostics.engine.reports.snapshot"

local function env(map)
	return { read = function(path) return map[path] end, exists = function(path) return map[path] ~= nil end }
end

local function with_collector(files, body)
	local logger, lines = Tagged.new()
	Doubles.with({
		["core.logger.engine.shim"] = logger,
		["core.fs.engine.paths"] = { shared_root = function() return "/shared" end,
			driver_root = function() return "/driver" end },
		["core.fs.adapters.file_system"] = env(files),
	}, { MODULE }, function() body(require(MODULE), lines) end)
end

helpers.describe("snapshot probe edges", function()
	helpers.it("reads a memory entry only under its exact key", function()
		with_collector({}, function(Collector)
			local function total(text) return Collector.system_facts(env({ ["/proc/meminfo"] = text })).ram_total end
			helpers.assert_eq(total("SwapMemTotal: 5 kB\nMemTotal: 100 kB\n"), 102400)
			helpers.assert_eq(total("SwapMemTotal: 5 kB\n"), nil)
		end)
	end)

	helpers.it("unquotes an empty double-quoted value", function()
		with_collector({}, function(Collector)
			helpers.assert_eq(Collector.system_facts(env({ ["/etc/os-release"] = 'NAME=""\n' })).os_name, "")
		end)
	end)

	helpers.it("asks the kernel for the architecture when there is no JIT", function()
		with_collector({}, function(Collector)
			local saved = _G.jit
			local function facts(text)
				_G.jit = nil
				local ok, result = pcall(Collector.system_facts, env({ ["/proc/sys/kernel/arch"] = text }))
				_G.jit = saved
				if not ok then error(result, 0) end
				return result
			end
			helpers.assert_eq(facts(" riscv64\n").arch, "riscv64")
			helpers.assert_eq(facts(nil).arch, nil)
			helpers.assert_eq(facts(nil).runtime, _VERSION)
		end)
	end)

	helpers.it("finds the package stamp in the shipped shared tree by default", function()
		local sha = "0123456789abcdef0123456789abcdef01234567"
		with_collector({}, function(Collector)
			local commit, source = Collector.resolve_commit({ env = env({ ["/shared/build_stamp.txt"] = "commit=" .. sha .. "\n" }) })
			helpers.assert_eq({ commit, source }, { sha:sub(1, 9), "build" })
		end)
	end)

	helpers.it("collects from the daemon's own files by default", function()
		with_collector({ ["/proc/self/status"] = "Name:\tx\nUid:\t1000\t0\n" }, function(Collector)
			helpers.assert_eq(Collector.collect({}).elevated, "true")
		end)
	end)

	helpers.it("warns about an unknown commit under the build commit tag", function()
		with_collector({}, function(Collector, lines)
			Collector.resolve_commit({ env = env({}), shared_root = "/s", source_dir = "/d" })
			helpers.assert_contains(lines[1], "warn|BuildCommit|Build commit unknown: ")
		end)
	end)
end)
