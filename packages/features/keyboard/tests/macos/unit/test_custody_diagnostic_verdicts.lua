--- tests/unit/keyboard/test_custody_diagnostic_verdicts.lua

--- ==============================================================================
--- MODULE: Owned Runtime Custody Verdicts
--- DESCRIPTION:
--- Each rule a node can break, how the listings of ls are read, and what the log
--- says of a clean tree, a broken one and a listing that was refused.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")

local MODULE = "keyboard.adapters.runtime.custody_diagnostic"
local PORTS = "diagnostics.adapters.field_check_ports"
local RUNTIME = "/Library/Tool/Runtime"
local CLEAN = "drwxr-xr-x  5 root  wheel  160 Dec 19 10:00 " .. RUNTIME .. "\n"

--- One line of `ls -l`.
local function entry(mode, links, owner, name)
	return string.format("%s  %d %s  wheel  160 Dec 19 10:00 %s", mode, links, owner, name)
end

--- Runs a body over the freshly loaded module.
local function with_custody(body) Harness.with_module(MODULE, body, { PORTS }) end

helpers.describe("owned runtime custody: the rules", function()
	helpers.it("names every rule a node breaks", function()
		local cases = {
			{ "drwxr-xr-x", 5, "root", {} },
			{ "-rwxr-xr-x", 1, "root", {} },
			{ "-rwxr-xr-x", nil, "root", {} },
			{ "drwxr-xr-x", 5, "alice", { "owner alice, not root" } },
			{ "drwx-w----", 5, "root", { "group-writable" } },
			{ "drwx----w-", 5, "root", { "writable by others" } },
			{ "drwxr-xr-x+", 5, "root", { "has an ACL" } },
			{ "drwxr-xr-x+ ", 5, "root", { "has an ACL" } },
			{ "lrwxr-xr-x", 2, "root", { "symbolic link" } },
			{ "prw-r--r--", 2, "root", { "neither a folder nor a regular file" } },
			{ "-rwxr-xr-x", 2, "root", { "2 hard links" } },
			{ "-rwxrwxrwx+", 3, "bob",
				{ "owner bob, not root", "group-writable", "writable by others", "has an ACL", "3 hard links" } },
		}
		with_custody(function(Custody)
			for index, case in ipairs(cases) do
				helpers.assert_eq(Custody.problems(case[1], case[2], case[3]), case[4], "case " .. index)
			end
		end)
	end)

	helpers.it("lists the folders of an absolute path only", function()
		with_custody(function(Custody)
			helpers.assert_eq(Custody.anchors("/a/b c"), { "/", "/a", "/a/b c" })
			for _, path in ipairs({ "a/b", "", 5 }) do
				Harness.assert_raises("runtime_dir must be absolute", Custody.anchors, path)
			end
		end)
	end)
end)

