--- tests/unit/settings/values/test_preferences_encryption_policy.lua

--- ==============================================================================
--- MODULE: The Encryption Request Read From The Preferences
--- DESCRIPTION:
--- metrics.encrypt decides whether typed text may be written in clear. Only an
--- absent value or a real boolean is a policy: every other shape reads as
--- unknown, which grants no plaintext. A read-only view may revoke the request
--- and never reopen it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.settings.preferences_mutation_fixture")

local PATH = Fixture.PATH
local CIPHER = "metrics.engine.privacy.text_cipher"
local OFF = "[metrics]\nencrypt = false\n"
local ON = "[metrics]\nencrypt = true\n"

--- Runs a body with a cipher double that counts the preparations.
--- @param source string|nil config.toml bytes.
--- @param body function Receives (preferences, run, cipher).
--- @param settle function|nil What prepare_roi_encryption does.
local function with_cipher(source, body, settle)
	local cipher = { calls = 0 }
	Fixture.with(source, function(preferences, run)
		body(preferences, run, cipher)
	end, function()
		package.loaded[CIPHER] = { prepare_roi_encryption = function()
			cipher.calls = cipher.calls + 1
			if settle then return settle() end
			return true
		end }
	end)
end

helpers.describe("the policy a source states", function()
	-- expected: false = no encryption asked, true = asked, "unknown" = nil.
	local CASES = {
		{ "an absent file", nil, false },
		{ "a file without the table", "[llm]\nenabled = true\n", false },
		{ "a table without the value", "[metrics]\n", false },
		{ "true", ON, true },
		{ "false", OFF, false },
		{ "text", '[metrics]\nencrypt = "false"\n', "unknown" },
		{ "a number", "[metrics]\nencrypt = 0\n", "unknown" },
		{ "a scalar where the table belongs", "metrics = 3\n", "unknown" },
		{ "an empty list where the table belongs", "metrics = []\n", "unknown" },
		{ "an array of tables", "[[metrics]]\nencrypt = false\n", "unknown" },
	}
	for _, case in ipairs(CASES) do
		helpers.it("reads " .. case[1], function()
			Fixture.with(case[2], function(preferences)
				preferences.load(PATH)
				local expected = case[3]
				if expected == "unknown" then expected = nil end
				helpers.assert_eq(preferences.roi_encryption_requested(), expected)
			end)
		end)
	end

	helpers.it("knows nothing before a load, or of an unreadable or undecodable file", function()
		Fixture.with(OFF, function(preferences, run)
			helpers.assert_eq(preferences.roi_encryption_requested(), nil)
			run.unreadable = true
			preferences.load(PATH)
			helpers.assert_eq(preferences.roi_encryption_requested(), nil)
		end)
		Fixture.with("metrics = [", function(preferences)
			preferences.load(PATH)
			helpers.assert_eq(preferences.roi_encryption_requested(), nil)
		end)
	end)

	helpers.it("knows nothing of an adopted cleanup whose bytes do not decode", function()
		Fixture.with(OFF, function(preferences)
			preferences.load(PATH)
			helpers.assert_eq(preferences.adopt_cleanup(PATH, OFF, "metrics = ["), true)
			helpers.assert_eq(preferences.roi_encryption_requested(), nil)
		end)
	end)

	helpers.it("grants no plaintext to a load that reports success without bytes", function()
		Fixture.with(OFF, function(preferences, run)
			run.file_system.read_with_status = function() return nil, "ok" end
			preferences.load(PATH)
			helpers.assert_eq(preferences.roi_encryption_requested(), nil)
		end)
	end)

	helpers.it("takes no authority from a read that reports another status or returns no bytes", function()
		for _, answer in ipairs({ { OFF, "error" }, { nil, "ok" } }) do
			Fixture.with(OFF, function(preferences, run)
				run.file_system.read_with_status = function() return answer[1], answer[2] end
				local view, source, reason = preferences.current_view(PATH)
				helpers.assert_eq({ view, source, reason }, { nil, nil, "unreadable" })
			end)
		end
	end)
end)

