--- tests/unit/hotstrings/engine/injector/test_injector_a_clipboard.lua

--- ==============================================================================
--- MODULE: Clipboard Delivery Admissions And Restoration
--- DESCRIPTION:
--- A destination or channel retired while the clipboard route runs must refuse
--- the paste with its own reason, and the borrowed clipboard must be given back
--- or reported, without touching an unrelated owner.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.injector_a_world")
local Errors = require("diagnostics._generated.adapter_errors")

local STALE = Errors.PROGRAMMABLE_PUBLICATION_STALE
--- An application that takes only pastes.
local function paste_only()
	return { id = "p", paste_above = 0, line_breaks = "soft", typed_break = "enter", paced = false,
		key_delay_ms = 0, pre_paste_ms = 0 }
end
local UNSETTLED = "The clipboard restoration did not settle; it is given up so typing goes on."

--- Pastes one untypable atom under a retained destination.
local function paste_atom(w, injector)
	local publication = World.publication(w)
	return injector.inject_template(0, { { paste = "§" } }, publication)
end

helpers.describe("injector: a paste admits its destination throughout", function()
	helpers.it("asks the live field, not only the cached fence, at the paste", function()
		World.with(nil, function(w, injector)
			w.on.paste_text = function(channel, _, admission)
				w.field.current = false
				if not admission() then return false end
				channel.emit(47, 1)
				return true
			end
			local result = paste_atom(w, injector)
			helpers.assert_eq(result.error, STALE)
			helpers.assert_eq(w.events, {})
			helpers.assert_eq(w.stops, {})
		end)
	end)

	helpers.it("does not wait for a destination that already left", function()
		World.with(nil, function(w, injector)
			w.on.paste_text = function(_, pause)
				w.field.current = false
				pause(30)
				return true
			end
			helpers.assert_eq(paste_atom(w, injector).error, STALE)
			helpers.assert_eq(w.pauses, {})
		end)
	end)

	helpers.it("waits the asked time and refuses a destination that left meanwhile", function()
		World.with(nil, function(w, injector)
			local went_on = false
			w.on.sleep = function() w.field.current = false end
			w.on.paste_text = function(_, pause)
				pause(30)
				went_on = true
				return true
			end
			helpers.assert_eq(paste_atom(w, injector).error, STALE)
			helpers.assert_eq(w.pauses, { 0.03 })
			helpers.assert_eq(went_on, false)
		end)
	end)

	helpers.it("delivers when the destination stays through the pause", function()
		World.with(nil, function(w, injector)
			w.on.paste_text = function(channel, pause)
				pause(30)
				return channel.emit(47, 1) and channel.emit(47, 0)
			end
			helpers.assert_eq(paste_atom(w, injector).ok, true)
			helpers.assert_eq(w.events, { "47:1", "47:0" })
		end)
	end)
end)

helpers.describe("injector: a paste the port or the wire refused", function()
	helpers.it("borrows no clipboard for a destination that left during planning", function()
		World.with(nil, function(w, injector)
			w.on.plan = function() w.field.current = false end
			local publication = World.publication(w)
			local result = injector.inject_template(0, { { terminator = "§" } }, publication)
			helpers.assert_eq(result.error, STALE)
			helpers.assert_eq(w.pasted, {})
		end)
	end)

	helpers.it("raises a refused chord key into the paste and keeps its reason", function()
		World.with(nil, function(w, injector)
			local chord_ok
			w.on.paste_text = function(channel)
				w.field.cached = false
				chord_ok = pcall(channel.emit, 29, 1)
				return chord_ok
			end
			local result = paste_atom(w, injector)
			helpers.assert_eq(chord_ok, false)
			helpers.assert_eq(result.error, STALE)
			helpers.assert_eq(w.events, {})
		end)
	end)

	helpers.it("keeps the refusal reason of a chord key the paste let through", function()
		World.with(nil, function(w, injector)
			w.on.paste_text = function(channel)
				w.field.cached = false
				channel.emit(29, 1)
				return true
			end
			helpers.assert_eq(paste_atom(w, injector).error, STALE)
		end)
	end)

	helpers.it("plays no typed fallback after a chord the wire refused", function()
		World.with(nil, function(w, injector)
			injector.set_insertion_rule(paste_only)
			w.fail["47:1"] = true
			local result = injector.inject_template(0, { { text = "ab" }, { left = 1 } })
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(result.failed_phase, Errors.CLIPBOARD_PASTE_CHORD)
			helpers.assert_eq(w.events, { "47:0" }, "only the cleanup release of the refused chord key")
			helpers.assert_eq(World.logged(w, "Cannot deliver"), nil)
		end)
	end)

	helpers.it("types the text in place of a paste the clipboard refused", function()
		World.with(nil, function(w, injector)
			w.paste_refused = true
			injector.set_insertion_rule(paste_only)
			local result = injector.inject_template(0, { { text = "ab" }, { left = 1 } })
			helpers.assert_eq(result.ok, true)
			helpers.assert_eq(w.events, { "30:1", "30:0", "48:1", "48:0", "105:1", "105:0" })
			helpers.assert_eq(World.logged(w, "Cannot deliver"), nil)
		end)
	end)
end)

