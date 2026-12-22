--- tests/unit/hotstrings/ui/test_hotstring_palette_bridge.lua

--- ==============================================================================
--- MODULE: Hotstring Palette Bridge Test (Linux driver)
--- DESCRIPTION:
--- The Linux host of the hotstring palette binds the shared session to its
--- page epoch: the catalogue reaches the page on ready, a chosen hotstring is
--- typed at the destination retained when the palette opened, after the
--- window closed, a message from another epoch is ignored, and New hands the
--- hotstring to the personal editor with its intent.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local DOUBLES = { "core.ui.ui.webview_manager", "shortcuts.engine.manager", "core.events.timer_scheduler",
	"clipboard.adapters.clipboard", "hotstrings.engine.catalogue.config", "hotstrings.ui.hotstring_editor.bridge",
	"shortcuts.engine.timed_pause_owner" }

--- Runs one case with the bridge's collaborators replaced, then restores them.
--- @param case function (fakes) -> nil
local function with_fakes(case)
	local saved = {}
	for _, name in ipairs(DOUBLES) do saved[name] = package.loaded[name] end
	local fakes = { scripts = {}, typed = {}, timers = {}, closed = 0, intents = {}, shown = {}, epoch = nil }
	package.loaded["core.ui.ui.webview_manager"] = {
		show = function(app) fakes.shown[#fakes.shown + 1] = app; fakes.epoch = fakes.epoch or 7; return true end,
		current_epoch = function(app) if app == "hotstring_editor" then return fakes.editor_epoch end return fakes.epoch end,
		set_placement = function(_, place) fakes.placements = fakes.placements or {}; fakes.placements[#fakes.placements + 1] = place or "none" end,
		eval_js = function(_, script) fakes.scripts[#fakes.scripts + 1] = script; return true end,
	}
	package.loaded["shortcuts.engine.manager"] = {
		capture_text_destination = function() return { origin = "editor window" } end,
		insert_text = function(text, publication)
			fakes.typed[#fakes.typed + 1] = { text = text, publication = publication }
			return true
		end,
	}
	package.loaded["core.events.timer_scheduler"] = {
		after = function(seconds, fn) fakes.timers[#fakes.timers + 1] = { seconds = seconds, fn = fn }; return {} end,
	}
	package.loaded["clipboard.adapters.clipboard"] = {
		read_for_preview = function() return { concealed = true } end,
		write = function(text) fakes.copied = text; return true end,
	}
	package.loaded["hotstrings.engine.catalogue.config"] = {
		palette_mappings = function()
			return {
				{ trigger = "brb", output = "be right back", group = "personal", section = "main", personal = true, kind = "text" },
				{ trigger = "cv★", output = "ça va", group = "magickey", section = "s", kind = "text" },
			}
		end,
		get_category = function() return nil end,
	}
	package.loaded["hotstrings.ui.hotstring_editor.bridge"] = {
		set_pending_intent = function(intent) fakes.intents[#fakes.intents + 1] = intent end,
	}
	package.loaded["shortcuts.engine.timed_pause_owner"] = {
		start = function(minutes) fakes.paused = minutes; return true end,
	}
	package.loaded["hotstrings.ui.hotstring_palette"] = nil
	local Bridge = require("hotstrings.ui.hotstring_palette")
	fakes.context = { epoch = 7, close_owned_window = function() fakes.closed = fakes.closed + 1; return true end }
	local ok, detail = xpcall(function() case(Bridge, fakes) end, debug.traceback)
	Bridge._reset()
	package.loaded["hotstrings.ui.hotstring_palette"] = nil
	for _, name in ipairs(DOUBLES) do package.loaded[name] = saved[name] end
	if not ok then error(detail, 0) end
end

--- The state of the last script pushed to the page.
local function last_state(fakes)
	return Json.decode(fakes.scripts[#fakes.scripts]:match("receiveHotstringPalette%((.*)%)$"))
end

helpers.describe("hotstring palette bridge (Linux)", function()
	helpers.it("sends the catalogue on ready and types the chosen hotstring after the window closed", function()
		with_fakes(function(Bridge, fakes)
			helpers.assert_true(Bridge.open(), "the palette opens")
			Bridge.on_message("ready", nil, fakes.context)
			local state = last_state(fakes)
			helpers.assert_eq(#state.entries, 2)
			helpers.assert_eq(state.keys.modifier, "ctrl")
			helpers.assert_true(state.clipboard.concealed == true, "a password manager's item is flagged, not sent")
			Bridge.on_message({ action = "insert", session = state.session, id = state.entries[2].id,
				history = { "cv" } }, nil, fakes.context)
			helpers.assert_eq(fakes.closed, 1, "the window closes first")
			helpers.assert_eq(#fakes.typed, 0, "nothing is typed into the closing palette")
			helpers.assert_true(fakes.timers[1].seconds > 0, "the insertion waits for the focus to come back")
			fakes.timers[1].fn()
			helpers.assert_eq(fakes.typed[1].text, "ça va")
			helpers.assert_eq(fakes.typed[1].publication.origin, "editor window",
				"the text goes where the user was typing")
		end)
	end)

	helpers.it("ignores a message from another page epoch", function()
		with_fakes(function(Bridge, fakes)
			Bridge.open()
			Bridge.on_message("ready", nil, { epoch = 3 })
			helpers.assert_eq(#fakes.scripts, 0)
		end)
	end)

	helpers.it("hands New to the personal editor and keeps the history for the next opening", function()
		with_fakes(function(Bridge, fakes)
			Bridge.open()
			Bridge.on_message("ready", nil, fakes.context)
			local state = last_state(fakes)
			Bridge.on_message({ action = "create", session = state.session, trigger = "ty", output = "thank you",
				history = { "ty" } }, nil, fakes.context)
			helpers.assert_eq(fakes.intents[1], { kind = "create", trigger = "ty", output = "thank you" })
			helpers.assert_eq(fakes.shown[#fakes.shown], "hotstring_editor")
			fakes.epoch = nil
			Bridge.open()
			fakes.epoch = 7
			Bridge.on_message("ready", nil, fakes.context)
			helpers.assert_eq(last_state(fakes).history, { "ty" })
			-- An editor already open takes the request on its page, keeping its document.
			fakes.editor_epoch = 4
			Bridge.on_message({ action = "edit", session = last_state(fakes).session,
				id = last_state(fakes).entries[1].id }, nil, fakes.context)
			helpers.assert_eq(#fakes.intents, 1, "no pending intent is left for a later opening")
			helpers.assert_true(fakes.scripts[#fakes.scripts]:find('openIntent({', 1, true) ~= nil)
		end)
	end)

	helpers.it("pauses for the minutes typed and copies the share line", function()
		with_fakes(function(Bridge, fakes)
			Bridge.open()
			Bridge.on_message("ready", nil, fakes.context)
			local state = last_state(fakes)
			Bridge.on_message({ action = "share", session = state.session, id = state.entries[1].id }, nil, fakes.context)
			helpers.assert_eq(fakes.copied, '"brb" = { output = "be right back" }')
			fakes.epoch = nil
			Bridge.open()
			fakes.epoch = 7
			Bridge.on_message("ready", nil, fakes.context)
			Bridge.on_message({ action = "pause", session = last_state(fakes).session, minutes = 15 }, nil, fakes.context)
			helpers.assert_eq(fakes.paused, 15)
		end)
	end)
end)

helpers.describe("hotstring palette bridge (Linux): a template that waits", function()
	helpers.it("(template-choices) shows a short list at the caret and reports the choice once the window closed", function()
		with_fakes(function(Bridge, fakes)
			local chosen = {}
			local request = { lines = { "Hello", "Hey" }, place = "at the caret", chosen = function(index) chosen[#chosen + 1] = index end }
			helpers.assert_true(Bridge.choose(request))
			helpers.assert_eq(fakes.placements, { "at the caret", "none" }, "only this opening is placed")
			helpers.assert_eq(Bridge.choose(request), false, "one list at a time")
			helpers.assert_eq(Bridge.open({ chosen = function() end }), false, "and its window is not handed over")
			Bridge.on_message("ready", nil, fakes.context)
			local state = last_state(fakes)
			helpers.assert_eq(state.mode, "choose")
			Bridge.on_message({ action = "insert", session = state.session, id = "r2" }, nil, fakes.context)
			helpers.assert_eq(fakes.closed, 1)
			helpers.assert_eq(#chosen, 0, "the focus goes back first")
			fakes.timers[1].fn()
			helpers.assert_eq(chosen, { 2 })
		end)
	end)

	helpers.it("(template-choices) offers only the category's rows and hands the record to the template", function()
		with_fakes(function(Bridge, fakes)
			local entries, records = Bridge.catalogue()
			local chosen
			Bridge.open({ catalogue = { entries = { entries[2] }, records = records }, chosen = function(record) chosen = record end })
			Bridge.on_message("ready", nil, fakes.context)
			local state = last_state(fakes)
			helpers.assert_eq(#state.entries, 1)
			Bridge.on_message({ action = "insert", session = state.session, id = state.entries[1].id }, nil, fakes.context)
			fakes.timers[1].fn()
			helpers.assert_eq(chosen.trigger, "cv★")
			helpers.assert_eq(#fakes.typed, 0, "the template types it, with the trigger erased")
		end)
	end)
end)
