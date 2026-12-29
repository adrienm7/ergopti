--- tests/unit/shortcuts/lifecycle/test_script_chords_reports.lua

--- ==============================================================================
--- MODULE: What the script chords read, write and say (Linux)
--- DESCRIPTION:
--- A broken catalogue or configuration is named; an edit never overwrites what
--- changed underneath it; a paused change waits for the resume of that pause;
--- every change and refusal is logged under the module's name.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.lua.shortcuts.sequences_world")
local Chording = require("tests.lua.shortcuts.script_chords_world")

local with_chords, write, raised = Chording.with_chords, Chording.write, Chording.raised
local ENTER, BACKSPACE, DELETE = Chording.ENTER, Chording.BACKSPACE, Chording.DELETE
local CAPTURE = Chording.CAPTURE

local LOG = "shortcuts.engine.script_chords"

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local body = handle:read("*a")
	handle:close()
	return body
end

helpers.describe("Linux script chords: a broken catalogue", function()
	--- Boots over a catalogue file holding `body` and returns why it raised.
	local function refusal(body)
		local file = World.config_file(body)
		local detail
		with_chords(nil, function(Chords, log)
			log.catalogue_path = file
			detail = raised(Chords.catalogue)
		end)
		os.remove(file)
		return detail, file
	end

	helpers.it("(mutation-chords) is named as unreadable when there is no path", function()
		with_chords(nil, function(Chords, log)
			log.catalogue_path = false
			local detail = raised(Chords.catalogue)
			helpers.assert_true(detail:find("script_chords: cannot read nil", 1, true) ~= nil, detail)
		end)
	end)

	helpers.it("(mutation-chords) is named as malformed when it is not a JSON object", function()
		for _, body in ipairs({ "{", "5" }) do
			local detail, file = refusal(body)
			helpers.assert_true(detail:find("script_chords: " .. file .. " is malformed", 1, true) ~= nil, detail)
		end
	end)

	helpers.it("(mutation-chords) is refused when a slot has no evdev code", function()
		local detail, file = refusal('{"slots":[{"id":"script_altgr_enter"}],"paused_actions":["script_quit"]}')
		helpers.assert_true(detail:find("script_chords: a slot of " .. file .. " lacks its evdev code", 1, true) ~= nil,
			detail)
	end)
end)

