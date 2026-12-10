--- tests/unit/menu/shortcuts/test_tap_hold_menu_native_per_key.lua

--- ==============================================================================
--- MODULE: The Linux Tap-Holds Tray Menu
--- DESCRIPTION:
--- The menu Windows has: the feature switch, reset and disable-all, and one row
--- per key with its tap picker, hold picker and delay. Before, this driver had
--- a « Kanata » submenu whose tap prompt took free text that broke kanata's
--- whole configuration, whose hold rows could not clear a default hold, and
--- which started a process the daemon never supervised.
--- ==============================================================================

package.loaded["tests.support.ui.menu.shortcuts.tap_hold_menu_fixture"] = nil
local Fixture = require("tests.support.ui.menu.shortcuts.tap_hold_menu_fixture")
local helpers, WRITER, build, restore, key_rows, find =
	Fixture.helpers, Fixture.WRITER, Fixture.build, Fixture.restore, Fixture.key_rows, Fixture.find




-- The delay prompt is asynchronous (own-fields-async-prompts): the row opens it,
-- and the answer's continuation reports the commit in `answered`.
local answered
local function answering(TextPrompt, text)
	TextPrompt.ask = function() error("the delay prompt must not block the daemon's loop", 0) end
	TextPrompt.ask_async = function(_, _, _, _, _, on_answer) answered = on_answer(text); return true end
end

