--- tests/unit/hotstrings/engine/menu/test_shortcuts_menu_dispatch_own_rows.lua

--- ==============================================================================
--- MODULE: The Shortcuts Submenu Answers by Id
--- DESCRIPTION:
--- That the Linux shortcuts submenu is built from the manifest rather than by
--- hand, and that the rows it owns come out where and how the other two drivers
--- put them.
---
--- WHY BEING HAND-ROLLED WAS A REAL COST, NOT AN AESTHETIC ONE:
--- `extensions_shortcuts` sat at platforms = ["ahk"] with the reason "neither Lua
--- driver has that concept". That was false for both — macOS has walked the
--- extensions tree since its shortcuts menu was written, and Linux since
--- 2026-08-05. The restriction survived a correction attempt anyway, because a
--- menu that dispatches nothing BY ID cannot be promised a row by id: the
--- handler-bijection ratchet would have flagged it the moment the manifest
--- widened. So the manifest went on describing the product wrongly, and the only
--- way out was to make this menu answer by id. That is what is pinned here.
---
--- PARAMETERIZED ACTIONS:
--- Keyboard slots dispatch through the gestures action catalogue. An action such
--- as open_url is incomplete without its binding-scoped parameter, so the menu
--- must persist that parameter before publishing the visible key assignment.
---
--- WHAT IS NOT ASSERTED HERE:
--- That an extension's own rows do what they say. They come from the extension's
--- sandboxed shortcuts/menu.lua and are its author's to get right; what this
--- driver owes is that they appear at all.
--- ==============================================================================

package.loaded["tests.support.hotstrings.engine.menu.shortcuts_menu_dispatch_fixture"] = nil
local Fixture = require("tests.support.hotstrings.engine.menu.shortcuts_menu_dispatch_fixture")
local helpers, fake_shortcuts, shortcuts_menu, find_row, find_row_prefix, with_keyboard_slot_picker, with_shortcut_locale =
	Fixture.helpers, Fixture.fake_shortcuts, Fixture.shortcuts_menu, Fixture.find_row, Fixture.find_row_prefix, Fixture.with_keyboard_slot_picker, Fixture.with_shortcut_locale