helpers.describe("injector: a prepared or field paste refused", function()
	helpers.it("pastes no field whose channel was retired after the erase", function()
		World.with(nil, function(w, injector)
			local releases = 0
			w.on["14:0"] = function()
				releases = releases + 1
				w.layout.is_ready = function() return true end
			end
			local result = injector.inject_fields(1, { "§", "a" })
			helpers.assert_eq(releases, 1)
			helpers.assert_eq(result.ok, false)
			helpers.assert_eq(w.pasted, {})
		end)
	end)

	helpers.it("names a refused prepared paste and replays no terminator after it", function()
		World.with(nil, function(w, injector)
			w.on.stage_paste = function() return false end
			local result = injector.inject(0, "§", false, "¤")
			helpers.assert_eq(result.error, "prepared clipboard paste refused")
			helpers.assert_eq(result.failed_phase, "clipboard paste")
			helpers.assert_eq(w.pasted, {})
			helpers.assert_eq(w.stops, {}, "a desktop refusal leaves the keyboard running")
		end)
	end)
end)

helpers.describe("injector: the borrowed clipboard is given back", function()
	helpers.it("settles an owed restore before the first key", function()
		World.with(nil, function(w, injector)
			local before
			w.owed = function() before = #w.events end
			injector.inject(1, "a")
			helpers.assert_eq(before, 0)
		end)
	end)

	helpers.it("settles an owed restore when the channel closes", function()
		World.with(nil, function(w, injector)
			local restored = false
			w.owed = function() restored = true end
			w.channel.close = function() return true end
			helpers.assert_eq(injector.close_fast_channel(), true)
			helpers.assert_eq(restored, true)
		end)
	end)

	for _, case in ipairs({ { "is refused", function() return false end },
		{ "raises", function() error("selection owner gone", 0) end } }) do
		helpers.it("reports a restoration that " .. case[1] .. " and goes on", function()
			World.with(nil, function(w, injector)
				w.on.stage_close = case[2]
				helpers.assert_eq(injector.inject(0, "§").ok, true)
				helpers.assert_true(World.logged(w, "error hotstrings.engine.injector " .. UNSETTLED) ~= nil)
				helpers.assert_eq(w.closed_with, { true })
			end)
		end)
	end

	helpers.it("says nothing about a restoration that settled", function()
		World.with(nil, function(w, injector)
			helpers.assert_eq(injector.inject(0, "§").ok, true)
			helpers.assert_eq(World.logged(w, UNSETTLED), nil)
		end)
	end)

	helpers.it("leaves a pasted terminator's restore owed after a typed replacement", function()
		World.with(nil, function(w, injector)
			local restored = false
			w.on.paste_text = function()
				w.owed = function() restored = true end
				return true
			end
			helpers.assert_eq(injector.inject(0, "a", false, "§").ok, true)
			helpers.assert_eq(restored, false, "the application may still be reading the text")
		end)
	end)

	helpers.it("settles nothing more for a stage an inner output already closed", function()
		World.with(nil, function(w, injector)
			local restored = false
			w.on.stage_close = function() return false end
			w.on.stage_paste = function()
				w.on.stage_paste = nil
				injector.inject(0, "a")
				w.owed = function() restored = true end
				return true
			end
			injector.inject(0, "§")
			helpers.assert_eq(restored, false)
		end)
	end)
end)

