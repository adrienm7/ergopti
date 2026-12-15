--- onboarding/engine/permissions.lua

--- ==============================================================================
--- MODULE: Permissions Assistant Flow
--- DESCRIPTION:
--- The state machine of the permissions assistant: which macOS privacy grants
--- the driver needs, what each one currently reads, which one the user is
--- being walked through, and when the assistant is done or needs a restart.
---
--- FEATURES & RATIONALE:
--- 1. One catalogue: every grant the assistant guides is declared once below,
---    with the System Settings pane it lives in, whether macOS has a request
---    prompt for it, whether it can be dragged into its list, and whether
---    macOS applies it only after a restart of the app.
--- 2. No documentation to read: granting a permission is one click. The click
---    asks macOS for its own prompt where one exists, opens the exact pane and
---    shows the floating panel whose app icon is dragged into the list, so the
---    user never looks for the + button and the app's install path.
--- 3. Live statuses: a poll reads every applicable grant while the assistant
---    is open. When the grant being guided arrives, the flow moves on to the
---    next missing one by itself; when every wanted grant is there it closes,
---    or offers a restart when a grant macOS applies only to a new process
---    arrived in this session.
--- 4. Pure: every effect goes through an injected port, so the flow is tested
---    with fakes and no Mac.
--- 5. Optional grants never block: Screen Recording and the remap runtime's
---    Input Monitoring are guided on request but do not keep the assistant
---    open; a grant macOS gives no way to read is shown as such and never
---    waited for.
--- ==============================================================================

local M = {}

local Logger = require("core.logger.engine.logger")

local LOG = "onboarding.permissions"

--- Seconds between two reads of every grant while the assistant guides.
--- @return number seconds
local function poll_seconds()
	return require("core.timing.engine.timings").sec("ui", "permissions_assistant_poll_ms")
end

--- Seconds the "everything is allowed" state stays on screen before closing.
--- @return number seconds
local function done_close_seconds()
	return require("core.timing.engine.timings").sec("ui", "permissions_assistant_done_close_ms")
end

--- Statuses a read answers.
M.status = { granted = "granted", missing = "missing", unknown = "unknown", checking = "checking" }

--- Phases of the flow.
M.phase_name = { closed = "closed", guiding = "guiding", done = "done", restart = "restart" }

--- The grants the assistant guides, in the order it walks them.
--- pane: privacy_settings pane id, or "driver_extensions";
--- required: keeps the assistant open until granted;
--- prompt: macOS has a request call that shows its own prompt;
--- drag: what the floating panel offers to drag ("app" or "remap_core"), nil when the list takes no app;
--- restart: macOS applies the grant only to a process started after it;
--- checkable: false when no API reads the grant;
--- owned_runtime: applies only while the owned remap runtime is installed.
M.PERMISSIONS = {
	{ id = "accessibility", pane = "accessibility", required = true, prompt = true, drag = "app",
		restart = false, checkable = true },
	{ id = "input_monitoring", pane = "input_monitoring", required = true, prompt = true, drag = "app",
		restart = true, checkable = true },
	{ id = "screen_recording", pane = "screen_recording", required = false, prompt = true, drag = "app",
		restart = true, checkable = true },
	{ id = "driver_extension", pane = "driver_extensions", required = true, prompt = false, drag = nil,
		restart = false, checkable = true, owned_runtime = true },
	{ id = "remap_input_monitoring", pane = "input_monitoring", required = false, prompt = false,
		drag = "remap_core", restart = false, checkable = false, owned_runtime = true },
}

local BY_ID = {}
for _, def in ipairs(M.PERMISSIONS) do BY_ID[def.id] = def end

local PORTS = { "applicable", "read", "request", "open_pane", "show_drag", "hide_drag", "show_window",
	"update_window", "raise_window", "close_window", "relaunch", "every", "after", "cancel" }

local STARTS = { show = true, guide = true, grant = true }





-- ==========================
-- ==========================
-- ======= 1/ Helpers =======
-- ==========================
-- ==========================

