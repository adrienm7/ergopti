--- tests/unit/keyboard/test_launcher_identity_diagnostic_facts.lua

--- ==============================================================================
--- MODULE: Launcher Identity Facts
--- DESCRIPTION:
--- Where a launcher runs from, how its signature and its folders are read, and
--- the exact block the log and the field report show.
--- ==============================================================================

local helpers = require("tests.helpers")
local Harness = require("tests.support.keyboard.runtime_ports_harness")

local MODULE = "keyboard.adapters.runtime.launcher_identity_diagnostic"
local CUSTODY = "keyboard.adapters.runtime.custody_diagnostic"
local PORTS = "diagnostics.adapters.field_check_ports"
local LEASE_HELPER = "keyboard.adapters.karabiner.lease_helper"
local HOME = "/Users/alice"
local BUNDLE = HOME .. "/Applications/My-App (1).app"
local FACTS = { home = HOME, user = "alice" }

--- Runs a body over the freshly loaded module.
local function with_diagnostic(body) Harness.with_module(MODULE, body, { CUSTODY, PORTS, LEASE_HELPER }) end

--- One line of `ls -lde`.
local function entry(mode, owner, name)
	return mode .. "  3 " .. owner .. "  staff  96 Dec 20 09:00 " .. name .. "\n"
end





-- ====================================
-- ====================================
-- ======= 1/ Place And Account =======
-- ====================================
-- ====================================

helpers.describe("launcher identity: the place", function()
	helpers.it("finds the bundle of an absolute launcher only", function()
		with_diagnostic(function(Diagnostic)
			helpers.assert_eq(Diagnostic.bundle_of("/A/X.app/Contents/MacOS/X"), "/A/X.app")
			for _, executable in ipairs({ "A/X.app/Contents/MacOS/X", "/usr/local/bin/x", 5 }) do
				helpers.assert_nil(Diagnostic.bundle_of(executable))
			end
		end)
	end)

	helpers.it("tells the four locations apart", function()
		local cases = {
			{ "/AppTranslocation/A/d/X.app", HOME, "translocated" },
			{ "/private/var/T/AppTranslocation/A/d/X.app", HOME, "translocated" },
			{ "/Applications/X.app", HOME, "applications" }, { "/Applications/X.app", nil, "applications" },
			{ "/Applications/Sub/X.app", HOME, "other" },
			{ BUNDLE, HOME, "user_applications" }, { BUNDLE, nil, "other" }, { BUNDLE, 5, "other" },
			{ HOME .. "/Applications//X.app", HOME, "other" }, { HOME .. "/Applications/Sub/X.app", HOME, "other" },
			{ HOME .. "/Downloads/X.app", HOME, "other" }, { "/opt/X.app", HOME, "other" },
			{ "/Applications/Tool", "", "other" },
		}
		with_diagnostic(function(Diagnostic)
			for index, case in ipairs(cases) do
				helpers.assert_eq(Diagnostic.location(case[1], case[2]), case[3], "case " .. index)
			end
		end)
	end)

	helpers.it("shows the home folder as a tilde and nothing else", function()
		local cases = {
			{ BUNDLE, HOME, "~/Applications/My-App (1).app" }, { BUNDLE, nil, BUNDLE }, { BUNDLE, "", BUNDLE },
			{ "/Users/alice2/X.app", HOME, "/Users/alice2/X.app" }, { "/opt/X.app", HOME, "/opt/X.app" },
		}
		with_diagnostic(function(Diagnostic)
			for index, case in ipairs(cases) do
				helpers.assert_eq(Diagnostic.shown(case[1], case[2]), case[3], "case " .. index)
			end
		end)
	end)

	helpers.it("reads the running account from its environment", function()
		local getenv = os.getenv
		os.getenv = function(name) return ({ HOME = "/Users/bob", USER = "bob" })[name] end
		local called, failure = pcall(with_diagnostic, function(Diagnostic)
			helpers.assert_eq(Diagnostic.account(), { home = "/Users/bob", user = "bob" })
		end)
		os.getenv = getenv
		assert(called, failure)
	end)
end)





-- =====================================
-- =====================================
-- ======= 2/ Signature, Custody =======
-- =====================================
-- =====================================

