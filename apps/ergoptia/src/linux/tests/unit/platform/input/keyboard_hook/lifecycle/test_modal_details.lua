--- tests/unit/platform/input/keyboard_hook/lifecycle/test_modal_details.lua

--- ==============================================================================
--- MODULE: What A Dialog's Caller And The Log Learn
--- DESCRIPTION:
--- A dialog that could not open answers nil and why, its observer hears a
--- refusal and never a success, and a capture it ended names the device or the
--- key. A mouse and a replaced engine count like the keyboards.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT, MOUSE = "/dev/input/event1", "/dev/input/event2", "/dev/input/event7"
local MOUSE_SLOT = "pointer:" .. MOUSE
local BOTH = { LEFT, RIGHT }

local function refuse() return false end
local function plain(w) return Session.engine(w, { [58] = 29 }) end
local function framed(w) return Session.engine(w, { [58] = 29 }, true) end

--- Runs a dialog; what its caller and its observer were given, and the end.
local function ask(w, dialog)
	local receipts, ran = {}, false
	local answer, why = w.hook.while_released(function()
		ran = true
		return dialog and dialog(w) or "answer"
	end, { observer = function(stage, receipt)
		receipts[#receipts + 1] = { stage, receipt.ok, receipt.reason }
	end })
	local stop = w.hook.last_stop()
	return { ran = ran, answer = answer, why = why, receipts = receipts, detail = stop and stop.detail }
end

--- Requires a dialog that never opened.
local function assert_refused(outcome, reason, why, detail, label)
	helpers.assert_eq({ outcome.ran, outcome.answer, outcome.why }, { false, nil, why }, label)
	helpers.assert_eq(outcome.receipts, { { "refused", false, reason } }, label)
	helpers.assert_eq(outcome.detail, detail, label)
end

helpers.describe("dialog details: one that did not open", function()

	helpers.it("answers nil and why", function()
		local emergency = "could not release virtual keys before a dialog: "
		local cases = {
			{ "the engine did not settle", { engine = framed }, function(w) w.on.ack_retirement = refuse end,
				"release_failed", "combination key retirement refused" },
			{ "a key stayed down", {}, function(w) w.type(LEFT, { 30, 1 }); w.refused.emit["30:0"] = true end,
				"release_failed", "virtual key retirement refused", "raw ownership settlement failed (code=30 value=0): debt" },
			{ "the layout raised as Shift was lifted", {}, function(w)
				w.type(LEFT, { 42, 1 })
				w.on.process = function() error("controlled layout failure", 0) end
			end, "release_failed", "virtual key retirement refused", emergency .. "release refused" },
			{ "the layout refused to lift Shift", {}, function(w)
				w.type(LEFT, { 42, 1 })
				w.on.process = function() return nil, nil, "keymap lost" end
			end, "release_failed", "virtual key retirement refused", emergency .. "departed modifier capture refused: keymap lost" },
			{ "a keyboard stayed grabbed", {}, function(w) w.refused.ungrab["keyboard:" .. RIGHT] = true end,
				"ungrab_failed", "keyboard release refused", "could not release the keyboard before a dialog: " .. RIGHT },
		}
		for _, case in ipairs(cases) do
			case[2].keyboards = BOTH
			Session.run(case[2], function(w)
				case[3](w)
				local outcome = ask(w)
				w.on = {}
				assert_refused(outcome, case[4], case[5], case[6], case[1])
			end)
		end
	end)

	helpers.it("answers why on a stopped hook and inside a move too", function()
		Session.run({ engine = framed }, function(w)
			w.hook.stop()
			w.on.ack_retirement = refuse
			assert_refused(ask(w), "release_failed", "combination key retirement refused", "stopped by its owner")
		end)
		Session.run({}, function(w)
			local inside
			w.on.open = function(open, path, slot)
				inside = ask(w)
				return open(path, slot)
			end
			w.keyboards = BOTH
			w.check()
			assert_refused(inside, "reconciliation_pending", "source reconciliation is already pending")
		end)
	end)

	helpers.it("lets the next session start", function()
		Session.run({ keyboards = BOTH }, function(w)
			w.refused.ungrab["keyboard:" .. RIGHT] = true
			ask(w)
			w.refused.ungrab = {}
			helpers.assert_eq(w.hook.start(w.start_options), true)
			helpers.assert_eq(ask(w).answer, "answer")
		end)
	end)

end)

helpers.describe("dialog details: a mouse the layer holds", function()

	--- Runs `body` over a capture whose layer holds the mouse.
	local function holding(body)
		Session.run({ pointers = { MOUSE }, start = { onEmitRelative = function() return true end }, engine = function(w)
			local engine = plain(w)
			engine.pointer_bound = function() return w.unbound_mouse ~= true end
			return engine
		end }, function(w)
			w.masks[MOUSE] = 7
			w.type(LEFT, { 30, 1 }, { 30, 0 })
			helpers.assert_eq(w.reader.is_grabbed(MOUSE_SLOT), true, "the layer takes the mouse")
			body(w)
		end)
	end

	helpers.it("goes back for the dialog, or keeps it from opening", function()
		holding(function(w)
			local during
			ask(w, function() during = w.reader.is_grabbed(MOUSE_SLOT); return "answer" end)
			helpers.assert_eq({ during, w.hook.isRunning() }, { false, true })
		end)
		for _, answer in ipairs({ refuse, function() error("controlled ungrab failure", 0) end }) do
			holding(function(w)
				w.on.ungrab = function(ungrab, slot) if slot == MOUSE_SLOT then return answer() end; return ungrab(slot) end
				assert_refused(ask(w), "ungrab_failed", "pointer release refused", "could not release the pointer before a dialog: " .. MOUSE)
			end)
		end
	end)

	helpers.it("is taken again by the session after a stop", function()
		for _, how in ipairs({ "stop", "emergency_stop" }) do
			holding(function(w)
				w.hook[how]("ended")
				helpers.assert_eq(w.hook.start(w.start_options), true)
				w.type(LEFT, { 30, 1 }, { 30, 0 })
				helpers.assert_eq(w.reader.is_grabbed(MOUSE_SLOT), true, how)
			end)
		end
	end)

	helpers.it("is taken again when it comes back", function()
		holding(function(w)
			for _, pointers in ipairs({ {}, { MOUSE } }) do
				w.pointers = pointers
				helpers.assert_eq(w.check(), true)
			end
			w.type(LEFT, { 30, 1 }, { 30, 0 })
			helpers.assert_eq(w.reader.is_grabbed(MOUSE_SLOT), true)
		end)
	end)

	helpers.it("is given back while a key of the keyboard is down", function()
		holding(function(w)
			w.type(LEFT, { 48, 1 })
			w.pointers = { MOUSE, "/dev/input/event8" }
			helpers.assert_eq(w.check(), true)
			w.unbound_mouse = true
			w.type(LEFT, { 30, 1 })
			helpers.assert_eq(w.reader.is_grabbed(MOUSE_SLOT), false)
		end)
	end)

end)

helpers.describe("dialog details: a capture that could not come back", function()

	local AFTER, UNPROVEN = "could not restore keyboard capture after a dialog: ", "native state reconciliation refused"

	helpers.it("names what failed", function()
		local cases = {
			["regrab_failed"] = function(w) w.refused.grab["keyboard:" .. LEFT] = true end,
			["resynchronisation_failed"] = function(w) w.hook.set_remapper(nil) end,
			["original_open_replaced"] = function(w) w.reader.close("keyboard:" .. LEFT); w.reader.open(LEFT, "keyboard:" .. LEFT) end,
		}
		for reason, break_it in pairs(cases) do
			for _, managed in ipairs({ true, false }) do
				Session.run({ managed = managed, engine = framed }, function(w)
					local outcome = ask(w, break_it)
					helpers.assert_eq({ outcome.answer, outcome.detail, w.hook.isRunning() }, { "answer", reason == "resynchronisation_failed" and UNPROVEN or AFTER .. reason, false }, reason)
					helpers.assert_eq(outcome.receipts, { { "refused", false, reason } })
					w.refused.grab = {}
					if reason == "original_open_replaced" then w.reader.close("keyboard:" .. LEFT) end
					helpers.assert_eq(w.hook.start(w.start_options), true, "and the next session starts")
				end)
			end
		end
	end)

	helpers.it("ends when the kernel's answer is not about the keyboards asked for", function()
		local alterations = {
			["one is missing"] = function(rows) rows[2] = nil end,
			["another slot"] = function(rows) rows[2].slot = "keyboard:x" end,
			["another device"] = function(rows) rows[2].source = "/dev/input/event9" end,
			["no lease"] = function(rows) rows[2].lease = nil end,
			["no observer"] = function(rows) rows[2].observer = true end,
		}
		for label, alter in pairs(alterations) do
			for _, managed in ipairs({ true, false }) do
				Session.run({ keyboards = BOTH, managed = managed }, function(w)
					w.on.reconcile_sources = function(reconcile, slots, restore, originals)
						return reconcile(slots, function(rows) alter(rows); return restore(rows) end, originals)
					end
					helpers.assert_eq({ ask(w).detail, w.hook.isRunning() }, { UNPROVEN, false }, label)
				end)
			end
		end
	end)

	helpers.it("ends when an engine of combinations gets no current right again", function()
		for _, port in ipairs({ "capture_input_owner", "input_owner_current" }) do
			Session.run({ engine = framed }, function(w)
				local outcome = ask(w, function() w.on[port] = function() return nil end end)
				helpers.assert_eq({ outcome.detail, w.hook.isRunning() }, { UNPROVEN, false }, port)
			end)
		end
	end)

	helpers.it("keeps the mice of an owned capture, and ends without a right on one", function()
		for _, refused in ipairs({ false, true }) do
			Session.run({ managed = true, pointers = { MOUSE }, start = { onClick = function() end } }, function(w)
				ask(w, function() w.refused.lease[MOUSE_SLOT] = refused or nil end)
				helpers.assert_eq(w.hook.isRunning(), not refused)
				if not refused then helpers.assert_eq({ w.check(), w.hook.isRunning() }, { true, true }) end
			end)
		end
	end)

end)

helpers.describe("dialog details: keys typed into it, and its end", function()

	helpers.it("are all dropped, however slowly the queue empties", function()
		local typed = {}
		Session.run({ start = { onChar = function(char) typed[#typed + 1] = char end } }, function(w)
			w.on.drain = function(_, handler, slot)
				local event = w.reader.read_event(slot)
				if event then handler(event) end
				return event and 1 or 0
			end
			ask(w, function() w.key(LEFT, 48, 1); w.key(LEFT, 48, 0); w.key(LEFT, 46, 1); w.key(LEFT, 46, 0) end)
			w.type(LEFT, { 30, 1 })
			helpers.assert_eq(typed, { "a" })
		end)
	end)

	helpers.it("names the callback that failed around it", function()
		Session.run({}, function(w)
			w.hook.while_released(function() end, { observer = function() error("observer died", 0) end })
			helpers.assert_eq(w.hook.last_stop().detail, "modal restoration observer failed")
		end)
		Session.run({}, function(w)
			w.on.desync = function() error("owner died", 0) end
			ask(w)
			helpers.assert_eq(w.hook.last_stop().detail, "input-desync callback failed")
		end)
	end)

	helpers.it("passes its own failure on unchanged when the observer fails too", function()
		Session.run({}, function(w)
			local heard = {}
			local ok, failure = pcall(w.hook.while_released, function() error("the dialog failed", 0) end, { observer = function(stage, receipt)
				heard[#heard + 1] = stage .. " " .. tostring(receipt.reason)
				if stage == "before" then error("observer died", 0) end
			end })
			helpers.assert_eq({ ok, failure, heard }, { false, "the dialog failed", { "before nil", "refused observer_failed" } })
		end)
	end)

	helpers.it("is noted when the keyboard goes and when it comes back", function()
		Session.run({}, function(w)
			w.said = {}
			ask(w)
			helpers.assert_eq(w.said, { "Keyboard released to the desktop for a dialog.", "Keyboard taken back after a dialog." })
		end)
	end)

end)
