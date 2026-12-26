--- tests/unit/diagnostics/engine/reports/test_snapshot_default_ports.lua

--- ==============================================================================
--- MODULE: Snapshot Collector Default Ports (macOS)
--- DESCRIPTION:
--- What the commit lookup reads when a caller names nothing: the file system
--- adapter, the shared tree and this file's own folder.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULE = "diagnostics.engine.reports.snapshot"
local STUBBED = { MODULE, "diagnostics.engine.snapshot", "core.fs.adapters.file_system", "core.fs.engine.paths",
	"platform.system.info" }

--- Runs body(collector, seen) over stubbed file access.
local function defaults(files, body)
	helpers.with_stub_scope(STUBBED, function()
		local seen = {}
		package.loaded["core.fs.adapters.file_system"] = {
			exists = function(path) return files[path] ~= nil and true or "no" end,
			read_with_status = function(path)
				if files[path] then return files[path], "ok" end
				return "partial", "missing"
			end,
		}
		package.loaded["core.fs.engine.paths"] = { shared_root = function() return "/the/shared" end }
		package.loaded["diagnostics.engine.snapshot"] = {
			COMMIT_SOURCE_UNKNOWN = "unknown",
			redact_home = function(path) return path end,
			features_ratio = function() return nil end,
			resolve_commit = function(fs, shared_root, source_dir)
				seen.fs, seen.shared_root, seen.source_dir = fs, shared_root, source_dir
				return "c", "git"
			end,
		}
		package.loaded[MODULE] = nil
		body(require(MODULE), seen)
	end)
end

helpers.describe("snapshot collector: the lookup it makes on its own", function()
	helpers.it("reads through the file system adapter, the shared tree and its own folder", function()
		defaults({ ["/present"] = "text" }, function(Collector, seen)
			helpers.assert_eq({ Collector.resolve_commit() }, { "c", "git" })
			helpers.assert_eq(seen.shared_root, "/the/shared")
			helpers.assert_true(seen.source_dir:match("/diagnostics/engine/reports$") ~= nil, seen.source_dir)
			helpers.assert_true(seen.source_dir:sub(1, 1) ~= "@")
			helpers.assert_eq({ seen.fs.exists("/present"), seen.fs.exists("/absent") }, { true, false })
			helpers.assert_eq(seen.fs.read("/present"), "text")
			helpers.assert_nil(seen.fs.read("/absent"))
		end)
	end)

	helpers.it("collects without a context, over the system probes it loads", function()
		defaults({}, function(Collector)
			local asked = {}
			package.loaded["platform.system.info"] = setmetatable({}, { __index = function(_, name)
				asked[name] = true
				return function() return nil end
			end })
			local values = Collector.collect()
			helpers.assert_eq({ values.driver, values.commit, asked.os_version, asked.home },
				{ "macos", "c", true, true })
		end)
	end)
end)
