--- tests/unit/platform/focus/windows/test_text_automation_notices.lua

--- ==============================================================================
--- MODULE: Text Automation Notices Tests
--- DESCRIPTION:
--- What the user and the log are told of the text automation mode: each lasting
--- reason once, after it has held, and nothing for a passing or intended one.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")

local TAG = "platform.focus.text_automation_status"
local HOLD_MS = require("core.timing.engine.timings").ms("privacy", "text_automation_notice_after_ms")

--- Opens a private status module over a clock the case moves.
--- @return table desk { status, clock, reports, lines, redraws }
local function open()
	local logger, lines = Session.logger()
	local desk = { clock = { now = 7000 }, reports = {}, lines = lines, redraws = 0 }
	desk.status = Session.load(TAG, { ["core.logger.engine.shim"] = logger,
		["core.logger.engine.monotonic"] = { now_ms = function() return desk.clock.now end } })
	desk.component = { report = function(row) desk.reports[#desk.reports + 1] = row; return true end }
	desk.status._set_dependencies_for_test(desk.component, function(key) return "say " .. key end)
	desk.status.set_notice_listener(function() desk.redraws = desk.redraws + 1 end)
	return desk
end

--- The lines of one level.
local function at(desk, level)
	local out = {}
	for _, line in ipairs(desk.lines) do
		helpers.assert_eq(line.tag, TAG)
		if line.level == level then out[#out + 1] = line.text end
	end
	return out
end

-- Every reason the tray names, and the mode it holds in.
local LASTING = { atspi_unavailable = "window", no_accessible_window = "window", no_focus_answer = "window",
	context_unavailable = "window", no_detector = "closed", window_policy_failed = "closed" }

helpers.describe("text automation notices: the tray row", function()
	helpers.it("names each lasting reason once it has held long enough", function()
		for reason, mode in pairs(LASTING) do
			local desk = open()
			desk.status.publish(mode, reason)
			desk.clock.now = 7000 + HOLD_MS - 1
			helpers.assert_eq(desk.status.tick(), false, reason .. ": not yet")
			desk.clock.now = 7000 + HOLD_MS
			helpers.assert_eq(desk.status.tick(), true, reason)
			helpers.assert_eq(desk.status.tick(), false, reason .. ": once")
			helpers.assert_eq({ #desk.reports, desk.redraws }, { 1, 1 })
			local row = desk.reports[1]
			local label = "say startup.linux_text_" .. (mode == "window" and "unchecked" or "closed") .. "_label"
			helpers.assert_eq({ row.code, row.label, row.title, row.body, row.degraded }, { "text_automation_" .. reason, label, label,
				"say startup.linux_text_reason_" .. reason, mode == "window" })
		end
	end)

	helpers.it("holds the row while the mode and the reason do", function()
		local desk = open()
		desk.status.publish("window", "no_focus_answer")
		desk.status.tick(7000 + HOLD_MS)
		local active = desk.reports[1].active
		helpers.assert_eq(active(), true)
		for _, state in ipairs({ { "closed", "no_focus_answer" }, { "window", "atspi_unavailable" }, { "field", "field_admitted" } }) do
			desk.status.publish(state[1], state[2])
			helpers.assert_eq(active(), false, state[1] .. " " .. state[2])
		end
		desk.status.publish("window", "no_focus_answer")
		helpers.assert_eq(active(), true, "the condition is back")
	end)

	helpers.it("names no passing reason, nor a lasting one in another mode", function()
		for _, state in ipairs({ { "window", "context_pending" }, { "closed", "password_field" }, { "closed", "no_focus_answer" },
			{ "window", "no_detector" } }) do
			local desk = open()
			desk.status.publish(state[1], state[2])
			helpers.assert_eq(desk.status.tick(1e12), false, state[2])
			helpers.assert_eq({ #desk.reports, desk.redraws }, { 0, 0 })
		end
		helpers.assert_eq(open().status.tick(1e12), false, "nothing was published")
	end)

	helpers.it("counts from the change, not from a repeat", function()
		local desk = open()
		desk.status.publish("window", "no_focus_answer")
		desk.clock.now = 7000 + HOLD_MS - 1
		desk.status.publish("window", "no_focus_answer")
		helpers.assert_eq(desk.status.tick(7000 + HOLD_MS), true)
		desk.status.publish("window", "atspi_unavailable")
		helpers.assert_eq(desk.status.tick(7000 + HOLD_MS), false, "another reason starts anew")
		helpers.assert_eq(desk.status.tick(7000 + 2 * HOLD_MS - 1), true)
	end)

	helpers.it("needs no listener", function()
		local desk = open()
		desk.status.set_notice_listener(nil)
		desk.status.publish("closed", "no_detector")
		helpers.assert_eq(desk.status.tick(1e12), true)
		helpers.assert_eq(desk.status.check_desktop_focus("not_loaded"), true)
		helpers.assert_eq(desk.status.check_focus_extension(function() return "absent" end), true)
		helpers.assert_eq({ #desk.reports, desk.redraws }, { 3, 0 })
	end)
end)

helpers.describe("text automation notices: the log", function()
	--- The line a reason writes in a mode.
	local function line(mode, reason, level)
		local desk = open()
		desk.status.publish(mode, reason)
		local written = at(desk, level)
		helpers.assert_eq(#written, 1, mode .. " " .. reason)
		return written[1]
	end

	helpers.it("explains every reason in its own words", function()
		local seen = { [line("window", "", "info")] = "no words at all" }
		for _, reason in ipairs({ "atspi_unavailable", "no_accessible_window", "no_focus_answer", "context_pending", "context_unavailable",
			"field_unknown", "no_detector", "window_policy_failed" }) do
			local text = line("window", reason, "info")
			helpers.assert_nil(text:find(reason, 1, true), "words, not the token " .. reason)
			helpers.assert_nil(seen[text], reason .. " reads like " .. tostring(seen[text]))
			seen[text] = reason
		end
		helpers.assert_contains(line("window", "brand_new", "info"), "brand_new", "an unknown reason is named as it is")
	end)

	helpers.it("warns once when everything is withheld, in the same words", function()
		local desk = open()
		for _ = 1, 2 do
			desk.status.publish("closed", "no_detector")
			desk.status.publish("closed", "password_field")
		end
		local warnings = at(desk, "warn")
		helpers.assert_eq({ #warnings, #at(desk, "info"), #at(desk, "debug") }, { 1, 0, 4 }, "a password field is no failure")
		helpers.assert_nil(warnings[1]:find("no_detector", 1, true), "words, not the token")
	end)

	helpers.it("traces each change with its mode and reason, and no repeat", function()
		local desk = open()
		for _ = 1, 3 do desk.status.publish("field", "field_admitted") end
		local traced = at(desk, "debug")
		helpers.assert_eq({ #traced, #desk.lines }, { 1, 1 })
		helpers.assert_contains(traced[1], "field (field_admitted)")
	end)

	helpers.it("names a window reason once per session", function()
		local desk = open()
		for _ = 1, 2 do
			desk.status.publish("window", "no_focus_answer")
			desk.status.publish("window", "context_pending")
		end
		helpers.assert_eq({ #at(desk, "info"), #at(desk, "warn") }, { 2, 0 })
	end)
end)

helpers.describe("text automation notices: the desktop's own helpers", function()
	helpers.it("names a KWin that does not run the focus script, once", function()
		for _, state in ipairs({ "not_loaded", "unanswered" }) do
			local desk = open()
			helpers.assert_eq(desk.status.check_desktop_focus("loaded"), false)
			helpers.assert_eq(desk.status.check_desktop_focus(nil), false)
			helpers.assert_eq(#desk.reports, 0)
			helpers.assert_eq({ desk.status.check_desktop_focus(state), desk.status.check_desktop_focus(state) }, { true, false }, state)
			helpers.assert_eq({ desk.reports, desk.redraws }, { { { code = "kwin_focus_script", label = "say startup.linux_kwin_script_label",
				title = "say startup.linux_kwin_script_label", body = "say startup.linux_kwin_script_body" } }, 1 })
		end
	end)

	helpers.it("names each problem of the GNOME extension", function()
		for _, problem in ipairs({ "absent", "inactive", "out_of_date", "error", "silent" }) do
			local desk = open()
			helpers.assert_eq(desk.status.check_focus_extension(function() return problem end), true)
			local row = desk.reports[1]
			helpers.assert_eq({ row.code, row.label, row.title, row.body }, { "gnome_focus_extension", "say startup.linux_gnome_extension_label",
				"say startup.linux_gnome_extension_label", "say startup.linux_gnome_extension_body_" .. problem })
		end
	end)

	helpers.it("redraws when the extension recovers and when it fails again", function()
		local desk = open()
		local problem = nil
		local function check() return desk.status.check_focus_extension(function() return problem end) end
		helpers.assert_eq({ check(), desk.redraws }, { false, 0 }, "nothing is wrong")
		for step, expected in ipairs({ "absent", false, "silent", false }) do
			problem = expected or nil
			helpers.assert_eq({ check(), check() }, { true, false })
			helpers.assert_eq({ desk.redraws, #desk.reports, desk.reports[1].active() }, { step, 1, problem ~= nil })
		end
	end)

	helpers.it("refuses a caller's mistakes", function()
		local desk = open()
		helpers.assert_contains(helpers.assert_throws(function() desk.status.check_focus_extension("absent") end), "problem reader")
		local detail = helpers.assert_throws(function() desk.status.check_focus_extension(function() return "melted" end) end)
		helpers.assert_contains(detail, "unknown focus extension problem melted")
		helpers.assert_eq(#desk.reports, 0)
	end)
end)

helpers.describe("text automation notices: the real tray and words", function()
	--- Reports one notice through the product's own dependencies.
	--- @param i18n table|false The words module.
	--- @return table row
	local function reported(i18n)
		local desk = open()
		desk.status._set_dependencies_for_test(nil, nil)
		Session.with({ ["core.ui.engine.component_status"] = desk.component, ["core.i18n.engine.i18n"] = i18n }, function()
			desk.status.publish("closed", "no_detector")
			desk.status.tick(1e12)
			desk.status.check_desktop_focus("unanswered")
			desk.status.check_focus_extension(function() return "absent" end)
		end)
		helpers.assert_eq(#desk.reports, 3, "the component status owner receives every row")
		return desk.reports[1]
	end

	helpers.it("shows the translated text", function()
		helpers.assert_eq(reported({ get = function(key) return "translated " .. key end }).label, "translated startup.linux_text_closed_label")
	end)

	helpers.it("shows the key when there is no text for it", function()
		for name, get in pairs({ raising = function() error("no catalogue") end, silent = function() return nil end }) do
			helpers.assert_eq(reported({ get = get }).label, "startup.linux_text_closed_label", name)
		end
		local words = "core.i18n.engine.i18n"
		local preload = package.preload[words]
		package.preload[words] = function() error("no words here") end
		local ok, row = pcall(reported, false)
		package.preload[words] = preload
		helpers.assert_eq({ ok, ok and row.label }, { true, "startup.linux_text_closed_label" })
	end)
end)

helpers.describe("text automation notices: the readers", function()
	helpers.it("say « unknown » when unbound or for a broken state", function()
		local desk = open()
		local state
		helpers.assert_eq({ { desk.status.summary() }, { desk.status.mode() } }, { {}, {} })
		helpers.assert_nil(desk.status.accessibility())
		desk.status.bind(function() return state end)
		for _, broken in ipairs({ "window", {}, { mode = 5 } }) do
			state = broken
			helpers.assert_eq({ { desk.status.summary() }, { desk.status.mode() } }, { {}, {} })
		end
		helpers.assert_nil(desk.status.accessibility(), "bound without an accessibility reader")
		state = { mode = "closed" }
		helpers.assert_eq({ desk.status.summary() }, { "closed", "nil" }, "a state always comes with a reason in words")
	end)

	helpers.it("forward the accessibility switch", function()
		local desk = open()
		desk.status.bind(function() end, function() return "off" end)
		helpers.assert_eq(desk.status.accessibility(), "off")
	end)

	helpers.it("refuse a wrong binding, with its reason", function()
		local reader = function() end
		for expected, attempt in pairs({
			["needs a state reader"] = function(status) status.bind("state") end,
			["accessibility reader must be a function"] = function(status) status.bind(reader, "off") end,
			["already bound"] = function(status) status.bind(reader); status.bind(reader) end,
			["listener must be a function"] = function(status) status.set_notice_listener("redraw") end,
		}) do
			helpers.assert_contains(helpers.assert_throws(function() attempt(open().status) end, expected), expected)
		end
	end)

	helpers.it("are forgotten with everything else by a reset", function()
		local desk = open()
		local status = desk.status
		local function fill()
			status._set_dependencies_for_test(desk.component, tostring)
			status.set_notice_listener(function() desk.redraws = desk.redraws + 1 end)
			status.bind(function() return { mode = "closed", reason = "no_detector" } end, function() return "on" end)
			status.publish("closed", "no_detector")
			helpers.assert_eq({ status.tick(1e12), status.check_focus_extension(function() return "absent" end) }, { true, true })
		end
		fill()
		status._reset_for_test()
		helpers.assert_eq({ { status.summary() }, status.accessibility() }, { {} })
		helpers.assert_eq(status.tick(1e12), false, "no condition is left")
		fill()
		helpers.assert_eq({ #desk.reports, desk.redraws, #at(desk, "warn") }, { 4, 4, 2 }, "all is named anew")
	end)
end)
