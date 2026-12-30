--- _shared/tests/lua/shortcuts/keep_awake_session_contract.lua

--- ==============================================================================
--- MODULE: Auto-Click Session Contract
--- DESCRIPTION:
--- When the shared policy lets the auto-clicker look or click, and what one
--- session does with its ports: one scan in flight, one click a tick, image
--- targets first, a cooldown, a stop, and what it reports.
--- ==============================================================================

local M = {}

local Policy = require("shortcuts.engine.keep_awake.auto_click_policy")
local Session = require("shortcuts.engine.keep_awake.auto_click_session")

local function assert_refuses(helpers, fn, fragment, label)
	local ok, err = pcall(fn)
	helpers.assert_eq(ok, false, label .. " is refused")
	helpers.assert_true(tostring(err):find(fragment, 1, true) ~= nil,
		label .. " says « " .. fragment .. " », got: " .. tostring(err))
end

local function click_state(extra)
	local state = {
		app_id = "code", allowed_apps = { "code" }, has_window = true,
		window = { width = 100, height = 50 }, match = { x = 0, y = 0, width = 100, height = 50 },
		image_id = "a", now_ms = 5000, cooldown_ms = 1000,
	}
	for key, value in pairs(extra or {}) do state[key] = value end
	return state
end

local function verdict(extra)
	local click, reason = Policy.may_click(click_state(extra))
	return tostring(click) .. " " .. reason
end

