--- tests/unit/keyboard/engine/runtime_owner/test_owner_manifest.lua

--- ==============================================================================
--- MODULE: Owned Runtime Owner Manifest
--- DESCRIPTION:
--- The boundary of each shape keyboard/adapters/runtime/manifest.lua accepts, and
--- the sentence that names what is not pinned.
---
--- ROOT CAUSE ENCODED: the pinned names become folders, addresses and signature
--- requirements. A value one character outside its shape must be refused, and the
--- refusal must say which one it is.
--- ==============================================================================

local helpers = require("tests.helpers")
local Manifest = require("keyboard.adapters.runtime.manifest")

local ADDRESS = "https://example.test/dl/"

--- A complete, valid manifest.
--- @return table manifest
local function complete()
	return {
		schema = 1,
		runtime = { upstream_repository = "pqrs-org/Karabiner-Elements", upstream_revision = ("1a"):rep(20),
			version = "16.3.0-ergopti.1", file_name = "Runtime.tar.gz", source_url = ADDRESS .. "Runtime.tar.gz",
			sha256 = ("ab"):rep(32), size = 123456 },
		virtual_hid_device = { version = "8.5.0", extension_version = "1.8.0", team_identifier = "G43BCU2T37",
			file_name = "Driver-8.5.0.pkg", source_url = ADDRESS .. "Driver-8.5.0.pkg", sha256 = ("cd"):rep(32), size = 2089117 },
		capture = { requirement = "identifier app", batch_limit = 64, frame_limit = 65536, history_capacity = 4096 },
	}
end

--- Lists what is unpinned once one field took a value.
--- @param path string Dotted path.
--- @param value any Its value.
--- @return table paths
local function with(path, value)
	local manifest = complete()
	local group, key = path:match("^([^.]+)%.(.+)$")
	manifest[group][key] = value
	return Manifest.unpinned(manifest)
end

local ACCEPTED = {
	{ "runtime.upstream_repository", { "a", "a_b/c.d-e" } },
	{ "runtime.upstream_revision", { ("0"):rep(40), ("AF"):rep(20) } },
	{ "runtime.version", { "1.2.3", "16.30.10-rc.1+build", "0.0.0" } },
	{ "runtime.size", { 1, 2 } },
	{ "runtime.sha256", { ("0"):rep(64) } },
	{ "virtual_hid_device.team_identifier", { "A123456789", "ABCDEFGHIJ" } },
	{ "capture.requirement", { "x" } },
	{ "capture.frame_limit", { 1 } },
}
local REFUSED = {
	{ "runtime.upstream_repository", { "", "a b", "a\n", 5, " a" } },
	{ "runtime.upstream_revision", { ("g"):rep(40), ("a"):rep(39), ("a"):rep(41), ("a"):rep(39) .. "g", "g" .. ("a"):rep(39), 5 } },
	{ "runtime.version", { "1.2", "v1.2.3", "1.2.3/..", "1.2.3..4", "1.2.3 ", "a.2.3", 5 } },
	{ "runtime.size", { 0, -1, 1.0, "1", false } },
	{ "runtime.sha256", { ("a"):rep(63), ("a"):rep(65), ("a"):rep(63) .. "A", ("a"):rep(63) .. "g", "g" .. ("a"):rep(63), 5 } },
	{ "runtime.file_name", { "", ".hidden", "-option", "a/b", "a b", 5 } },
	{ "runtime.source_url", { "", 5, "https:///Runtime.tar.gz", "ahttps://example.test/Runtime.tar.gz",
		"https://example.test", ADDRESS, "https://example.test/a@b/Runtime.tar.gz" } },
	{ "virtual_hid_device.team_identifier", { "1ABCDEFGHI", "ABCDEFGHI", "ABCDEFGHIJK", "ABCDEFGHIj", "aBCDEFGHIJ", 5 } },
	{ "virtual_hid_device.source_url", { ADDRESS .. "Runtime.tar.gz" } },
	{ "capture.requirement", { "", "a\rb", "a\nb", "a\0b", 5 } },
	{ "capture.history_capacity", { 0 } },
}

helpers.describe("owned runtime manifest: the boundary of each shape", function()
	for _, case in ipairs(ACCEPTED) do
		helpers.it("accepts every valid " .. case[1], function()
			for _, value in ipairs(case[2]) do helpers.assert_eq(with(case[1], value), {}, tostring(value)) end
		end)
	end

	for _, case in ipairs(REFUSED) do
		helpers.it("names a malformed " .. case[1] .. ", and nothing else", function()
			for _, value in ipairs(case[2]) do helpers.assert_eq(with(case[1], value), { case[1] }, tostring(value)) end
		end)
	end

	helpers.it("accepts a file name with every character it may hold", function()
		local manifest = complete()
		manifest.runtime.file_name = "a_B-1.tar"
		manifest.runtime.source_url = "https://a-b.test/x/a_B-1.tar"
		helpers.assert_eq(Manifest.unpinned(manifest), {})
	end)

	helpers.it("names the malformed name alone when the address has nothing to match", function()
		local manifest = complete()
		manifest.runtime.file_name = "a b"
		helpers.assert_eq(Manifest.unpinned(manifest), { "runtime.file_name" })
		manifest.runtime.source_url = "text"
		helpers.assert_eq(Manifest.unpinned(manifest), { "runtime.file_name", "runtime.source_url" })
	end)

	helpers.it("judges a version alone as it judges a pinned one", function()
		helpers.assert_eq({ Manifest.valid_version("1.2.3"), Manifest.valid_version("1.2.3..4"),
			Manifest.valid_version("latest"), Manifest.valid_version(nil) }, { true, false, false, false })
	end)
end)

helpers.describe("owned runtime manifest: the sentence of a refusal", function()
	--- The refusal of a manifest without some of its groups.
	--- @param cut function Receives the manifest.
	--- @return table answer { pinned, reason }
	local function refusal(cut)
		local manifest = complete()
		cut(manifest)
		local pinned, reason = Manifest.pinned(manifest)
		helpers.assert_nil(pinned)
		return reason
	end

	helpers.it("names the first missing field and counts the others", function()
		helpers.assert_eq(refusal(function(m) m.runtime.sha256 = nil end),
			"the runtime manifest is not pinned (runtime.sha256)")
		helpers.assert_eq(refusal(function(m) m.runtime.sha256, m.runtime.size = nil, nil end),
			"the runtime manifest is not pinned (runtime.sha256 and 1 more)")
		helpers.assert_eq(refusal(function(m) m.capture = nil end),
			"the runtime manifest is not pinned (capture.requirement and 3 more)")
	end)

	helpers.it("names a group that is not a table by its fields", function()
		helpers.assert_eq(refusal(function(m) m.runtime = "text" end),
			"the runtime manifest is not pinned (runtime.upstream_repository and 6 more)")
	end)

	helpers.it("leaves every field unpinned under another schema", function()
		helpers.assert_eq(refusal(function(m) m.schema = 2 end),
			"the runtime manifest is not pinned (runtime.upstream_repository and 17 more)")
	end)

	helpers.it("hands over the capture limits, each in its place", function()
		helpers.assert_eq({ Manifest.pinned(complete()) }, { { virtual_hid_version = "1.8.0", capture = {
			requirement = "identifier app", batch_limit = 64, frame_limit = 65536, history_capacity = 4096 } } })
	end)
end)