helpers.describe("injector: a prepared clipboard stage", function()
	helpers.it("refuses a destination that left while the stage was admitted", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.on.stage_prepare = function(admission)
				w.field.current = false
				return admission()
			end
			local result = injector.inject(1, "§", false, nil, publication)
			helpers.assert_eq(result.error, STALE)
			helpers.assert_eq(w.events, {})
		end)
	end)

	helpers.it("keeps a refusal the stage saw even after the destination came back", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.on.stage_paste = function(admission)
				w.field.current = false
				admission()
				w.field.current = true
				admission()
				return true
			end
			local result = injector.inject(0, "§", false, nil, publication)
			helpers.assert_eq(result.error, STALE)
		end)
	end)

	helpers.it("pastes nothing once the layout changed under the last field read", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.on.stage_prepare = function()
				local reads = 0
				w.on.publication_current = function()
					reads = reads + 1
					if #w.events == 2 and reads > 1 then w.layout.is_ready = function() return false end end
					return true
				end
				return true
			end
			injector.inject(1, "§", false, nil, publication)
			helpers.assert_eq(w.calls.stage_paste, nil)
		end)
	end)

	helpers.it("reports a stage that could not prepare", function()
		World.with(nil, function(w, injector)
			w.on.stage_prepare = function() return false end
			local result = injector.inject(1, "§")
			helpers.assert_eq(result.error, "clipboard preparation failed")
			helpers.assert_eq(result.failed_phase, "replacement preflight")
			helpers.assert_eq(w.events, {})
		end)
	end)
end)

helpers.describe("injector: a clipboard stage that is not usable", function()
	for _, method in ipairs({ "prepare", "paste", "close" }) do
		helpers.it("refuses a stage without " .. method, function()
			World.with(nil, function(w, injector)
				w.on.new_stage = function(stage) stage[method] = nil end
				local result = injector.inject(1, "§")
				helpers.assert_contains(result.error, "invalid clipboard stage")
				helpers.assert_eq(w.events, {})
			end)
		end)
	end

	for _, port in ipairs({ "new_paste_stage", "paste_keycode" }) do
		helpers.it("refuses a clipboard without " .. port, function()
			World.with(nil, function(w, injector)
				w.clipboard[port] = nil
				local result = injector.inject(1, "§")
				helpers.assert_eq(result.error, "clipboard preparation unavailable")
				helpers.assert_eq(w.events, {})
			end)
		end)
	end
end)

helpers.describe("injector: a clipboard stage built over a moving owner", function()
	helpers.it("asks for no paste key for a destination that already left", function()
		World.with(nil, function(w, injector)
			local publication = World.publication(w)
			w.field.current = false
			helpers.assert_eq(injector.inject(1, "§", false, nil, publication).error, STALE)
			helpers.assert_eq(w.calls.paste_keycode, nil)
		end)
	end)

	helpers.it("builds no stage once the paste key probe moved the channel", function()
		World.with(nil, function(w, injector)
			w.on.paste_keycode = function() injector._set_uinput(World.channel(w)) end
			helpers.assert_eq(injector.inject(1, "§").ok, false)
			helpers.assert_eq(w.calls.new_stage, nil)
		end)
	end)

	helpers.it("saves no clipboard once building the stage moved the channel", function()
		World.with(nil, function(w, injector)
			w.on.new_stage = function() injector._set_uinput(World.channel(w)) end
			helpers.assert_eq(injector.inject(1, "§").ok, false)
			helpers.assert_eq(w.calls.stage_prepare, nil)
		end)
	end)

	helpers.it("refuses a second stage while an interrupted output owns one", function()
		World.with(nil, function(w, injector)
			w.on.available = function()
				w.on.available = nil
				w.on.stage_prepare = function() coroutine.yield() end
				coroutine.wrap(function() injector.inject(0, "§") end)()
				w.on.stage_prepare = nil
			end
			local result = injector.inject(1, "§")
			helpers.assert_eq(result.error, "clipboard preparation already owned")
			helpers.assert_eq(w.calls.new_stage, 1)
		end)
	end)
end)
