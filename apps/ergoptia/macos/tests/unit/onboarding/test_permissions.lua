--- tests/unit/onboarding/test_permissions.lua

--- ==============================================================================
--- MODULE: Permissions assistant flow (permissions-assistant-drag)
--- DESCRIPTION:
--- Granting a macOS permission used to mean reading steps, clicking + under
--- the list and pasting the app's path. The assistant asks macOS for its
--- prompt (which adds the app to the list) before it opens the exact pane,
--- then offers the app's icon in the guided row, follows the live statuses,
--- moves on to the next missing grant by itself, closes when every wanted
--- grant is there, and offers a restart when macOS applies a new grant only
--- at launch. A grant that never answers shows « Couldn't check » with a
--- retry instead of an endless « Checking… » (field report 2026-12-18).
--- ==============================================================================

local helpers = require("tests.helpers")

--- Builds a flow over fake ports.
--- @param overrides table|nil Port replacements and settings.
--- @return table harness
local function harness(overrides)
	overrides = overrides or {}
	package.loaded["onboarding.engine.permissions"] = nil
	local Flow = require("onboarding.engine.permissions")
	local h = { Flow = Flow, events = {}, reads = {}, views = {}, timers = {}, requests = {}, applies = overrides.applies or {
		accessibility = true, input_monitoring = true, screen_recording = true,
		driver_extension = false, remap_input_monitoring = false,
	} }
	local function event(text) h.events[#h.events + 1] = text end
	h.ports = {
		applicable = function(id) return h.applies[id] == true end,
		read = function(id, fn) h.reads[id] = fn end,
		request = function(id, done)
			event("request:" .. id)
			if overrides.request_result == false then return false end
			if overrides.request_async then h.requests[id] = done else done(true) end
			return true
		end,
		open_pane = function(id) event("pane:" .. id); return true end,
		show_window = function(view, floating)
			event("window:" .. tostring(floating)); h.views[#h.views + 1] = view
			return overrides.window_result ~= false
		end,
		update_window = function(view) h.views[#h.views + 1] = view end,
		raise_window = function() event("raise") end,
		close_window = function() event("close_window") end,
		relaunch = function() event("relaunch"); return true end,
		every = function(_, fn) h.tick = fn; event("every"); return "poll", true end,
		after = function(seconds, fn)
			h.timers[#h.timers + 1] = { seconds = seconds, fn = fn }
			h.later = fn; event("after"); return "later" .. #h.timers, true
		end,
		cancel = function(handle) event("cancel:" .. tostring(handle)); return true end,
	}
	h.flow = Flow.new(h.ports)
	--- Answers the pending read of every listed grant.
	function h.answer(statuses)
		for id, status in pairs(statuses) do
			local fn = h.reads[id]
			assert(fn, "no pending read for " .. id)
			h.reads[id] = nil
			fn(status)
		end
	end
	function h.has(text)
		for _, e in ipairs(h.events) do if e == text then return true end end
		return false
	end
	function h.last_view() return h.views[#h.views] end
	--- Fires the scheduled timer armed for a timing key.
	function h.fire(key)
		local seconds = require("core.timing.engine.timings").sec("ui", key)
		for index, timer in ipairs(h.timers) do
			if timer.seconds == seconds then
				table.remove(h.timers, index)
				timer.fn()
				return
			end
		end
		error("no timer armed for " .. key)
	end
	function h.armed(key)
		local seconds = require("core.timing.engine.timings").sec("ui", key)
		for _, timer in ipairs(h.timers) do if timer.seconds == seconds then return true end end
		return false
	end
	function h.row(id)
		for _, row in ipairs(h.last_view().rows) do if row.id == id then return row end end
		return nil
	end
	return h
end

helpers.describe("permissions assistant flow (permissions-assistant-drag)", function()
	helpers.it("declares each grant once with a known pane", function()
		local h = harness()
		local seen = {}
		local panes = { accessibility = true, input_monitoring = true, screen_recording = true, driver_extensions = true }
		for _, def in ipairs(h.Flow.PERMISSIONS) do
			helpers.assert_true(not seen[def.id], "duplicate " .. def.id)
			seen[def.id] = true
			helpers.assert_true(panes[def.pane] == true, "unknown pane " .. tostring(def.pane))
		end
		helpers.assert_throws(function() h.Flow.definition("camera") end)
	end)

	helpers.it("refuses incomplete ports before any effect", function()
		local h = harness()
		local ports = {}
		for k, v in pairs(h.ports) do ports[k] = v end
		ports.open_pane = nil
		helpers.assert_throws(function() h.Flow.new(ports) end)
	end)

	helpers.it("opens with every applicable grant checking and reads them all", function()
		local h = harness()
		helpers.assert_true(h.flow.open())
		helpers.assert_true(h.has("window:false"))
		helpers.assert_eq(#h.last_view().rows, 3, "only applicable rows are drawn")
		helpers.assert_eq(h.row("accessibility").status, "checking")
		helpers.assert_true(h.reads.accessibility ~= nil and h.reads.input_monitoring ~= nil
			and h.reads.screen_recording ~= nil, "every readable grant is read at once")
		helpers.assert_true(h.reads.driver_extension == nil, "a grant that does not apply is not read")
	end)

	helpers.it("grant asks macOS, then opens the pane and offers the icon in the row", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "missing", input_monitoring = "missing", screen_recording = "missing" })
		h.events = {}
		helpers.assert_true(h.flow.grant("accessibility"))
		helpers.assert_eq(table.concat(h.events, " "), "request:accessibility pane:accessibility")
		helpers.assert_true(h.row("accessibility").focused)
		helpers.assert_true(h.row("accessibility").drag, "the guided row offers the icon")
		helpers.assert_true(not h.row("input_monitoring").drag, "only the guided row offers it")
	end)

	helpers.it("the pane opens only once macOS's request answered (permissions-request-before-pane)", function()
		local h = harness({ request_async = true })
		h.flow.open()
		h.answer({ accessibility = "missing", input_monitoring = "missing", screen_recording = "missing" })
		h.events = {}
		h.flow.grant("input_monitoring")
		helpers.assert_true(not h.has("pane:input_monitoring"),
			"a list drawn before the request lacks the app until Settings reopens")
		helpers.assert_true(not h.row("input_monitoring").drag, "no icon before macOS had its chance to add the app")
		h.requests.input_monitoring(true)
		helpers.assert_true(h.has("pane:input_monitoring"))
		helpers.assert_true(h.row("input_monitoring").drag)
		h.fire("permissions_assistant_request_grace_ms")
		local panes = 0
		for _, e in ipairs(h.events) do if e == "pane:input_monitoring" then panes = panes + 1 end end
		helpers.assert_eq(panes, 1, "the grace does not open the pane twice")
	end)

	helpers.it("a request that keeps macOS's prompt open does not keep the pane closed", function()
		local h = harness({ request_async = true })
		h.flow.open()
		h.flow.grant("screen_recording")
		helpers.assert_true(not h.has("pane:screen_recording"))
		h.fire("permissions_assistant_request_grace_ms")
		helpers.assert_true(h.has("pane:screen_recording"))
	end)

	helpers.it("a request that cannot start opens the pane at once", function()
		local h = harness({ request_result = false })
		h.flow.open()
		h.flow.grant("input_monitoring")
		helpers.assert_true(h.has("pane:input_monitoring"))
	end)

	helpers.it("a grant without a list to drag into opens its pane without an icon", function()
		local h = harness({ applies = { accessibility = true, driver_extension = true } })
		h.flow.open()
		h.events = {}
		h.flow.grant("driver_extension")
		helpers.assert_true(h.has("pane:driver_extension"))
		helpers.assert_true(not h.has("request:driver_extension"), "no prompt exists for a driver extension")
		helpers.assert_true(not h.row("driver_extension").drag)
	end)

	helpers.it("an unanswered read shows failed past the deadline, then a retry reads it again "
		.. "(permissions-check-timeout)", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "missing" })
		h.fire("permissions_assistant_check_timeout_ms")
		helpers.assert_eq(h.row("input_monitoring").status, "failed", "never an endless Checking")
		helpers.assert_eq(h.row("accessibility").status, "missing", "an answered grant keeps its answer")
		h.reads.input_monitoring = nil
		h.tick()
		helpers.assert_true(h.reads.input_monitoring ~= nil, "the read that never answered no longer blocks the poll")
		h.reads.screen_recording = nil
		helpers.assert_true(h.flow.retry("screen_recording"))
		helpers.assert_eq(h.row("screen_recording").status, "checking")
		helpers.assert_true(h.reads.screen_recording ~= nil, "the retry reads at once")
		h.answer({ screen_recording = "granted" })
		helpers.assert_eq(h.row("screen_recording").status, "granted")
	end)

	helpers.it("a read answer that is neither granted nor missing shows failed", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "unknown", input_monitoring = "failed", screen_recording = "granted" })
		helpers.assert_eq(h.row("accessibility").status, "failed")
		helpers.assert_eq(h.row("input_monitoring").status, "failed")
	end)

	helpers.it("a granted read ticks its row at the next poll (permissions-live-tick)", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "missing", input_monitoring = "missing", screen_recording = "missing" })
		local drawn = #h.views
		h.tick()
		h.answer({ screen_recording = "granted" })
		helpers.assert_true(#h.views > drawn, "the change is drawn without reopening")
		helpers.assert_eq(h.row("screen_recording").status, "granted")
	end)

	helpers.it("auto-advances to the next missing grant once the guided one arrives", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "missing", input_monitoring = "missing", screen_recording = "missing" })
		h.flow.grant("accessibility")
		h.events = {}
		h.tick()
		h.answer({ accessibility = "granted" })
		helpers.assert_true(h.has("pane:input_monitoring") and h.row("input_monitoring").drag,
			"the next required grant is guided by itself")
		helpers.assert_eq(h.last_view().focus, "input_monitoring")
		helpers.assert_eq(h.row("accessibility").status, "granted")
	end)

	helpers.it("closes by itself when every wanted grant arrives in the session", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "missing", input_monitoring = "granted", screen_recording = "missing" })
		h.flow.grant("accessibility")
		h.tick()
		h.answer({ accessibility = "granted" })
		helpers.assert_eq(h.flow.phase(), "done", "optional Screen Recording does not block")
		helpers.assert_true(h.has("cancel:poll"), "the poll stops")
		helpers.assert_true(h.armed("permissions_assistant_done_close_ms"), "the close is scheduled")
		h.fire("permissions_assistant_done_close_ms")
		helpers.assert_true(h.has("close_window"))
		helpers.assert_true(not h.flow.is_open())
	end)

	helpers.it("offers a restart instead of closing when a launch-time grant arrived", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "granted", input_monitoring = "missing", screen_recording = "missing" })
		h.flow.grant("input_monitoring")
		h.tick()
		h.answer({ input_monitoring = "granted" })
		helpers.assert_eq(h.flow.phase(), "restart")
		helpers.assert_true(h.last_view().restart_needed)
		helpers.assert_true(not h.armed("permissions_assistant_done_close_ms"), "a restart offer never closes by itself")
		helpers.assert_true(h.flow.relaunch())
		helpers.assert_true(h.has("relaunch"))
	end)

	helpers.it("stays open when it was opened with everything already granted", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "granted", input_monitoring = "granted", screen_recording = "missing" })
		helpers.assert_eq(h.flow.phase(), "done")
		helpers.assert_true(not h.armed("permissions_assistant_done_close_ms"), "nothing changed, so the user closes it")
		helpers.assert_true(h.flow.is_open())
	end)

	helpers.it("a feature's focus makes an optional grant wanted until it arrives", function()
		local h = harness()
		h.flow.open({ focus = "screen_recording", start = "grant" })
		helpers.assert_true(h.has("request:screen_recording") and h.row("screen_recording").drag)
		h.answer({ accessibility = "granted", input_monitoring = "granted", screen_recording = "missing" })
		helpers.assert_eq(h.flow.phase(), "guiding")
		h.tick()
		h.answer({ screen_recording = "granted" })
		helpers.assert_eq(h.flow.phase(), "restart", "Screen Recording applies at launch")
	end)

	helpers.it("guide start offers only the icon: the caller already prompted", function()
		local h = harness()
		h.flow.open({ focus = "accessibility", start = "guide", floating = true })
		helpers.assert_true(h.has("window:true"), "floating before Accessibility is granted")
		helpers.assert_true(h.row("accessibility").drag)
		helpers.assert_true(not h.has("request:accessibility") and not h.has("pane:accessibility"))
	end)

	helpers.it("a second open raises the window and moves the focus", function()
		local h = harness()
		h.flow.open()
		h.flow.open({ focus = "screen_recording" })
		helpers.assert_true(h.has("raise"))
		helpers.assert_eq(h.last_view().focus, "screen_recording")
	end)

	helpers.it("an unreadable grant shows unknown and is never read or waited for", function()
		local h = harness({ applies = { accessibility = true, remap_input_monitoring = true } })
		h.flow.open()
		helpers.assert_eq(h.row("remap_input_monitoring").status, "unknown")
		helpers.assert_true(h.reads.remap_input_monitoring == nil)
		h.flow.grant("remap_input_monitoring")
		helpers.assert_true(h.row("remap_input_monitoring").drag)
		h.answer({ accessibility = "granted" })
		helpers.assert_eq(h.flow.phase(), "done")
	end)

	helpers.it("a read in flight is not started twice", function()
		local h = harness()
		h.flow.open()
		local first = h.reads.accessibility
		h.reads.accessibility = nil
		h.tick()
		helpers.assert_true(h.reads.accessibility == nil, "the pending read is not doubled")
		first("missing")
		h.tick()
		helpers.assert_true(h.reads.accessibility ~= nil)
	end)

	helpers.it("a window that cannot open leaves the flow closed with no poll", function()
		local h = harness({ window_result = false })
		helpers.assert_true(not h.flow.open())
		helpers.assert_true(not h.flow.is_open())
		helpers.assert_true(not h.has("every"))
	end)

	helpers.it("the start check reports only proven refusals of required grants, in order", function()
		local h = harness({ applies = { accessibility = true, input_monitoring = true, screen_recording = true,
			driver_extension = true } })
		local reported
		h.Flow.check_required(h.ports, function(missing) reported = missing end)
		helpers.assert_true(h.reads.screen_recording == nil, "an optional grant is not checked at start")
		h.answer({ driver_extension = "missing", accessibility = "granted" })
		helpers.assert_nil(reported, "the report waits for every read")
		h.answer({ input_monitoring = "missing" })
		helpers.assert_eq(table.concat(reported, ","), "input_monitoring,driver_extension")
	end)

	helpers.it("the start check ignores an unreadable grant and answers with nothing to check", function()
		local h = harness({ applies = { accessibility = true, input_monitoring = true } })
		local reported
		h.Flow.check_required(h.ports, function(missing) reported = missing end)
		h.answer({ accessibility = "unknown", input_monitoring = "granted" })
		helpers.assert_eq(#reported, 0)
		local empty
		h.applies = {}
		h.Flow.check_required(h.ports, function(missing) empty = missing end)
		helpers.assert_eq(#empty, 0)
	end)

	helpers.it("closing stops the poll and the deadline; late reads change nothing", function()
		local h = harness()
		h.flow.open()
		h.flow.grant("accessibility")
		h.flow.close("user", true)
		helpers.assert_true(h.has("cancel:poll") and h.has("cancel:later1"))
		helpers.assert_true(not h.has("close_window"), "a window the user closed is not closed again")
		local views = #h.views
		h.answer({ accessibility = "granted" })
		helpers.assert_eq(#h.views, views, "a late read draws nothing")
	end)
end)
