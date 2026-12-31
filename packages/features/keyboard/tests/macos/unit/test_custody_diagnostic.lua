--- tests/unit/keyboard/test_custody_diagnostic.lua

--- ==============================================================================
--- MODULE: Owned runtime custody diagnostic
--- DESCRIPTION:
--- Field report 2026-12-19: the capture refused the installed runtime with the
--- `runtime` proof and the maintainer had to type ls and find in a Terminal to
--- learn which folder broke custody. The diagnostic must name that node from the
--- listings by the native publisher's rules, run once per launch, and never
--- report a clean tree as broken.
--- ==============================================================================

local helpers = require("tests.helpers")
local Custody = require("keyboard.adapters.runtime.custody_diagnostic")

-- The application's names and folders come from the products manifest (the
-- generated app_dirs and repo_paths), so a rename needs no edit here.
local AppDirs = require("core.fs._generated.app_dirs")
local STEM = require("core.text._generated.repo_paths").products["app.file_stem"]
local SLUG = require("core.text._generated.repo_paths").products["app.slug"]

--- Fills a test text's {LOGS}, {CACHE}, {SUPPORT}, {CONFIG} (the macOS
--- folders), {STEM} and {SLUG} with the application's names.
--- @param text string
--- @return string
local function named(text)
	local values = {
		LOGS = AppDirs.macos.relative, CACHE = AppDirs.macos.cache_relative,
		SUPPORT = AppDirs.macos.support_relative, CONFIG = AppDirs.config.macos_relative,
		STEM = STEM, SLUG = SLUG,
	}
	return (text:gsub("{(%u+)}", values))
end

local RUNTIME = named("/{SUPPORT}/Runtime")

local CLEAN_ANCHORS = table.concat({
	"drwxr-xr-x  20 root  wheel   640 Dec 19 10:00 /",
	"drwxr-xr-x  70 root  wheel  2240 Dec 19 10:00 /Library",
	"drwxr-xr-x  40 root  admin  1280 Dec 19 10:00 /Library/Application Support",
	named("drwxr-xr-x   4 root  wheel   128 Dec 19 10:00 /{SUPPORT}"),
	"drwxr-xr-x   5 root  wheel   160 Dec 19 10:00 " .. RUNTIME,
}, "\n") .. "\n"

-- A managed Mac: the MDM agent put an ACL on Application Support and a group
-- write bit on the application's folder.
local MANAGED_ANCHORS = table.concat({
	"drwxr-xr-x  20 root  wheel   640 Dec 19 10:00 /",
	"drwxr-xr-x  70 root  wheel  2240 Dec 19 10:00 /Library",
	"drwxr-xr-x+ 40 root  admin  1280 Dec 19 10:00 /Library/Application Support",
	" 0: group:everyone deny delete",
	named("drwxrwxr-x   4 root  admin   128 Dec 19 10:00 /{SUPPORT}"),
	"drwxr-xr-x   5 root  wheel   160 Dec 19 10:00 " .. RUNTIME,
}, "\n") .. "\n"

local TREE = table.concat({
	RUNTIME .. ":",
	"total 0",
	named("drwxr-xr-x  3 root   wheel   96 Dec 19 10:00 {STEM}-Remap-Core.app"),
	"drwxr-xr-x  3 adrien staff   96 Dec 19 10:00 bin",
	"",
	RUNTIME .. "/bin:",
	"total 8",
	named("-rwxr-xr-x  2 root   wheel  4096 Dec 19 10:00 {SLUG}_remap_cli"),
	named("lrwxr-xr-x  1 root   wheel    20 Dec 19 10:00 latest -> {SLUG}_remap_cli"),
}, "\n") .. "\n"