helpers.describe("owned runtime custody: the listing", function()
	helpers.it("reads each entry with its own ACL", function()
		with_custody(function(Custody)
			helpers.assert_eq(Custody.parse_listing(nil), {})
			helpers.assert_eq(Custody.parse_listing(" 0: group:everyone deny delete\n"), {}, "a rule without its entry")
			helpers.assert_eq(Custody.parse_listing(table.concat({
				"total 8",
				entry("drwxr-xr-x+", 5, "root", "/Library/Application Support"),
				" 0: group:everyone deny delete", " 1: user:x allow write",
				entry("drwxr-xr-x@", 3, "alice", "/b"),
				"-rw-r--r--  1 root  wheel  7 short",
			}, "\n")), {
				{ mode = "drwxr-xr-x+", links = 5, owner = "root", name = "/Library/Application Support",
					acl = { "group:everyone deny delete", "user:x allow write" } },
				{ mode = "drwxr-xr-x", links = 3, owner = "alice", name = "/b", acl = {} },
				{ mode = "-rw-r--r--", links = 1, owner = "root", name = "7 short", acl = {} },
			})
		end)
	end)

	helpers.it("names each broken node by its whole path, with its ACL", function()
		with_custody(function(Custody)
			local tree = table.concat({
				entry("drwxrwxr-x", 3, "bob", "top"),
				RUNTIME .. ":", "total 0",
				entry("drwxr-xr-x", 3, "root", "clean"),
				entry("lrwxr-xr-x", 1, "root", "latest -> bin/tool"),
				RUNTIME .. "/bin:",
				entry("-rwxr-xr-x+", 1, "root", "tool"), "unreadable line",
				" 0: user:x allow write", " 1: user:y allow write",
			}, "\n")
			local anchors = entry("drwxrwxr-x", 5, "root", "/Library") .. "\n" .. CLEAN
			helpers.assert_eq(Custody.summarize(anchors, tree), { offending = 4, culprit = "/Library", lines = {
				"drwxrwxr-x root /Library: group-writable",
				"drwxrwxr-x bob top: owner bob, not root, group-writable",
				"lrwxr-xr-x root " .. RUNTIME .. "/latest: symbolic link",
				"-rwxr-xr-x+ root " .. RUNTIME .. "/bin/tool: has an ACL [ACL user:x allow write; user:y allow write]",
			} })
			helpers.assert_eq(Custody.summarize(CLEAN, nil), { offending = 0, lines = {} })
			helpers.assert_eq(Custody.summarize(nil, nil), { offending = 0, lines = {} })
		end)
	end)

	helpers.it("names a node of the folder rather than the folder's own dot entries", function()
		with_custody(function(Custody)
			for _, dots in ipairs({ ".", ".." }) do
				local tree = table.concat({ RUNTIME .. ":", entry("drwxrwxr-x", 3, "root", dots),
					entry("drwxrwxr-x", 3, "root", "bin") }, "\n")
				helpers.assert_eq(Custody.summarize(CLEAN, tree).culprit, RUNTIME .. "/bin", dots)
			end
		end)
	end)

	helpers.it("counts the nodes past the logged ones", function()
		with_custody(function(Custody)
			for _, extra in ipairs({ 0, 1 }) do
				local tree = {}
				for index = 1, Custody.MAX_LINES + extra do tree[index] = entry("drwxr-xr-x", 1, "bob", "n" .. index) end
				local result = Custody.summarize(CLEAN, table.concat(tree, "\n"))
				helpers.assert_eq(result.offending, Custody.MAX_LINES + extra)
				helpers.assert_eq(#result.lines, Custody.MAX_LINES + extra)
				helpers.assert_eq(result.lines[#result.lines], extra == 1 and "… and 1 more offending node(s)"
					or "drwxr-xr-x bob n" .. Custody.MAX_LINES .. ": owner bob, not root")
			end
		end)
	end)
end)

helpers.describe("owned runtime custody: the diagnostic", function()
	--- Diagnoses a tree over two canned listings.
	local function diagnose(anchors, tree, body)
		with_custody(function(Custody, lines)
			local exec, commands = Harness.runner(function(_, args)
				return table.unpack(args[1] == "-lde" and anchors or tree, 1, 3)
			end)
			local result
			Custody.diagnose(exec, RUNTIME, function(value) result = value end)
			Custody.diagnose(exec, RUNTIME)
			helpers.assert_eq(#commands, 4, "a caller may ask for the log alone")
			body(Custody, result, lines, commands)
		end)
	end
	local START = "start runtime_custody: Listing the custody of " .. RUNTIME .. " by the capture's proof rules…"

	helpers.it("lists the folders, then the tree, and calls a clean one clean", function()
		diagnose({ 0, CLEAN }, { 0, "" }, function(Custody, result, lines, commands)
			helpers.assert_eq({ Harness.vectors(commands)[1], Harness.vectors(commands)[2] }, {
				{ "/bin/ls", { "-lde", "/", "/Library", "/Library/Tool", RUNTIME }, Custody.TIMEOUT_S },
				{ "/bin/ls", { "-leRA", RUNTIME }, Custody.TIMEOUT_S },
			})
			helpers.assert_eq(Custody.verdict(result), "clean")
			helpers.assert_eq({ lines[1], lines[2], lines[3] }, { START, "success runtime_custody: Every folder and file of "
				.. RUNTIME .. " passes the custody rules; a refusal is a signature or a change during the check.", START })
		end)
	end)

	helpers.it("logs the refused listings and the broken nodes", function()
		local broken = entry("drwxrwxr-x", 5, "root", "/Library") .. "\n" .. entry("drwxr-xr-x", 5, "bob", "/Library/Tool")
		diagnose({ 1, broken, "ls: a: denied\nls: b: denied\n" }, { 1, nil, "ls: c: denied" }, function(Custody, result, lines)
			helpers.assert_eq(Custody.verdict(result), "broken_2")
			helpers.assert_eq(table.move(lines, 1, 7, 1, {}), { START,
				"warn runtime_custody: Listing refused: ls: a: denied",
				"warn runtime_custody: Listing refused: ls: b: denied",
				"warn runtime_custody: Listing refused: ls: c: denied",
				"warn runtime_custody: Custody: drwxrwxr-x root /Library: group-writable",
				"warn runtime_custody: Custody: drwxr-xr-x bob /Library/Tool: owner bob, not root",
				"success runtime_custody: 2 node(s) break the custody rules; the first is /Library.",
			})
		end)
	end)

	helpers.it("runs once per launch through the field check runner", function()
		with_custody(function(Custody)
			local exec, commands = Harness.runner(function() return 0, "", "" end)
			package.loaded[PORTS] = { exec = exec }
			local results = {}
			local function on_done(result) results[#results + 1] = result.offending end
			helpers.assert_eq(Custody.run_once(RUNTIME, on_done), true)
			helpers.assert_eq(Custody.run_once(RUNTIME, on_done), false)
			helpers.assert_eq({ #commands, results }, { 2, { 0 } })
			Custody._reset()
			helpers.assert_eq(Custody.run_once(RUNTIME, on_done), true)
			helpers.assert_eq({ #commands, results }, { 4, { 0, 0 } })
		end)
	end)
end)
