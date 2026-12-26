--- tests/unit/menu/shortcuts/test_shortcuts_submenu_commands.lua

--- ==============================================================================
--- MODULE: Shortcuts Submenu Commands — Unit Tests (Linux)
--- DESCRIPTION:
--- The category switch, the script-chord switch, the ChatGPT address and the
--- rows that open a window: what each one stores, announces and refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.unit.menu.shortcuts.shortcuts_menu_world")
local T = World.T


local SCRIPT = T("menu.shortcuts.script_shortcuts") .. " (1)"
local SAVE_FAILED = T("save.failed") .. "|" .. T("common.error_title")

-- The two switches: where the row is, what it announces, how its state is read
-- and written, and what a refusal logs.
local SWITCHES = {
	{ row = T("menu.shortcuts.enable"), notice = T("menu.shortcuts.title"), log = "The shortcuts master did not acknowledge",
		rows = function(w) return w.rows end, state = function(w) return w.manager.enabled end,
		owner = function(w) return w.sc end, read = "is_enabled", write = "set_enabled" },
	{ row = T("menu.shortcuts.script_shortcuts_enable"), notice = T("notify.script_control"),
		log = "The script chord switch did not acknowledge", rows = function(w) return w.find(SCRIPT).menu end,
		state = function(w) return w.chords_on end,
		owner = function(w) return w.modules["shortcuts.engine.script_chords"] end,
		read = "chords_enabled", write = "set_chords_enabled" },
}