helpers.describe("native per-key delay acknowledgement", function()
	for _, receipt in ipairs({ { name = "false", value = false }, { name = "nil" },
		{ name = "truthy", value = "accepted" }, { name = "throw", throws = true } }) do
		helpers.it("refuses " .. receipt.name .. " and retries the retained native owner (tap-hold-key-delay)", function()
			local section, Manager = build({}, {})
			local TextPrompt = require("core.ui.ui.text_prompt")
			local original_ask, original_async, original_execute = TextPrompt.ask, TextPrompt.ask_async, os.execute
			local i18n = require("core.i18n.engine.i18n")
			local calls, notices = {}, 0
			local current = receipt
			local ok, err = pcall(function()
				answering(TextPrompt, "376")
				os.execute = function(command)
					if command:find("dialog_host.lua' --error", 1, true) then notices = notices + 1; return 1 end
					return original_execute(command)
				end
				package.loaded[WRITER].set_threshold = function(key, seconds)
					calls[#calls + 1] = { key, seconds }
					if current.throws then error("controlled native threshold refusal") end
					return current.value
				end
				local key = assert(find(key_rows(section), i18n.get("key_name.left_shift")))
				local callback = function() helpers.assert_eq(key.menu[6].fn(), true); return answered end
				helpers.assert_eq(callback(), false)
				helpers.assert_eq(calls, { { "left_shift", 0.376 } })
				helpers.assert_eq(notices, 1, "the existing native failure notification remains visible")
				current = { value = true }
				helpers.assert_eq(callback(), true)
				helpers.assert_eq(calls, { { "left_shift", 0.376 }, { "left_shift", 0.376 } })
				helpers.assert_eq(notices, 1, "accepted retry adds no false failure notification")
			end)
			TextPrompt.ask, TextPrompt.ask_async, os.execute = original_ask, original_async, original_execute
			restore(Manager)
			if not ok then error(err, 0) end
		end)
	end
	helpers.it("(tap-hold-invalid-markup) refuses invalid text with the accepted range, never its markup", function()
		local calls = {}
		local section, Manager = build(calls, {})
		local TextPrompt = require("core.ui.ui.text_prompt")
		local original_ask, original_async, original_execute = TextPrompt.ask, TextPrompt.ask_async, os.execute
		local command
		local ok, err = pcall(function()
			answering(TextPrompt, "<invalid & value>")
			os.execute = function(value) command = value; return 0 end
			local key = assert(find(key_rows(section), require("core.i18n.engine.i18n").get("key_name.left_shift")))
			helpers.assert_eq(key.menu[6].fn(), true, "the row opens the dialog")
			helpers.assert_eq(answered, false)
			-- The refusal names the accepted range (1 to 10000 ms) and never echoes
			-- the typed markup into the dialog.
			helpers.assert_contains(command, "10000")
			helpers.assert_true(not command:find("<invalid", 1, true), "typed markup never reaches the dialog")
			helpers.assert_eq(#calls, 0)
		end)
		TextPrompt.ask, TextPrompt.ask_async, os.execute = original_ask, original_async, original_execute
		restore(Manager)
		if not ok then error(err, 0) end
	end)

	for _, value in ipairs({ "0.49", "0", "-1", "1e309", "nan", "375.5", "10001", "0x10" }) do
		helpers.it("refuses invalid " .. value .. " before the native threshold writer (tap-hold-key-delay)", function()
			local calls = {}
			local section, Manager = build(calls, {})
			local TextPrompt = require("core.ui.ui.text_prompt")
			local original_ask, original_async, original_execute = TextPrompt.ask, TextPrompt.ask_async, os.execute
			local ok, err = pcall(function()
				answering(TextPrompt, value)
				os.execute = function(command)
					if command:find("dialog_host.lua' --error", 1, true) then return 1 end
					return original_execute(command)
				end
				local key = assert(find(key_rows(section), require("core.i18n.engine.i18n").get("key_name.left_shift")))
				helpers.assert_eq(key.menu[6].fn(), true, "the row opens the dialog")
				helpers.assert_eq(answered, false)
				helpers.assert_eq(#calls, 0, "invalid input reaches no mutation owner")
			end)
			TextPrompt.ask, TextPrompt.ask_async, os.execute = original_ask, original_async, original_execute
			restore(Manager)
			if not ok then error(err, 0) end
		end)
	end
end)




helpers.describe("inert existing-provider status data", function()
	local function status_definition(Menu)
		for _, item in ipairs(Menu.get_array("llm_menu")) do
			if item.id == "llm_model" then return item.status_rows.unavailable end
		end
		error("Canonical backend status declaration is missing")
	end
	local function assert_inert_rows(Menu, Mutate)
		local definition = status_definition(Menu)
		helpers.assert_eq(#definition, 3)
		local header, unavailable = definition[2], definition[3]
		local old_caption = unavailable.i18n
		local ok, err = pcall(function()
			if Mutate then
				unavailable.i18n = "menu.llm.local_servers.rescan"
				definition[2], definition[3] = unavailable, header
			end
			local rows = Menu.status_rows("llm_menu", "llm_model", "unavailable")
			helpers.assert_type(rows, "table")
			helpers.assert_eq(#rows, 3)
			helpers.assert_true(rows[1].separator)
			local tr = require("core.i18n.engine.i18n").get
			-- The local servers heading is a section header, framed by the shared format.
			local section = require("menu.engine.labels").decorate_section
			helpers.assert_eq(rows[2].label, Mutate and tr("menu.llm.local_servers.rescan") or section(tr("menu.llm.local_servers.header")))
			helpers.assert_eq(rows[3].label, Mutate and section(tr("menu.llm.local_servers.header")) or tr("menu.llm.unavailable"))
			for index = 2, 3 do
				helpers.assert_eq(rows[index].disabled, true)
				helpers.assert_nil(rows[index].action)
				helpers.assert_nil(rows[index].items)
				helpers.assert_nil(rows[index].submenu)
			end
		end)
		definition[2], definition[3] = header, unavailable
		unavailable.i18n = old_caption
		if not ok then error(err, 0) end
	end

	helpers.it("returns actual canonical inactive data without command owners", function()
		assert_inert_rows(require("menu.engine.manifest_menu"), false)
	end)
	helpers.it("reads actual canonical caption and order mutations", function()
		assert_inert_rows(require("menu.engine.manifest_menu"), true)
	end)
	helpers.it("refuses a malformed actual header without partial template data", function()
		local Menu = require("menu.engine.manifest_menu")
		local item = status_definition(Menu)[3]
		local saved = item.i18n
		item.i18n = ""
		local ok, err = pcall(function()
			helpers.assert_nil(Menu.status_rows("llm_menu", "llm_model", "unavailable"))
		end)
		item.i18n = saved
		if not ok then error(err, 0) end
	end)
end)

