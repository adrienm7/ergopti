--- tests/unit/platform/input/keyboard_hook/lifecycle/test_layout_refresh.lua

--- ==============================================================================
--- MODULE: Another Keymap Under Held Keys
--- DESCRIPTION:
--- Changing the keymap while keys are down must keep the modifiers the desktop
--- still sees, read them under the new map, and either finish or leave the old
--- map in charge. When neither is certain the capture ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.keyboard_hook_lifecycle.session")

local LEFT, RIGHT = "/dev/input/event1", "/dev/input/event2"

local function yes() return true end

--- What the menu does: names the family and loads the other map.
local function change(w)
	return function()
		w.note("refresh")
		w.hook.set_layout("azerty")
		w.map = w.map + 1
		return true
	end
end

--- Requires a refused refresh, and either the old map kept or the capture ended.
--- @param w table
--- @param applied boolean
--- @param kept boolean Whether the old map must stay in charge.
--- @param label string
local function assert_refused(w, applied, kept, label)
	helpers.assert_eq(applied, false, label .. ": it is not applied")
	helpers.assert_eq({ w.hook.isRunning(), w.reader.is_open("keyboard:" .. LEFT) }, { kept, kept },
		label .. (kept and ": the old map still types" or ": no map is certain, so the capture ends"))
	if kept then helpers.assert_eq(w.hook.get_layout(), "qwerty", label .. ": the old family is reported") end
end





-- =======================================
-- =======================================
-- ======= 1/ A refresh that works =======
-- =======================================
-- =======================================

