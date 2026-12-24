--- tests/unit/core/network/adapters/test_update_launcher.lua

--- ==============================================================================
--- MODULE: Regression — the Lua update command crosses into the native launcher
--- DESCRIPTION:
--- The embedded Hammerspoon process does not own the outer ErgoptiPlus bundle.
--- Its update action must therefore send one exact command to the already-running
--- launcher, where Sparkle owns verification, installation, progress, and relaunch.
--- The command names the subscribed channel so Sparkle reads that channel's feed;
--- anything that is not a channel id never reaches Launch Services.
--- ==============================================================================

local helpers = require("tests.helpers")

-- A well-formed consent token: [adapters] update_consent_token_characters hex digits.
local TOKEN = string.rep("0123456789abcdef", 4)

--- Runs a callback while os.getenv reports one consent token value.
--- @param token string|nil Value of ERGOPTI_UPDATE_CONSENT_TOKEN.
--- @param callback function
local function with_consent_token(token, callback)
	local original = os.getenv
	os.getenv = function(name)
		if name == "ERGOPTI_UPDATE_CONSENT_TOKEN" then return token end
		return original(name)
	end
	local ok, failure = pcall(callback)
	os.getenv = original
	if not ok then error(failure, 0) end
end

local function load_subject(open_url, alert)
	local errors = {}
	local dialogs = {}
	local notifications = {}
	-- The release tag bound is a registry read; the logger double below cannot
	-- report a registry load.
	helpers.provide_timings()
	package.loaded["core.logger.engine.logger"] = {
		start = function() end,
		success = function() end,
		info = function() end,
		error = function(_tag, message) errors[#errors + 1] = message end,
	}
	package.loaded["core.ui.engine.dialog_util"] = {
		block_alert = alert or function(...) dialogs[#dialogs + 1] = { ... }; return "OK" end,
	}
	package.loaded["platform.focus.application_notifier"] = {
		send = function(...) notifications[#notifications + 1] = { ... }; return true end,
	}
	local subject = helpers.load_with_stubs("updater.adapters.update_launcher", {
		urlevent = { openURL = open_url },
	})
	return subject, errors, dialogs, notifications
end

helpers.describe("update_launcher: exact native updater command", function()
	helpers.it("sends exactly one channel check and reports success only for true", function()
		local seen = {}
		local subject, errors, dialogs = load_subject(function(url)
			seen[#seen + 1] = url
			return true
		end)

		helpers.assert_eq(subject.request_check("dev"), true)
		helpers.assert_eq(seen, { "ergoptiplus://updater/check/dev" },
			"the check must name the subscribed channel so Sparkle reads its feed")
		helpers.assert_eq(#errors, 0)
		helpers.assert_eq(#dialogs, 0)
	end)

	helpers.it("tells the launcher the channel of Sparkle's scheduled checks", function()
		local seen = {}
		local subject, errors, dialogs = load_subject(function(url)
			seen[#seen + 1] = url
			return true
		end)

		helpers.assert_eq(subject.select_channel("main"), true)
		helpers.assert_eq(seen, { "ergoptiplus://updater/channel/main" })
		helpers.assert_eq(#errors, 0)
		helpers.assert_eq(#dialogs, 0, "selecting a channel never opens a dialog")
	end)

	helpers.it("never sends a value that is not a channel id", function()
		local seen = {}
		local subject, errors, dialogs = load_subject(function(url)
			seen[#seen + 1] = url
			return true
		end)

		for _, value in ipairs({ "Dev", "dev/../check", "dev?x=1", "", false }) do
			helpers.assert_eq(subject.select_channel(value), false, tostring(value))
		end
		helpers.assert_eq(subject.request_check("dev check"), false)
		helpers.assert_eq(#seen, 0, "nothing may reach Launch Services")
		helpers.assert_eq(#dialogs, 1, "a refused check stays visible")
		helpers.assert_true(#errors >= 6)
	end)

	-- Field report 2026-12-20: the About row « Mettre à jour vers vX » sent a
	-- check, and Sparkle asked again. The install command names the release
	-- the user chose, so the launcher installs exactly it with no prompt.
	helpers.it("sends one install command naming the chosen release", function()
		local seen = {}
		local subject, errors, dialogs = load_subject(function(url)
			seen[#seen + 1] = url
			return true
		end)

		with_consent_token(TOKEN, function()
			helpers.assert_eq(subject.request_install("dev", "v1.2.1-dev.7"), true)
		end)
		-- The same command root as the check, so the scheme is spelled once here.
		subject.request_check("dev")
		local root, stripped = seen[2]:gsub("check/dev$", "")
		helpers.assert_eq(stripped, 1, "the check URL ends with its command")
		helpers.assert_eq(seen[1], root .. "install/dev/v1.2.1-dev.7/" .. TOKEN,
			"the install must name the channel, the exact release and this launch's consent token")
		helpers.assert_eq(#errors, 0)
		helpers.assert_eq(#dialogs, 0)
	end)

	helpers.it("never sends an install for a value that is not a release tag", function()
		local seen = {}
		local subject, _, dialogs = load_subject(function(url)
			seen[#seen + 1] = url
			return true
		end)

		with_consent_token(TOKEN, function()
			for _, tag in ipairs({ "1.2.1", "v", "vX", "v1/../check", "v1.2?x=1", "v1 2", "v1%2F", "", false,
				"v" .. string.rep("1", 64) }) do
				helpers.assert_eq(subject.request_install("dev", tag), false, tostring(tag))
			end
			helpers.assert_eq(subject.request_install("Dev", "v1.2.1"), false)
		end)
		helpers.assert_eq(#seen, 0, "nothing may reach Launch Services")
		helpers.assert_eq(#dialogs, 11, "every refused install stays visible")
	end)

	-- TODO of 2026-12-18: the launcher skips Sparkle's prompt only for an
	-- install carrying its token. Without a well-formed one the command would
	-- only ask again, so the adapter refuses it visibly instead.
	helpers.it("never sends an install without the launcher's consent token", function()
		local seen = {}
		local subject, errors, dialogs = load_subject(function(url)
			seen[#seen + 1] = url
			return true
		end)

		for _, token in ipairs({ false, "", TOKEN:sub(2), TOKEN .. "0", TOKEN:upper(), TOKEN:sub(2) .. "g" }) do
			with_consent_token(token or nil, function()
				helpers.assert_eq(subject.request_install("dev", "v1.2.1"), false, tostring(token))
			end)
		end
		helpers.assert_eq(#seen, 0, "nothing may reach Launch Services")
		helpers.assert_eq(#dialogs, 6, "every refused install stays visible")
		for _, message in ipairs(errors) do
			helpers.assert_eq(message:find(TOKEN:sub(2), 1, true), nil, "no token reaches the log")
		end
	end)

	helpers.it("refuses a syntactically valid channel absent from the registry", function()
		local sent = {}
		local subject, _, dialogs = load_subject(function(url) sent[#sent + 1] = url; return true end)
		helpers.assert_eq(subject.select_channel("unknown_channel"), false)
		helpers.assert_eq(subject.request_check("unknown_channel"), false)
		helpers.assert_eq(#sent, 0)
		helpers.assert_eq(#dialogs, 1)
	end)

	helpers.it("does not send a command when the channel registry is unavailable", function()
		helpers.with_stub_scope({ "updater.engine" }, function()
			package.loaded["updater.engine"] = { channels = function() error("registry unavailable") end }
			local sent = {}
			local subject, _, dialogs = load_subject(function(url) sent[#sent + 1] = url; return true end)
			helpers.assert_eq(subject.request_check("dev"), false)
			helpers.assert_eq(#sent, 0)
			helpers.assert_eq(#dialogs, 1)
		end)
	end)

	helpers.it("fails visibly when Hammerspoon refuses the URL", function()
		local subject, errors, dialogs = load_subject(function() return false end)

		helpers.assert_eq(subject.request_check("main"), false)
		helpers.assert_eq(#errors, 1)
		helpers.assert_eq(#dialogs, 1)
	end)

	helpers.it("contains a synchronous URL-handler exception and fails visibly", function()
		local subject, errors, dialogs = load_subject(function() error("launch failed") end)

		local ok, result = pcall(subject.request_check, "main")
		helpers.assert_true(ok, "the adapter must contain native boundary exceptions")
		helpers.assert_eq(result, false)
		helpers.assert_eq(#errors, 1)
		helpers.assert_eq(#dialogs, 1)
	end)

	helpers.it("surfaces an opaque native URL error without formatting it", function()
		local failure = setmetatable({}, { __tostring = function() error("cannot format") end })
		local subject, _, dialogs = load_subject(function() error(failure) end)
		local ok, result = pcall(subject.request_check, "dev")
		helpers.assert_true(ok)
		helpers.assert_eq(result, false)
		helpers.assert_eq(#dialogs, 1)
		local channel_ok, changed = pcall(subject.select_channel, "dev")
		helpers.assert_true(channel_ok)
		helpers.assert_eq(changed, false)
	end)

	helpers.it("falls back when the modal returns no button", function()
		for _, answer in ipairs({ false, "" }) do
			local subject, _, _, notifications = load_subject(function() return false end, function() return answer end)
			helpers.assert_eq(subject.request_check("main"), false)
			helpers.assert_eq(#notifications, 1, "a refused modal must not hide the check failure")
		end
		local subject, _, _, notifications = load_subject(function() return false end, function() return nil end)
		helpers.assert_eq(subject.request_check("main"), false)
		helpers.assert_eq(#notifications, 1, "a modal without a result must fall back")
	end)

	helpers.it("contains a failed fallback notification", function()
		for _, failure in ipairs({ "throw", "refuse" }) do
			local subject, errors = load_subject(function() return false end, function() error("dialog unavailable") end)
			package.loaded["platform.focus.application_notifier"].send = function()
				if failure == "throw" then error("notification unavailable") end
				return false
			end
			local ok, sent = pcall(subject.request_check, "main")
			helpers.assert_true(ok, "notification failure must not escape the adapter")
			helpers.assert_eq(sent, false)
			helpers.assert_eq(#errors, 2, "both the failed check and failed notification must be logged")
		end
	end)

	helpers.it("falls back to a notification when the modal boundary throws", function()
		local subject, _, _, notifications = load_subject(
			function() return false end,
			function() error("dialog unavailable") end
		)

		helpers.assert_eq(subject.request_check("main"), false)
		helpers.assert_eq(#notifications, 1)
	end)
end)

-- A refused check command used to tell the user that "the update installation
-- failed": nothing had been downloaded or installed, only the request to look
-- for an update never reached the launcher. Every surface of that failure must
-- name the check. The unit environment has no catalogue, so the stub echoes
-- the requested key; translation parity is the JS catalogue gates' job.
local CHECK_FAILED_KEY = "updater.check_request_failed"

--- Runs one refused check under an i18n double that echoes each key.
--- @param open_url function URL opener double.
--- @param alert function|nil Modal alert double.
--- @return table dialogs, table notifications
local function refuse_with_echoed_keys(open_url, alert)
	return helpers.with_fresh_modules({ "core.i18n.engine.i18n", "updater.adapters.update_launcher" }, function()
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		local subject, _, dialogs, notifications = load_subject(open_url, alert)
		helpers.assert_eq(subject.request_check(), false)
		return dialogs, notifications
	end)
end

helpers.describe("update_launcher: a refused check names the check", function()
	helpers.it("shows the check-failure text in the modal alert", function()
		local dialogs = refuse_with_echoed_keys(function() return false end)

		helpers.assert_eq(#dialogs, 1)
		helpers.assert_eq(dialogs[1][2], CHECK_FAILED_KEY)
	end)

	helpers.it("shows the check-failure text in the fallback notification", function()
		local _, notifications = refuse_with_echoed_keys(
			function() error("launch failed") end,
			function() error("dialog unavailable") end
		)

		helpers.assert_eq(#notifications, 1)
		helpers.assert_eq(notifications[1][2].body, CHECK_FAILED_KEY)
	end)
end)
