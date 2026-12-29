--- tests/unit/updater/engine/check/test_check_session_edges.lua

--- ==============================================================================
--- MODULE: Update Check Window Session Edges
--- DESCRIPTION:
--- The window shows the answer of its own check only, acts on the release it
--- shows, and says in the log what it refused or could not show.
--- ==============================================================================

local helpers = require("tests.helpers")
local CheckSession = helpers.load_module("updater.engine.check_session")
local CheckResult = require("updater.engine.check_result")

local REPOSITORY = { owner = "o", repo = "r" }
local LINK = "https://github.com/o/r/releases/tag/v2"
local OTHERS = { { channel = "dev" } }

local function available(extra)
	local answer = { state = "available", channel = "main", current = "v1", latest = "v2", others = OTHERS,
		release = '{"body":"notes"}' }
	for key, value in pairs(extra or {}) do answer[key] = value end
	return answer
end

--- A window over ports that record what they were asked.
local function window(overrides)
	local w = { pushed = {}, logs = {}, calls = {}, answers = {} }
	local function called(name, result)
		return function(value) w.calls[#w.calls + 1] = { name, value }; return result end
	end
	local ports = {
		push = function(message) w.pushed[#w.pushed + 1] = message; return true end,
		check = function(_, answer) w.answers[#w.answers + 1] = answer; return true end,
		channel = function() return "main" end,
		current = function() return "v1" end,
		set_channel = called("set_channel", true),
		install = called("install", true),
		open_changelog = called("open_changelog", true),
		report = function(_, complete) w.complete = complete end,
		open_log = called("open_log", true),
		repository = function() return REPOSITORY end,
		open_url = called("open_url", true),
		close = called("close"),
		log_path = function() return "/logs/today.log" end,
		log = function(level, message, ...) w.logs[#w.logs + 1] = level .. " " .. string.format(message, ...) end,
	}
	for name, port in pairs(overrides or {}) do ports[name] = port end
	w.session = CheckSession.new(ports)
	w.ports = ports
	function w.answer(value) w.session.start(); w.answers[#w.answers](value) end
	function w.ack() return w.pushed[#w.pushed] end
	function w.errors() return select(2, ("\n" .. table.concat(w.logs, "\n")):gsub("\nerror ", "")) end
	function w.said(text) return table.concat(w.logs, "\n"):find(text, 1, true) ~= nil end
	return w
end

local function ack(action, ok, missing)
	return { type = "action", action = action, ok = ok, missing = missing == true }
end

helpers.describe("update window construction", function()
	helpers.it("(update-window) refuses a missing port, naming it, at the caller", function()
		local ports = window().ports
		for name in pairs(ports) do
			local given = {}
			for other, port in pairs(ports) do given[other] = port end
			given[name] = 7
			local function call() CheckSession.new(given) end
			local ok, reason = pcall(call)
			helpers.assert_eq(ok, false, name)
			helpers.assert_contains(reason, ":" .. debug.getinfo(call, "S").linedefined
				.. ": an update-check session needs its '" .. name .. "' port")
		end
		local function call() CheckSession.new(nil) end
		local ok, reason = pcall(call)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(reason, ":" .. debug.getinfo(call, "S").linedefined .. ": an update-check session needs its ports")
	end)
end)

helpers.describe("update window check", function()
	helpers.it("(update-window) shows checking, then the answer with its notes", function()
		local w = window()
		helpers.assert_nil(w.session.message())
		helpers.assert_eq(w.session.start(), true)
		local checking = { type = "state", state = "checking", channel = "main", current = "v1", others = {} }
		helpers.assert_eq({ w.pushed[1], w.session.message() }, { checking, checking })
		helpers.assert_nil(w.session.result())
		local answer = available()
		w.answers[1](answer)
		helpers.assert_eq(w.pushed[2], { type = "state", state = "available", channel = "main", current = "v1",
			latest = "v2", others = OTHERS, notes = { body = "notes", owner = "o", repo = "r" } })
		helpers.assert_eq(w.session.result(), answer)
		helpers.assert_true(w.said("info Update check window: available (channel main)."))
		w.session.on_message("ready")
		helpers.assert_eq({ #w.pushed, w.pushed[3] }, { 3, w.pushed[2] })
		w.session.on_message({ action = "whats_new" })
		helpers.assert_eq(w.errors(), 0)
		w.session.start()
		helpers.assert_nil(w.session.result())
		local quiet = window()
		quiet.session.on_message("ready")
		helpers.assert_eq(#quiet.pushed, 0)
	end)

	helpers.it("(update-window) shows no notes without a release or a repository identity", function()
		for _, repository in ipairs({ function() error("unreadable") end, function() return "o/r" end,
			function() return { owner = 7, repo = "r" } end, function() return { owner = "o" } end }) do
			local w = window({ repository = repository })
			w.answer(available())
			helpers.assert_nil(w.ack().notes)
			helpers.assert_true(w.said("error The repository identity is unavailable"))
		end
		local w = window()
		w.answer(available({ release = false, check_only = true, withheld = { tag = "v3" } }))
		helpers.assert_eq({ w.ack().notes, w.ack().check_only, w.ack().withheld }, { nil, true, { tag = "v3" } })
		w.answer({ state = "up_to_date", channel = "main", current = "v1", release = "{}", check_only = true })
		helpers.assert_eq({ w.ack().notes, w.ack().check_only, w.ack().others }, { nil, nil, {} })
		helpers.assert_nil(w.ack().reason_key)
		helpers.assert_nil(w.ack().log_path)
	end)

	helpers.it("(update-window) a failure shows only a known reason, and today's log for an app error", function()
		local w = window()
		w.answer({ state = "error", reason_key = "updater.parse_failed" })
		helpers.assert_eq({ w.ack().reason_key, w.ack().log_path }, { "updater.parse_failed", "/logs/today.log" })
		w.answer({ state = "offline", reason_key = "nonsense" })
		helpers.assert_eq({ w.ack().reason_key, w.ack().log_path }, { "update_check.error_unexpected", nil })
		helpers.assert_true(w.said("error Refused the update-check failure key 'nonsense'."))
		for _, log_path in ipairs({ function() error("no folder") end, function() return nil end }) do
			local broken = window({ log_path = log_path })
			broken.answer({ state = "error", reason_key = "updater.parse_failed" })
			helpers.assert_eq(broken.ack().log_path, "")
			helpers.assert_true(broken.said("error Today's log path is unavailable"))
		end
	end)

end)

helpers.describe("update window failed checks", function()
	helpers.it("(update-window) an answer without a known phase is an app error of the same check", function()
		for _, odd in ipairs({ 7, { state = "maybe" } }) do
			local w = window()
			w.answer(odd or nil)
			helpers.assert_eq({ w.ack().state, w.ack().reason_key, w.ack().channel, w.ack().current },
				{ "error", "update_check.error_unexpected", "main", "v1" })
			helpers.assert_true(w.said("error The update check answered without a known phase."))
			helpers.assert_eq(w.session.result().detail, "the check answered without a known phase")
		end
	end)

	helpers.it("(update-window) a check that was not dispatched fails the window", function()
		for _, check in ipairs({ function() return false end, function() error("no transport") end }) do
			local w = window({ check = check })
			helpers.assert_eq(w.session.start(), false)
			helpers.assert_eq(w.ack().state, "error")
			local detail = w.session.result().detail
			helpers.assert_true(detail == "the check was not dispatched" or detail:find("no transport", 1, true) ~= nil, detail)
		end
		local refused = window({ check = function() return false end })
		refused.session.start()
		helpers.assert_eq(refused.session.result().detail, "the check was not dispatched")
		local answered
		local w = window({ check = function(_, answer)
			answer(available())
			answered = true
			return false
		end })
		helpers.assert_eq({ w.session.start(), answered, w.session.result().state }, { false, true, "available" })
	end)

end)

helpers.describe("update window lifetime", function()
	helpers.it("(update-window) a late answer of an older check or a closed window changes nothing", function()
		local w = window()
		w.session.start()
		w.session.start()
		w.answers[1](available())
		helpers.assert_nil(w.session.result())
		helpers.assert_true(w.said("debug Discarded the answer of a superseded update check."))
		w.session.retire()
		local shown = #w.pushed
		w.answers[2](available())
		w.session.on_message("ready")
		w.session.on_message({ action = "close" })
		helpers.assert_eq({ w.session.start(), #w.pushed, #w.calls, w.session.result() }, { false, shown, 0 })
		helpers.assert_true(w.said("warn Refused to start a check in a retired update-check session."))
		helpers.assert_true(w.said("warn Refused a message for a retired update-check session."))
	end)

	helpers.it("(update-window) a page that cannot be written to is logged", function()
		for _, push in ipairs({ function() return false end, function() error("closed") end }) do
			local w = window({ push = push })
			w.answer(available())
			w.session.on_message({ action = "whats_new" })
			helpers.assert_true(w.said("error The update-check window could not be updated"))
			helpers.assert_true(w.said("error The update-check action result could not be shown"))
		end
	end)
end)

helpers.describe("update window actions", function()
	local function acting(overrides, answer)
		local w = window(overrides)
		w.answer(answer or available())
		return w
	end

	helpers.it("(update-action) refuses what is not one of its actions, or not of its phase", function()
		local w = acting()
		local shown = #w.pushed
		for _, message in ipairs({ 7, "close", {}, { action = 7 }, { action = "delete" } }) do
			w.session.on_message(message)
		end
		helpers.assert_eq({ #w.pushed, #w.calls }, { shown, 0 })
		helpers.assert_true(w.said("warn Refused an update-check window message"))
		w.session.on_message({ action = "open_log" })
		helpers.assert_eq(w.ack(), ack("open_log", false))
		helpers.assert_true(w.said("warn Refused the update-check action 'open_log' outside the 'error' phase."))
	end)

	helpers.it("(update-action) installs the shown release and closes, or says it could not", function()
		local w = acting()
		w.session.on_message({ action = "update" })
		helpers.assert_eq({ w.calls[1][1], w.calls[1][2].latest, w.calls[2][1] }, { "install", "v2", "close" })
		helpers.assert_true(w.said("info Update check window action: update."))
		for _, install in ipairs({ function() return false end, function() return "yes" end }) do
			local refused = acting({ install = install })
			refused.session.on_message({ action = "update" })
			helpers.assert_eq({ refused.ack(), #refused.calls }, { ack("update", false), 0 })
		end
		local raising = acting({ install = function() error("disk full") end })
		raising.session.on_message({ action = "update" })
		helpers.assert_eq(raising.ack(), ack("update", false))
		helpers.assert_true(raising.said("error The update-check action 'update' failed:"))
	end)

	helpers.it("(update-action) opens the release notes of the channel and only its repository's links", function()
		local w = acting()
		w.session.on_message({ action = "whats_new" })
		helpers.assert_eq({ w.calls[1], w.ack() }, { { "open_changelog", "main" }, ack("whats_new", true) })
		w.session.on_message({ action = "open_url", url = LINK })
		helpers.assert_eq({ w.calls[2], w.ack() }, { { "open_url", LINK }, ack("open_url", true) })
		w.session.on_message({ action = "open_url", url = "https://github.com/o/other/x" })
		helpers.assert_eq({ #w.calls, w.ack() }, { 2, ack("open_url", false) })
		helpers.assert_true(w.said("warn Refused a release-notes link outside the repository."))
		local without = acting({ repository = function() return nil end })
		without.session.on_message({ action = "open_url", url = LINK })
		helpers.assert_eq({ #without.calls, without.ack() }, { 0, ack("open_url", false) })
		for _, name in ipairs({ "open_changelog", "open_url" }) do
			local refused = acting({ [name] = function() return false end })
			local action = name == "open_url" and "open_url" or "whats_new"
			refused.session.on_message({ action = action, url = LINK })
			helpers.assert_eq(refused.ack(), ack(action, false))
		end
	end)

	helpers.it("(update-action) switches only to a channel the answer listed, and checks it", function()
		local w = acting()
		w.session.on_message({ action = "switch_channel", channel = "nightly" })
		helpers.assert_eq({ #w.calls, w.ack() }, { 0, ack("switch_channel", false) })
		helpers.assert_true(w.said("warn Refused a switch to 'nightly': the last answer did not list it."))
		w.session.on_message({ action = "switch_channel", channel = "dev" })
		helpers.assert_eq({ w.calls[1], #w.answers, w.ack().state }, { { "set_channel", "dev" }, 2, "checking" })
		local refused = acting({ set_channel = function() return false end })
		refused.session.on_message({ action = "switch_channel", channel = "dev" })
		helpers.assert_eq({ #refused.answers, refused.ack() }, { 1, ack("switch_channel", false) })
		local checking = window()
		checking.session.start()
		checking.session.on_message({ action = "switch_channel", channel = "dev" })
		helpers.assert_eq(checking.ack(), ack("switch_channel", false))
	end)

	helpers.it("(update-action) opens today's log, saying when there is none", function()
		local w = acting({ open_log = function() return false, true end }, { state = "error", reason_key = "updater.parse_failed" })
		w.session.on_message({ action = "open_log" })
		helpers.assert_eq(w.ack(), ack("open_log", false, true))
		w.session.on_message({ action = "close" })
		helpers.assert_eq(w.calls[1][1], "close")
	end)
end)

local ERROR = { state = "error", reason_key = "updater.parse_failed" }

local function reporting(report)
	local w = window({ report = report })
	w.answer(ERROR)
	w.session.on_message({ action = "report" })
	return w
end

--- A report port holding its request: it records cancellations.
local function held()
	local port = { cancels = 0 }
	function port.report(result, complete, current)
		port.result, port.complete, port.current = result, complete, current
		return { cancel = function() port.cancels = port.cancels + 1 end }
	end
	return port
end

helpers.describe("update window report", function()
	helpers.it("(update-report) acknowledges the outcome once, when it arrives", function()
		local port = held()
		local w = reporting(port.report)
		helpers.assert_eq({ port.result, port.current(), w.ack().state }, { ERROR, true, "error" })
		port.complete(true)
		helpers.assert_eq(w.ack(), ack("report", true))
		local shown = #w.pushed
		port.complete(false)
		helpers.assert_eq({ #w.pushed, port.cancels, w.errors() }, { shown, 0, 0 })
		w.session.retire()
		helpers.assert_eq({ port.cancels, w.errors() }, { 1, 0 })
	end)

	helpers.it("(update-report) is canceled and silenced by what replaces it", function()
		for _, replace in ipairs({ function(w) w.session.start() end, function(w) w.session.retire() end,
			function(w) w.session.on_message({ action = "close" }) end }) do
			local port = held()
			local w = reporting(port.report)
			replace(w)
			local shown = #w.pushed
			port.complete(true)
			helpers.assert_eq({ port.cancels, port.current(), #w.pushed }, { 1, false, shown })
		end
		local w = reporting(function() return { cancel = function() error("gone") end } end)
		w.session.retire()
		helpers.assert_true(w.said("error The report request could not be canceled:"))
	end)

	helpers.it("(update-report) a port that cannot dispatch is a failed report", function()
		for _, report in ipairs({ function() return nil, "no transport" end, function() error("no transport") end,
			function() return {} end, function() return "handle" end }) do
			local w = reporting(report)
			helpers.assert_eq(w.ack(), ack("report", false))
			helpers.assert_true(w.said("error The report could not be dispatched:"))
		end
		helpers.assert_true(reporting(function() return nil, "no transport" end).said("no transport"))
	end)

	helpers.it("(update-report) a port that completes at once has its handle released then", function()
		local cancels = 0
		local w = reporting(function(_, complete)
			complete(true)
			return { cancel = function() cancels = cancels + 1 end }
		end)
		helpers.assert_eq({ w.ack(), cancels }, { ack("report", true), 1 })
		w.session.retire()
		helpers.assert_eq({ cancels, w.errors() }, { 1, 0 })
		local raised = reporting(function(_, complete) complete(true); error("after") end)
		helpers.assert_eq(raised.ack(), ack("report", true))
		helpers.assert_true(raised.said("error The completed report port failed:"))
	end)

end)

helpers.describe("update window replaced while reporting", function()
	helpers.it("(update-report) a cancellation that replaces the window wins over what asked for it", function()
		for _, case in ipairs({ { "start", "start" }, { "start", "retire" }, { "answer", "start" }, { "answer", "retire" },
			{ "action", "start" }, { "action", "retire" } }) do
			local w
			w = window({ report = function()
				return { cancel = function() w.session[case[2]]() end }
			end })
			w.answer(ERROR)
			w.session.on_message({ action = "report" })
			local checks, shown = #w.answers, #w.pushed
			if case[1] == "start" then
				helpers.assert_eq(w.session.start(), false, case[2])
			elseif case[1] == "answer" then
				w.answers[1](available())
			else
				w.session.on_message({ action = "open_log" })
			end
			local restarted = case[2] == "start" and 1 or 0
			helpers.assert_eq({ #w.answers - checks, #w.pushed - shown, #w.calls }, { restarted, restarted, 0 },
				case[1] .. " then " .. case[2])
		end
	end)

	helpers.it("(update-window) a window closed while its answer is prepared shows nothing", function()
		local w
		w = window({ repository = function() w.session.retire(); return REPOSITORY end })
		w.answer(available())
		helpers.assert_eq(#w.pushed, 1)
		local closing
		closing = window({ install = function() closing.session.retire(); return false end })
		closing.answer(available())
		closing.session.on_message({ action = "update" })
		helpers.assert_eq(#closing.pushed, 2)
	end)

	helpers.it("(update-report) a port that replaces the window while dispatching is canceled", function()
		local cancels, w = 0, nil
		w = window({ report = function()
			w.session.start()
			return { cancel = function() cancels = cancels + 1 end }
		end })
		w.answer(ERROR)
		w.session.on_message({ action = "report" })
		helpers.assert_eq({ cancels, w.ack().state }, { 1, "checking" })
	end)
end)

helpers.describe("update window interrupted from inside a port", function()
	helpers.it("(update-window) keeps its page when canceling the report brings another action", function()
		local w
		w = window({ report = function()
			return { cancel = function() w.session.on_message({ action = "open_log" }) end }
		end })
		w.answer({ state = "error", channel = "main", current = "v1", reason_key = CheckResult.REASONS.unexpected })
		w.session.on_message({ action = "report" })
		w.answers[1](available())
		helpers.assert_eq(w.calls, { { "open_log" } })
		helpers.assert_eq(w.session.message().state, "error")
	end)

	helpers.it("(update-window) says nothing more when the check retires it", function()
		local w
		w = window({ check = function() w.session.retire(); return false end })
		helpers.assert_eq(w.session.start(), false)
		helpers.assert_eq({ #w.pushed, w.logs }, { 1, {} })
	end)

	helpers.it("(update-window) keeps the check started while an odd answer is logged", function()
		local w, restarted
		w = window({ log = function(_, message)
			if not restarted and message:find("answered without a known phase", 1, true) then
				restarted = true
				w.session.start()
			end
		end })
		w.session.start()
		w.answers[1]("odd")
		helpers.assert_eq({ restarted, w.session.message().state, w.session.result() }, { true, "checking" })
	end)

	helpers.it("(update-window) says nothing of a start whose check started another and retired it", function()
		local w, nested
		w = window({ check = function()
			if nested then return true end
			nested = true
			w.session.start()
			w.session.retire()
			return false
		end })
		helpers.assert_eq(w.session.start(), false)
		helpers.assert_eq({ nested, w.logs }, { true, {} })
	end)
end)