helpers.describe("launcher identity: the signature and the folders", function()
	helpers.it("reads the identifier, an ad hoc signature and the required certificate", function()
		with_diagnostic(function(Diagnostic)
			local parse = Diagnostic.parse_signing
			helpers.assert_eq(parse(nil), { adhoc = false })
			helpers.assert_eq(parse("Signature=adhoc\nIdentifier=org.x"), { adhoc = true, identifier = "org.x" })
			helpers.assert_eq(parse("CodeDirectory v=1 flags=0x2(adhoc) hashes=1"), { adhoc = true })
			helpers.assert_eq(parse('designated => certificate root = H"ABCD12"'),
				{ adhoc = false, anchor = "root", leaf = "abcd12" })
		end)
	end)

	helpers.it("judges the bundle's own mode and the ACLs above it", function()
		with_diagnostic(function(Diagnostic)
			local above = entry("drwxr-xr-x", "root", "/")
				.. entry("drwxr-xr-x+", "root", "/deny") .. " 0: group:everyone deny delete\n"
				.. entry("drwxr-xr-x+", "root", "/mixed") .. " 0: x deny delete\n 1: y allow write\n 2: z deny write\n"
			local cases = {
				{ entry("drwxr-xr-x", "alice", BUNDLE), { mode = "drwxr-xr-x", owner = "self", acl = 0, writable = false } },
				{ entry("drwx-w----", "root", BUNDLE), { mode = "drwx-w----", owner = "root", acl = 0, writable = true } },
				{ entry("drwx----w-", "bob", BUNDLE), { mode = "drwx----w-", owner = "other", acl = 0, writable = true } },
				{ entry("drwxr-xr-x+", "alice", BUNDLE) .. " 0: x deny delete\n",
					{ mode = "drwxr-xr-x+", owner = "self", acl = 1, writable = false } },
			}
			for index, case in ipairs(cases) do
				helpers.assert_eq(Diagnostic.custody(above .. case[1], "alice"),
					{ refused_above = { "/mixed" }, deny_only_above = 1, bundle = case[2] }, "case " .. index)
			end
			helpers.assert_eq(Diagnostic.custody("", "alice"), { refused_above = {}, deny_only_above = 0 })
		end)
	end)

	helpers.it("writes each fact in its place of the field report value", function()
		--- A result with some facts replaced.
		local function result(changes)
			local facts = { location = "applications", verify_code = 0, quarantine = false, signing = {},
				custody = { refused_above = {}, deny_only_above = 0, bundle = { writable = false, acl = 0 } } }
			for key, value in pairs(changes) do facts[key] = value end
			return facts
		end
		local function custody(bundle, refused, denied)
			return { custody = { bundle = bundle, refused_above = refused, deny_only_above = denied } }
		end
		local cases = {
			{ {}, "apps:v0:none:q0:bundle_ok:acl_none" },
			{ { location = "translocated", verify_code = "timeout" }, "trans:vtimeout:none:q0:bundle_ok:acl_none" },
			{ { location = "other", quarantine = true }, "other:v0:none:q1:bundle_ok:acl_none" },
			{ { location = "user_applications", signing = { leaf = "ab" } }, "user_apps:v0:leaf:q0:bundle_ok:acl_none" },
			{ { signing = { adhoc = true, leaf = "ab" } }, "apps:v0:adhoc:q0:bundle_ok:acl_none" },
			{ custody(nil, {}, 1), "apps:v0:none:q0:bundle_unlisted:acl_deny" },
			{ custody({ writable = true, acl = 0 }, { "/x" }, 1), "apps:v0:none:q0:bundle_ko:acl_allow" },
			{ custody({ writable = false, acl = 1 }, { "/x" }, 0), "apps:v0:none:q0:bundle_ko:acl_allow" },
		}
		with_diagnostic(function(Diagnostic)
			for index, case in ipairs(cases) do
				helpers.assert_eq(Diagnostic.verdict(result(case[1])), case[2], "case " .. index)
			end
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 3/ The Collection =======
-- =================================
-- =================================

--- Answers by the command's first argument.
local function answering(answers)
	return Harness.runner(function(_, args) return table.unpack(answers[args[1]] or {}, 1, 3) end)
end

--- A launcher macOS refused: a broken seal, a quarantine and an ACL above.
local REFUSED = {
	["--verify"] = { 1, " later", "In " .. BUNDLE .. ": a sealed resource is missing" },
	["-dr"] = { 0, "Identifier=org.x", 'Signature=adhoc\ncertificate leaf = H"AB"' },
	["-p"] = { 0, "0081;", "" },
	["-lde"] = { 0, entry("drwxr-xr-x+", "root", "/a") .. " 0: x allow write\n"
		.. entry("drwxr-xr-x+", "root", "/b") .. " 0: x allow write\n"
		.. entry("drwxr-xr-x+", "alice", BUNDLE) .. " 0: x deny delete\n", "" },
}

helpers.describe("launcher identity: the collection", function()
	helpers.it("runs four read-only commands and logs one paired block", function()
		with_diagnostic(function(Diagnostic, lines)
			local exec, commands = answering(REFUSED)
			local seen
			Diagnostic.diagnose(exec, BUNDLE, FACTS, "launcher_tree_refused", function(result) seen = result end)
			local limit = require("core.timing.engine.timings").sec("adapters", "launcher_identity_probe_timeout_ms")
			helpers.assert_eq(Harness.vectors(commands), {
				{ "/usr/bin/codesign", { "--verify", "--strict", "--deep", BUNDLE }, limit },
				{ "/usr/bin/codesign", { "-dr", "-", "--verbose=2", BUNDLE }, limit },
				{ "/usr/bin/xattr", { "-p", "com.apple.quarantine", BUNDLE }, limit },
				{ "/bin/ls", { "-lde", "/", "/Users", HOME, HOME .. "/Applications", BUNDLE }, limit },
			})
			helpers.assert_eq(Diagnostic.verdict(seen), "user_apps:v1:adhoc:q1:bundle_ko:acl_allow")
			helpers.assert_eq(lines, {
				"start launcher_identity: Collecting the launcher identity facts (guard launcher_tree_refused)…",
				"info launcher_identity: Bundle: ~/Applications/My-App (1).app (user_applications).",
				"info launcher_identity: Strict deep verification: status 1, In <bundle>: a sealed resource is missing later.",
				"info launcher_identity: Signing: identifier org.x, ad hoc, certificate leaf ab.",
				"info launcher_identity: Quarantine attribute: present.",
				"info launcher_identity: Bundle custody: drwxr-xr-x+, owner self, 1 ACL entry.",
				"info launcher_identity: Folders above: 0 with a deny-only ACL, 2 with an allow entry (/a, /b).",
				"success launcher_identity: Launcher identity facts collected (guard launcher_tree_refused): "
					.. "user_apps:v1:adhoc:q1:bundle_ko:acl_allow.",
			})
		end)
	end)

	helpers.it("says what it could not learn when every command times out", function()
		with_diagnostic(function(Diagnostic, lines)
			Diagnostic.diagnose(answering({}), BUNDLE, FACTS, nil, nil)
			helpers.assert_eq(lines, {
				"start launcher_identity: Collecting the launcher identity facts (guard not refused)…",
				"info launcher_identity: Bundle: ~/Applications/My-App (1).app (user_applications).",
				"info launcher_identity: Strict deep verification: status timeout.",
				"info launcher_identity: Signing: identifier nil, not ad hoc, certificate nil nil.",
				"info launcher_identity: Quarantine attribute: absent.",
				"warn launcher_identity: Bundle custody: the folder listing named no bundle.",
				"info launcher_identity: Folders above: 0 with a deny-only ACL, 0 with an allow entry.",
				"success launcher_identity: Launcher identity facts collected (guard not refused): "
					.. "user_apps:vtimeout:none:q0:bundle_unlisted:acl_none.",
			})
		end)
	end)

	helpers.it("counts the ACL entries of a clean bundle", function()
		with_diagnostic(function(Diagnostic, lines)
			Diagnostic.diagnose(answering({ ["--verify"] = { 3, "", "requirement refused\nmore" }, ["-p"] = { 1 },
				["-lde"] = { 0, entry("drwxr-xr-x+", "root", "/a") .. " 0: x allow write\n"
					.. entry("drwxr-xr-x", "alice", BUNDLE) } }), BUNDLE, FACTS)
			helpers.assert_eq(lines[3], "info launcher_identity: Strict deep verification: status 3, requirement refused.")
			helpers.assert_eq(lines[5], "info launcher_identity: Quarantine attribute: absent.")
			helpers.assert_eq(lines[6], "info launcher_identity: Bundle custody: drwxr-xr-x, owner self, 0 ACL entries.")
			helpers.assert_eq(lines[7],
				"info launcher_identity: Folders above: 0 with a deny-only ACL, 1 with an allow entry (/a).")
		end)
	end)

	helpers.it("refuses a bundle path that is not absolute", function()
		with_diagnostic(function(Diagnostic)
			for _, bundle in ipairs({ "X.app", "", 5 }) do
				Harness.assert_raises("bundle must be absolute", Diagnostic.collect, answering({}), bundle, FACTS, function() end)
			end
		end)
	end)
end)

helpers.describe("launcher identity: once per launch", function()
	helpers.it("waits for a launcher to resolve, then runs once", function()
		with_diagnostic(function(Diagnostic, lines)
			local exec, commands = answering({})
			local executable
			package.loaded[PORTS] = { exec = exec }
			package.loaded[LEASE_HELPER] = { resolve = function() return executable, "no bundle" end }
			helpers.assert_eq(Diagnostic.run_once("launcher_unsigned"), false)
			helpers.assert_eq(lines, { "warn launcher_identity: Launcher identity facts not collected: no launcher bundle resolves." })
			executable = "/opt/X.app/Contents/MacOS/X"
			helpers.assert_eq(Diagnostic.run_once("launcher_unsigned"), true)
			helpers.assert_eq(lines[2],
				"start launcher_identity: Collecting the launcher identity facts (guard launcher_unsigned)…")
			helpers.assert_eq(Diagnostic.run_once("launcher_unsigned"), false)
			helpers.assert_eq(#commands, 4)
			Diagnostic._reset()
			helpers.assert_eq(Diagnostic.run_once(), true)
			helpers.assert_eq(#commands, 8)
		end)
	end)
end)
