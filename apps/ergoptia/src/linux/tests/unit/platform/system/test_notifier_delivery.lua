--- tests/unit/platform/system/test_notifier_delivery.lua

--- ==============================================================================
--- MODULE: What notify-send Is Asked, And What The Log Keeps
--- DESCRIPTION:
--- The exact argument vector of a notice for each level and option, the native
--- admission checked at the moment of the effect, and the fallback log: a
--- notice the desktop could not show is written there once, unless it is
--- private.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.system_session")
local Shell = require("core.process.adapters.shell_runner")
local Timings = require("core.timing.engine.timings")
local APP = require("core.text._generated.identifiers").app.display_name

local TTL = string.format("--expire-time=%d", Timings.ms("ui", "notification_ttl_ms"))

--- Runs a body over a private notifier and a scripted notify-send.
--- @param machine table { absent = boolean, refusal = string|nil, result = table|nil }
--- @param body function (notifier, runs, log): runs hold { executable, args, options }.
local function with_notifier(machine, body)
	local notifier, log = Session.load_with_log("platform.system.notifier")
	local runs = {}
	Shell._set_async_runner(function(executable, args, options, callback)
		runs[#runs + 1] = { executable = executable, args = args, options = options }
		if machine.refusal then return nil, machine.refusal end
		callback(machine.result or { ok = true, code = 0 })
		return { cancel = function() return true end, on_settled = function() return true end }
	end)
	local ok, failure = pcall(Session.with_programs, machine.absent and {} or { "notify-send" }, function() end, function()
		body(notifier, runs, log)
	end)
	Shell._reset_async_runner()
	if not ok then error(failure, 0) end
end

--- The whole argument vector of a notice.
local function argv(urgency, title, message, expiry, hint)
	local out = { "--app-name=" .. APP, "--urgency=" .. urgency, expiry or TTL }
	if hint then out[#out + 1] = hint end
	for _, word in ipairs({ "--", title, message }) do out[#out + 1] = word end
	return out
end

helpers.describe("notifier delivery: the argument vector", function()
	helpers.it("shows each level with its urgency and its sign, under a deadline", function()
		local cases = {
			{ level = "info", urgency = "low", title = "Mise à jour" },
			{ level = "success", urgency = "low", title = "Mise à jour" },
			{ level = "warning", urgency = "normal", title = "⚠ Mise à jour" },
			{ level = "error", urgency = "normal", title = "✖ Mise à jour" },
		}
		for _, case in ipairs(cases) do
			with_notifier({}, function(notifier, runs, log)
				helpers.assert_eq(notifier.send("texte", { level = case.level, title = "Mise à jour" }), true)
				helpers.assert_eq(runs[1], { executable = "notify-send", args = argv(case.urgency, case.title, "texte"),
					options = { timeout_ms = Timings.ms("ui", "notification_send_timeout_ms") } }, "level " .. case.level)
				helpers.assert_eq(#log, 0, "a shown notice leaves no line")
			end)
		end
	end)

	helpers.it("falls back to the application's name and to the info level", function()
		local cases = { { opts = nil }, { opts = "no table" }, { opts = {} }, { opts = { title = "" } }, { opts = { title = 3, level = 3 } } }
		for index, case in ipairs(cases) do
			with_notifier({}, function(notifier, runs, log)
				helpers.assert_eq(notifier.send("texte", case.opts), true)
				helpers.assert_eq(runs[1].args, argv("low", APP, "texte"), "options " .. index)
				helpers.assert_eq(#log, 0, "a level left out is no unknown level")
			end)
		end
	end)

	helpers.it("shows an unknown level as info and says so", function()
		with_notifier({}, function(notifier, runs, log)
			helpers.assert_eq(notifier.send("texte", { level = "critical", title = "Titre" }), true)
			helpers.assert_eq(runs[1].args, argv("low", "Titre", "texte"))
			helpers.assert_eq(log.levels(), "warn")
			local sign
			notifier._send_application(function(title, prefix) sign = prefix; return title end, "texte", { level = "critical", title = "Titre" })
			helpers.assert_eq(sign, "", "an application notice gets the sign of info too")
			helpers.assert_eq(log[1].tag, "platform.system.notifier", "the line names its module")
		end)
	end)

	helpers.it("keeps a notice until closed, or out of the history, only when asked", function()
		with_notifier({}, function(notifier, runs)
			notifier.send("texte", { persistent = true })
			notifier.send("texte", { transient = true })
			notifier.send("texte", { persistent = "yes", transient = "yes" })
			helpers.assert_eq(runs[1].args, argv("low", APP, "texte", "--expire-time=0"))
			helpers.assert_eq(runs[2].args, argv("low", APP, "texte", nil, "--hint=int:transient:1"))
			helpers.assert_eq(runs[3].args, argv("low", APP, "texte"), "only true asks for them")
		end)
	end)

	helpers.it("refuses a notice with no text, with an error in the log", function()
		for _, message in ipairs({ "", 12, false }) do
			with_notifier({}, function(notifier, runs, log)
				helpers.assert_eq(notifier.send(message), false)
				helpers.assert_eq(#runs, 0)
				helpers.assert_eq(log.levels(), "error")
			end)
		end
	end)
end)

helpers.describe("notifier delivery: the fallback log", function()
	helpers.it("probes for notify-send once and reports its absence once", function()
		with_notifier({ absent = true }, function(notifier, runs, log)
			helpers.assert_eq(notifier.send("premier"), false)
			helpers.assert_eq(notifier.send("second", { title = "Titre" }), false)
			helpers.assert_eq(#runs, 0)
			helpers.assert_eq(log.levels(), "warn,info,info", "one warning, and each notice kept")
			helpers.assert_eq(log[2].text, "[notification] " .. APP .. ": premier")
			helpers.assert_eq(log[3].text, "[notification] Titre: second")
		end)
		with_notifier({}, function(notifier, runs)
			notifier.send("premier")
			Session.with_programs({}, function() end, function() notifier.send("second") end)
			helpers.assert_eq(#runs, 2, "a notify-send found once is not looked for at each notice")
		end)
	end)

	helpers.it("keeps a notice that notify-send could not show, with why", function()
		local failures = {
			{ machine = { result = { ok = false, code = 4 } }, sent = true, why = "exit code 4" },
			{ machine = { result = { ok = false, error = "timeout" } }, sent = true, why = "timeout" },
			{ machine = { refusal = "spawn failed" }, sent = false, why = "spawn failed" },
		}
		for _, failure in ipairs(failures) do
			with_notifier(failure.machine, function(notifier, _, log)
				helpers.assert_eq(notifier.send("texte", { title = "Titre" }), failure.sent, failure.why)
				helpers.assert_eq(log.levels(), "error,info", failure.why)
				helpers.assert_contains(log[1].text, failure.why, "the error names the cause")
				helpers.assert_eq(log[2].text, "[notification] Titre: texte")
			end)
			with_notifier(failure.machine, function(notifier, _, log)
				notifier.send("texte secret", { title = "Titre secret", private = true })
				helpers.assert_eq(log.levels(), "error,info", failure.why)
				helpers.assert_contains(log[2].text, failure.why, "a private notice leaves only the cause")
				helpers.assert_eq(log[2].text:find("secret", 1, true), nil, "never its words")
			end)
		end
		with_notifier({ absent = true }, function(notifier, _, log)
			notifier.send("texte secret", { private = true })
			helpers.assert_contains(log[2].text, "notify-send is not installed")
		end)
	end)
end)

helpers.describe("notifier delivery: owned and application notices", function()
	helpers.it("sends an owned notice only while its owner still admits it", function()
		with_notifier({}, function(notifier, runs)
			helpers.assert_eq(notifier.send_owned("texte", { title = "Titre" }, function() return true end), true)
			helpers.assert_eq(runs[1].args, argv("low", "Titre", "texte"))
			helpers.assert_eq(notifier.send_owned("texte", nil, function() return false end), false, "a retired owner")
			helpers.assert_eq(notifier.send_owned("texte", nil, function() return 1 end), false, "only true admits")
			helpers.assert_eq(notifier.send_owned("texte", nil, function() error("gone") end), false, "an owner that raises")
			helpers.assert_eq(notifier.send_owned("texte", nil, nil), false, "no owner")
			helpers.assert_eq(#runs, 1, "a refused notice never starts notify-send")
		end)
	end)

	helpers.it("lets the application's caption compose the title, shown and logged", function()
		local asked = {}
		local function caption(title, sign)
			asked[#asked + 1] = { title = title, sign = sign }
			return "App / " .. sign .. tostring(title)
		end
		with_notifier({}, function(notifier, runs)
			helpers.assert_eq(notifier._send_application(caption, "texte", { title = "Titre", level = "error" }), true)
			helpers.assert_eq(notifier._send_application_owned(caption, "texte", { level = "info" }, function() return true end), true)
			helpers.assert_eq(notifier._send_application_owned(caption, "texte", {}, function() return false end), false)
			helpers.assert_eq(notifier._send_application_owned(caption, "texte", {}, nil), false, "no owner")
			helpers.assert_eq(#runs, 2)
			helpers.assert_eq(runs[1].args, argv("normal", "App / ✖ Titre", "texte"))
			helpers.assert_eq(runs[2].args, argv("low", "App / nil", "texte"))
			helpers.assert_eq(asked[1], { title = "Titre", sign = "✖ " })
		end)
		with_notifier({ absent = true }, function(notifier, _, log)
			notifier._send_application(caption, "texte", { title = "Titre" })
			helpers.assert_eq(log[2].text, "[notification] App / Titre: texte", "the log shows the composed title")
		end)
	end)

	helpers.it("needs a caption to compose an application's title", function()
		with_notifier({}, function(notifier)
			for _, method in ipairs({ "_send_application", "_send_application_owned" }) do
				local refusal = helpers.assert_throws(function()
					notifier[method](nil, "texte", {}, function() return true end)
				end, method .. " without a caption")
				helpers.assert_contains(tostring(refusal), "application caption callback is required")
			end
		end)
	end)
end)