helpers.describe("owned runtime custody diagnostic", function()
	helpers.it("reads its listing deadline and logged-node bound from the timing registry", function()
		local Timings = require("core.timing.engine.timings")
		helpers.assert_eq(Custody.TIMEOUT_S, Timings.sec("adapters", "runtime_custody_listing_timeout_ms"))
		helpers.assert_eq(Custody.MAX_LINES, Timings.count("adapters", "runtime_custody_max_logged_nodes"))
		local source = assert(helpers.read_driver_source("runtime_custody_max_logged_nodes"))
		helpers.assert_true(source:find("M.MAX_LINES = Timings.count(", 1, true) ~= nil
			and source:find("M.TIMEOUT_S = Timings.sec(", 1, true) ~= nil,
			"the bounds are read from common, never typed in the driver")
	end)

	helpers.it("lists every folder from / down to the runtime folder", function()
		helpers.assert_eq(Custody.anchors(RUNTIME), {
			"/", "/Library", "/Library/Application Support",
			named("/{SUPPORT}"), RUNTIME,
		})
	end)

	helpers.it("applies the native publisher's rules to one entry", function()
		helpers.assert_eq(Custody.problems("drwxr-xr-x", 5, "root"), {})
		helpers.assert_eq(Custody.problems("-rw-r--r--", 1, "root"), {})
		helpers.assert_eq(Custody.problems("drwxrwxr-x", 4, "root"), { "group-writable" })
		helpers.assert_eq(Custody.problems("drwxr-xrwx", 4, "root"), { "writable by others" })
		helpers.assert_eq(Custody.problems("drwxr-xr-x+", 4, "root"), { "has an ACL" })
		helpers.assert_eq(Custody.problems("drwxr-xr-x", 4, "adrien"), { "owner adrien, not root" })
		helpers.assert_eq(Custody.problems("lrwxr-xr-x", 1, "root"), { "symbolic link" })
		helpers.assert_eq(Custody.problems("-rwxr-xr-x", 2, "root"), { "2 hard links" })
	end)

	helpers.it("reports nothing for a clean tree", function()
		local result = Custody.summarize(CLEAN_ANCHORS, RUNTIME .. ":\ntotal 0\n")
		helpers.assert_eq(result.offending, 0)
		helpers.assert_eq(result.lines, {})
	end)

	helpers.it("names the managed folders and their ACL, then the tree's bad nodes", function()
		local result = Custody.summarize(MANAGED_ANCHORS, TREE)
		helpers.assert_eq(result.culprit, "/Library/Application Support")
		helpers.assert_eq(result.offending, 5)
		helpers.assert_eq(result.lines[1],
			"drwxr-xr-x+ root /Library/Application Support: has an ACL [ACL group:everyone deny delete]")
		helpers.assert_eq(result.lines[2], named("drwxrwxr-x root /{SUPPORT}: group-writable"))
		helpers.assert_eq(result.lines[3], "drwxr-xr-x adrien " .. RUNTIME .. "/bin: owner adrien, not root")
		helpers.assert_eq(result.lines[4], "-rwxr-xr-x root " .. RUNTIME .. named("/bin/{SLUG}_remap_cli: 2 hard links"))
		helpers.assert_eq(result.lines[5], "lrwxr-xr-x root " .. RUNTIME .. "/bin/latest: symbolic link")
	end)

	helpers.it("caps the logged nodes and says how many it left out", function()
		local lines = { RUNTIME .. ":" }
		for index = 1, Custody.MAX_LINES + 3 do
			lines[#lines + 1] = string.format("-rw-rw-r--  1 root  wheel  1 Dec 19 10:00 f%d", index)
		end
		local result = Custody.summarize(CLEAN_ANCHORS, table.concat(lines, "\n"))
		helpers.assert_eq(result.offending, Custody.MAX_LINES + 3)
		helpers.assert_eq(#result.lines, Custody.MAX_LINES + 1)
		helpers.assert_eq(result.lines[#result.lines], "… and 3 more offending node(s)")
	end)

	helpers.it("lists the tree once per launch, read-only", function()
		local calls = {}
		local previous = package.loaded["diagnostics.adapters.field_check_ports"]
		package.loaded["diagnostics.adapters.field_check_ports"] = {
			exec = function(executable, args, _, callback)
				calls[#calls + 1] = { executable = executable, args = args }
				callback(0, #calls == 1 and MANAGED_ANCHORS or TREE, "")
			end,
		}
		Custody._reset()
		local seen
		helpers.assert_eq(Custody.run_once(RUNTIME, function(result) seen = result end), true)
		helpers.assert_eq(Custody.run_once(RUNTIME), false, "a retried capture does not list again")
		package.loaded["diagnostics.adapters.field_check_ports"] = previous
		Custody._reset()
		helpers.assert_eq(#calls, 2)
		helpers.assert_eq(calls[1].executable, "/bin/ls")
		helpers.assert_eq(calls[1].args[1], "-lde")
		helpers.assert_eq(calls[1].args[#calls[1].args], RUNTIME)
		helpers.assert_eq(calls[2].args, { "-leRA", RUNTIME })
		helpers.assert_eq(seen.culprit, "/Library/Application Support")
	end)
end)
