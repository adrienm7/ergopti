--- tests/unit/layouts/engine/test_managed_python_transaction.lua

--- ==============================================================================
--- MODULE: Ergopti's Own Python, Whole Transaction (Linux)
--- DESCRIPTION:
--- test_managed_python.lua replays the outcomes a user meets. These cases write
--- down every effect in order, because the module's promise is about effects: a
--- folder that is no longer its own is never removed, an interpreter is
--- published only after each check, and an unproven download keeps its staging
--- folder reserved.
--- ==============================================================================

local helpers = require("tests.helpers")
local Logged = require("tests.support.layouts.engine.logged_module")
local Trace = require("tests.support.layouts.engine.managed_python_trace")

local ARCHIVE = Trace.STAGE .. "/archive.tar.gz"
local DOWNLOAD = "download https://host/python.tar.gz " .. ARCHIVE .. " 100"
local REMOVE = "remove " .. Trace.STAGE
local DONE = "done true " .. Trace.INTERPRETER .. " nil"

--- A function that raises.
local function raises() error("refused by the fixture", 0) end

local function location()
	helpers.it("names the archive of each machine and C library", function()
		local Managed = helpers.fresh_module("layouts.engine.managed_python")
		for _, case in ipairs({
			{ "x86_64", nil, "x86_64-gnu" },
			{ "x86_64", "/lib/ld-musl-x86_64.so.1", "x86_64-musl" },
			{ "aarch64", nil, "aarch64-gnu" },
			{ "aarch64", "/lib/ld-musl-aarch64.so.1", "aarch64-musl" },
			-- Another machine's loader says nothing about this one.
			{ "aarch64", "/lib/ld-musl-x86_64.so.1", "aarch64-gnu" },
			{ "riscv64", nil, nil },
		}) do
			helpers.assert_eq(Managed.platform({ machine = function() return case[1] end,
				exists = function(path) return path == case[2] end }), case[3], case[1] .. " " .. tostring(case[2]))
		end
	end)

	helpers.it("answers the installed interpreter only where it exists for this machine", function()
		local Managed = helpers.fresh_module("layouts.engine.managed_python")
		local function installed(machine, present)
			return Managed.installed(Trace.deps({}, { machine = function() return machine end,
				exists = function(path) return present and path:find("/python/bin/python3", 1, true) ~= nil end }))
		end
		helpers.assert_eq(installed("x86_64", true), Trace.INTERPRETER)
		helpers.assert_nil(installed("x86_64", false))
		helpers.assert_nil(installed("aarch64", true), "no pinned archive for this machine")
		helpers.assert_nil(installed("riscv64", true), "an unknown machine")
	end)

	helpers.it("refuses a machine without a pinned build before asking anything", function()
		for _, machine in ipairs({ "riscv64", "aarch64" }) do
			local trace = Trace.install({ machine = function() return machine end })
			helpers.assert_eq(trace, { "done false python_unsupported_platform no Ergopti Python build for " .. machine })
		end
	end)
end

local function publication()
	helpers.it("publishes after every check, in order, then answers once", function()
		local trace, _, _, logged = Trace.install()
		helpers.assert_eq(Logged.counts(logged, "start", "success", "error"), { 1, 1, 0 }, "one download, started and ended")
		helpers.assert_eq(trace, { "confirm 100", "stage " .. Trace.ROOT, DOWNLOAD, "size " .. ARCHIVE,
			"sha256 " .. ARCHIVE, "unpack " .. ARCHIVE .. " " .. Trace.STAGE, "delete " .. ARCHIVE,
			"rename " .. Trace.STAGE .. " " .. Trace.ROOT, "list " .. Trace.PARENT, DONE })
	end)

	helpers.it("takes only an exact yes for a consent", function()
		for _, answer in ipairs({ false, "yes", 1 }) do
			helpers.assert_eq(Trace.install({ confirm = function() return answer end }),
				{ "done false python_declined the download was not accepted" }, tostring(answer))
		end
	end)

	helpers.it("downloads nothing without a private staging folder", function()
		for name, create in pairs({
			raised = raises,
			nameless = function() return nil, function() return true end end,
			unowned = function() return Trace.STAGE, nil end,
		}) do
			helpers.assert_eq(Trace.install({ create_stage = create }),
				{ "confirm 100", "done false python_publish_failed a private staging folder could not be reserved" }, name)
		end
	end)

	helpers.it("removes its staging folder and names the check that failed", function()
		local function transfer(result)
			return { download = function() return true, Trace.operation(result, { closed = true }) end }
		end
		for name, case in pairs({
			error = { transfer({ ok = false, status = 0, error = "no network" }), "python_download_failed no network" },
			refused = { transfer({ ok = false, status = 200 }), "python_download_failed 200" },
			partial = { transfer({ ok = true, status = 206 }), "python_download_failed 206" },
			no_result = { transfer("gone"),
				"python_download_failed the download was not admitted or did not return a settled result" },
			size = { { size = function() return 99 end }, "python_download_failed the archive is not 100 bytes" },
			digest = { { sha256 = function(_, done) done("bad", nil) end }, "python_checksum_mismatch bad" },
			digest_error = { { sha256 = function(_, done) done(nil, "unreadable") end }, "python_checksum_mismatch unreadable" },
			unpack = { { unpack = function(_, _, done) done(false, "tar refused") end }, "python_unpack_failed tar refused" },
			empty = { { exists = function() return false end }, "python_unpack_failed no interpreter in the archive" },
			archive_kept = { { delete = function() return false end },
				"python_publish_failed the downloaded archive cannot be removed" },
			rename = { { rename = function() return nil, "EEXIST" end }, "python_publish_failed EEXIST" },
		}) do
			local trace, _, _, logged = Trace.install(case[1])
			helpers.assert_eq(Trace.from(trace, REMOVE), { REMOVE, "done false " .. case[2] }, name)
			helpers.assert_eq(Logged.counts(logged, "error", "success"), { 1, 0 }, name)
		end
	end)