helpers.describe("keyboard hook: a keymap changed under held keys", function()

	helpers.it("feeds the held modifiers to the new map once each, in press order, and types nothing", function()
		Session.run({ keyboards = { LEFT, RIGHT }, managed = true }, function(w)
			w.type(LEFT, { 42, 1 }, { 30, 1 }, { 29, 1 })
			w.type(RIGHT, { 42, 1 })
			w.leds[LEFT] = { [1] = true }
			w.happened()
			helpers.assert_eq(w.hook.refresh_capture("azerty", change(w), yes), true)
			helpers.assert_eq(w.happened(), { "refresh", "xkb 42:1", "xkb 29:1", "xkb 58:1", "xkb 58:0", "publish" })
			helpers.assert_eq({ w.hook.get_layout(), w.hook.isRunning() }, { "azerty", true })
			helpers.assert_eq(w.hook.held_text_modifier_codes(), { 42 })
			w.type(LEFT, { 42, 0 }, { 29, 0 }, { 30, 0 })
			helpers.assert_eq(w.hook.held_modifiers(), { shift = true }, "the other keyboard's Shift is still down")
			helpers.assert_eq(w.check(), true, "the capture still owns its devices")
		end)
	end)

	helpers.it("gives each held key the role it has in the new map", function()
		Session.run({}, function(w)
			w.type(LEFT, { 100, 1 }, { 58, 1 })
			local roles = { [100] = "alt", [58] = "ctrl" }
			helpers.assert_eq(w.hook.refresh_capture("azerty", function()
				w.on.modifier_role = function(_, code) return roles[code] end
				return change(w)()
			end, yes), true)
			helpers.assert_eq(w.hook.held_modifiers(), { alt = true, ctrl = true })
		end)
	end)

	helpers.it("keeps a consumed key consumed and a hold running", function()
		local holds = {}
		local start = { onConsume = function(detail) return detail.code == 48 end,
			onHold = function(code) holds[#holds + 1] = code end }
		Session.run({ start = start }, function(w)
			w.type(LEFT, { 48, 1 }, { 30, 1 })
			helpers.assert_eq(w.hook.refresh_capture("azerty", change(w), yes), true)
			w.happened()
			w.type(LEFT, { 48, 2 }, { 48, 0 }, { 30, 0 })
			local emitted = {}
			for _, step in ipairs(w.happened()) do if step:find("^emit") then emitted[#emitted + 1] = step end end
			helpers.assert_eq(emitted, { "emit 30:0" }, "the application never saw B go down")
			helpers.assert_eq(holds, { 48, 30 }, "both keys were held all along")
		end)
	end)

	helpers.it("does not press again a modifier the output already spent", function()
		Session.run({}, function(w)
			w.type(LEFT, { 42, 1 })
			w.on.view = function(view)
				local seen = view()
				for _, row in pairs(seen.owners) do row.state = "spent" end
				return seen
			end
			w.happened()
			helpers.assert_eq(w.hook.refresh_capture("azerty", change(w), yes), true)
			helpers.assert_eq(w.happened(), { "refresh" })
		end)
	end)

	helpers.it("works on an observed keyboard whose Shift is down", function()
		Session.run({ observe = true }, function(w)
			w.type(LEFT, { 42, 1 })
			helpers.assert_eq(w.hook.refresh_capture("azerty", change(w), yes), true)
		end)
	end)

	helpers.it("lets the next refresh run", function()
		Session.run({}, function(w)
			helpers.assert_eq(w.hook.refresh_capture("azerty", change(w), yes), true)
			helpers.assert_eq(w.hook.refresh_capture("azerty", change(w), yes), true)
		end)
	end)

end)

helpers.describe("keyboard hook: letters a new keymap turns into modifiers", function()
	helpers.it("feeds held letters that became modifiers in one fixed order", function()
		Session.run({}, function(w)
			local pressed = { 35, 30, 33, 31, 34, 32 }
			for _, code in ipairs(pressed) do w.type(LEFT, { code, 1 }) end
			w.happened()
			helpers.assert_eq(w.hook.refresh_capture("azerty", function()
				w.on.modifier_role = function() return "shift" end
				return change(w)()
			end, yes), true)
			helpers.assert_eq(w.happened(),
				{ "refresh", "xkb 30:1", "xkb 31:1", "xkb 32:1", "xkb 33:1", "xkb 34:1", "xkb 35:1" })
		end)
	end)
end)





-- ====================================
-- ====================================
-- ======= 2/ A refresh refused =======
-- ====================================
-- ====================================

helpers.describe("keyboard hook: a keymap change it does not start", function()
	helpers.it("refuses arguments it cannot use, and a stopped hook, without calling anything", function()
		Session.run({}, function(w)
			local called = false
			local function call() called = true; return true end
			for _, arguments in ipairs({ { nil, call, call }, { 3, call, call }, { "azerty", nil, call }, { "azerty", call, "yes" } }) do
				helpers.assert_eq(w.hook.refresh_capture(arguments[1], arguments[2], arguments[3]), false)
			end
			helpers.assert_eq({ called, w.hook.isRunning() }, { false, true })
			w.hook.stop()
			helpers.assert_eq(w.hook.refresh_capture("azerty", call, call), false)
			helpers.assert_eq(called, false)
		end)
	end)

	helpers.it("refuses from inside another refresh", function()
		Session.run({}, function(w)
			local inner
			helpers.assert_eq(w.hook.refresh_capture("azerty", function()
				inner = w.hook.refresh_capture("qwerty", yes, yes)
				return change(w)()
			end, yes), true)
			helpers.assert_eq(inner, false)
		end)
	end)

	helpers.it("keeps the old map when the change is not made", function()
		for _, case in ipairs({
			{ yes, function() return false end, "the menu's choice moved on" },
			{ yes, function() error("controlled selection failure", 0) end, "the choice cannot be read" },
			{ function() return false end, yes, "the new map did not load" },
			{ function() return "yes" end, yes, "the load does not say true" },
			{ function() error("controlled load failure", 0) end, yes, "the load raises" },
			{ yes, yes, "nothing changed" },
		}) do
			Session.run({ managed = true }, function(w)
				assert_refused(w, w.hook.refresh_capture("azerty", case[1], case[2]), true, case[3])
				helpers.assert_eq(w.hook.refresh_capture("azerty", change(w), yes), true, case[3] .. ": and a later one works")
			end)
		end
	end)

	helpers.it("reports the old family again when the new map did not load", function()
		Session.run({}, function(w)
			local applied = w.hook.refresh_capture("azerty", function() w.hook.set_layout("azerty"); return false end, yes)
			assert_refused(w, applied, true, "a family named before its map")
		end)
	end)

	helpers.it("does not begin without a layout that can be read back", function()
		for _, lacks in ipairs({ { "inverse_table" }, { "inverse_current" } }) do
			Session.run({ lacks = lacks }, function(w)
				helpers.assert_eq({ w.hook.refresh_capture("azerty", change(w), yes), w.hook.isRunning() }, { false, true }, lacks[1])
				helpers.assert_eq(w.map, 1, "nothing was called")
			end)
		end
	end)
end)

helpers.describe("keyboard hook: an old map it keeps or gives up", function()
	helpers.it("does not begin when the map, the choice or the engine moved as they were read", function()
		local cases = {
			["the map was already another one"] = function(w)
				w.on.inverse_table = function(inverse, ...)
					local rows, reason, receipt = inverse(...)
					w.map = w.map + 1
					return rows, reason, receipt
				end
				return yes
			end,
			["the menu's choice moved on"] = function() return function() return false end end,
			["the engine was replaced by the menu's answer"] = function(w)
				return function() w.hook.set_remapper(nil); return true end
			end,
		}
		for label, prepare in pairs(cases) do
			Session.run({}, function(w)
				local called = false
				local selected = prepare(w)
				helpers.assert_eq(w.hook.refresh_capture("azerty", function() called = true; return true end, selected), false, label)
				helpers.assert_eq(called, false, label)
			end)
		end
	end)

	helpers.it("keeps the old map when only its family was named", function()
		Session.run({}, function(w)
			local applied = w.hook.refresh_capture("azerty", function() return w.hook.set_layout("azerty") end, yes)
			assert_refused(w, applied, true, "a family without its map")
		end)
	end)

	helpers.it("ends the capture when the new map loaded but says it did not", function()
		Session.run({}, function(w)
			local applied = w.hook.refresh_capture("azerty", function() change(w)(); return false end, yes)
			assert_refused(w, applied, false, "a load that is not certain")
		end)
	end)

	helpers.it("ends the capture when the map cannot be read at all", function()
		Session.run({}, function(w)
			w.on.inverse_table = function() return nil, "no map" end
			assert_refused(w, w.hook.refresh_capture("azerty", change(w), yes), false, "no map to keep")
		end)
	end)

	helpers.it("keeps the old map while the output is busy or owes a key", function()
		for _, state in ipairs({ "busy", "debt" }) do
			Session.run({}, function(w)
				local called = false
				w.on.view = function(view)
					local seen = view()
					seen[state] = true
					return seen
				end
				helpers.assert_eq(w.hook.refresh_capture("azerty", function() called = true; return true end, yes), false, state)
				helpers.assert_eq(called, false, "the map must not change while the output is in " .. state)
			end)
		end
	end)
end)





-- =========================================
-- =========================================
-- ======= 3/ A refresh cut half-way =======
-- =========================================
-- =========================================

helpers.describe("keyboard hook: a keymap change cut half-way", function()

	--- A change that also breaks something.
	local function change_and(w, break_it) return function() change(w)(); break_it(w); return true end end

	helpers.it("ends the capture once the old map is gone and the new one is not complete", function()
		for label, break_it in pairs({
			["another family was named"] = function(w) w.hook.set_layout("qwerty") end,
			["the new map cannot be read"] = function(w) w.on.inverse_table = function() return nil, "no map" end end,
			["the output is busy"] = function(w) w.on.view = function(view) local seen = view(); seen.busy = true; return seen end end,
			["the output owes a key"] = function(w) w.on.view = function(view) local seen = view(); seen.debt = true; return seen end end,
			["the output has no roster"] = function(w) w.on.view = function(view) local seen = view(); seen.owners = nil; return seen end end,
			["the output has no answer"] = function(w) w.on.view = function() return nil end end,
			["the output lost a held key"] = function(w) w.on.view = function(view) local seen = view(); seen.owners = {}; return seen end end,
			["the output holds another key"] = function(w)
				w.on.view = function(view) local seen = view(); seen.owners[{}] = { code = 99, state = "held" }; return seen end
			end,
			["a held key changed state"] = function(w)
				w.on.view = function(view) local seen = view(); for _, row in pairs(seen.owners) do row.state = "spent" end; return seen end
			end,
			["a held key changed code"] = function(w)
				w.on.view = function(view) local seen = view(); for _, row in pairs(seen.owners) do row.code = 99 end; return seen end
			end,
			["the new map refuses a held modifier"] = function(w) w.on.process = function() return nil, nil, "refused" end end,
			["the new map cannot name the roles"] = function(w) w.on.modifier_role = function() return nil, "refused" end end,
			["the lights cannot be read"] = function(w) w.on.active_leds = function() return nil, "refused" end end,
			["the owner refuses it"] = function(w) w.on.publish = function() return false end end,
			["the owner raises"] = function(w) w.on.publish = function() error("controlled publication failure", 0) end end,
			["the owner replaced the engine"] = function(w) w.on.publish = function() w.hook.set_remapper(nil); return true end end,
			["the owner changed the map again"] = function(w) w.on.publish = function() w.map = w.map + 1; return true end end,
			["the capture was stopped"] = function(w) w.hook.stop() end,
			["the engine was replaced"] = function(w) w.hook.set_remapper(nil) end,
			["the capture module was replaced"] = function() package.loaded["layouts.adapters.xkb_capture"] = {} end,
			["the inverse was replaced"] = function(w) w.capture.inverse_table = function() end end,
			["the inverse check was replaced"] = function(w) w.capture.inverse_current = function() return true end end,
		}) do
			Session.run({ managed = true }, function(w)
				w.type(LEFT, { 42, 1 })
				assert_refused(w, w.hook.refresh_capture("azerty", change_and(w, break_it), yes), false, label)
			end)
		end
	end)

	helpers.it("ends the capture when the choice moves after the map did", function()
		for moment = 2, 3 do
			Session.run({}, function(w)
				local asked = 0
				local applied = w.hook.refresh_capture("azerty", change(w), function() asked = asked + 1; return asked < moment end)
				assert_refused(w, applied, false, "the choice moved at question " .. moment)
				helpers.assert_eq(asked, moment)
			end)
		end
	end)

	helpers.it("ends the capture when an engine's input right is gone", function()
		Session.run({ engine = function(w) return Session.engine(w, { [58] = 29 }, true) end }, function(w)
			assert_refused(w, w.hook.refresh_capture("azerty", change_and(w, function() w.engine.epoch = 99 end), yes), false,
				"the engine restarted during the change")
		end)
	end)

	helpers.it("carries an engine whose right is current", function()
		Session.run({ engine = function(w) return Session.engine(w, { [58] = 29 }, true) end }, function(w)
			w.type(LEFT, { 58, 1 })
			helpers.assert_eq(w.hook.refresh_capture("azerty", change(w), yes), true)
			helpers.assert_eq(w.hook.held_modifiers(), { ctrl = true }, "the Ctrl the engine holds stays")
			w.type(LEFT, { 58, 0 })
			helpers.assert_eq(w.hook.held_modifiers(), {})
		end)
	end)

end)
