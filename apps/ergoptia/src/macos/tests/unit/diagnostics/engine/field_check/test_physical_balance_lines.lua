--- tests/unit/diagnostics/engine/field_check/test_physical_balance_lines.lua

--- ==============================================================================
--- MODULE: Physical Shortcut And Snapshot Lines
--- DESCRIPTION:
--- The delivery steps at one press, one missing receipt and none bound; what
--- the driver snapshot reads from a linked worktree and refuses to read
--- without a shared folder; and the once-only lines of an unreadable event.
--- ==============================================================================

local helpers = require("tests.helpers")
local Report = require("diagnostics.engine.field_check.report")
local Physical = require("diagnostics.engine.field_check.physical_shortcuts")
local Snapshot = require("diagnostics.engine.snapshot")

local function steps(facts)
	local report = Report.new_report("physical")
	local complete = { available = true, bound = 1, suppressed = 1, delivered = 1, unacknowledged = 0, dropped = 0 }
	for key, value in pairs(facts) do complete[key] = value end
	Physical.physical_shortcuts({ physical_shortcut_facts = function() return complete end }, report, function() end)
	local found = {}
	for _, step in ipairs(report.result().steps) do found[step.id] = step.state .. ":" .. tostring(step.value) end
	return found
end

helpers.describe("physical shortcut steps", function()
	helpers.it("counts one bound slot and one delivered press", function()
		local found = steps({})
		helpers.assert_eq(found.physical_delivery_available, "pass:yes")
		helpers.assert_eq(found.physical_slots_bound, "pass:1")
		helpers.assert_eq(found.physical_delivery_balance, "pass:delivered:1")
		helpers.assert_eq(steps({ bound = 0 }).physical_slots_bound, "skip:none_bound")
	end)

	helpers.it("fails on a single missing receipt of either kind", function()
		helpers.assert_eq(steps({ unacknowledged = 1 }).physical_delivery_balance, "fail:unacknowledged:1+dropped:0")
		helpers.assert_eq(steps({ dropped = 1 }).physical_delivery_balance, "fail:unacknowledged:0+dropped:1")
	end)
end)

--- A file reader over `files`, recording what it was asked.
local function reader(files)
	local asked = {}
	return { read = function(path)
		asked[#asked + 1] = path
		return files[path]
	end }, asked
end

helpers.describe("driver snapshot: what it reads", function()
	helpers.it("reads nothing without a shared folder", function()
		for _, name in ipairs({ "build_commit", "build_version" }) do
			local fs, asked = reader({})
			Snapshot[name](fs, "")
			helpers.assert_eq(asked, {}, name)
		end
	end)
end)

local SHA = string.rep("a", 40)

--- A repository whose files are `files`, under /r/.git.
local function repository(files)
	local fs = reader(files)
	function fs.exists(path) return path == "/r/.git" or files[path] ~= nil end
	return fs
end

helpers.describe("driver snapshot: the checked out commit", function()
	helpers.it("reads a ref kept in the worktree's own directory", function()
		local commit = Snapshot.git_commit(repository({ ["/r/.git/HEAD"] = "ref: refs/bisect/bad\n",
			["/r/.git/commondir"] = "/shared/git\n", ["/r/.git/refs/bisect/bad"] = SHA }), "/r")
		helpers.assert_eq(commit, SHA:sub(1, #commit))
		helpers.assert_eq(#commit, 9)
	end)

	helpers.it("falls back on the packed refs when the loose ref is blank", function()
		local commit = Snapshot.git_commit(repository({ ["/r/.git/HEAD"] = "ref: refs/heads/dev\n",
			["/r/.git/refs/heads/dev"] = "\n", ["/r/.git/packed-refs"] = SHA .. " refs/heads/dev\n" }), "/r")
		helpers.assert_eq(commit, SHA:sub(1, 9))
	end)
end)

helpers.describe("event provenance: one line per failure class", function()
	helpers.it("reports each unreadable property once", function()
		local modules = { "diagnostics.adapters.event_provenance", "core.logger.engine.logger" }
		helpers.with_stub_scope(modules, function()
			local lines, logger = {}, helpers.make_logger_stub()
			for _, level in ipairs({ "error", "warn" }) do
				logger[level] = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
			end
			package.loaded[modules[2]] = logger
			package.loaded[modules[1]] = nil
			-- The report is deferred off the tap: run it at once
			local deferred = hs.timer.doAfter
			hs.timer.doAfter = function(_, callback) callback(); return {} end
			local Provenance = require(modules[1])
			for _ = 1, 3 do Provenance.classify({}, nil) end
			helpers.assert_eq(#lines, 1)
			local ok, err = pcall(Provenance.classify_with_fence, {}, "")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err),
				"adapters.event_provenance.classify_with_fence: consumer_id must be a non-empty string")
			hs.timer.doAfter = deferred
		end)
	end)
end)