end

--- Installs while the staging folder stays ours for a number of checks only.
--- @param checks number
--- @param lost any What the ownership check answers afterwards.
--- @return table trace
local function install_losing_stage(checks, lost)
	return (Trace.install({ create_stage = function()
		return Trace.STAGE, function()
			checks = checks - 1
			if checks >= 0 then return true end
			if lost == "raise" then raises() end
			return lost
		end
	end }))
end

local function lost_folder()
	helpers.it("neither removes nor publishes a folder that changed hands, whenever it did", function()
		local after = { { DOWNLOAD }, { DOWNLOAD, "size " .. ARCHIVE, "sha256 " .. ARCHIVE } }
		after[3] = { after[2][1], after[2][2], after[2][3], "unpack " .. ARCHIVE .. " " .. Trace.STAGE }
		after[4] = { after[3][1], after[3][2], after[3][3], after[3][4], "delete " .. ARCHIVE }
		for checks, effects in ipairs(after) do
			for _, lost in ipairs({ false, "raise", "replaced" }) do
				local expected = { "confirm 100" }
				for _, effect in ipairs(effects) do expected[#expected + 1] = effect end
				expected[#expected + 1] = "done false python_publish_failed the staging folder changed"
				helpers.assert_eq(install_losing_stage(checks - 1, lost), expected, checks .. " " .. tostring(lost))
			end
		end
	end)
end

local function superseded()
	local KEPT = {
		"not an entry", { kind = "directory" },
		{ name = "cpython-3.10.0+1-x86_64-gnu", kind = "file" },
		{ name = "pypy-3.10.0+1-x86_64-gnu", kind = "directory" },
		{ name = "cpython-3.10.0+1-aarch64-gnu", kind = "directory" },
		{ name = "cpython-3.10.0+1x86_64-gnu", kind = "directory" },
		{ name = "cpython-3.10.0+1.staging-x86_64-gnu", kind = "directory" },
		{ name = Trace.ROOT:match("[^/]+$"), kind = "directory" },
	}
	-- A build tag that merely ends in « staging » is no staging folder.
	local old, older = "cpython-3.10.0+1-x86_64-gnu", "cpython-3.9.0+prestaging-x86_64-gnu"

	helpers.it("removes each superseded build of this machine in turn, then answers once", function()
		for _, removed in ipairs({ true, false }) do
			local pending = {}
			local entries = { { name = old, kind = "directory" } }
			for _, entry in ipairs(KEPT) do entries[#entries + 1] = entry end
			entries[#entries + 1] = { name = older, kind = "directory" }
			local trace, _, _, logged = Trace.install({ list = function() return entries end,
				remove_tree = function(path, done) pending[#pending + 1] = { path = path, done = done } end })
			helpers.assert_eq(#pending, 1, "one removal at a time")
			pending[1].done(removed)
			helpers.assert_eq(#pending, 2)
			helpers.assert_eq({ pending[1].path, pending[2].path },
				{ Trace.PARENT .. "/" .. old, Trace.PARENT .. "/" .. older })
			helpers.assert_true(trace[#trace] ~= DONE, "no answer before the last removal")
			pending[2].done(removed)
			helpers.assert_eq(#pending, 2)
			helpers.assert_eq(Trace.from(trace, "done"), { DONE }, "a folder that stays does not refuse the install")
			helpers.assert_eq(Logged.counts(logged, "start", "success", "error"), removed and { 3, 3, 0 } or { 3, 1, 2 })
		end
	end)

	helpers.it("installs even when the earlier builds cannot be listed", function()
		for cause, list in pairs({ ["refused by the fixture"] = raises, EACCES = function() return nil, "EACCES" end }) do
			local name = cause
			local trace, _, _, logged = Trace.install({ list = list })
			helpers.assert_eq(#logged.error, 1, name)
			helpers.assert_contains(logged.error[1], cause)
			helpers.assert_eq(trace[#trace], DONE, name)
			helpers.assert_eq(#Trace.from(trace, "remove"), 0, name)
		end
	end)
end

helpers.describe("managed Python transaction: location", location)
helpers.describe("managed Python transaction: publication", publication)
helpers.describe("managed Python transaction: lost staging folder", lost_folder)
helpers.describe("managed Python transaction: superseded builds", superseded)