local function policy(helpers)
	helpers.it("policy: every outcome has its own name", function()
		local names = {}
		for key, value in pairs(Policy.REASONS) do
			helpers.assert_eq(value, key, "the vocabulary")
			names[#names + 1] = key
		end
		table.sort(names)
		helpers.assert_eq(table.concat(names, " "), "app_not_allowed click cooldown no_foreground_window "
			.. "outside_window paused screen_locked secure_field", "closed")
	end)

	helpers.it("policy: an app is allowed by name without case, and an empty list allows all", function()
		helpers.assert_eq(Policy.app_allowed("Code.EXE", { "code.exe" }), true, "without case")
		helpers.assert_eq(Policy.app_allowed("vim", { "code" }), false, "not listed")
		helpers.assert_eq(Policy.app_allowed(nil, {}), true, "empty list")
		helpers.assert_eq(Policy.app_allowed(nil, { "code" }), false, "unknown app")
		helpers.assert_eq(Policy.app_allowed("", { "" }), false, "an empty identity")
		helpers.assert_eq(Policy.app_allowed(5, { "code" }), false, "no identity")
		helpers.assert_eq(Policy.app_allowed("code", { 5, "code" }), true, "past a broken entry")
		assert_refuses(helpers, function() Policy.app_allowed("code", "code") end, "the allowed apps are a list", "a text")
	end)

	helpers.it("policy: a locked, paused, secure or unreadable desktop is never clicked", function()
		helpers.assert_eq(verdict(), "true click", "the sample clicks")
		helpers.assert_eq(verdict({ locked = true, paused = true }), "false screen_locked", "locked first")
		helpers.assert_eq(verdict({ paused = true, secure_field = true }), "false paused", "then paused")
		helpers.assert_eq(verdict({ secure_field = true, has_window = false }), "false secure_field", "then secure")
		helpers.assert_eq(verdict({ has_window = false, app_id = "vim" }), "false no_foreground_window", "then no window")
		helpers.assert_eq(verdict({ app_id = "vim" }), "false app_not_allowed", "then the app")
		local ok, reason = Policy.may_capture(click_state())
		helpers.assert_eq(tostring(ok) .. " " .. reason, "true click", "it may look")
		assert_refuses(helpers, function() Policy.may_capture(nil) end, "the policy needs the session state", "no state")
	end)

	helpers.it("policy: the whole match must lie within the window", function()
		for label, match in pairs({
			left = { x = -1, y = 0, width = 10, height = 10 }, top = { x = 0, y = -1, width = 10, height = 10 },
			right = { x = 91, y = 0, width = 10, height = 10 }, bottom = { x = 0, y = 41, width = 10, height = 10 },
		}) do
			helpers.assert_eq(verdict({ match = match }), "false outside_window", label)
		end
		helpers.assert_eq(verdict({ match = { x = 90, y = 40, width = 10, height = 10 } }), "true click", "the far corner")
	end)

	helpers.it("policy: an image waits its cooldown", function()
		helpers.assert_eq(verdict({ last_clicks = { a = 4001 } }), "false cooldown", "one millisecond short")
		helpers.assert_eq(verdict({ last_clicks = { a = 4000 } }), "true click", "exactly over")
		helpers.assert_eq(verdict({ last_clicks = { b = 4999 } }), "true click", "another image")
	end)

	helpers.it("policy: a click decision needs its whole state", function()
		for label, case in pairs({
			window = { { window = 1 }, "a click decision needs the window and the match" },
			match = { { match = "m" }, "a click decision needs the window and the match" },
			image = { { image_id = 3 }, "a click decision needs the image id" },
			now = { { now_ms = "0" }, "a click decision needs the time and the cooldown" },
			cooldown = { { cooldown_ms = "0" }, "a click decision needs the time and the cooldown" },
		}) do
			assert_refuses(helpers, function() Policy.may_click(click_state(case[1])) end, case[2], label)
		end
	end)
end

local PLAN = { allowed_apps = { "code" }, auto_click = true, templates = { { id = "a" } }, text_targets = {} }

local function hit(id, x) return { id = id, x = x or 0, y = 0, width = 10, height = 10 } end

local function answer(hits, text_hits)
	return { image = { width = 100, height = 50, scale = 1, frame = { x = 0, y = 0 } }, hits = hits,
		text_hits = text_hits }
end

--- A session over fake ports, with everything it asked and said.
local function desk(plan_extra)
	local d = { scans = {}, clicks = {}, logs = {}, counted = {}, now = 10000, state_now = {}, sends = true,
		app = "code", window = "w1" }
	d.plan = {}
	for key, value in pairs(PLAN) do d.plan[key] = value end
	for key, value in pairs(plan_extra or {}) do d.plan[key] = value end
	d.ports = {
		foreground = function() if d.app then return { app_id = d.app, window = d.window } end end,
		state = function() return d.state_now end,
		scan = function(window, request, callback)
			d.scans[#d.scans + 1] = { window = window, request = request, answer = callback }
		end,
		click = function(x, y) d.clicks[#d.clicks + 1] = x .. "," .. y; return d.sends end,
		now_ms = function() return d.now end,
		log = function(level, message, ...) d.logs[#d.logs + 1] = level .. " " .. string.format(message, ...) end,
		on_click = function(count, id) d.counted[#d.counted + 1] = count .. " " .. id end,
	}
	d.session = Session.new(d.ports, d.plan, { cooldown_ms = 1000, options = "opts", ocr = "ocr" })
	--- Ticks and answers the scan that tick started.
	function d.run(result, reason)
		local before = #d.scans
		d.session.tick()
		if #d.scans > before then d.scans[#d.scans].answer(result, reason) end
	end
	function d.said() return table.concat(d.logs, "\n") end
	return d
end

local function scanning(helpers)
	helpers.it("session: it needs its ports, plan and cooldown", function()
		for _, name in ipairs({ "foreground", "state", "scan", "click", "now_ms", "log" }) do
			local ports = desk().ports
			ports[name] = nil
			assert_refuses(helpers, function() Session.new(ports, PLAN, { cooldown_ms = 1 }) end,
				"an auto-click session needs the port " .. name, name)
		end
		local ports = desk().ports
		for _, plan in ipairs({ false, {}, "plan" }) do
			assert_refuses(helpers, function() Session.new(ports, plan or nil, { cooldown_ms = 1 }) end,
				"an auto-click session needs a plan", "plan " .. tostring(plan))
		end
		for _, settings in ipairs({ false, {}, { cooldown_ms = "1" } }) do
			assert_refuses(helpers, function() Session.new(ports, PLAN, settings or nil) end,
				"an auto-click session needs its cooldown", "settings")
		end
	end)

	helpers.it("session: a tick asks for one scan of the foreground window and waits for it", function()
		local d = desk()
		d.session.tick()
		d.session.tick()
		helpers.assert_eq(#d.scans, 1, "one scan in flight")
		local scan = d.scans[1]
		helpers.assert_eq(scan.window, "w1", "of that window")
		helpers.assert_eq(scan.request.templates, d.plan.templates, "the images")
		helpers.assert_eq(scan.request.text_targets, d.plan.text_targets, "the captions")
		helpers.assert_eq(scan.request.options .. " " .. scan.request.ocr, "opts ocr", "the settings")
		scan.answer(answer({}))
		d.session.tick()
		helpers.assert_eq(#d.scans, 2, "the next one once answered")
	end)

	helpers.it("session: no scan without auto-click, without a target or without a permitted window", function()
		local off = desk({ auto_click = false })
		off.session.tick()
		helpers.assert_eq(#off.scans, 0, "switched off")
		local empty = desk({ templates = {} })
		empty.session.tick()
		helpers.assert_eq(#empty.scans, 0, "nothing to find")
		local captions = desk({ templates = {}, text_targets = { { id = "t" } } })
		captions.session.tick()
		helpers.assert_eq(#captions.scans, 1, "captions alone are worth a scan")
		local images = desk()
		images.session.tick()
		helpers.assert_eq(#images.scans, 1, "images alone too")
		for label, change in pairs({
			screen_locked = { state_now = { locked = true } }, paused = { state_now = { paused = true } },
			secure_field = { state_now = { secure_field = true } }, app_not_allowed = { app = "vim" },
			no_foreground_window = { app = false },
		}) do
			local d = desk()
			for key, value in pairs(change) do d[key] = value end
			d.session.tick()
			d.session.tick()
			helpers.assert_eq(#d.scans, 0, label .. ": not looked at")
			helpers.assert_eq(d.said(), "debug Auto-click waits: reason=" .. label .. ".", label .. ": said once")
		end
		local bare = desk()
		bare.ports.foreground = function() return { app_id = "code" } end
		bare.session.tick()
		helpers.assert_eq(bare.said(), "debug Auto-click waits: reason=no_foreground_window.", "an app with no window")
	end)

end

local function waiting(helpers)
	helpers.it("session: a failed scan is named, once per reason", function()
		local d = desk()
		d.run(nil, "ocr_missing")
		d.run(nil, "ocr_missing")
		d.run(nil)
		d.run(nil, "ocr_missing")
		helpers.assert_eq(d.said(), "debug Auto-click waits: reason=ocr_missing.\n"
			.. "debug Auto-click waits: reason=capture_unavailable.\n"
			.. "debug Auto-click waits: reason=ocr_missing.", "each change once")
		helpers.assert_eq(#d.scans, 4, "it keeps looking")
	end)

	helpers.it("session: stopping drops the scan in flight", function()
		local d = desk()
		d.session.tick()
		d.session.stop()
		d.session.tick()
		helpers.assert_eq(#d.scans, 2, "nothing is left in flight")
		d.scans[1].answer(answer({ hit("a") }))
		helpers.assert_eq(#d.clicks, 0, "the stopped scan clicks nothing")
		d.session.tick()
		helpers.assert_eq(#d.scans, 2, "and does not free the new one")
		d.scans[2].answer(answer({ hit("a") }))
		helpers.assert_eq(#d.clicks, 1, "which is still heard")
	end)
end

local function clicking(helpers)
	helpers.it("session: it clicks the middle of one target a tick, then waits its cooldown", function()
		local d = desk()
		helpers.assert_eq(d.session.count(), 0, "none yet")
		d.run(answer({ hit("a"), hit("b", 40) }, { hit("t", 70) }))
		helpers.assert_eq(table.concat(d.clicks, ";"), "5,5", "the first image only")
		helpers.assert_eq(d.session.count() .. " " .. d.counted[1], "1 1 a", "counted and told")
		helpers.assert_eq(d.said(), "info Auto-click on a: reason=click.", "logged")
		d.now = d.now + 999
		d.run(answer({ hit("a"), hit("b", 40) }))
		helpers.assert_eq(d.clicks[2], "45,5", "the other one meanwhile")
		d.now = d.now + 1
		d.run(answer({ hit("a") }))
		helpers.assert_eq(#d.clicks .. " " .. d.session.count() .. " " .. d.counted[3], "3 3 3 a", "cooled down")
	end)

	helpers.it("session: captions are clicked when no image can be", function()
		local d = desk()
		d.run(answer({}, { hit("t", 70) }))
		helpers.assert_eq(table.concat(d.clicks), "75,5", "no image found")
		d.run(answer(nil, { hit("u", 20) }))
		helpers.assert_eq(d.clicks[2], "25,5", "no image list")
		d.run(answer(nil, nil))
		helpers.assert_eq(#d.clicks, 2, "nothing found")
		d.run(answer({ hit("off", 95) }, { hit("v", 30) }))
		helpers.assert_eq(d.clicks[3], "35,5", "the image lies outside the window")
		helpers.assert_true(d.said():find("reason=outside_window.", 1, true) ~= nil, "and it is said")
	end)

	helpers.it("session: a refusal after a click is said again", function()
		local d = desk()
		d.run(nil, "ocr_missing")
		d.run(answer({ hit("a") }))
		d.run(nil, "ocr_missing")
		helpers.assert_eq(d.logs[3], "debug Auto-click waits: reason=ocr_missing.", "said again")
	end)

	helpers.it("session: a click that cannot be sent is reported and not counted", function()
		local d = desk()
		d.sends = false
		d.run(answer({ hit("a"), hit("b", 40) }, { hit("t", 70) }))
		helpers.assert_eq(table.concat(d.clicks, ";"), "5,5;75,5", "one image try, then the captions")
		helpers.assert_eq(d.logs[1], "warn Auto-click on a could not be sent.", "reported")
		helpers.assert_eq(d.session.count() .. " " .. #d.counted, "0 0", "not counted")
		d.sends = true
		d.run(answer({ hit("a") }))
		helpers.assert_eq(d.session.count(), 1, "retried at once, no cooldown")
	end)

	helpers.it("session: nothing is clicked if the desktop changed during the scan", function()
		for label, change in pairs({
			screen_locked = function(d) d.state_now = { locked = true } end,
			paused = function(d) d.state_now = { paused = true } end,
			secure_field = function(d) d.state_now = { secure_field = true } end,
			no_foreground_window = function(d) d.window = "w2" end,
		}) do
			for _, gone in ipairs({ change, label == "no_foreground_window" and function(d) d.app = false end or nil }) do
				local d = desk()
				d.session.tick()
				gone(d)
				d.scans[1].answer(answer({ hit("a") }))
				helpers.assert_eq(#d.clicks, 0, label)
				helpers.assert_eq(d.said(), "debug Auto-click waits: reason=" .. label .. ".", label)
			end
		end
	end)

	helpers.it("session: it clicks without anyone counting", function()
		local d = desk()
		d.ports.on_click = nil
		d.session = Session.new(d.ports, d.plan, { cooldown_ms = 1 })
		d.run(answer({ hit("a") }))
		helpers.assert_eq(d.session.count(), 1, "clicked")
	end)
end

--- Registers the contract.
--- @param helpers table The suite's test helpers.
function M.register(helpers)
	helpers.describe("auto-click policy: refusals", function() policy(helpers) end)
	helpers.describe("auto-click session: scans", function() scanning(helpers) end)
	helpers.describe("auto-click session: waiting and stopping", function() waiting(helpers) end)
	helpers.describe("auto-click session: clicks", function() clicking(helpers) end)
end

return M
