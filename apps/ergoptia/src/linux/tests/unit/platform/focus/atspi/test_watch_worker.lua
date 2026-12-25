--- tests/unit/platform/focus/atspi/test_watch_worker.lua

--- ==============================================================================
--- MODULE: Resident Focus Publication Reentrancy Regressions
--- DESCRIPTION:
--- Synchronous native callbacks cannot revive an interrupted ordinary snapshot
--- or relabel its old query as a newer admission request. Original worker bodies
--- execute over controlled native ports; fresh positive publication stays live.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.platform.focus_watch_worker_fixture")

--- Connects the actual parent watcher and contextual Guard to the actual worker
--- bodies. A controlled native callback moves from ordinary A to password B.
--- @return table guard
--- @return table worker
--- @return function race Arms exactly one old query crossing a newer request.
--- @param counts table|nil Receives the resets and cancellations the guard asks for.
local function parent_fixture(counts)
	local Json = require("core.text.engine.json")
	local worker = Fixture.new()
	local next_message, raced = 1, false
	local epoch, secure = 0, true
	local operation = { started = true }
	function operation:is_running() return true end
	function operation:is_settled() return false end
	function operation:on_settled() end
	function operation:cancel() return false end
	local transport = {}
	function transport.command() return "controlled-resident-worker", {} end
	function transport.cleanup() return true end
	function transport.close() return true end
	function transport.read()
		local message = worker.messages[next_message]
		if not message then return nil, "again" end
		next_message = next_message + 1
		return Json.encode(message) .. "\n"
	end
	function transport.request(request)
		if raced then
			raced = false
			worker.during_check = function() worker.focus("B"); worker.request(request) end
			worker.publish()
		else worker.request(request); worker.publish() end
		return true
	end
	function transport.announce_paste(number, length) worker.announce_paste(number, length); return true end
	local watch = require("platform.focus.atspi_focus_watch").new({
		now_ms = function() return worker.now end, create_transport = function() return transport end,
		start_process = function() return operation end,
		pause = function() worker.now = worker.now + 1; worker.publish() end,
	})
	local guard = require("metrics.engine.focus_guard").new({ watch = watch,
		now_ms = function() return worker.now end,
		detector = {
			invalidateFocus = function() epoch = epoch + 1; secure = true; return epoch end,
			currentEpoch = function() return epoch end,
			publishFocus = function(role, wanted, protected)
				if wanted ~= epoch then return false end; secure = role == 40 or protected; return true
			end,
			isSecureField = function() return secure end,
			getVerdict = function() return secure and "secure" or "insecure" end,
		},
		keystats = { set_secure_field = function(value) secure = value end,
			is_context_protected = function(_, title) return title:find("Private", 1, true) ~= nil end },
		reset_text = function() if counts then counts.resets = counts.resets + 1 end end,
		prediction = { cancel = function() if counts then counts.cancels = counts.cancels + 1 end end },
		capture_context = function() return { app_id = "editor", title = "same-frame", native_identity = "frame:1" } end,
		publish_context = function() return true, false end,
	})
	assert(watch.start()); worker.ready(); assert(watch.pump()); assert(guard.refresh(true))
	assert(guard.blocks_text() == false, "ordinary native field must be an admitted positive control")
	return guard, worker, function() raced = true end, function() guard.stop(); watch.stop() end, watch
end

