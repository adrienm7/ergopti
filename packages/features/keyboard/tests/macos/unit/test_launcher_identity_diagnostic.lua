--- tests/unit/keyboard/test_launcher_identity_diagnostic.lua

--- ==============================================================================
--- MODULE: Launcher identity diagnostic
--- DESCRIPTION:
--- Field report 2026-12-20: a CI-signed launcher moved to ~/Applications was
--- refused as the owned runtime's publisher, and the maintainer runs no
--- Terminal diagnostics. The app must collect the facts the launcher's proof
--- reads (location, strict seal, identifier and leaf, quarantine, the bundle's
--- custody and the ACLs above it), log them without the home folder, and give
--- the field report a compact value that names the failing fact.
--- ==============================================================================

local helpers = require("tests.helpers")
local Diagnostic = require("keyboard.adapters.runtime.launcher_identity_diagnostic")

-- The application's names come from the products manifest, so a rename needs no edit here.
local APP = require("core.text._generated.repo_paths").products["app.file_stem"] .. ".app"
local EXECUTABLE = require("core.text._generated.repo_paths").products["app.file_stem"]
local IDENTIFIER = require("core.text._generated.identifiers").bundle_ids.launcher

local HOME = "/Users/employee"
local BUNDLE = HOME .. "/Applications/" .. APP
local LEAF = "759d8aae58886bac8886d834f9eeae52274051bc"

--- The `ls -lde` of / down to the bundle, the home folder with macOS's own ACL.
local function listing(bundle_mode, home_rule)
	return table.concat({
		"drwxr-xr-x  20 root  wheel  640 Dec 20 09:00 /",
		"drwxr-xr-x   5 root  admin  160 Dec 20 09:00 /Users",
		"drwxr-x---+ 40 employee  staff  1280 Dec 20 09:00 " .. HOME,
		" 0: " .. home_rule,
		"drwxr-xr-x   3 employee  staff  96 Dec 20 09:00 " .. HOME .. "/Applications",
		bundle_mode .. "   3 employee  staff  96 Dec 20 09:00 " .. BUNDLE,
	}, "\n")
end

--- A command runner over canned answers, recording each command.
local function runner(answers)
	local commands = {}
	return function(executable, args, timeout, callback)
		commands[#commands + 1] = executable .. " " .. args[1]
		helpers.assert_eq(timeout, Diagnostic.TIMEOUT_S)
		local answer = answers[executable .. " " .. args[1]] or { 0, "", "" }
		callback(answer[1], answer[2], answer[3])
	end, commands
end

local function collect(answers)
	local exec, commands = runner(answers)
	local result
	Diagnostic.collect(exec, BUNDLE, { home = HOME, user = "employee" }, function(value) result = value end)
	return assert(result, "the collection must settle"), commands
end

local SIGNED = { 0, "", "Executable=" .. BUNDLE .. "/Contents/MacOS/" .. EXECUTABLE .. "\nIdentifier=" .. IDENTIFIER .. "\n"
	.. "Authority=Publisher\n# designated => identifier \"" .. IDENTIFIER .. "\" and certificate leaf = H\"" .. LEAF:upper() .. "\"\n" }

helpers.describe("launcher identity diagnostic", function()
	helpers.it("reads the work Mac's launcher in ~/Applications below the home folder's deny-only ACL", function()
		local result, commands = collect({
			["/usr/bin/codesign -dr"] = SIGNED,
			["/usr/bin/xattr -p"] = { 1, "", "xattr: No such xattr: com.apple.quarantine" },
			["/bin/ls -lde"] = { 0, listing("drwxr-xr-x", "group:everyone deny delete"), "" },
		})
		helpers.assert_eq(commands, { "/usr/bin/codesign --verify", "/usr/bin/codesign -dr", "/usr/bin/xattr -p", "/bin/ls -lde" })
		helpers.assert_eq(result.location, "user_applications")
		helpers.assert_eq(result.bundle, "~/Applications/" .. APP, "the home folder is never logged")
		helpers.assert_eq(result.signing.identifier, IDENTIFIER)
		helpers.assert_eq(result.signing.leaf, LEAF)
		helpers.assert_eq(result.signing.anchor, "leaf")
		helpers.assert_eq(result.quarantine, false)
		helpers.assert_eq(result.custody.bundle.owner, "self")
		helpers.assert_eq(result.custody.deny_only_above, 1)
		helpers.assert_eq(Diagnostic.verdict(result), "user_apps:v0:leaf:q0:bundle_ok:acl_deny")
	end)

	helpers.it("names a broken seal, an allow entry above and a writable bundle", function()
		local result = collect({
			["/usr/bin/codesign --verify"] = { 1, "", BUNDLE .. ": a sealed resource is missing or invalid\nmore\n" },
			["/usr/bin/codesign -dr"] = SIGNED,
			["/usr/bin/xattr -p"] = { 0, "0081;6762f1a0;Safari;\n", "" },
			["/bin/ls -lde"] = { 0, listing("drwxrwxr-x", "group:everyone allow add_file"), "" },
		})
		helpers.assert_eq(result.verify_error, "<bundle>: a sealed resource is missing or invalid")
		helpers.assert_eq(result.custody.refused_above, { HOME })
		helpers.assert_eq(Diagnostic.verdict(result), "user_apps:v1:leaf:q1:bundle_ko:acl_allow")
	end)

	helpers.it("classifies every location the launcher tells apart", function()
		helpers.assert_eq(Diagnostic.location("/private/var/folders/x/T/AppTranslocation/ABC/d/" .. APP, HOME), "translocated")
		helpers.assert_eq(Diagnostic.location("/Applications/" .. APP, HOME), "applications")
		helpers.assert_eq(Diagnostic.location(BUNDLE, HOME), "user_applications")
		helpers.assert_eq(Diagnostic.location(HOME .. "/Downloads/" .. APP, HOME), "other")
		helpers.assert_eq(Diagnostic.location(HOME .. "/Applications/Sub/" .. APP, HOME), "other")
		helpers.assert_eq(Diagnostic.bundle_of(BUNDLE .. "/Contents/MacOS/" .. EXECUTABLE), BUNDLE)
		helpers.assert_nil(Diagnostic.bundle_of(nil))
	end)

	helpers.it("keeps the longest verdict inside a field report value", function()
		local value = Diagnostic.verdict({
			location = "user_applications", verify_code = "timeout", quarantine = true,
			signing = { adhoc = true }, custody = { bundle = { writable = true, acl = 1 }, refused_above = { "/x" }, deny_only_above = 0 },
		})
		helpers.assert_true(#value <= require("diagnostics.engine.field_check.report").MAX_VALUE_LENGTH, value)
		helpers.assert_true(value:match("^[%w_%.:%+%-]+$") ~= nil, value)
	end)
end)
