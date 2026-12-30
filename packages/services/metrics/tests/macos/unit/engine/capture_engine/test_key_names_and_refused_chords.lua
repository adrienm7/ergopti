--- tests/unit/metrics/engine/capture_engine/test_key_names_and_refused_chords.lua

--- ==============================================================================
--- MODULE: Key Names and Refused Chords
--- DESCRIPTION:
--- Without these, a shortcut is listed under a name nobody recognizes, an
--- unreadable key table silently hides the end of every typing burst, or a copy
--- made where nothing may be recorded lends its application to a later paste.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.metrics.engine.capture_engine.world")

local C_KEY, V_KEY = 8, 9
local COMMAND = 55

--- One untagged event whose text depends on whether the modifiers are ignored.
--- @param read function (clean) → text, clean true for the unmodified key.
local function event(w, event_type, code, flags, read)
	local properties = w.hs.eventtap.event.properties
	return {
		getType = function() return event_type end,
		getKeyCode = function() return code end,
		getFlags = function() return flags end,
		getCharacters = function(_, clean) return read(clean) end,
		getProperty = function(_, property)
			if property == properties.eventSourceUserData then return 0 end
			return w.hs.processInfo.processID
		end,
	}
end

--- Presses one chord whose unmodified and composed texts differ.
local function chord(w, code, flags, unmodified, composed)
	return w.dispatch(event(w, w.hs.eventtap.event.types.keyDown, code, flags, function(clean)
		if clean then return unmodified end
		return composed
	end))
end

--- Keeps the metadata of every clipboard row.
local function clipboard_rows()
	local rows = {}
	package.loaded["metrics.engine.journal.log_manager"].log_clipboard_event = function(kind, app, meta)
		rows[#rows + 1] = { kind = kind, app = app, source_app = meta.source_app }
	end
	return rows
end

helpers.describe("capture: shortcut names", function()
	World.it("names a chord by the key pressed, then by what it types, then by its layout name", function(w)
		w.hs.keycodes.map = { yen = 93 }
		chord(w, C_KEY, { cmd = true, alt = true }, "c", "©")
		chord(w, 10, { cmd = true }, nil, "ß")
		chord(w, 93, { cmd = true }, nil, nil)
		chord(w, 12, { cmd = true }, "ij", "ij")
		local names = {}
		for index, shortcut in ipairs(w.shortcuts) do names[index] = shortcut[1] end
		helpers.assert_eq(names, { "Cmd+Alt+C", "Cmd+ß", "Cmd+Yen", "Cmd+Ij" })
	end)

	World.it("names F18 even for a layout that does not list it", function(w)
		w.hs.keycodes.map = {}
		chord(w, 79, { cmd = true }, nil, nil)
		helpers.assert_eq(w.shortcuts, { { "Cmd+F18", "Editor" } })
	end)

	World.it("names a key by its code when the layout has no usable name, the same all along the run", function(w)
		w.hs.keycodes.map = { [""] = 93, yen = 94 }
		chord(w, 93, { cmd = true }, nil, nil)
		chord(w, 94, { cmd = true }, nil, nil)
		w.hs.keycodes.map = { yen = 93, ro = 94 }
		chord(w, 94, { cmd = true }, nil, nil)
		helpers.assert_eq({ w.shortcuts[1][1], w.shortcuts[2][1], w.shortcuts[3][1] },
			{ "Cmd+Keycode 93", "Cmd+Yen", "Cmd+Yen" })
	end)

	World.it("records Caps Lock pressed with Command as Caps Lock, not as a shortcut", function(w)
		w.key(57, nil, { cmd = true })
		helpers.assert_eq({ w.stored(), #w.shortcuts }, { { "[CAPS]" }, 0 })
	end)
end)

helpers.describe("capture: unreadable typing burst keys", function()
	World.it("says once that no key ends a burst and still records the keys", function(w)
		local errors = {}
		package.loaded["core.logger.engine.logger"].error = function(_, message, ...)
			errors[#errors + 1] = string.format(message, ...)
		end
		local keys = require("metrics.engine.wpm.typing_keys")
		local files = require("core.fs.adapters.file_system")
		local read = files.read
		keys._reset()
		files.read = function() return nil, "volume gone" end
		w.type("a")
		w.type("b")
		w.modifier(COMMAND, { cmd = true })
		files.read = read
		keys._reset()
		helpers.assert_eq(#errors, 1, table.concat(errors, "\n"))
		helpers.assert_true(errors[1]:find("no key ends a burst until a reload", 1, true) ~= nil, errors[1])
		helpers.assert_eq({ w.stored(), #w.presses }, { { "a", "b" }, 1 })
	end)
end)

helpers.describe("capture: a copy made where nothing may be recorded", function()
	World.it("never lends its application to a later paste", function(w)
		local refusals = {
			{ function() w.state.is_secure_field = true end, function() w.state.is_secure_field = false end },
			{ function() w.paused = true end, function() w.paused = false end },
		}
		for index, refusal in ipairs(refusals) do
			local rows = clipboard_rows()
			chord(w, C_KEY, { cmd = true }, "c", "\3")
			refusal[1]()
			chord(w, C_KEY, { cmd = true }, "c", "\3")
			refusal[2]()
			chord(w, V_KEY, { cmd = true }, "v", "\22")
			helpers.assert_eq(rows[2], { kind = "clipboard_paste", app = "Editor", source_app = "" }, tostring(index))
		end
	end)

	World.it("keeps the copied application across an ordinary refused key", function(w)
		local rows = clipboard_rows()
		chord(w, C_KEY, { cmd = true }, "c", "\3")
		w.state.is_secure_field = true
		w.type("s")
		w.state.is_secure_field = false
		chord(w, V_KEY, { cmd = true }, "v", "\22")
		helpers.assert_eq(rows[2].source_app, "Editor")
	end)

	World.it("reads no text from a modifier, which has none", function(w)
		local function raises() error("a modifier event has no characters") end
		for _, refuse in ipairs({ function(on) w.state.is_secure_field = on end, function(on) w.paused = on end }) do
			w.modifier(COMMAND, { cmd = true })
			local presses = #w.presses
			refuse(true)
			w.dispatch(event(w, w.hs.eventtap.event.types.flagsChanged, COMMAND, {}, raises))
			refuse(false)
			w.modifier(COMMAND, { cmd = true })
			helpers.assert_eq({ #w.presses, #w.holds }, { presses + 1, 0 }, "a new press, not the release of the old one")
			w.state.modifier_down_at = {}
		end
	end)
end)