helpers.describe("Linux script chords: an unreadable or misshapen configuration", function()
	helpers.it("(mutation-chords) names a file it cannot read", function()
		with_chords(nil, function(Chords, log)
			log.read = function() return nil, "error", "denied" end
			local detail = raised(Chords.get_action, "script_altgr_enter")
			helpers.assert_true(detail:find("script_chords: cannot read configuration: denied", 1, true) ~= nil, detail)
		end)
	end)

	helpers.it("(mutation-chords) names the table that is not one", function()
		for body, table_name in pairs({ ["shortcuts = 5\n"] = "shortcuts",
			["[shortcuts]\nscript_control = 5\n"] = "shortcuts.script_control" }) do
			with_chords(body, function(Chords, log)
				helpers.assert_eq(Chords.get_action("script_altgr_enter"), "script_pause_toggle")
				helpers.assert_true(log.has("warn config_outdated: Outdated configuration entry '" .. table_name
					.. "' ignored (a table of settings is expected here); it is offered for cleanup."),
					table.concat(log.lines, "\n"))
			end)
		end
	end)

	helpers.it("(mutation-chords) without the action catalogue the cleanup keeps every slot, not a bad switch", function()
		with_chords(nil, function(Chords, log)
			log.manager.is_assignable = nil
			local marked = {}
			Chords.mark_config_reads({ shortcuts = { script_control = {
				script_altgr_enter = "anything", chords_enabled = "no" } } },
				function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
			helpers.assert_eq(marked, { "shortcuts.script_control.script_altgr_enter" })
		end)
	end)

	helpers.it("(mutation-chords) says whether the chords were loaded on or off", function()
		for body, state in pairs({ [""] = "on", ["[shortcuts.script_control]\nchords_enabled = false\n"] = "off" }) do
			with_chords(body, function(Chords, log)
				Chords.get_action("script_altgr_enter")
				helpers.assert_true(log.has("info " .. LOG .. ": Script chords loaded (" .. state .. ")."))
			end)
		end
	end)

	helpers.it("(mutation-chords) answers whether a failed load was recovered", function()
		with_chords("[shortcuts\n", function(Chords, log)
			raised(Chords.get_action, "script_altgr_enter")
			write(log.path, CAPTURE)
			helpers.assert_eq(Chords.retry_failed_load(1e12), true)
			helpers.assert_eq(Chords.retry_failed_load(2e12), false)
		end)
	end)

	helpers.it("(mutation-chords) a name that is no slot runs none", function()
		with_chords(nil, function(Chords)
			helpers.assert_eq(Chords.get_action("nowhere"), "none")
		end)
	end)
end)

helpers.describe("Linux script chords: an edit", function()
	helpers.it("(mutation-chords) is refused when a slot changed in the file underneath", function()
		with_chords(nil, function(Chords, log)
			Chords.get_action("script_altgr_enter")
			write(log.path, CAPTURE)
			helpers.assert_eq(Chords.set_action("script_altgr_enter", "script_reload"), false)
			helpers.assert_eq(read(log.path), CAPTURE)
			helpers.assert_true(log.has("warn " .. LOG
				.. ": Script chord configuration changed externally; reload shortcuts before editing."))
		end)
	end)

	helpers.it("(mutation-chords) writes nothing over a file it cannot read", function()
		with_chords(nil, function(Chords, log)
			Chords.get_action("script_altgr_enter")
			log.read = function() return nil, "error", "denied" end
			helpers.assert_eq(Chords.set_action("script_altgr_enter", "script_reload"), false)
			helpers.assert_eq(log.writes, nil)
		end)
	end)

	helpers.it("(mutation-chords) is refused, not raised, when the file turned malformed", function()
		with_chords(nil, function(Chords, log)
			Chords.get_action("script_altgr_enter")
			write(log.path, "[shortcuts\n")
			helpers.assert_eq(Chords.set_action("script_altgr_enter", "script_reload"), false)
			helpers.assert_eq(read(log.path), "[shortcuts\n")
		end)
	end)

end)

helpers.describe("Linux script chords: an edit that loses its turn or its write", function()
	helpers.it("(mutation-chords) is refused when an owner came and went while it was checked", function()
		with_chords(nil, function(Chords, log)
			Chords.get_action("script_altgr_enter")
			log.on_assignable = function()
				log.on_assignable = nil
				local owner = {}
				Chords.acquire_configuration(owner)
				Chords.release_configuration(owner)
			end
			helpers.assert_eq(Chords.set_chords_enabled(false), false)
			helpers.assert_eq(log.writes, nil)
		end)
	end)

	helpers.it("(mutation-chords) is refused when an owner took over while the file was first read", function()
		with_chords(nil, function(Chords, log)
			log.on_assignable = function()
				log.on_assignable = nil
				Chords.acquire_configuration({})
			end
			write(log.path, CAPTURE)
			helpers.assert_eq(Chords.set_chords_enabled(false), false)
			helpers.assert_eq(log.writes, nil)
		end)
	end)

	helpers.it("(mutation-chords) says a write that failed, and keeps the earlier value", function()
		with_chords(nil, function(Chords, log)
			log.write_refused = true
			helpers.assert_eq(Chords.set_action("script_altgr_enter", "none"), false)
			helpers.assert_eq(Chords.set_chords_enabled(false), false)
			helpers.assert_eq(Chords.get_action("script_altgr_enter"), "script_pause_toggle")
			helpers.assert_eq(Chords.chords_enabled(), true)
			helpers.assert_true(log.has("error " .. LOG
				.. ": Could not persist script chord 'script_altgr_enter': disk full."))
		end)
	end)

	helpers.it("(mutation-chords) logs each change and each refusal", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_true(Chords.set_chords_enabled(false), "the first call of the daemon")
			helpers.assert_true(Chords.set_chords_enabled(true))
			helpers.assert_true(Chords.set_action("script_altgr_enter", "script_reload"))
			helpers.assert_eq(Chords.set_action("nowhere", "script_reload"), false)
			local writes = log.writes
			helpers.assert_eq(Chords.set_chords_enabled("yes"), false)
			helpers.assert_eq(log.writes, writes)
			for _, line in ipairs({
				"info " .. LOG .. ": Script chords switched off.",
				"info " .. LOG .. ": Script chords switched on.",
				"info " .. LOG .. ": Script chord 'script_altgr_enter' → 'script_reload'.",
				"error " .. LOG .. ": set_action(): 'nowhere' is not a script chord slot — nothing bound.",
				"error " .. LOG .. ": set_chords_enabled(): the switch must be a boolean.",
			}) do helpers.assert_true(log.has(line), line) end
		end)
	end)
end)

