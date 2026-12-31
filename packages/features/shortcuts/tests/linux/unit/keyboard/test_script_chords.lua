--- tests/unit/shortcuts/keyboard/test_script_chords.lua

--- ==============================================================================
--- MODULE: Script-management chords (Linux)
--- DESCRIPTION:
--- AltGr + Enter, Backspace, Delete and Escape, the four chords the three
--- drivers share: an empty configuration runs each slot's preset (pause toggle,
--- reload, personal shortcuts, quit) on the next loop tick and keeps the chord
--- from the application; an unassigned slot, the switch off, another modifier,
--- a layout without AltGr and, while paused, any action outside script
--- management leave the chord to the application.
---
--- ROOT CAUSE ENCODED:
--- The Linux driver had no script-management chord at all: a paused daemon
--- could only be resumed from the tray (script-chords-three-os-2026-09-30).
--- ==============================================================================

local helpers = require("tests.helpers")
local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
local TomlCodec = require("core.text.engine.toml_codec")

-- evdev codes of the four keys.
local KEY_ENTER, KEY_BACKSPACE, KEY_DELETE, KEY_ESC = 28, 14, 111, 1
local ALTGR = { altgr = true }

local PRESETS = {
	script_altgr_enter = "script_pause_toggle",
	script_altgr_backspace = "script_reload",
	script_altgr_delete = "open_personal_shortcuts",
	script_altgr_escape = "script_quit",
}