helpers.describe("shortcut switches (Linux)", function()
	helpers.it("store the opposite state, announce it and redraw", function()
		for _, switch in ipairs(SWITCHES) do
			World.open(nil, function(w)
				local row = w.find(switch.row, switch.rows(w))
				helpers.assert_eq(row.checked, true)
				helpers.assert_eq(row.fn(), true)
				helpers.assert_eq({ switch.state(w), w.redraws, #w.errors }, { false, 1, 0 })
				w.ctx.on_menu_changed = nil
				helpers.assert_eq(row.fn(), true, "without a menu to redraw")
				helpers.assert_eq(w.notices, { switch.notice .. "=false", switch.notice .. "=true" })
			end)
		end
	end)

	helpers.it("say that nothing was saved when the state cannot be read or stored", function()
		local function fails() error("disk") end
		local faults = {
			function(owner, switch) owner[switch.read] = nil end,
			function(owner, switch) owner[switch.read] = fails end,
			function(owner, switch) owner[switch.read] = function() return "on" end end,
			function(owner, switch) owner[switch.write] = nil end,
			function(owner, switch) owner[switch.write] = fails end,
			function(owner, switch) owner[switch.write] = function() return false end end,
			function(owner, switch) owner[switch.write] = function() return nil end end,
		}
		for _, switch in ipairs(SWITCHES) do
			for index, fault in ipairs(faults) do
				World.open(nil, function(w)
					local click = w.find(switch.row, switch.rows(w)).fn
					local owner, stored = switch.owner(w), 0
					local write = owner[switch.write]
					owner[switch.write] = function(...) stored = stored + 1; return write(...) end
					fault(owner, switch)
					helpers.assert_eq(click(), false, switch.row .. " with fault " .. index)
					helpers.assert_eq(w.errors, { SAVE_FAILED })
					helpers.assert_eq({ stored, #w.notices, w.redraws }, { 0, 0, 0 }, "fault " .. index)
					helpers.assert_contains(w.logged("error"), switch.log)
				end)
			end
		end
	end)
end)

helpers.describe("ChatGPT address row (Linux)", function()
	local ROW = T("menu.shortcuts.chatgpt_url_item")

	helpers.it("asks with the current address and stores a valid one", function()
		World.open(nil, function(w)
			w.took()
			helpers.assert_eq(w.click(ROW), true)
			local asked = w.asked[1]
			helpers.assert_eq({ asked.title, asked.prompt, asked.initial },
				{ T("dialog.shortcuts.chatgpt_title"), T("dialog.shortcuts.chatgpt_prompt"), "https://chat.example/" })
			asked.answer("https://other.example/")
			helpers.assert_eq({ w.took(), w.redraws, #w.errors }, { "url https://other.example/", 1, 0 })
			w.url_outcome = false
			asked.answer("https://third.example/")
			helpers.assert_eq(w.redraws, 1, "a refused write redraws nothing")
			w.url_outcome, w.ctx.on_menu_changed = nil, nil
			asked.answer("https://fourth.example/")
			w.prompt_opens = false
			helpers.assert_eq(w.click(ROW), false, "a dialog that did not open is reported")
		end)
	end)

	helpers.it("keeps the address on Cancel and names what is wrong with a bad one", function()
		World.open(nil, function(w)
			w.click(ROW)
			w.took()
			w.asked[1].answer(nil)
			helpers.assert_eq({ w.took(), #w.errors }, { "", 0 })
			w.asked[1].answer("not an address")
			helpers.assert_eq({ w.took(), #w.errors, w.redraws }, { "", 1, 0 })
			local ValueCheck = require("settings.engine.value_check")
			local key = ValueCheck.KEY.SHORTCUTS_CHATGPT_URL
			local refused = ValueCheck.parse_entry(ValueCheck.declaration(key), "not an address")
			helpers.assert_eq(w.errors[1], ValueCheck.refusal_text(key, refused, World.T) .. "|" .. T("dialog.value_check.title"))
			helpers.assert_contains(w.logged("warn"), "Typed ChatGPT URL refused (" .. refused.reason .. ").")
		end)
	end)

	helpers.it("asks nothing when the address settings are unavailable", function()
		local function url() end
		for _, settings in ipairs({ World.BROKEN, { get_url = url }, { set_url = url } }) do
			World.open({ modules = { ["shortcuts.engine.chatgpt"] = settings } }, function(w)
				w.click(ROW)
				helpers.assert_eq(#w.asked, 0)
				helpers.assert_contains(w.logged("error"), "ChatGPT URL settings are unavailable")
			end)
		end
	end)
end)

helpers.describe("rows that open something (Linux)", function()
	helpers.it("open the user's file, workflows and sequences", function()
		World.open(nil, function(w)
			w.took()
			helpers.assert_eq(w.click(T("menu.shortcuts.edit_personal_file")), true)
			helpers.assert_eq(w.took(), "execute open_personal_shortcuts")
			helpers.assert_eq(w.click(T("menu.shortcuts.user_workflows")), "workflows")
			helpers.assert_eq(w.took(), "workflows")
			helpers.assert_eq(w.click(T("menu.shortcuts.sequences.open")), "sequences")
			helpers.assert_eq(w.took(), "sequences")
		end)
	end)

	helpers.it("toggle the personal part of the clicked row", function()
		World.open({ setup = function(w)
			w.parts = { { name = "one", label = "One", checked = true }, { name = "two", label = "Two", checked = false } }
		end }, function(w)
			w.took()
			helpers.assert_eq(w.click("Two"), "toggled")
			helpers.assert_eq(w.took(), "part two")
			table.remove(w.parts)
			w.build()
			helpers.assert_eq(w.titles(w.find(T("menu.shortcuts.personal") .. " (1)").menu), "One*", "a single part is listed")
		end)
		World.open(nil, function(w)
			helpers.assert_eq(w.titles(w.find(T("menu.shortcuts.personal") .. " (0)").menu), T("menu.shortcuts.personal_empty") .. "!")
		end)
	end)
end)

helpers.describe("what the daemon's context keeps (Linux)", function()
	local MENUS = { "shortcuts_menu", "script_control_group", "caps_word_auto_off_group" }

	helpers.it("reaches every submenu, without being changed by it", function()
		local command, getter, feature = function() end, function() return true end, function() return nil end
		World.open({ ctx = { mark = "daemon", commands = { extra = command }, state_getters = { extra = getter },
			feature_rows = { extra = feature } } }, function(w)
			for _, menu in ipairs(MENUS) do
				local ctx = w.contexts[menu]
				helpers.assert_eq({ ctx.mark, ctx.commands.extra, ctx.state_getters.extra }, { "daemon", command, getter }, menu)
			end
			helpers.assert_eq(w.contexts.shortcuts_menu.feature_rows.extra, feature)
			for _, name in ipairs({ "commands", "state_getters", "feature_rows" }) do
				helpers.assert_eq(next(w.ctx[name], "extra"), nil, name .. " holds only what the daemon put there")
				helpers.assert_eq(next(w.ctx[name]), "extra")
			end
		end)
	end)
end)