helpers.describe("Linux script chords: pauses", function()
	helpers.it("(mutation-chords) a switch turned off while paused applies from the resume", function()
		with_chords(nil, function(Chords, log)
			log.init()
			log.paused = true
			helpers.assert_true(Chords.set_chords_enabled(false))
			helpers.assert_eq(Chords.on_key(ENTER), true, "the resume chord stays")
			log.paused = false
			helpers.assert_eq(Chords.on_key(ENTER), false)
		end)
	end)

	helpers.it("(mutation-chords) a later pause does not keep the chords of an earlier one", function()
		with_chords(nil, function(Chords, log)
			local epoch = 1
			log.init(function() return epoch end)
			log.paused = true
			helpers.assert_true(Chords.set_action("script_altgr_enter", "none"))
			-- Resumed and paused again with no chord pressed in between.
			epoch = 3
			helpers.assert_true(Chords.set_action("script_altgr_delete", "none"))
			helpers.assert_eq(Chords.slot_runs("script_altgr_enter"), false)
		end)
	end)

	helpers.it("(mutation-chords) a change made while running keeps nothing for the next pause", function()
		with_chords(nil, function(Chords, log)
			log.init()
			helpers.assert_true(Chords.set_action("script_altgr_enter", "none"))
			log.paused = true
			helpers.assert_eq(Chords.on_key(ENTER), false)
		end)
	end)

	helpers.it("(mutation-chords) judges by the pause state it is asked about", function()
		with_chords(CAPTURE, function(Chords, log)
			log.init()
			helpers.assert_eq(Chords.slot_runs("script_altgr_delete", true), false)
			log.paused = true
			helpers.assert_eq(Chords.slot_runs("script_altgr_delete", false), true)
		end)
	end)

	helpers.it("(mutation-chords) keeps the key native when the pause epoch is not a number", function()
		with_chords(CAPTURE, function(Chords, log)
			log.init(function() return "one" end)
			helpers.assert_eq(Chords.on_key(DELETE), false)
			helpers.assert_eq(#log.deferred, 0)
			helpers.assert_eq(Chords.on_key(BACKSPACE), true, "script management asks no epoch")
		end)
	end)
end)

helpers.describe("Linux script chords: the hint and the boot", function()
	helpers.it("(mutation-chords) the tray's first question already reads the file", function()
		with_chords(nil, function(Chords)
			helpers.assert_eq(Chords.hint_slot("script_reload"), "script_altgr_backspace")
			helpers.assert_nil(Chords.hint_slot("screen_capture"))
		end)
	end)

	helpers.it("(mutation-chords) accepts its ports and refuses an epoch reader that is no function", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_eq(log.init(), true)
			local detail = raised(log.init, 5)
			helpers.assert_true(detail:find("script_chords.init() pause_epoch must be a function", 1, true) ~= nil,
				detail)
		end)
	end)

	helpers.it("(mutation-chords) a report that is no key press is left alone", function()
		with_chords(nil, function(Chords, log)
			log.init()
			helpers.assert_eq(Chords.on_key(nil), false)
			helpers.assert_eq(Chords.on_key({ code = "28", mods = { altgr = true }, prior_role = "altgr" }), false)
			helpers.assert_eq(#log.deferred, 0)
		end)
	end)
end)