helpers.describe("resident focus worker: causal publication", function()
	helpers.it("(focus-publication) actual parent Guard blocks password callbacks crossing a newer request", function()
		local guard, worker, race, cleanup = parent_fixture()
		local ok, reason = pcall(function()
			race()
			-- A key sends no query (decided 2026-11-25): the race crosses the
			-- focus refresh's barrier, the request that remains.
			guard.invalidate()
			helpers.assert_eq(guard.refresh(true), false, "the refresh cannot join old ordinary A as the new field")
			helpers.assert_true(guard.blocks_text(), "old-request unknown cannot let the parent accept old ordinary text as a new password query")
			helpers.assert_eq(worker.current, "B")
		end)
		cleanup()
		if not ok then error(reason, 0) end
	end)

	-- An editor marks its document modified at the first key: the field was
	-- withdrawn there, which lost that letter and, on a slow computer, the
	-- prediction of the whole word.
	helpers.it("(focus-retitle) a new title of the focused window keeps the field, the text and the prediction", function()
		local counts = { resets = 0, cancels = 0 }
		local guard, worker, _, cleanup, watch = parent_fixture(counts)
		local ok, reason = pcall(function()
			local owner = assert(guard.capture_field_owner(nil, false), "an output on its way owns the field")
			counts.resets, counts.cancels = 0, 0
			worker.retitle("*same-frame")
			helpers.assert_true(watch.pump())
			helpers.assert_eq(guard.blocks_text(), false, "the key that renamed the window is still in its field")
			helpers.assert_eq(guard.current_context().title, "*same-frame", "the new title is the one judged from now on")
			helpers.assert_eq(counts, { resets = 0, cancels = 0 }, "the typed text and the prediction are kept")
			helpers.assert_true(owner.cached(), "an output on its way keeps its field")
			helpers.assert_true(worker.scheduled, "the field is checked again")
			worker.publish(); helpers.assert_true(watch.pump())
			helpers.assert_eq(guard.blocks_text(), false)
			helpers.assert_eq(counts, { resets = 0, cancels = 0 }, "the same field answers nothing new")
		end)
		cleanup()
		if not ok then error(reason, 0) end
	end)

	helpers.it("(focus-retitle) a title that tells a private window withdraws the field at once", function()
		local counts = { resets = 0, cancels = 0 }
		local guard, worker, _, cleanup, watch = parent_fixture(counts)
		local ok, reason = pcall(function()
			local owner = assert(guard.capture_field_owner(nil, false))
			counts.resets, counts.cancels = 0, 0
			worker.retitle("Private Browsing")
			watch.pump()
			helpers.assert_true(guard.blocks_text(), "nothing is read under the private title")
			helpers.assert_nil(guard.current_context())
			helpers.assert_eq(counts, { resets = 1, cancels = 1 })
			helpers.assert_eq(owner.cached(), false, "no output goes to the private window")
		end)
		cleanup()
		if not ok then error(reason, 0) end
	end)

	helpers.it("(focus-retitle) the title of a field the parent does not hold withdraws its receipt", function()
		local guard, worker, _, cleanup, watch = parent_fixture()
		local ok, reason = pcall(function()
			worker.retitle("*same-frame")
			worker.messages[#worker.messages].path = "/field/other"
			watch.pump()
			helpers.assert_true(guard.blocks_text(), "the focus moved: the old field answers for nothing")
		end)
		cleanup()
		if not ok then error(reason, 0) end
	end)

	helpers.it("(focus-retitle) a title that cannot be sent whole withdraws the receipt", function()
		for _, title in ipairs({ false, ("x"):rep(4096) .. " Private Browsing" }) do
			local state = Fixture.new()
			state.publish()
			local before = #state.messages
			state.retitle(title or nil)
			helpers.assert_eq(#state.messages, before + 1)
			helpers.assert_eq(state.messages[before + 1].kind, "unknown")
			helpers.assert_true(state.scheduled, "a fresh answer is scheduled")
		end
	end)

	for _, mode in ipairs({ "focus", "request", "both" }) do
		helpers.it("(focus-publication) rejects retained query interrupted by " .. mode, function()
			local state = Fixture.new()
			state.during_check = function()
				if mode ~= "request" then state.focus("B") end
				if mode ~= "focus" then state.request(1) end
			end
			state.publish()
			for _, message in ipairs(state.messages) do
				helpers.assert_true(message.kind ~= "snapshot", "a native callback revoked the original query before publication")
			end
			helpers.assert_eq(state.released, 2, "both interrupted retained GObjects must release exactly once")
			state.publish()
			local fresh = state.messages[#state.messages]
			helpers.assert_eq(fresh.kind, "snapshot")
			helpers.assert_eq(fresh.role, mode == "request" and 61 or 40)
			helpers.assert_eq(fresh.request, mode == "focus" and 0 or 1)
			helpers.assert_nil(state.failed)
		end)
	end

	helpers.it("(focus-publication) releases full-scan results interrupted by a native callback", function()
		local state = Fixture.new()
		state.clear_handles()
		state.during_scan = function() state.focus("B"); state.request(1) end
		state.publish()
		helpers.assert_eq(#state.messages, 1)
		helpers.assert_eq(state.messages[1].kind, "unknown")
		helpers.assert_eq(state.released, 2, "an interrupted new scan must release its returned native references")
		state.publish()
		local fresh = state.messages[#state.messages]
		helpers.assert_eq(fresh.kind, "snapshot"); helpers.assert_eq(fresh.role, 40)
		helpers.assert_eq(fresh.path, "/field/B"); helpers.assert_eq(fresh.request, 1)
	end)

	helpers.it("(focus-publication) nested GLib publication cannot query the same retained objects twice", function()
		local state = Fixture.new()
		state.during_check = state.publish
		state.publish()
		helpers.assert_eq(state.checks, 1, "synchronous GLib reentry cannot start a second native focus query")
		helpers.assert_eq(#state.messages, 1)
		helpers.assert_eq(state.messages[1].role, 61)
	end)

	helpers.it("(focus-role-event) a role change of the focused control revokes its receipt and republishes", function()
		local state = Fixture.new()
		state.publish()
		helpers.assert_eq(state.messages[#state.messages].role, 61)
		local before = #state.messages
		state.role_change("A", 40)
		helpers.assert_eq(state.messages[before + 1].kind, "unknown", "the old ordinary receipt is withdrawn at once")
		helpers.assert_true(state.scheduled, "a fresh answer is scheduled")
		state.publish()
		local fresh = state.messages[#state.messages]
		helpers.assert_eq(fresh.kind, "snapshot")
		helpers.assert_eq(fresh.role, 40, "the same object now answers as a password field")
		helpers.assert_eq(fresh.path, "/field/A", "the control keeps its identity")
	end)

	helpers.it("(focus-role-event) ignores the role change of a control that is not focused", function()
		local state = Fixture.new()
		state.publish()
		local before = #state.messages
		state.role_change("B", 61)
		helpers.assert_eq(#state.messages, before, "another control's role leaves the receipt alone")
		helpers.assert_eq(state.events_freed, 1, "the native event is still freed")
	end)

	helpers.it("(focus-role-event) subscribes to the role property event", function()
		local subscribed = {}
		for _, event_type in ipairs(require("platform.focus.atspi_focus_watch_worker").EVENT_TYPES) do
			subscribed[event_type] = true
		end
		helpers.assert_true(subscribed["object:property-change:accessible-role"], "a role change is an event")
		helpers.assert_true(subscribed["object:state-changed:focused"], "a focus change is an event")
	end)

	--- A worker whose held ordinary field silently became a password field.
	local function silently_hidden()
		local state = Fixture.new()
		state.clear_handles() -- The field is found by a scan, as at startup.
		state.publish()
		helpers.assert_eq(state.messages[#state.messages].role, 61)
		state.silent_role_change("A", 40)
		return state, #state.messages
	end

	helpers.it("(focus-silent-role) the first character typed withdraws a field that became a password field without an event", function()
		local state, before = silently_hidden()
		state.caret_moved("A")
		state.run_idle()
		helpers.assert_eq(state.messages[before + 1].kind, "unknown", "the ordinary receipt is withdrawn before anything else")
		helpers.assert_eq(state.caret_reads, 0, "no caret of a field whose verdict is unknown")
		state.publish()
		helpers.assert_eq(state.messages[#state.messages].role, 40, "the same object now answers as a password field")
		local settled = #state.messages
		state.now = state.now + 1000 -- Past the caret read interval.
		state.caret_moved("A")
		state.run_idle()
		for index = settled + 1, #state.messages do
			helpers.assert_eq(state.messages[index].kind, "caret", "the held role is the new one: no second withdrawal")
		end
	end)

	helpers.it("(focus-silent-role) an untouched field is asked once per lease, not on every heartbeat", function()
		local state, before = silently_hidden()
		state.beat(250); state.beat(250); state.beat(250)
		helpers.assert_eq(state.failed, nil, "the heartbeat runs")
		helpers.assert_eq(state.role_reads, 0, "a heartbeat within the lease asks the application nothing")
		state.beat(250)
		helpers.assert_eq(state.role_reads, 1)
		helpers.assert_eq(state.messages[#state.messages].kind, "unknown", "the stale receipt is withdrawn")
		for index = before + 1, #state.messages - 1 do helpers.assert_eq(state.messages[index].kind, "heartbeat") end
	end)

	helpers.it("(focus-silent-role) an application too busy to answer keeps its receipt", function()
		local state = Fixture.new()
		state.clear_handles()
		state.publish()
		state.busy = true
		state.beat(1000)
		helpers.assert_eq(state.role_reads, 1)
		helpers.assert_eq(state.messages[#state.messages].kind, "heartbeat", "silence is no news of the field")
	end)

	helpers.it("(focus-silent-role) a new title carries the role the field has now", function()
		local state = Fixture.new()
		state.publish()
		state.role_change("A", 40)
		state.publish()
		state.retitle("Sign in")
		local message = state.messages[#state.messages]
		helpers.assert_eq(message.kind, "title")
		helpers.assert_eq(message.role, 40, "a title must not bring back the ordinary role")
	end)

	helpers.it("(focus-publication) ignores child names and preserves an unchanged ordinary positive", function()
		local state = Fixture.new()
		state.during_check = state.child_name
		state.publish()
		helpers.assert_eq(#state.messages, 1)
		helpers.assert_eq(state.messages[1].kind, "snapshot")
		helpers.assert_eq(state.messages[1].role, 61)
		helpers.assert_eq(state.events_freed, 1)
		helpers.assert_eq(state.released, 0)
	end)

	helpers.it("(caret-tooltip) reads the caret only when the focused field's own caret moves", function()
		local state = Fixture.new()
		state.caret_moved("B")
		helpers.assert_eq(state.scheduled, nil, "another field's caret move schedules no read")
		helpers.assert_eq(#state.messages, 0, "and publishes nothing")
		helpers.assert_eq(state.events_freed, 1, "the event is freed either way")
		state.caret_moved("A")
		helpers.assert_eq(state.scheduled, true, "the focused field's caret move schedules one idle read")
		helpers.assert_eq(#state.messages, 0, "a caret move changes no focus authority")
		helpers.assert_eq(state.checks, 0, "nor asks the focus again")
	end)
end)

helpers.describe("resident focus worker: a paste the field took (paste-field-report)", function()
	--- The numbers of the pastes the worker reported.
	local function pasted(state)
		local numbers = {}
		for _, message in ipairs(state.messages) do
			if message.kind == "pasted" then numbers[#numbers + 1] = message.paste end
		end
		return numbers
	end

	helpers.it("(paste-field-report) reports the caret's jump, never the Backspaces before it", function()
		local state = Fixture.new()
		state.caret_moved("A", 10)
		state.announce_paste(1, 2)
		for _, offset in ipairs({ 9, 8, 7 }) do state.caret_moved("A", offset) end
		helpers.assert_eq(pasted(state), {})
		state.caret_moved("B", 40)
		helpers.assert_eq(pasted(state), {}, "another field's caret says nothing")
		state.caret_moved("A", 9)
		helpers.assert_eq(pasted(state), { 1 })
		state.caret_moved("A", 20)
		helpers.assert_eq(pasted(state), { 1 }, "reported once")
		helpers.assert_eq(state.offset_reads, 0, "a caret already known is not asked")
	end)

	helpers.it("(paste-field-report) asks the caret once when the focus came back for the paste", function()
		local state = Fixture.new()
		state.fields.A.offset = 4
		state.publish_and_locate()
		helpers.assert_eq(state.offset_reads, 0, "no paste is awaited")
		state.announce_paste(1, 3)
		helpers.assert_eq(state.offset_reads, 1)
		-- The session's writer takes the focus and gives it back
		state.focus("A")
		state.fields.A.offset = 5
		state.publish_and_locate()
		state.caret_moved("A", 7)
		helpers.assert_eq(pasted(state), {}, "the offset of before the change no longer counts")
		state.caret_moved("A", 8)
		helpers.assert_eq(pasted(state), { 1 })
	end)

	helpers.it("(paste-field-report) the parent answers for the last announced paste only", function()
		local _, worker, _, cleanup, watch = parent_fixture()
		local ok, reason = pcall(function()
			worker.caret_moved("A", 10)
			helpers.assert_eq(watch.paste_taken(), false, "no paste was announced")
			helpers.assert_true(watch.announce_paste(3))
			worker.caret_moved("A", 13)
			helpers.assert_true(watch.announce_paste(5))
			helpers.assert_eq(watch.paste_taken(), false, "a late report of the paste before")
			worker.caret_moved("A", 18)
			helpers.assert_true(watch.paste_taken())
			helpers.assert_true(watch.snapshot() ~= nil, "the field's receipt is kept")
		end)
		cleanup()
		if not ok then error(reason, 0) end
		helpers.assert_eq(watch.announce_paste(3), false, "a stopped watcher announces nothing")
	end)

	helpers.it("(paste-field-report) a field without a caret reports nothing", function()
		local state = Fixture.new()
		state.announce_paste(1, 1)
		helpers.assert_eq(pasted(state), {})
		helpers.assert_nil(state.failed)
	end)
end)