--- The pair rows of the wrap submenu: every catalogue group's toggles, in order.
--- @param menu table The rendered wrap-symbols submenu.
--- @return table rows
local function wrap_pair_rows(menu)
	local found = {}
	for _, row in ipairs(menu) do
		if type(row.menu) == "table" then
			for _, child in ipairs(row.menu) do
				if type(child.title) == "string" and child.title:find(" \226\128\166 ", 1, true) then
					found[#found + 1] = child
				end
			end
		end
	end
	return found
end




-- =================================================================
-- =================================================================
-- ======= 1/ The rows this driver owns ============================
-- =================================================================
-- =================================================================

helpers.describe("shortcuts menu: this driver's own rows", function()

	helpers.it("draws the master toggle the renderer refuses to", function()
		local rows = shortcuts_menu()
		helpers.assert_not_nil(rows, "the shortcuts submenu must exist")
		helpers.assert_true(type(rows[1].fn) == "function",
			"row 1 of the manifest is a `toggle`, which the shared renderer skips by "
				.. "contract — so this caller has to build it, and a submenu whose "
				.. "first row is missing has no way to switch shortcuts off at all")
	end)

	helpers.it("labels every row from the catalogue, not from a French literal", function()
		for _, row in ipairs(shortcuts_menu() or {}) do
			if type(row.title) == "string" and row.title ~= "-" then
				helpers.assert_true(not row.title:find("texte", 1, true),
					"a translated label followed by an untranslated one is worse than "
						.. "either: it tells a Japanese user the row was localised and "
						.. "then hands them French")
			end
		end
	end)

	helpers.it("lists every catalogue pair once even when two pairs share an endpoint (WSL-002)", function()
		local shortcuts = fake_shortcuts()
		-- The alias map keeps one owner per key: the lower pair's closing quote
		-- overwrote the standard pair's opener, so a menu built from it lost a pair.
		local standard = { left = "\226\128\156", right = "\226\128\157" }
		local lower = { left = "\226\128\158", right = "\226\128\156" }
		shortcuts.get_wrap_pair_list = function() return { standard, lower } end
		shortcuts.get_wrap_groups = function()
			return { { i18n = "menu.shortcuts.wrap_symbols_title", pairs = { standard, lower } } }
		end
		local rows = shortcuts_menu({ shortcuts = shortcuts })
		local wrap = assert(find_row_prefix(rows, require("core.i18n.engine.i18n").get("menu.shortcuts.wrap_symbols") .. " ("))
		local titles = {}
		for _, row in ipairs(wrap_pair_rows(wrap.menu)) do titles[#titles + 1] = row.title end
		helpers.assert_eq(titles, { standard.left .. " \226\128\166 " .. standard.right,
			lower.left .. " \226\128\166 " .. lower.right }, "both quotation pairs are menu choices")
	end)

	helpers.it("orders the wrapping pairs, so a rebuild does not shuffle them", function()
		local function titles()
			local wrap = assert(find_row_prefix(shortcuts_menu(), require("core.i18n.engine.i18n").get("menu.shortcuts.wrap_symbols") .. " ("))
			local out = {}
			for _, row in ipairs(wrap_pair_rows(wrap.menu)) do out[#out + 1] = row.title end
			return out
		end
		-- The catalogue's own order, one row per PAIR: each pair is stored under
		-- both of its ends, and listing both would double the submenu.
		helpers.assert_eq(titles(), { "( \226\128\166 )", "\194\171 \226\128\166 \194\187" })
		helpers.assert_eq(titles(), titles())
	end)

	-- « Symboles encadrants (n) » (maintainer, 2026-12-21): the title counts the
	-- symbols that wrap now, the catalogue pairs switched on plus the ones added.
	helpers.it("counts the enabled and user-added wrap symbols in its title (wrap-symbol-count)", function()
		local i18n = require("core.i18n.engine.i18n")
		local log = {}
		local shortcuts = fake_shortcuts(log)
		local function title()
			local wrap = assert(find_row_prefix(shortcuts_menu({ shortcuts = shortcuts }), i18n.get("menu.shortcuts.wrap_symbols") .. " ("))
			return wrap.title
		end
		local WrapPair = require("keyboard.engine.wrap_pair")
		local enabled = 0
		for _, pair in ipairs(shortcuts.get_wrap_pair_list()) do
			if WrapPair.is_enabled(pair, {}) then enabled = enabled + 1 end
		end
		helpers.assert_true(enabled > 0, "the fixture catalogue enables a pair by default")
		helpers.assert_eq(title(), i18n.get("menu.shortcuts.wrap_symbols") .. " (" .. enabled .. ")")
		log.wrap_states = {}
		WrapPair.set_enabled(log.wrap_states, { left = "(", right = ")" }, false)
		helpers.assert_eq(title(), i18n.get("menu.shortcuts.wrap_symbols") .. " (" .. (enabled - 1) .. ")",
			"a pair switched off leaves the count")
		log.wrap_custom = { { left = "§", right = "§" } }
		helpers.assert_eq(title(), i18n.get("menu.shortcuts.wrap_symbols") .. " (" .. enabled .. ")",
			"a user-added symbol is counted")
	end)

	-- OK used to be clickable with any text (wrap-symbol-two-chars-2026-12-20):
	-- the dialog now keeps it insensitive, and the answer is checked again.
	helpers.it("never adds two characters and gates both dialogs on one character (wrap-symbol-two-chars-2026-12-20)", function()
		local log = {}
		local shortcuts = fake_shortcuts(log)
		local i18n = require("core.i18n.engine.i18n")
		local add = assert(find_row(assert(find_row_prefix(shortcuts_menu({ shortcuts = shortcuts }),
			i18n.get("menu.shortcuts.wrap_symbols") .. " (")).menu, i18n.get("menu.shortcuts.wrap_symbols_add_custom")))
		local TextPrompt = require("core.ui.ui.text_prompt")
		local Modal = require("core.ui.ui.modal")
		local original_async, original_run = TextPrompt.ask_async, Modal.run
		local answers, rules, refusals = { "ab", nil, "(", "))", nil }, {}, 0
		local asked = 0
		TextPrompt.ask_async = function(_, _, _, _, _, on_answer, accept)
			asked = asked + 1
			rules[#rules + 1] = accept
			on_answer(answers[asked])
			return true
		end
		-- The refusal message is a native dialog: counted, never opened.
		Modal.run = function() refusals = refusals + 1; return true end
		local ok, detail = pcall(function()
			add.fn()
			add.fn()
		end)
		TextPrompt.ask_async, Modal.run = original_async, original_run
		assert(ok, detail)
		helpers.assert_eq(log.wrap_custom, nil, "two characters never reach the add path")
		helpers.assert_eq(refusals, 2, "each refused answer is reported")
		helpers.assert_eq(rules, { "symbol", "symbol", "symbol", "symbol-or-empty", "symbol-or-empty" },
			"the opening dialog needs one character, the closing one also accepts nothing")
	end)

	helpers.it("switches a pair off, adds and deletes one, as Windows and macOS do", function()
		local log = {}
		local shortcuts = fake_shortcuts(log)
		local redraws = 0
		local function wrap()
			return assert(find_row_prefix(shortcuts_menu({ shortcuts = shortcuts, on_menu_changed = function() redraws = redraws + 1 end }),
				require("core.i18n.engine.i18n").get("menu.shortcuts.wrap_symbols") .. " (")).menu
		end
		local pair = wrap_pair_rows(wrap())[1]
		helpers.assert_eq(pair.checked, true)
		pair.fn()
		helpers.assert_eq(log.wrap_states["("], false)
		helpers.assert_eq(wrap_pair_rows(wrap())[1].checked, false, "the redrawn row shows the choice")
		local i18n = require("core.i18n.engine.i18n")
		assert(find_row(wrap(), i18n.get("menu.shortcuts.wrap_symbols_check_all"))).fn()
		helpers.assert_eq(log.wrap_states["("], true)
		local answers = { "§", "" }
		local TextPrompt = require("core.ui.ui.text_prompt")
		local original, original_async = TextPrompt.ask, TextPrompt.ask_async
		-- The wrap symbols are typed in asynchronous prompts (own-fields-async-prompts).
		TextPrompt.ask = function() error("a wrap symbol prompt must not block the daemon's loop", 0) end
		TextPrompt.ask_async = function(_, _, _, _, _, on_answer) on_answer(table.remove(answers, 1)); return true end
		local ok, detail = pcall(function()
			assert(find_row(wrap(), i18n.get("menu.shortcuts.wrap_symbols_add_custom"))).fn()
		end)
		TextPrompt.ask, TextPrompt.ask_async = original, original_async
		assert(ok, detail)
		helpers.assert_eq(log.wrap_custom, { { left = "§", right = "§" } }, "an empty closing symbol is symmetric")
		-- A custom row shows just its symbol, under the custom section title, and
		-- the add row follows it with no separator.
		local rows = wrap()
		local custom = assert(find_row(rows, "§"))
		helpers.assert_eq(custom.checked, true)
		local header = require("menu.engine.labels").decorate_section(i18n.get("menu.shortcuts.wrap_symbols_custom_header"))
		for index, row in ipairs(rows) do
			if row == custom then
				helpers.assert_eq(rows[index - 1].title, header, "the custom rows sit under their section title")
				helpers.assert_eq(rows[index + 1].title, i18n.get("menu.shortcuts.wrap_symbols_add_custom"),
					"the add row follows the custom rows directly")
				helpers.assert_eq(rows[index - 2].title, "-", "a separator still parts the catalogue from the section")
			end
		end
		assert(find_row(custom.menu, i18n.get("button.delete"))).fn()
		helpers.assert_eq(log.wrap_custom, {})
		assert(find_row(wrap(), i18n.get("common.restore_recommended"))).fn()
		helpers.assert_eq(log.wrap_states, {})
		helpers.assert_eq(redraws, log.wrap_commits)
	end)

end)




helpers.describe("shortcuts menu: dispatched by id", function()

	helpers.it("stores a parameter under the exact keyboard dispatch binding before assignment", function()
		with_keyboard_slot_picker(function(binding, action, spec, prior)
			return "https://new.example"
		end, function(scene)
			helpers.assert_eq(scene.picker.opts.current, "none")
			helpers.assert_true(scene.picker.on_confirm("open_url"))

			helpers.assert_eq(scene.prompt_args[1], "keyboard__primary_k")
			helpers.assert_eq(scene.prompt_args[2], "open_url")
			helpers.assert_eq(scene.prompt_args[3], "url")
			helpers.assert_eq(scene.prompt_args[4], "https://old.example")
			helpers.assert_eq(scene.events[#scene.events - 1],
				"parameter:keyboard__primary_k:open_url:https://new.example")
			helpers.assert_eq(scene.events[#scene.events], "assign:primary_k:open_url",
				"the visible key assignment must be published only after its parameter")
		end)
	end)

	helpers.it("hands the picker its editor for the slot's binding and stores what it collected", function()
		with_keyboard_slot_picker(function()
			error("the value the picker's editor collected must not be asked again")
		end, function(scene)
			helpers.assert_eq(scene.events[1], "editor:keyboard__primary_k",
				"the editor starts from the values this slot's binding holds")
			helpers.assert_eq(scene.picker.opts.items, scene.items, "the marked items are the ones shown")
			helpers.assert_eq(scene.picker.opts.send_vocabulary, scene.editor.send_vocabulary)
			helpers.assert_eq(scene.picker.opts.parameter_strings, scene.editor.parameter_strings)

			helpers.assert_true(scene.picker.on_confirm("send_key", {}, "enter"))
			helpers.assert_eq(scene.prompt_args, nil, "no prompt for a value the page collected")
			helpers.assert_eq(scene.events[#scene.events - 1], "parameter:keyboard__primary_k:send_key:enter")
			helpers.assert_eq(scene.events[#scene.events], "assign:primary_k:send_key")
		end)
	end)

	helpers.it("picks an open_app application in the desktop-entry chooser, never a text prompt", function()
		local prior_chooser = package.loaded["apps.ui.chooser"]
		local chooser_titles = {}
		package.loaded["apps.ui.chooser"] = {
			pick = function(shell, title)
				helpers.assert_eq(type(shell.exec_line), "function", "the chooser runs through the shell runner")
				chooser_titles[#chooser_titles + 1] = title
				return "firefox"
			end,
		}
		local ok, err = pcall(function()
			with_keyboard_slot_picker(nil, function(scene)
				helpers.assert_true(scene.picker.on_confirm("open_app"))
				helpers.assert_eq(chooser_titles, { "prompt:open_app" })
				helpers.assert_eq(scene.events[#scene.events - 1], "parameter:keyboard__primary_k:open_app:firefox")
				helpers.assert_eq(scene.events[#scene.events], "assign:primary_k:open_app")
			end)
		end)
		package.loaded["apps.ui.chooser"] = prior_chooser
		if not ok then error(err, 0) end
	end)

	helpers.it("renders the Linux ChatGPT URL editor declared by the manifest", function()
		local rows = shortcuts_menu()
		local wanted = require("core.i18n.engine.i18n").get("menu.shortcuts.chatgpt_url_item")
		local editor = nil
		for _, row in ipairs(rows or {}) do
			if row.title == wanted then editor = row end
		end
		helpers.assert_not_nil(editor,
			"declaring shortcuts.chatgpt_url for Linux without a reachable editor would "
				.. "turn parity into a configuration value users cannot change")
		helpers.assert_true(type(editor.fn) == "function")
	end)

	helpers.it("renders an extension's rows through the manifest handler", function()
		-- The handler is reached only if the menu dispatches by id at all, which is
		-- the whole point: before this, the manifest could not promise Linux this
		-- row, and the restriction said no Lua driver had the concept while both
		-- did.
		local mb = helpers.load_module("menu.ui.builder.builder")
		helpers.assert_true(mb ~= nil)

		local source = helpers.read_menu_source()
		helpers.assert_not_nil(source, "the builder's source must be readable")
		helpers.assert_contains(source, 'ManifestMenu.build("shortcuts_menu"',
			"the submenu must go through the shared renderer — a hand-rolled one "
				.. "cannot be handed a row by id, and that is exactly what kept "
				.. "extensions_shortcuts restricted to Windows in the manifest")
		helpers.assert_contains(source, '["extensions_shortcuts"]',
			"and it must register the handler the manifest names, or the renderer "
				.. "logs a warning and renders one row short, permanently")
	end)

	helpers.it("keeps the rest of the tray when the shortcuts module is absent", function()
		local mb = helpers.load_module("menu.ui.builder.builder")
		local tree = mb.build({ _version = "9.9.9" })

		-- Not "it did not throw": that would pass just as well if build returned an
		-- empty list. What the user must still get is every OTHER submenu, and a
		-- shortcuts entry that says it is unavailable rather than vanishing.
		-- Compared against the resolved key, not against a substring of the French
		-- label: the label became a catalogue entry on 2026-08-05 and a test that
		-- pinned its spelling would have reported that improvement as a defect.
		local unavailable = require("core.i18n.engine.i18n").get("menu.shortcuts.unavailable")
		local top_level, placeholder = 0, false
		for _, item in ipairs(tree) do
			if type(item.menu) == "table" then
				top_level = top_level + 1
				for _, row in ipairs(item.menu) do
					if row.title == unavailable then placeholder = row.disabled == true end
				end
			end
		end
		helpers.assert_true(top_level >= 5,
			"a missing shortcuts module costs the user that submenu, never their menu")
		helpers.assert_true(placeholder,
			"and the entry stays, greyed: a row that disappears reads as a bug, and "
				.. "the user has no way to tell it apart from a feature they never had")
	end)

end)




helpers.describe("shortcuts menu: configured binding labels", function()
	for _, surface in ipairs({ "keyboard", "tap" }) do
		helpers.it("shows the saved value in the real " .. surface .. " provider", function()
			local owned = { "shortcuts.engine.keyboard_shortcuts", "shortcuts.engine.tap_keys", "gestures.engine.manager" }
			local saved = {}
			for _, name in ipairs(owned) do saved[name] = package.loaded[name] end
			local ok, failure = xpcall(function()
				local parameters = { ["owner_keyboard__primary_k"] = "https://keyboard.example/?q=[x]&p=50%",
					["owner_tap__number_row_left"] = "https://tap.example" }
				package.loaded[owned[1]] = {
					SLOT_GROUPS = { { prefix = "primary_", group_key = "menu.shortcuts.mod_ctrl" } },
					get_group_label = function(group) return group.group_key end,
					available_slots = function() return { "primary_k" } end,
					get_action = function() return "open_url" end,
					get_slot_label = function() return "Ctrl+K" end,
					binding_id = function(slot) return "owner_keyboard__" .. slot end,
				}
				package.loaded[owned[2]] = {
					keys = function() return { { id = "number_row_left" } } end,
					get_action = function() return "open_url" end,
					display_name = function() return "Left" end,
					binding_id = function(id) return "owner_tap__" .. id end,
				}
				package.loaded[owned[3]] = {
					get_action_label = function() return "Open [configurable]" end,
					get_action_parameter = function(binding, action)
						helpers.assert_eq(action, "open_url")
						return parameters[binding] or ""
					end,
				}
				local rows = shortcuts_menu()
				local row = find_row_prefix(rows, surface == "keyboard" and "Ctrl+K" or "Left")
				helpers.assert_not_nil(row, "the real provider must render its assigned row")
				local value = parameters[surface == "keyboard" and "owner_keyboard__primary_k" or "owner_tap__number_row_left"]
				helpers.assert_true(row.title:find("Open [" .. value .. "]", 1, true) ~= nil, row.title)
				helpers.assert_true(row.title:find("[configurable]", 1, true) == nil)
			end, debug.traceback)
			for _, name in ipairs(owned) do package.loaded[name] = saved[name] end
			assert(ok, failure)
		end)
	end
end)




helpers.describe("shortcuts menu: master publication receipt", function()
	--- Records visible refusals while preserving the real menu callback boundary.
	--- @param action function Native rendered callback.
	--- @return boolean called
	--- @return any receipt
	--- @return table notices
	--- @return integer releases
	local function observe(action)
		local execute, modal = os.execute, require("core.ui.ui.modal")
		local run, notices, releases = modal.run, {}, 0
		modal.run = function(callback) releases = releases + 1; return callback() end
		os.execute = function(command)
			if command:find("dialog_host.lua", 1, true) then notices[#notices + 1] = command; return 0 end
			return execute(command)
		end
		local called, receipt = pcall(action)
		os.execute, modal.run = execute, run
		return called, receipt, notices, releases
	end
	--- Selects the exact declared master rather than a coincidental native index.
	--- @param sc table Native shortcuts owner.
	--- @param changed function Menu publication observer.
	--- @return table row
	local function master_row(sc, changed)
		local key, declarations = nil, 0
		for _, declaration in ipairs(require("menu.engine.manifest_menu").get_array("shortcuts_menu")) do
			if declaration.id == "shortcuts_toggle" then key = declaration.i18n; declarations = declarations + 1 end
		end
		helpers.assert_eq(declarations, 1)
		local row = find_row(shortcuts_menu({ shortcuts = sc, on_menu_changed = changed }), require("core.i18n.engine.i18n").get(key))
		helpers.assert_not_nil(row)
		helpers.assert_eq(type(row.fn), "function")
		return row
	end
	for _, initial in ipairs({ true, false }) do
		for _, outcome in ipairs({ "true", "false", "nil", "number", "text", "throw", "missing" }) do
			helpers.it("requires the native master receipt " .. outcome .. " from " .. tostring(initial), function()
				local state, asked, legacy, redraws = initial, {}, 0, 0
				local sc = fake_shortcuts()
				sc.is_enabled = function() return state end
				sc.toggle = function() legacy = legacy + 1; return state end
				sc.set_enabled = function(value)
					asked[#asked + 1] = value
					if outcome == "throw" then error("controlled master refusal") end
					if outcome == "nil" then return nil end
					if outcome == "number" then return 2 end
					if outcome == "text" then return "true" end
					if outcome == "true" then state = value end
					return outcome == "true"
				end
				if outcome == "missing" then sc.set_enabled = nil end
				local row = master_row(sc, function() redraws = redraws + 1 end)
				local called, receipt, notices, releases = observe(row.fn)
				helpers.assert_true(called)
				helpers.assert_eq(legacy, 0, "posture is not a durable acknowledgement")
				helpers.assert_eq(asked, outcome == "missing" and {} or { not initial })
				helpers.assert_eq(receipt, outcome == "true")
				helpers.assert_eq(redraws, outcome == "true" and 1 or 0)
				helpers.assert_eq(#notices, outcome == "true" and 0 or 1)
				helpers.assert_eq(releases, #notices)
				if #notices > 0 then
					helpers.assert_true(notices[1]:find(require("core.process.adapters.shell_runner").quote(
						require("core.i18n.engine.i18n").get("dialog.bulk_toggle.save_failed")), 1, true) ~= nil)
				end
			end)
		end
		helpers.it("uses the current master instead of the held checked state " .. tostring(initial), function()
			local state, asked, redraws = initial, {}, 0
			local sc = fake_shortcuts()
			sc.is_enabled = function() return state end
			sc.set_enabled = function(value) asked[#asked + 1] = value; state = value; return true end
			local row = master_row(sc, function() redraws = redraws + 1 end)
			state = not initial
			local called, receipt, notices = observe(row.fn)
			helpers.assert_true(called)
			helpers.assert_eq(receipt, true)
			helpers.assert_eq(asked, { initial })
			helpers.assert_eq(state, initial)
			helpers.assert_eq(redraws, 1)
			helpers.assert_eq(#notices, 0)
		end)
	end
	for _, invalid in ipairs({ "nil", "number", "text", "throw", "missing" }) do
		helpers.it("refuses malformed current master " .. invalid .. " before writing", function()
			local sc, writes, redraws = fake_shortcuts(), 0, 0
			sc.set_enabled = function() writes = writes + 1; return true end
			local row = master_row(sc, function() redraws = redraws + 1 end)
			sc.is_enabled = function()
				if invalid == "throw" then error("controlled read refusal") end
				if invalid == "number" then return 2 end
				if invalid == "text" then return "true" end
				return nil
			end
			if invalid == "missing" then sc.is_enabled = nil end
			local called, receipt, notices, releases = observe(row.fn)
			helpers.assert_true(called)
			helpers.assert_eq(receipt, false)
			helpers.assert_eq(writes, 0)
			helpers.assert_eq(redraws, 0)
			helpers.assert_eq(#notices, 1)
			helpers.assert_eq(releases, 1)
		end)
	end
end)




helpers.describe("shortcuts menu: current script chord publication", function()
	--- Observes the existing localized modal boundary outside caught callbacks.
	--- @param action function Rendered native command.
	--- @return boolean called
	--- @return any receipt
	--- @return table notices
	--- @return integer releases
	local function observe(action)
		local execute, modal = os.execute, require("core.ui.ui.modal")
		local run, notices, releases = modal.run, {}, 0
		modal.run = function(callback) releases = releases + 1; return callback() end
		os.execute = function(command)
			if command:find("dialog_host.lua", 1, true) then notices[#notices + 1] = command; return 0 end
			return execute(command)
		end
		local called, receipt = pcall(action)
		os.execute, modal.run = execute, run
		return called, receipt, notices, releases
	end
	--- Borrows the exact shared command and the supplied native chord owner.
	--- @param chords table Script chord owner.
	--- @param changed function Publication observer.
	--- @return function action
	local function command(chords, changed)
		local key, declared = nil, 0
		for _, row in ipairs(require("menu.engine.manifest_menu").get_array("script_control_group")) do
			if row.id == "script_control_toggle" then key = row.i18n; declared = declared + 1 end
		end
		helpers.assert_eq(declared, 1)
		local prior = package.loaded["shortcuts.engine.script_chords"]
		package.loaded["shortcuts.engine.script_chords"] = chords
		local called, row = pcall(function()
			return find_row(shortcuts_menu({ on_menu_changed = changed }), require("core.i18n.engine.i18n").get(key))
		end)
		package.loaded["shortcuts.engine.script_chords"] = prior
		helpers.assert_true(called, tostring(row))
		helpers.assert_not_nil(row)
		helpers.assert_eq(type(row.fn), "function")
		return row.fn
	end
	--- Supplies only the native fields the actual group renderer consumes.
	--- @param current boolean Initial runtime posture.
	--- @return table owner
	local function inert_owner(current)
		return { chords_enabled = function() return current end, slots = function() return {} end }
	end
	for _, initial in ipairs({ true, false }) do
		for _, outcome in ipairs({ "true", "false", "nil", "number", "text", "throw", "missing" }) do
			helpers.it("requires the script chord setter receipt " .. outcome .. " from " .. tostring(initial), function()
				local owner, asked, redraws = inert_owner(initial), {}, 0
				owner.set_chords_enabled = function(value)
					asked[#asked + 1] = value
					if outcome == "throw" then error("controlled native chord refusal") end
					if outcome == "nil" then return nil end
					if outcome == "number" then return 2 end
					if outcome == "text" then return "true" end
					return outcome == "true"
				end
				if outcome == "missing" then owner.set_chords_enabled = nil end
				local called, receipt, notices, releases = observe(command(owner, function() redraws = redraws + 1 end))
				helpers.assert_true(called, "a native setter refusal remains a contained menu result")
				helpers.assert_eq(asked, outcome == "missing" and {} or { not initial })
				helpers.assert_eq(redraws, outcome == "true" and 1 or 0)
				helpers.assert_eq(receipt, outcome == "true")
				helpers.assert_eq(#notices, outcome == "true" and 0 or 1)
				helpers.assert_eq(releases, #notices)
				if #notices > 0 then
					helpers.assert_true(notices[1]:find(require("core.process.adapters.shell_runner").quote(
						require("core.i18n.engine.i18n").get("dialog.bulk_toggle.save_failed")), 1, true) ~= nil)
				end
			end)
		end
		helpers.it("retires the held script chord target from " .. tostring(initial), function()
			local current, asked, redraws = initial, {}, 0
			local owner = inert_owner(initial)
			owner.chords_enabled = function() return current end
			owner.set_chords_enabled = function(value) asked[#asked + 1] = value; current = value; return true end
			local action = command(owner, function() redraws = redraws + 1 end)
			current = not initial
			local called, receipt, notices = observe(action)
			helpers.assert_true(called)
			helpers.assert_eq(asked, { initial }, "the current posture decides the requested opposite")
			helpers.assert_eq(current, initial)
			helpers.assert_eq(receipt, true)
			helpers.assert_eq(redraws, 1)
			helpers.assert_eq(#notices, 0)
		end)
	end
	for _, invalid in ipairs({ "nil", "number", "text", "throw", "missing" }) do
		helpers.it("rejects the current script chord read " .. invalid .. " before writes", function()
			local owner, writes, redraws = inert_owner(true), 0, 0
			owner.set_chords_enabled = function() writes = writes + 1; return true end
			local action = command(owner, function() redraws = redraws + 1 end)
			owner.chords_enabled = function()
				if invalid == "throw" then error("controlled chord read refusal") end
				if invalid == "number" then return 2 end
				if invalid == "text" then return "true" end
				return nil
			end
			if invalid == "missing" then owner.chords_enabled = nil end
			local called, receipt, notices, releases = observe(action)
			helpers.assert_true(called)
			helpers.assert_eq(writes, 0)
			helpers.assert_eq(redraws, 0)
			helpers.assert_eq(receipt, false)
			helpers.assert_eq(#notices, 1)
			helpers.assert_eq(releases, 1)
		end)
	end
	--- Uses the real chord loader, sparse native writer and private canonical file.
	--- @param initial boolean Durable/runtime posture.
	--- @param body function Test over the actual initialized owner.
	local function with_real_owner(initial, body)
		local path = os.tmpname()
		local source = '# independently owned future configuration\n[shortcuts.script_control]\nchords_enabled = '
			.. tostring(initial) .. '\nscript_altgr_enter = "script_reload"\nfuture_mode = "kept" # independent comment\n[future]\nvalues = ["a", "b"]\n'
		local file = assert(io.open(path, "wb"));assert(file:write(source));assert(file:close())
		local paths, loaded = require("settings.engine.paths"), {}
		for _, name in ipairs({ "settings.engine.paths", "shortcuts.engine.script_chords" }) do
			loaded[#loaded + 1] = { name = name, value = package.loaded[name] }
		end
		local port = {}
		for key, value in pairs(paths) do port[key] = value end
		port.config = function(name) if name == "config.toml" then return path end return paths.config(name) end
		local rename = os.rename
		local called, failure = pcall(function()
			package.loaded["settings.engine.paths"] = port
			package.loaded["shortcuts.engine.script_chords"] = nil
			local chords = require("shortcuts.engine.script_chords")
			chords.init({ is_paused = function() return false end, defer = function() return true end })
			helpers.assert_eq(chords.chords_enabled(), initial)
			body(chords, path, source)
		end)
		os.rename = rename
		for _, row in ipairs(loaded) do package.loaded[row.name] = row.value end
		os.remove(path .. ".tmp"); os.remove(helpers.stage_path(path))
		assert(os.remove(path), "the actual private chord config is retired")
		if not called then error(failure, 0) end
	end
	--- Reads the complete owned canonical byte image.
	--- @param path string Private config path.
	--- @return string source
	local function read(path)
		local file = assert(io.open(path, "rb"));local source = file:read("*a");assert(file:close());return source
	end
	for _, initial in ipairs({ true, false }) do
		for _, outcome in ipairs({ "true", "false", "nil", "number", "throw" }) do
			helpers.it("acknowledges the actual chord publication " .. outcome .. " from " .. tostring(initial), function()
				with_real_owner(initial, function(chords, path, source)
					local redraws, writes, rename = 0, 0, os.rename
					local action = command(chords, function() redraws = redraws + 1 end)
					os.rename = function(from, to)
						if from == helpers.stage_path(path) and to == path then
							writes = writes + 1
							if outcome == "throw" then error("controlled native publication refusal") end
							if outcome == "false" then return false end
							if outcome == "nil" then return nil end
							if outcome == "number" then return 2 end
						end
						return rename(from, to)
					end
					local called, receipt, notices, releases = observe(action)
					os.rename = rename
					helpers.assert_true(called)
					helpers.assert_eq(writes, 1)
					helpers.assert_eq(receipt, outcome == "true")
					helpers.assert_eq(redraws, outcome == "true" and 1 or 0)
					helpers.assert_eq(#notices, outcome == "true" and 0 or 1)
					helpers.assert_eq(releases, #notices)
					if outcome == "true" then
						helpers.assert_eq(chords.chords_enabled(), not initial)
						local expected = source:gsub("chords_enabled = " .. tostring(initial), "chords_enabled = " .. tostring(not initial), 1)
						if not initial then expected = source:gsub("chords_enabled = false\n", "", 1) end
						helpers.assert_eq(read(path), expected, "only the owned sparse switch leaf changes")
						local decoded = require("core.text.engine.toml_codec").decode(read(path))
						if not initial then helpers.assert_nil(decoded.shortcuts.script_control.chords_enabled, "the true default is a deletion") end
						package.loaded["shortcuts.engine.script_chords"] = nil
						local reloaded = require("shortcuts.engine.script_chords")
						helpers.assert_eq(reloaded.chords_enabled(), not initial, "a native reload reads the acknowledged target")
					else
						helpers.assert_eq(read(path), source, "all slot assignments/comments/future fields survive refusal")
						helpers.assert_eq(chords.chords_enabled(), initial)
					end
					helpers.assert_eq(chords.get_action("script_altgr_enter"), "script_reload")
				end)
			end)
		end
		helpers.it("uses the real owner after independent chord publication from " .. tostring(initial), function()
			with_real_owner(initial, function(chords, path, source)
				local redraws, writes, rename = 0, 0, os.rename
				local action = command(chords, function() redraws = redraws + 1 end)
				helpers.assert_true(chords.set_chords_enabled(not initial), "the actual independent writer changes the live posture")
				helpers.assert_eq(chords.chords_enabled(), not initial)
				os.rename = function(from, to)
					if from == helpers.stage_path(path) and to == path then writes = writes + 1 end
					return rename(from, to)
				end
				local called, receipt, notices = observe(action)
				os.rename = rename
				helpers.assert_true(called)
				helpers.assert_eq(chords.chords_enabled(), initial, "the real held callback toggles the current durable state")
				helpers.assert_eq(receipt, true)
				helpers.assert_eq(writes, 1)
				helpers.assert_eq(redraws, 1)
				helpers.assert_eq(#notices, 0)
				local observed = read(path):gsub("\nchords_enabled = %a+\n", "\n")
				local retained = source:gsub("\nchords_enabled = %a+\n", "\n")
				helpers.assert_eq(observed, retained, "all independent slot/comment/future bytes remain exact")
				package.loaded["shortcuts.engine.script_chords"] = nil
				helpers.assert_eq(require("shortcuts.engine.script_chords").chords_enabled(), initial)
			end)
		end)
		helpers.it("respects the native chord configuration reservation from " .. tostring(initial), function()
			with_real_owner(initial, function(chords, path, source)
				local action, redraws = nil, 0
				action = command(chords, function() redraws = redraws + 1 end)
				local owner = {}
				helpers.assert_true(chords.acquire_configuration(owner))
				local called, receipt, notices = observe(action)
				local released = chords.release_configuration(owner)
				helpers.assert_true(released)
				helpers.assert_true(called)
				helpers.assert_eq(receipt, false)
				helpers.assert_eq(redraws, 0)
				helpers.assert_eq(#notices, 1)
				helpers.assert_eq(read(path), source)
				helpers.assert_eq(chords.chords_enabled(), initial)
			end)
		end)
	end
end)




helpers.describe("declared Shortcut wrap presentation source", function()
	helpers.it("withdraws and repairs the actual wrap-parent source without a fixed fallback", function()
		local renderer = require("menu.engine.manifest_menu")
		local root = renderer.get_root()
		local original = root.shortcut_wrap_frame
		local label = require("core.i18n.engine.i18n").get("menu.shortcuts.wrap_symbols") .. " ("
		local log = {}
		local ok, detail = xpcall(function()
			local current = assert(find_row_prefix(shortcuts_menu({ shortcuts = fake_shortcuts(log) }), label))
			helpers.assert_eq(#wrap_pair_rows(current.menu), 2, "the actual source returns each catalogue pair once")
			root.shortcut_wrap_frame = nil
			helpers.assert_nil(find_row_prefix(shortcuts_menu({ shortcuts = fake_shortcuts(log) }), label), "no undeclared parent is fabricated")
			helpers.assert_nil(log.wrapped, "presentation withdrawal never invokes a native selection action")
			root.shortcut_wrap_frame = original
			local repaired = assert(find_row_prefix(shortcuts_menu({ shortcuts = fake_shortcuts(log) }), label))
			wrap_pair_rows(repaired.menu)[1].fn()
			helpers.assert_eq(log.wrap_states["("], false)
		end, debug.traceback)
		root.shortcut_wrap_frame = original
		if not ok then error(detail, 0) end
	end)

	helpers.it("uses the declared live-wrap label and late source readiness before its unchanged native setter", function()
		local renderer = require("menu.engine.manifest_menu")
		local root = renderer.get_root()
		local original = root.shortcut_wrap_live_control
		local i18n = require("core.i18n.engine.i18n")
		local state, admitted, writes, redraws = false, true, 0, 0
		local shortcuts = fake_shortcuts()
		shortcuts.configuration_admitted = function() return admitted end
		shortcuts.is_wrap_on_type_enabled = function() return state end
		shortcuts.set_wrap_on_type_enabled = function(value) writes = writes + 1; state = value; return true end
		local function rows() return shortcuts_menu({ shortcuts = shortcuts, on_menu_changed = function() redraws = redraws + 1 end }) end
		local ok, detail = xpcall(function()
			local row = assert(find_row(rows(), i18n.get("shortcuts.label_wrap_text")))
			helpers.assert_eq(row.checked, false)
			helpers.assert_nil(row.disabled)
			helpers.assert_eq(writes + redraws, 0)
			root.shortcut_wrap_live_control = nil
			helpers.assert_eq(row.fn(), false, "retained callback cannot bypass actual declaration withdrawal")
			helpers.assert_nil(find_row(rows(), i18n.get("shortcuts.label_wrap_text")))
			helpers.assert_eq(writes + redraws, 0)
			root.shortcut_wrap_live_control = original
			admitted = false
			helpers.assert_eq(row.fn(), false)
			helpers.assert_eq(writes + redraws, 0)
			admitted = true
			helpers.assert_eq(row.fn(), true)
			helpers.assert_eq(writes, 1)
			helpers.assert_eq(redraws, 1)
			helpers.assert_eq(assert(find_row(rows(), i18n.get("shortcuts.label_wrap_text"))).checked, true)
		end, debug.traceback)
		root.shortcut_wrap_live_control = original
		if not ok then error(detail, 0) end
	end)
end)




helpers.describe("Shortcut frame genuine translated hierarchy", function()
	for _, code in ipairs({ "en", "fr" }) do
		local language = code
		helpers.it("retains the handwritten cold and warm " .. language .. " wrap hierarchy and callbacks", function()
			with_shortcut_locale(language, function()
				local path = require("core.fs.engine.paths").shared("tests/corpus/menus/shortcut_presentation_frames.json")
				local file = assert(io.open(path, "rb"))
				local bytes = assert(file:read("*a")); assert(file:close())
				local expected = assert(require("core.text.engine.json").decode(bytes))[language]
				local state, writes, redraws = false, 0, 0
				local log, shortcuts = {}, fake_shortcuts()
				shortcuts.wrap_selection = function(left, right) log.wrapped = left .. right end
				shortcuts.configuration_admitted = function() return true end
				shortcuts.is_wrap_on_type_enabled = function() return state end
				shortcuts.set_wrap_on_type_enabled = function(value) state = value; writes = writes + 1; return true end
				local function build()
					return shortcuts_menu({ shortcuts = shortcuts, on_menu_changed = function() redraws = redraws + 1 end })
				end
				local cold = assert(build())
				-- « Symboles encadrants (n) »: the frozen caption, then its count.
				local parent = assert(find_row_prefix(cold, expected.lua_wrap .. " ("))
				local live = assert(find_row(cold, expected.linux_wrap_feature))
				local pairs_rows = wrap_pair_rows(parent.menu)
				helpers.assert_eq(#pairs_rows, 2)
				helpers.assert_eq(pairs_rows[1].title, "( … )")
				helpers.assert_eq(pairs_rows[2].title, "« … »")
				helpers.assert_eq(live.checked, false)
				helpers.assert_eq(writes + redraws, 0, "building the complete hierarchy cannot apply native state")
				helpers.assert_eq(live.fn(), true)
				helpers.assert_eq(writes, 1)
				helpers.assert_eq(redraws, 1)
				local warm = assert(build())
				helpers.assert_eq(assert(find_row(warm, expected.linux_wrap_feature)).checked, true)
				helpers.assert_eq(#wrap_pair_rows(assert(find_row_prefix(warm, expected.lua_wrap .. " (")).menu), 2)
				helpers.assert_eq(writes + redraws, 2, "a warm rebuild retains state without repeating the setter")
			end)
		end)
	end
end)