helpers.describe("the cipher preparation a policy asks", function()
	helpers.it("withdraws the earlier request before it reads the file again", function()
		with_cipher(OFF, function(preferences, run, cipher)
			preferences.load(PATH)
			helpers.assert_eq(preferences.roi_encryption_requested(), false)
			local seen
			run.on_read = function() seen = { preferences.roi_encryption_requested(), cipher.calls } end
			preferences.load(PATH)
			helpers.assert_eq(seen, { nil, 2 })
		end)
	end)

	helpers.it("prepares for an unknown or an asked encryption, never for a refused one", function()
		-- A load prepares once while the policy is unknown, then once per asked one.
		for _, case in ipairs({ { OFF, 1 }, { ON, 2 }, { "metrics = 3\n", 2 } }) do
			with_cipher(case[1], function(preferences, run, cipher)
				preferences.load(PATH)
				helpers.assert_eq(cipher.calls, case[2], case[1])
				helpers.assert_eq(Fixture.texts(run, "error"), {})
			end)
		end
	end)

	helpers.it("says when the preparation does not settle", function()
		for _, settle in ipairs({ function() return false end, function() return nil end, function() error("busy") end }) do
			with_cipher(ON, function(preferences, run)
				preferences.load(PATH)
				helpers.assert_contains(table.concat(Fixture.texts(run, "error"), "\n"), "Canonical encryption policy closed textual ROI")
			end, settle)
		end
	end)

	helpers.it("loads without a cipher, or with one that cannot prepare", function()
		for _, cipher in ipairs({ false, "text", {}, { prepare_roi_encryption = true } }) do
			Fixture.with(ON, function(preferences, run)
				preferences.load(PATH)
				helpers.assert_eq(preferences.roi_encryption_requested(), true)
				helpers.assert_eq(Fixture.texts(run, "error"), {})
			end, function() package.loaded[CIPHER] = cipher or nil end)
		end
	end)

	helpers.it("prepares nothing for another destination", function()
		with_cipher(ON, function(preferences, run, cipher)
			preferences.load(PATH)
			local before = cipher.calls
			local other = "/virtual/other/config.toml"
			helpers.assert_eq(preferences.publish_owned(other, { { section = "metrics", key = "encrypt", value = true } },
				{ status = "absent" }), true)
			helpers.assert_eq(cipher.calls, before)
			helpers.assert_eq(preferences.current_view(other) ~= nil, true)
			helpers.assert_eq(preferences.roi_encryption_requested(), true)
			run.disk[other] = nil
		end)
	end)
end)

helpers.describe("what a read-only view does to the request", function()
	helpers.it("answers an absent file with an empty view", function()
		Fixture.with(nil, function(preferences)
			local view, source, reason = preferences.current_view(PATH)
			helpers.assert_eq({ view, source, reason }, { {}, { status = "absent" } })
		end)
	end)

	-- loaded source, bytes on disk at the view, request after the view.
	local CASES = {
		{ "revokes a refused encryption the disk now asks", OFF, ON, true },
		{ "revokes it when the disk value is unknown", OFF, "[metrics]\nencrypt = 1\n", "unknown" },
		{ "revokes it when the view is refused", OFF, "metrics = [", "unknown" },
		{ "revokes it when the file cannot be read", OFF, false, "unknown" },
		{ "never reopens capture for a disk that now refuses", ON, OFF, true },
	}
	for _, case in ipairs(CASES) do
		helpers.it(case[1], function()
			Fixture.with(case[2], function(preferences, run)
				preferences.load(PATH)
				if case[3] then run.disk[PATH] = case[3] else run.unreadable = true end
				preferences.current_view(PATH)
				local expected = case[4]
				if expected == "unknown" then expected = nil end
				helpers.assert_eq(preferences.roi_encryption_requested(), expected)
			end)
		end)
	end

	helpers.it("revokes it while a publication of the active file is in flight", function()
		Fixture.with(OFF, function(preferences, run)
			preferences.load(PATH)
			local seen
			run.on_write = function()
				local view, _, reason = preferences.current_view(PATH)
				seen = { view, reason, preferences.roi_encryption_requested() }
			end
			helpers.assert_eq(preferences.publish_owned(PATH, { { section = "llm", key = "enabled", value = true } },
				{ status = "ok", content = OFF }), true)
			helpers.assert_eq(seen, { nil, "publication_in_flight", nil })
		end)
	end)

	helpers.it("leaves the request alone for a view of another file", function()
		Fixture.with(ON, function(preferences, run)
			preferences.load(PATH)
			run.disk["/virtual/other/config.toml"] = "metrics = 3\n"
			preferences.current_view("/virtual/other/config.toml")
			helpers.assert_eq(preferences.roi_encryption_requested(), true)
		end)
	end)
end)