--- A fresh script_chords module over a real config file, its deferred work
--- queued rather than run.
--- @param source string|nil config.toml content; nil for an absent file.
--- @return table chords, table log
local function fresh(source)
	local log = { deferred = {}, executed = {}, paused = false }
	local names = { "settings.engine.paths", "gestures.engine.manager", "shortcuts.engine.script_chords" }
	local previous = {}
	for _, name in ipairs(names) do
		previous[name] = package.loaded[name]
	end
	local path = os.tmpname()
	os.remove(path)
	if source then Sandbox.write_bytes(path, source) end
	log.path = path
	package.loaded["settings.engine.paths"] = { config = function() return path end }
	package.loaded["gestures.engine.manager"] = {
		is_assignable = function(id)
			return PRESETS.script_altgr_enter == id or id == "script_reload" or id == "open_personal_shortcuts"
				or id == "script_quit" or id == "screen_capture"
		end,
		execute_action = function(action, binding) log.executed[#log.executed + 1] = action .. "@" .. binding end,
	}
	package.loaded["shortcuts.engine.script_chords"] = nil
	local Chords = require("shortcuts.engine.script_chords")
	Chords.init({
		is_paused = function() return log.paused end,
		defer = function(fn) log.deferred[#log.deferred + 1] = fn return true end,
	})
	log.run = function()
		local queued = log.deferred
		log.deferred = {}
		for _, fn in ipairs(queued) do fn() end
	end
	log.restore = function()
		for _, name in ipairs(names) do package.loaded[name] = previous[name] end
		os.remove(path)
		os.remove(path .. ".tmp")
	end
	return Chords, log
end

--- Runs a body over a fresh module and always restores the loaded modules.
local function with_chords(source, body)
	local Chords, log = fresh(source)
	local ok, err = pcall(body, Chords, log)
	log.restore()
	helpers.assert_true(ok, tostring(err))
end

for _, initial in ipairs({ "absent", "false" }) do
	helpers.it("script-chord fixture restores " .. initial .. " cached dependencies", function()
		local names = { "settings.engine.paths", "gestures.engine.manager", "shortcuts.engine.script_chords" }
		local previous = {}
		for _, name in ipairs(names) do
			previous[name] = package.loaded[name]
			if initial == "false" then package.loaded[name] = false else package.loaded[name] = nil end
		end
		local ok, detail = pcall(function()
			local _, log = fresh(nil)
			log.restore()
			for _, name in ipairs(names) do
				if initial == "false" then helpers.assert_eq(package.loaded[name], false, name)
				else helpers.assert_nil(package.loaded[name], name) end
			end
		end)
		for _, name in ipairs(names) do package.loaded[name] = previous[name] end
		if not ok then error(detail, 0) end
	end)
end

helpers.describe("Linux script-management chords (script-chords-three-os-2026-09-30)", function()
	helpers.it("script-chord: refuses an edit when the external switch differs from runtime", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_eq(Chords.chords_enabled(), true)
			local external = "[shortcuts.script_control]\nchords_enabled = false\n"
			Sandbox.write_bytes(log.path, external)
			helpers.assert_eq(Chords.set_action("script_altgr_enter", "script_reload"), false)
			helpers.assert_eq(Sandbox.read_bytes(log.path), external)
			helpers.assert_eq(Chords.chords_enabled(), true)
		end)
	end)

	helpers.it("script-chord: refuses a switch change racing the file write", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_eq(Chords.chords_enabled(), true)
			local Writer = require("core.text.engine.toml_codec.writer")
			local original = Writer.batch_write
			local external = "[shortcuts.script_control]\nchords_enabled = false\n"
			local ok, err = pcall(function()
				Writer.batch_write = function(...) Sandbox.write_bytes(log.path, external); return original(...) end
				helpers.assert_eq(Chords.set_action("script_altgr_enter", "script_reload"), false)
				helpers.assert_eq(Sandbox.read_bytes(log.path), external)
				helpers.assert_eq(Chords.chords_enabled(), true)
			end)
			Writer.batch_write = original
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("script-chord: an empty configuration runs the four presets and keeps each chord from the application", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_eq(Chords.chords_enabled(), true)
			for _, code in ipairs({ KEY_ENTER, KEY_BACKSPACE, KEY_DELETE, KEY_ESC }) do
				helpers.assert_eq(Chords.on_key({ code = code, mods = ALTGR, prior_role = "altgr" }), true, "AltGr + " .. code)
			end
			helpers.assert_eq(#log.executed, 0, "nothing runs inside the consumption callback")
			log.run()
			helpers.assert_eq(table.concat(log.executed, " / "),
				"script_pause_toggle@script__script_altgr_enter / script_reload@script__script_altgr_backspace / "
				.. "open_personal_shortcuts@script__script_altgr_delete / script_quit@script__script_altgr_escape")
		end)
	end)

	helpers.it("script-chord: the four slots are the shared catalogue's, in menu order", function()
		with_chords(nil, function(Chords)
			local ids = {}
			for _, slot in ipairs(Chords.slots()) do ids[#ids + 1] = slot.id end
			helpers.assert_eq(table.concat(ids, ","),
				"script_altgr_enter,script_altgr_backspace,script_altgr_delete,script_altgr_escape")
			for id, action in pairs(PRESETS) do helpers.assert_eq(Chords.get_action(id), action, id) end
		end)
	end)

	helpers.it("script-chord: the switch off leaves every chord native and keeps the slots' actions", function()
		with_chords("[shortcuts.script_control]\nchords_enabled = false\n", function(Chords, log)
			helpers.assert_eq(Chords.chords_enabled(), false)
			for _, code in ipairs({ KEY_ENTER, KEY_BACKSPACE, KEY_DELETE, KEY_ESC }) do
				helpers.assert_eq(Chords.on_key({ code = code, mods = ALTGR, prior_role = "altgr" }), false)
			end
			helpers.assert_eq(Chords.get_action("script_altgr_escape"), "script_quit")
			helpers.assert_true(Chords.set_chords_enabled(true))
			helpers.assert_eq(Chords.on_key({ code = KEY_ESC, mods = ALTGR, prior_role = "altgr" }), true)
			local saved = TomlCodec.decode(Sandbox.read_bytes(log.path))
			helpers.assert_eq(((saved.shortcuts or {}).script_control or {}).chords_enabled, nil,
				"the switch back on its default is a deletion")
		end)
	end)

	helpers.it("script-chord: an explicit none is kept and leaves that chord to the application", function()
		with_chords('[shortcuts.script_control]\nscript_altgr_enter = "none"\n', function(Chords, log)
			helpers.assert_eq(Chords.get_action("script_altgr_enter"), "none")
			helpers.assert_eq(Chords.on_key({ code = KEY_ENTER, mods = ALTGR, prior_role = "altgr" }), false)
			helpers.assert_eq(Chords.on_key({ code = KEY_ESC, mods = ALTGR, prior_role = "altgr" }), true)
			helpers.assert_true(Chords.set_action("script_altgr_backspace", "none"))
			local saved = TomlCodec.decode(Sandbox.read_bytes(log.path)).shortcuts.script_control
			helpers.assert_eq(saved.script_altgr_backspace, "none", "none is written, since absence is the preset")
			helpers.assert_eq(saved.script_altgr_enter, "none")
			helpers.assert_true(Chords.set_action("script_altgr_backspace", "script_reload"))
			saved = TomlCodec.decode(Sandbox.read_bytes(log.path)).shortcuts.script_control
			helpers.assert_eq(saved.script_altgr_backspace, nil, "the preset back is a deletion")
		end)
	end)

	helpers.it("script-chord: paused, only a script-management action runs", function()
		with_chords('[shortcuts.script_control]\nscript_altgr_delete = "screen_capture"\n', function(Chords, log)
			log.paused = true
			helpers.assert_eq(Chords.on_key({ code = KEY_DELETE, mods = ALTGR, prior_role = "altgr" }), false,
				"a paused daemon leaves any other action's chord to the application")
			helpers.assert_eq(Chords.on_key({ code = KEY_ENTER, mods = ALTGR, prior_role = "altgr" }), true, "the way back from a pause")
			log.run()
			helpers.assert_eq(table.concat(log.executed, " / "), "script_pause_toggle@script__script_altgr_enter")
			log.paused = false
			helpers.assert_eq(Chords.on_key({ code = KEY_DELETE, mods = ALTGR, prior_role = "altgr" }), true)
			log.paused = true
			log.run()
			helpers.assert_eq(#log.executed, 1, "a pause between the press and its tick runs nothing else")
		end)
	end)

	helpers.it("script-chord: without AltGr, with another modifier or on another key the press is the application's", function()
		with_chords(nil, function(Chords, log)
			helpers.assert_eq(Chords.on_key({ code = KEY_ENTER, mods = {}, prior_role = "altgr" }), false)
			for _, name in ipairs({ "ctrl", "alt", "meta" }) do
				helpers.assert_eq(Chords.on_key({ code = KEY_ENTER, mods = { altgr = true, [name] = true }, prior_role = "altgr" }), false, name)
			end
			helpers.assert_eq(Chords.on_key({ code = KEY_ENTER, mods = { altgr = true, shift = true }, prior_role = "altgr" }), true,
				"Shift rides along, as on Windows")
			helpers.assert_eq(Chords.on_key({ code = 30, mods = ALTGR, prior_role = "altgr" }), false, "AltGr + A types its character")
			helpers.assert_eq(#log.deferred, 1)
		end)
	end)

	-- Ergopti+ AltGr types symbols: a fast « (# » then Enter or Backspace while
	-- AltGr is still held paused or reloaded the driver (the maintainer,
	-- 2026-11-17). A chord is AltGr pressed, then its key, as on Windows.
	helpers.it("script-chord: a slot key typed after another key while AltGr is held is text", function()
		with_chords(nil, function(Chords, log)
			for _, code in ipairs({ KEY_ENTER, KEY_BACKSPACE, KEY_DELETE, KEY_ESC }) do
				helpers.assert_eq(Chords.on_key({ code = code, mods = ALTGR, prior_role = false }), false,
					"AltGr symbol then " .. code)
				helpers.assert_eq(Chords.on_key({ code = code, mods = ALTGR, prior_role = "shift" }), false,
					"Shift pressed after AltGr then " .. code)
				helpers.assert_eq(Chords.on_key({ code = code, mods = ALTGR }), false, "no key before " .. code)
			end
			log.paused = true
			helpers.assert_eq(Chords.on_key({ code = KEY_ENTER, mods = ALTGR, prior_role = false }), false,
				"paused, the resume chord is a sequence too")
			helpers.assert_eq(#log.deferred, 0)
			helpers.assert_eq(Chords.on_key({ code = KEY_ENTER, mods = ALTGR, prior_role = "altgr" }), true,
				"right after AltGr the resume chord runs")
		end)
	end)

	helpers.it("script-chord: the cleanup keeps what the loader reads and offers an unknown action", function()
		with_chords('[shortcuts.script_control]\nscript_altgr_enter = "retired_action"\nchords_enabled = true\n'
			.. 'script_altgr_escape = "none"\nforeign = 1\n', function(Chords)
			local marked = {}
			Chords.mark_config_reads(TomlCodec.decode(
				'[shortcuts.script_control]\nscript_altgr_enter = "retired_action"\nchords_enabled = true\n'
				.. 'script_altgr_escape = "none"\nforeign = 1\n'),
				function(...) marked[#marked + 1] = table.concat({ ... }, ".") end)
			table.sort(marked)
			helpers.assert_eq(table.concat(marked, ","),
				"shortcuts.script_control.chords_enabled,shortcuts.script_control.script_altgr_escape")
			helpers.assert_eq(Chords.get_action("script_altgr_enter"), "script_pause_toggle",
				"an outdated action reads as the slot's preset")
		end)
	end)
end)

helpers.describe('script chord after a pause cycle', function()
  helpers.it('retires non-script action but preserves new presses after resume', function()
    with_chords('[shortcuts.script_control]\nscript_altgr_delete = "screen_capture"\n', function(chords, log)
      local script = require('shortcuts.engine.script_actions').new({reset=function() end,reload=function() end,quit=function() end})
      chords.init({is_paused=script.is_paused,pause_epoch=script.pause_epoch,defer=function(fn) log.deferred[#log.deferred+1]=fn; return true end})
      assert(chords.on_key({code=KEY_DELETE,mods=ALTGR,prior_role="altgr"}))
      assert(script.toggle_pause()); assert(script.toggle_pause())
      log.run()
      helpers.assert_eq(log.executed, {})
      assert(chords.on_key({code=KEY_DELETE,mods=ALTGR,prior_role="altgr"})); log.run()
      helpers.assert_eq(log.executed, {'screen_capture@script__script_altgr_delete'})
    end)
  end)
  helpers.it('keeps script-control commands available across a pause cycle', function()
    with_chords(nil, function(chords, log)
      local script = require('shortcuts.engine.script_actions').new({reset=function() end,reload=function() end,quit=function() end})
      chords.init({is_paused=script.is_paused,pause_epoch=script.pause_epoch,defer=function(fn) log.deferred[#log.deferred+1]=fn; return true end})
      assert(chords.on_key({code=KEY_BACKSPACE,mods=ALTGR,prior_role="altgr"}))
      assert(script.toggle_pause()); assert(script.toggle_pause())
      log.run()
      helpers.assert_eq(log.executed, {'script_reload@script__script_altgr_backspace'})
    end)
  end)
  -- The maintainer's decision of 2026-11-14: a chord changed while paused is
  -- saved at once and runs from the resume. Before, moving the pause toggle off
  -- AltGr + Enter while paused left the daemon with no chord back.
  helpers.it('(paused-chord-change) keeps the resume chord until the resume', function()
    with_chords('[shortcuts.script_control]\nscript_altgr_backspace = "none"\n', function(chords, log)
      local script = require('shortcuts.engine.script_actions').new({reset=function() end,reload=function() end,quit=function() end})
      chords.init({is_paused=script.is_paused,pause_epoch=script.pause_epoch,defer=function(fn) log.deferred[#log.deferred+1]=fn; return true end})
      assert(script.toggle_pause())
      helpers.assert_eq(chords.set_action('script_altgr_enter', 'none'), true, 'a paused assignment is saved')
      helpers.assert_eq(chords.set_action('script_altgr_backspace', 'script_pause_toggle'), true, 'a paused assignment is saved')
      helpers.assert_eq(chords.get_action('script_altgr_enter'), 'none', 'the configured value is the new one at once')
      local file = assert(io.open(log.path, 'rb'))
      local saved = TomlCodec.decode(file:read('a'))
      file:close()
      helpers.assert_eq(saved.shortcuts.script_control.script_altgr_enter, 'none', 'the change is written at once')
      helpers.assert_eq(chords.set_chords_enabled(false), true, 'a paused switch is saved')
      helpers.assert_eq(chords.on_key({code=KEY_ENTER,mods=ALTGR,prior_role="altgr"}), true, 'the chord active at pause time still resumes')
      helpers.assert_eq(chords.on_key({code=KEY_BACKSPACE,mods=ALTGR,prior_role="altgr"}), false, 'the new chord waits for the resume')
      log.run()
      helpers.assert_eq(log.executed, {'script_pause_toggle@script__script_altgr_enter'})
      assert(chords.set_chords_enabled(true))
      assert(script.toggle_pause())
      helpers.assert_eq(chords.on_key({code=KEY_ENTER,mods=ALTGR,prior_role="altgr"}), false, 'the paused change applies on resume')
      helpers.assert_eq(chords.on_key({code=KEY_BACKSPACE,mods=ALTGR,prior_role="altgr"}), true, 'the paused change applies on resume')
    end)
  end)
end)

local corpus_path = helpers.driver_root() .. "/../common/tests/corpus/control/paused_chord_vectors.json"
local corpus_file = assert(io.open(corpus_path, "r"))
local corpus = require("core.text.engine.json").decode(assert(corpus_file:read("*a")))
corpus_file:close()

--- config.toml holding these chords.
local function source(saved)
	local lines = { "[shortcuts.script_control]" }
	for key, value in pairs(saved) do
		lines[#lines + 1] = key .. " = " .. (type(value) == "boolean" and tostring(value) or '"' .. value .. '"')
	end
	return table.concat(lines, "\n") .. "\n"
end

--- Runs one driver over a real pause controller; `carried` is the text of the reload before it.
local function driver(saved, carried, body)
	with_chords(source(saved), function(chords, log)
		local script = helpers.fresh_module("shortcuts.engine.script_actions").new({
			reset = function() end, reload = function() end, quit = function() end })
		if carried then
			assert(script.toggle_pause())
			chords.carry_pause_text(carried)
		end
		chords.init({ is_paused = script.is_paused, pause_epoch = script.pause_epoch,
			defer = function(fn) log.deferred[#log.deferred + 1] = fn return true end })
		body(chords, script)
	end)
end

--- The slot that toggles the pause now, nil when none does.
local function pause_slot(chords)
	local slot = chords.hint_slot("script_pause_toggle")
	return slot and chords.slot_runs(slot) and slot or nil
end

--- Runs one driver of a shared case; answers what its reload carries.
local function run_step(chords, script, step, saved, reloaded, label)
	local function change(changes)
		for key, value in pairs(changes or {}) do
			saved[key] = value
			if key == "chords_enabled" then
				helpers.assert_true(chords.set_chords_enabled(value), label)
			else
				helpers.assert_true(chords.set_action(key, value), label)
			end
		end
	end
	helpers.assert_eq(script.is_paused(), reloaded, label)
	helpers.assert_true(step.before == nil or not reloaded, "`before` is an awake driver's")
	change(step.before)
	if not script.is_paused() then assert(script.toggle_pause()) end
	change(step.during)
	helpers.assert_eq(pause_slot(chords), step.resumes, label)
	local text = step["end"] == "reload" and assert(chords.pause_text()) or nil
	if step["end"] == nil or step["end"] == "refused_reload" then
		assert(script.toggle_pause())
		helpers.assert_nil(chords.pause_text(), "an awake driver carries no chord")
		helpers.assert_eq(pause_slot(chords), step["then"], label .. ", resumed")
		for key, value in pairs(saved) do
			local now = key == "chords_enabled" and chords.chords_enabled() or key ~= "chords_enabled" and chords.get_action(key)
			helpers.assert_eq(now, value, label)
		end
	end
	return text
end

helpers.describe("script chord across a reload while paused", function()
	helpers.assert_true(#corpus.cases > 0, "the shared cases are listed")
	for _, case in ipairs(corpus.cases) do
		helpers.it(case.name, function()
			local saved, carried = {}, nil
			for key, value in pairs(corpus.configured) do saved[key] = value end
			for number, step in ipairs(case.drivers) do
				local label = case.name .. ", driver " .. number
				local reloaded, text = carried ~= nil, nil
				driver(saved, carried, function(chords, script)
					text = run_step(chords, script, step, saved, reloaded, label)
				end)
				carried = text
			end
		end)
	end

	helpers.it("writes the text the three systems write", function()
		driver(corpus.configured, nil, function(chords, script)
			assert(script.toggle_pause())
			helpers.assert_eq(chords.pause_text(), corpus.carried_text)
		end)
	end)

	helpers.it("answers the configured chords when the carried ones cannot be used", function()
		local saved = { script_altgr_enter = "none", script_altgr_escape = "script_pause_toggle" }
		for label, text in pairs({
			empty = "", ["retired action"] = (corpus.carried_text:gsub("script_quit", "an_action_of_another_build")),
			["missing slot"] = (corpus.carried_text:gsub("script_altgr_escape=[^\n]*\n", "")),
			["unknown slot"] = corpus.carried_text .. "script_altgr_tab=none\n",
		}) do
			driver(saved, text, function(chords)
				helpers.assert_eq(pause_slot(chords), "script_altgr_escape", label)
			end)
		end
	end)

	helpers.it("forgets the carried chords of a pause that ended before the keyboard was ready", function()
		with_chords(source({ script_altgr_enter = "none", script_altgr_escape = "script_pause_toggle" }), function(chords, log)
			chords.carry_pause_text(corpus.carried_text)
			local ports = { is_paused = function() return log.paused end, defer = function() return true end }
			chords.init(ports)
			log.paused = true
			chords.init(ports)
			helpers.assert_eq(pause_slot(chords), "script_altgr_escape")
		end)
	end)

	helpers.it("carries nothing when the configuration cannot be read", function()
		with_chords("[shortcuts", function(chords, log)
			log.paused = true
			helpers.assert_nil(chords.pause_text(), "the restart stays the way out of a damaged file")
		end)
	end)
end)
