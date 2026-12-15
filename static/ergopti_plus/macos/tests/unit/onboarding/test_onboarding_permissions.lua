--- tests/unit/onboarding/test_onboarding_permissions.lua

--- ==============================================================================
--- MODULE: Permissions assistant flow (permissions-assistant-drag)
--- DESCRIPTION:
--- Granting a macOS permission used to mean reading steps, clicking + under
--- the list and pasting the app's path. The assistant asks macOS for its
--- prompt, opens the exact pane, shows the panel whose icon is dragged into
--- the list, follows the live statuses, moves on to the next missing grant
--- by itself, closes when every wanted grant is there, and offers a restart
--- when macOS applies a new grant only at launch.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Builds a flow over fake ports.
--- @param overrides table|nil Port replacements and settings.
--- @return table harness
local function harness(overrides)
	overrides = overrides or {}
	package.loaded["onboarding.engine.onboarding_permissions"] = nil
	local Flow = require("onboarding.engine.onboarding_permissions")
	local h = { Flow = Flow, events = {}, reads = {}, views = {}, applies = overrides.applies or {
		accessibility = true, input_monitoring = true, screen_recording = true,
		driver_extension = false, remap_input_monitoring = false,
	} }
	local function event(text) h.events[#h.events + 1] = text end
	h.ports = {
		applicable = function(id) return h.applies[id] == true end,
		read = function(id, fn) h.reads[id] = fn end,
		request = function(id) event("request:" .. id); return true end,
		open_pane = function(id) event("pane:" .. id); return true end,
		show_drag = function(id) event("drag:" .. id); return overrides.drag_result ~= false end,
		hide_drag = function() event("hide_drag") end,
		show_window = function(view, floating)
			event("window:" .. tostring(floating)); h.views[#h.views + 1] = view
			return overrides.window_result ~= false
		end,
		update_window = function(view) h.views[#h.views + 1] = view end,
		raise_window = function() event("raise") end,
		close_window = function() event("close_window") end,
		relaunch = function() event("relaunch"); return true end,
		every = function(_, fn) h.tick = fn; event("every"); return "poll", true end,
		after = function(_, fn) h.later = fn; event("after"); return "later", true end,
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
		ports.show_drag = nil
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

	helpers.it("grant asks macOS, opens the pane and shows the drag panel", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "missing", input_monitoring = "missing", screen_recording = "missing" })
		h.events = {}
		helpers.assert_true(h.flow.grant("accessibility"))
		helpers.assert_eq(table.concat(h.events, " "), "request:accessibility pane:accessibility hide_drag drag:accessibility")
		helpers.assert_true(h.row("accessibility").focused)
	end)

	helpers.it("a grant without a list to drag into opens its pane without a drag panel", function()
		local h = harness({ applies = { accessibility = true, driver_extension = true } })
		h.flow.open()
		h.events = {}
		h.flow.grant("driver_extension")
		helpers.assert_true(h.has("pane:driver_extension"))
		helpers.assert_true(not h.has("request:driver_extension"), "no prompt exists for a driver extension")
		helpers.assert_true(not h.has("drag:driver_extension"))
	end)

	helpers.it("a refused drag panel is shown on the row instead of hidden", function()
		local h = harness({ drag_result = false })
		h.flow.open()
		h.flow.grant("accessibility")
		helpers.assert_true(h.row("accessibility").drag_failed)
	end)

	helpers.it("auto-advances to the next missing grant once the guided one arrives", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "missing", input_monitoring = "missing", screen_recording = "missing" })
		h.flow.grant("accessibility")
		h.events = {}
		h.tick()
		h.answer({ accessibility = "granted" })
		helpers.assert_true(h.has("pane:input_monitoring") and h.has("drag:input_monitoring"),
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
		helpers.assert_true(h.later ~= nil, "the close is scheduled")
		h.later()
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
		helpers.assert_true(h.later == nil, "a restart offer never closes by itself")
		helpers.assert_true(h.flow.relaunch())
		helpers.assert_true(h.has("relaunch"))
	end)

	helpers.it("stays open when it was opened with everything already granted", function()
		local h = harness()
		h.flow.open()
		h.answer({ accessibility = "granted", input_monitoring = "granted", screen_recording = "missing" })
		helpers.assert_eq(h.flow.phase(), "done")
		helpers.assert_true(h.later == nil, "nothing changed, so the user closes it")
		helpers.assert_true(h.flow.is_open())
	end)

	helpers.it("a feature's focus makes an optional grant wanted until it arrives", function()
		local h = harness()
		h.flow.open({ focus = "screen_recording", start = "grant" })
		helpers.assert_true(h.has("request:screen_recording") and h.has("drag:screen_recording"))
		h.answer({ accessibility = "granted", input_monitoring = "granted", screen_recording = "missing" })
		helpers.assert_eq(h.flow.phase(), "guiding")
		h.tick()
		h.answer({ screen_recording = "granted" })
		helpers.assert_eq(h.flow.phase(), "restart", "Screen Recording applies at launch")
	end)

	helpers.it("guide start shows only the drag panel: the caller already prompted", function()
		local h = harness()
		h.flow.open({ focus = "accessibility", start = "guide", floating = true })
		helpers.assert_true(h.has("window:true"), "floating before Accessibility is granted")
		helpers.assert_true(h.has("drag:accessibility"))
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
		helpers.assert_true(h.has("drag:remap_input_monitoring"))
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

	helpers.it("closing stops the poll and the drag panel; late reads change nothing", function()
		local h = harness()
		h.flow.open()
		h.flow.grant("accessibility")
		h.flow.close("user", true)
		helpers.assert_true(h.has("cancel:poll") and h.has("hide_drag"))
		helpers.assert_true(not h.has("close_window"), "a window the user closed is not closed again")
		local views = #h.views
		h.answer({ accessibility = "granted" })
		helpers.assert_eq(#h.views, views, "a late read draws nothing")
	end)
end)
