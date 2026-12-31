--- tests/unit/updater/engine/test_update_launcher_commands.lua

--- ==============================================================================
--- MODULE: Native Update Launcher Commands (macOS)
--- DESCRIPTION:
--- The launcher receives only exact commands built from registry channels,
--- release tags and this launch's consent token. A refused command is shown to
--- the user by a dialog, else a notification, and the token never reaches a log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.unit.updater.engine.updater_log_fixture")

-- The command scheme kept the slug of the former bundle identifier.
local SCHEME = require("core.text._generated.identifiers").macos_former.launcher_bundle_id:match("^com%.(%a+)%.app$")
local ROOT = SCHEME .. "://updater/"
local TOKEN_ENV = require("core.text._generated.identifiers").macos_host.update_consent_token_env

--- A count of the shared timing registry's adapters section.
local function count(name)
	return require("core.timing.engine.timings").count("adapters", name)
end

--- Loads a fresh adapter over recording ports.
--- @param ports table { answer, open_raises, dialog, notify, token }.
--- @param case function fn(Launcher, world, lines).
local function with_launcher(ports, case)
	Log.with_recorded_log({ "updater.adapters.update_launcher", "core.ui.engine.dialog_util",
		"core.i18n.engine.i18n", "platform.focus.application_notifier", "updater.engine",
		"diagnostics.engine.reports.error_description" }, function(lines)
		local world = { opened = {}, dialogs = {}, notices = {} }
		package.loaded["core.ui.engine.dialog_util"] = { block_alert = function(...)
			world.dialogs[#world.dialogs + 1] = { ... }
			if ports.dialog == "raise" then error("no window server") end
			if ports.dialog == nil then return "button.ok" end
			return ports.dialog
		end }
		package.loaded["core.i18n.engine.i18n"] = { get = function(key) return key end }
		package.loaded["platform.focus.application_notifier"] = { send = function(title, options)
			world.notices[#world.notices + 1] = { title, options }
			if ports.notify == "raise" then error("no notification center") end
			if ports.notify == nil then return true end
			return ports.notify
		end }
		package.loaded["diagnostics.engine.reports.error_description"] = {
			describe = function() return "described failure" end,
		}
		package.loaded["updater.engine"] = { channels = function()
			return { channel = function(id)
				-- "dev/x" stands for a registry entry that is no URL-safe id.
				if id == "main" or id == "dev" or id == "beta_2" or id == "dev/x" then return { id = id } end
				if id == "text" then return "not an entry" end
				if id == "explode" then error("registry gone") end
				return nil
			end }
		end }
		local real_getenv = os.getenv
		os.getenv = function(name)
			if name == TOKEN_ENV then return ports.token end
			return real_getenv(name)
		end
		local ok, err = xpcall(function()
			local Launcher = helpers.load_with_stubs("updater.adapters.update_launcher", { urlevent = {
				openURL = function(url)
					world.opened[#world.opened + 1] = url
					if ports.open_raises then error("Launch Services is gone") end
					if ports.answer == nil then return true end
					return ports.answer
				end,
			} })
			case(Launcher, world, lines)
		end, debug.traceback)
		os.getenv = real_getenv
		if not ok then error(err, 0) end
	end)
end

--- A well-formed consent token.
local function token() return string.rep("a1", count("update_consent_token_characters") / 2) end

helpers.describe("launcher commands: the exact URLs", function()
	helpers.it("sends check, channel and install commands and logs each success", function()
		with_launcher({ token = token() }, function(Launcher, world, lines)
			helpers.assert_eq(Launcher.request_check("dev"), true)
			helpers.assert_eq(Launcher.select_channel("beta_2"), true)
			helpers.assert_eq(Launcher.request_install("main", "v1.2.1-dev.7"), true)
			helpers.assert_eq(world.opened, { ROOT .. "check/dev", ROOT .. "channel/beta_2",
				ROOT .. "install/main/v1.2.1-dev.7/" .. token() })
			helpers.assert_eq(Log.texts(lines, "start"), { "Requesting a native Sparkle update check (channel=dev).",
				"Requesting a native Sparkle install of v1.2.1-dev.7 (channel=main)." })
			helpers.assert_eq(Log.texts(lines, "success"), { "Native Sparkle update check requested.",
				"Native Sparkle install of v1.2.1-dev.7 requested." })
			helpers.assert_eq(Log.texts(lines, "info"), { "Launcher update channel set to 'beta_2'." })
			helpers.assert_eq(lines[1].tag, "update_launcher")
			for _, line in ipairs(lines) do
				helpers.assert_eq(line.text:find(token(), 1, true), nil, "the token is a credential")
			end
			helpers.assert_eq(#world.dialogs, 0)
		end)
	end)

	for label, channel in pairs({ uppercase = "Dev", digit_first = "1dev", dash = "de-v", path = "dev/x",
		unknown = "nightly", not_an_entry = "text", registry_error = "explode", missing = false, number = 7 }) do
		helpers.it("refuses a channel that is no registry id (" .. label .. ")", function()
			with_launcher({ token = token() }, function(Launcher, world, lines)
				helpers.assert_eq(Launcher.request_check(channel or nil), false)
				helpers.assert_eq(Launcher.select_channel(channel or nil), false)
				helpers.assert_eq(Launcher.request_install(channel or nil, "v1.0.0"), false)
				helpers.assert_eq(world.opened, {})
				local errors = Log.texts(lines, "error")
				helpers.assert_eq(errors[1], "Native Sparkle update command failed: the channel is not a registry id.")
				helpers.assert_eq(errors[2], "Refused to send a channel that is not a registry id to the launcher.")
				helpers.assert_eq(errors[3], errors[1])
				helpers.assert_eq(#world.dialogs, 2, "a refused request is shown, a refused selection only logged")
			end)
		end)
	end

	helpers.it("accepts a release tag up to the shared length and no other shape", function()
		with_launcher({ token = token() }, function(Launcher, world, lines)
			local longest = "v1" .. string.rep("a", count("release_tag_characters") - 2)
			helpers.assert_eq(Launcher.request_install("main", longest), true)
			for _, tag in ipairs({ longest .. "a", "1.0.0", "v", "va1", "v1/../x", "v1 0", "xv1", "v1+2" }) do
				helpers.assert_eq(Launcher.request_install("main", tag), false, tag)
			end
			helpers.assert_eq(Launcher.request_install("main", nil), false)
			helpers.assert_eq(Launcher.request_install("main", 12), false)
			helpers.assert_eq(#world.opened, 1)
			helpers.assert_eq(Log.texts(lines, "error")[1],
				"Native Sparkle update command failed: the tag is not a release tag.")
		end)
	end)

	for label, value in pairs({ absent = false, short = "ab", long = "extra", uppercase = "upper",
		not_hex = "not_hex", leading = "leading" }) do
		helpers.it("asks for no install without the launch's consent token (" .. label .. ")", function()
			local good = token()
			local values = { short = good:sub(2), long = good .. "a", uppercase = good:upper(),
				not_hex = good:sub(2) .. "g", leading = "g" .. good:sub(2) }
			with_launcher({ token = value and values[label] or nil }, function(Launcher, world, lines)
				helpers.assert_eq(Launcher.request_install("main", "v1.0.0"), false)
				helpers.assert_eq(world.opened, {})
				helpers.assert_eq(Log.texts(lines, "error")[1],
					"Native Sparkle update command failed: the launcher gave no update consent token.")
			end)
		end)
	end
end)

helpers.describe("launcher commands: a refusal is never silent", function()
	for _, case in ipairs({ { answer = false, reason = "Launch Services refused the URL" },
		{ answer = "yes", reason = "Launch Services refused the URL" },
		{ open_raises = true, reason = "described failure" } }) do
		helpers.it("reports why Launch Services did not take the URL (" .. tostring(case.answer) .. ")", function()
			with_launcher(case, function(Launcher, world, lines)
				helpers.assert_eq(Launcher.request_check("main"), false)
				helpers.assert_eq(Launcher.select_channel("main"), false)
				helpers.assert_eq(Launcher.open_page("https://example.test/page"), false)
				helpers.assert_eq(Log.texts(lines, "error"), {
					"Native Sparkle update command failed: " .. case.reason .. ".",
					"The launcher did not receive the update channel 'main': " .. case.reason .. ".",
					"The page https://example.test/page could not be opened: " .. case.reason .. ".",
				})
				helpers.assert_eq(world.dialogs, { { "common.error_title", "updater.check_request_failed", "button.ok" } })
				helpers.assert_eq(#world.notices, 0, "an answered dialog needs no notification")
				helpers.assert_eq(#Log.texts(lines, "success"), 0)
			end)
		end)
	end

	for _, dialog in ipairs({ "raise", "", false }) do
		helpers.it("notifies when the dialog gives no answer (" .. tostring(dialog) .. ")", function()
			with_launcher({ answer = false, dialog = dialog }, function(Launcher, world, lines)
				Launcher.request_check("main")
				helpers.assert_eq(world.notices,
					{ { "common.error_title", { body = "updater.check_request_failed", kind = "error" } } })
				helpers.assert_eq(#Log.texts(lines, "error"), 1, "a delivered notification is no further failure")
			end)
		end)
	end

	for _, notify in ipairs({ "raise", false }) do
		helpers.it("logs when neither the dialog nor the notification shows (" .. tostring(notify) .. ")", function()
			with_launcher({ answer = false, dialog = "raise", notify = notify }, function(Launcher, _, lines)
				helpers.assert_eq(Launcher.request_check("main"), false)
				helpers.assert_eq(Log.texts(lines, "error")[2],
					"The update-check failure notification could not be delivered.")
			end)
		end)
	end

	helpers.it("opens a repository page without a word when it succeeds", function()
		with_launcher({}, function(Launcher, world, lines)
			helpers.assert_eq(Launcher.open_page("https://example.test/page"), true)
			helpers.assert_eq(world.opened, { "https://example.test/page" })
			helpers.assert_eq(#lines, 0)
		end)
	end)
end)