--- Returns the declaration of one grant.
--- @param id string Permission id.
--- @return table def
function M.definition(id)
	local def = BY_ID[id]
	if def == nil then error("onboarding.engine.permissions: unknown permission " .. tostring(id), 2) end
	return def
end

--- Normalises a read answer onto the closed statuses.
--- @param status any Read answer.
--- @return string status
local function closed_status(status)
	if status == M.status.granted or status == M.status.missing then return status end
	return M.status.unknown
end

--- Calls one port, logging a raise as an error.
--- @param ports table Ports.
--- @param name string Port name.
--- @return boolean ok, any ... Every result of the port.
local function call(ports, name, ...)
	local results = table.pack(xpcall(ports[name], debug.traceback, ...))
	if not results[1] then Logger.error(LOG, "The %s port raised: %s.", name, tostring(results[2])) end
	return table.unpack(results, 1, results.n)
end





-- =======================
-- =======================
-- ======= 2/ Flow =======
-- =======================
-- =======================

--- Creates a flow bound to its ports.
--- Port contracts:
---   applicable(id) -> boolean: the grant concerns this Mac now;
---   read(id, fn(status)): granted, missing or unknown, asynchronously;
---   request(id) -> ok, detail: asks macOS for its prompt;
---   open_pane(id) -> ok: opens the exact System Settings pane;
---   show_drag(id) -> ok: shows the floating panel to drag from; hide_drag();
---   show_window(view, floating) -> ok; update_window(view); raise_window(); close_window();
---   relaunch() -> ok: restarts the app;
---   every(seconds, fn) -> handle, committed; after(seconds, fn) -> handle, committed; cancel(handle).
--- @param ports table The ports above.
--- @return table flow
function M.new(ports)
	if type(ports) ~= "table" then error("onboarding.engine.permissions.new: ports must be a table", 2) end
	for _, name in ipairs(PORTS) do
		if type(ports[name]) ~= "function" then
			error("onboarding.engine.permissions.new: missing port " .. name, 2)
		end
	end
	local flow = {}
	local s = {
		phase = M.phase_name.closed, statuses = {}, wanted = {}, inflight = {}, granted_now = {},
		drag_failed = {}, focus = nil, engaged = false, restart_needed = false,
		timer = nil, close_timer = nil, applicable = {},
	}

	--- The ids that apply on this Mac, read when the window opens.
	local function refresh_applicable()
		s.applicable = {}
		for _, def in ipairs(M.PERMISSIONS) do
			local ok, applies = call(ports, "applicable", def.id)
			s.applicable[def.id] = ok and applies == true
		end
	end

	local function is_open() return s.phase ~= M.phase_name.closed end

	--- The first wanted, readable grant that is still missing.
	local function next_missing()
		for _, def in ipairs(M.PERMISSIONS) do
			if s.applicable[def.id] and def.checkable and s.wanted[def.id] and s.statuses[def.id] ~= M.status.granted then
				return def.id
			end
		end
		return nil
	end

	--- Whether every wanted, readable grant reads granted.
	local function complete()
		for _, def in ipairs(M.PERMISSIONS) do
			if s.applicable[def.id] and def.checkable and s.wanted[def.id] and s.statuses[def.id] ~= M.status.granted then
				return false
			end
		end
		return true
	end

	--- Builds what the window draws.
	--- @return table view
	function flow.view()
		local rows = {}
		for _, def in ipairs(M.PERMISSIONS) do
			if s.applicable[def.id] then
				rows[#rows + 1] = {
					id = def.id,
					status = def.checkable and (s.statuses[def.id] or M.status.checking) or M.status.unknown,
					required = def.required,
					focused = s.focus == def.id,
					drag_failed = s.drag_failed[def.id] == true,
				}
			end
		end
		return { state = s.phase, focus = s.focus, rows = rows, restart_needed = s.restart_needed }
	end

	local function render()
		if is_open() then call(ports, "update_window", flow.view()) end
	end

	local function stop_poll()
		if s.timer ~= nil then
			call(ports, "cancel", s.timer)
			s.timer = nil
		end
	end

	local function hide_drag()
		call(ports, "hide_drag")
	end

	local poll

	local function start_poll()
		if s.timer ~= nil then return true end
		local ok, handle, committed = call(ports, "every", poll_seconds(), function() poll() end)
		if not ok or committed ~= true then
			Logger.error(LOG, "The permissions poll could not be armed; statuses stay as last read.")
			return false
		end
		s.timer = handle
		return true
	end

	--- Ends the guiding phase once every wanted grant is there.
	local function settle_if_complete()
		if s.phase ~= M.phase_name.guiding or not complete() then return end
		stop_poll()
		hide_drag()
		s.focus = nil
		if s.restart_needed then
			s.phase = M.phase_name.restart
			Logger.info(LOG, "Every wanted permission is granted; macOS applies some only after a restart.")
			render()
			return
		end
		s.phase = M.phase_name.done
		Logger.success(LOG, "Every wanted permission is granted.")
		render()
		if next(s.granted_now) ~= nil then
			local ok, handle, committed = call(ports, "after", done_close_seconds(), function()
				s.close_timer = nil
				if s.phase == M.phase_name.done then flow.close("done") end
			end)
			if ok and committed == true then s.close_timer = handle
			else Logger.warn(LOG, "The assistant could not schedule its own close; it stays open.") end
		end
	end

	--- Asks for one grant: macOS's prompt, the exact pane and the drag panel.
	--- @param id string Permission id.
	--- @return boolean started
	function flow.grant(id)
		local def = M.definition(id)
		if not is_open() or not s.applicable[id] then return false end
		Logger.start(LOG, "Guiding the %s permission…", id)
		s.engaged = true
		s.wanted[id] = true
		s.focus = id
		if s.phase ~= M.phase_name.guiding then
			s.phase = M.phase_name.guiding
			if s.close_timer ~= nil then call(ports, "cancel", s.close_timer); s.close_timer = nil end
			start_poll()
		end
		if def.prompt and s.statuses[id] ~= M.status.granted then
			local ok, requested, detail = call(ports, "request", id)
			if ok and requested ~= true then
				Logger.warn(LOG, "macOS's %s prompt could not be requested: %s.", id, tostring(detail))
			end
		end
		local opened_ok, opened = call(ports, "open_pane", id)
		if not opened_ok or opened ~= true then
			Logger.error(LOG, "The %s pane could not be opened.", id)
		end
		hide_drag()
		if def.drag ~= nil then
			local shown_ok, shown = call(ports, "show_drag", id)
			s.drag_failed[id] = not (shown_ok and shown == true)
			if s.drag_failed[id] then Logger.error(LOG, "The drag panel of %s could not be shown.", id) end
		end
		Logger.success(LOG, "The %s permission is being guided.", id)
		render()
		return true
	end

	--- Records one read and moves the flow on.
	--- @param id string Permission id.
	--- @param status any Read answer.
	function flow.on_status(id, status)
		s.inflight[id] = nil
		if not is_open() then return end
		local def = M.definition(id)
		local now = closed_status(status)
		local before = s.statuses[id]
		if before == now then return end
		s.statuses[id] = now
		Logger.info(LOG, "The %s permission reads %s.", id, now)
		if before == M.status.missing and now == M.status.granted then
			s.granted_now[id] = true
			if def.restart then s.restart_needed = true end
		end
		if s.focus == id and now == M.status.granted then
			hide_drag()
			s.focus = nil
			local following = next_missing()
			if following ~= nil and s.engaged and s.phase == M.phase_name.guiding then
				flow.grant(following)
				return
			end
			s.focus = following
		end
		settle_if_complete()
		render()
	end

	--- Reads every applicable, readable grant not already being read.
	poll = function()
		if not is_open() then return end
		for _, def in ipairs(M.PERMISSIONS) do
			if s.applicable[def.id] and def.checkable and not s.inflight[def.id] then
				s.inflight[def.id] = true
				local id = def.id
				local ok = call(ports, "read", id, function(status) flow.on_status(id, status) end)
				if not ok then s.inflight[id] = nil end
			end
		end
	end
	flow.poll = function() poll() end

	--- Opens the assistant, or raises it and moves its focus when it is open.
	--- @param opts table|nil { focus = id|nil, start = "show"|"guide"|"grant"|nil,
	---        floating = boolean (shown before Accessibility is granted) }.
	--- @return boolean shown
	function flow.open(opts)
		opts = opts or {}
		if opts.focus ~= nil then M.definition(opts.focus) end
		local start = opts.start or "show"
		if not STARTS[start] then error("onboarding.engine.permissions.open: unknown start " .. tostring(start), 2) end
		if not is_open() then
			refresh_applicable()
			s.statuses, s.inflight, s.granted_now, s.drag_failed = {}, {}, {}, {}
			s.wanted, s.engaged, s.restart_needed, s.focus = {}, false, false, nil
			for _, def in ipairs(M.PERMISSIONS) do
				if def.required then s.wanted[def.id] = true end
			end
			s.phase = M.phase_name.guiding
			local ok, shown = call(ports, "show_window", flow.view(), opts.floating == true)
			if not ok or shown ~= true then
				s.phase = M.phase_name.closed
				Logger.error(LOG, "The permissions assistant window could not open.")
				return false
			end
			Logger.info(LOG, "The permissions assistant is open.")
			start_poll()
			poll()
		else
			call(ports, "raise_window")
		end
		local focus = opts.focus
		if focus ~= nil and s.applicable[focus] then
			s.wanted[focus] = true
			if start == "grant" then
				flow.grant(focus)
			elseif start == "guide" then
				-- The caller already asked macOS and opened the pane: only the drag panel is missing.
				s.engaged, s.focus = true, focus
				local def = M.definition(focus)
				hide_drag()
				if def.drag ~= nil then
					local shown_ok, shown = call(ports, "show_drag", focus)
					s.drag_failed[focus] = not (shown_ok and shown == true)
				end
			else
				s.focus = focus
			end
		end
		render()
		return true
	end

	--- Restarts the app so the grants macOS applies at launch take effect.
	--- @return boolean accepted
	function flow.relaunch()
		Logger.info(LOG, "Restarting the app for the permissions macOS applies at launch.")
		local ok, accepted = call(ports, "relaunch")
		if not ok or accepted ~= true then
			Logger.error(LOG, "The restart was refused.")
			return false
		end
		return true
	end

	--- Closes the assistant and everything it shows.
	--- @param reason string Why it closes (logged).
	--- @param window_gone boolean|nil The user already closed the window.
	function flow.close(reason, window_gone)
		if not is_open() then return end
		s.phase = M.phase_name.closed
		stop_poll()
		if s.close_timer ~= nil then call(ports, "cancel", s.close_timer); s.close_timer = nil end
		hide_drag()
		s.focus = nil
		if window_gone ~= true then call(ports, "close_window") end
		Logger.info(LOG, "The permissions assistant closed (%s).", tostring(reason))
	end

	--- @return boolean open
	function flow.is_open() return is_open() end

	--- @return string phase
	function flow.phase() return s.phase end

	return flow
end

--- Reads every applicable, required, readable grant once and reports the
--- missing ones, in catalogue order. A grant whose read fails counts as not
--- missing: only a proven refusal opens the assistant by itself.
--- @param ports table { applicable(id), read(id, fn(status)) }.
--- @param callback function fn(missing_ids).
function M.check_required(ports, callback)
	local pending, answers, order = 0, {}, {}
	local finished = false
	local function finish()
		if finished or pending > 0 then return end
		finished = true
		local missing = {}
		for _, id in ipairs(order) do
			if answers[id] == M.status.missing then missing[#missing + 1] = id end
		end
		callback(missing)
	end
	for _, def in ipairs(M.PERMISSIONS) do
		if def.required and def.checkable and ports.applicable(def.id) == true then
			order[#order + 1] = def.id
			pending = pending + 1
		end
	end
	for _, id in ipairs(order) do
		ports.read(id, function(status)
			if answers[id] ~= nil then return end
			answers[id] = closed_status(status)
			pending = pending - 1
			finish()
		end)
	end
	finish()
end

return M
