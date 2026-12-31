--- tests/unit/ai/ui/menu/root/test_submenu_rows.lua

--- ==============================================================================
--- MODULE: AI Submenu Rows
--- DESCRIPTION:
--- The AI submenu as the driver receives it from the real renderer: every row in
--- order with its caption, tick and graying, and what each click does.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_root = require("tests.support.ai.ui.menu.root_world")

--- Writes one level of rows as text: the caption, then its tick, graying and click.
--- @param rows table Native rows.
--- @return string[]
local function outline(rows)
	local lines = {}
	for _, row in ipairs(rows) do
		local line = row.title
		if row.checked == true then line = line .. " [x]" elseif row.checked == false then line = line .. " [ ]" end
		if row.disabled then line = line .. " (grey)" end
		if row.fn then line = line .. " >" end
		lines[#lines + 1] = line
	end
	return lines
end

--- The rows of one submenu of a fresh build.
local function submenu(world, title)
	world.build()
	return assert(world.row(title), title .. " is not drawn").menu
end

local GENERATION, NAVIGATION, OLLAMA =
	"menu.llm.generation_menu_title", "menu.llm.nav_menu_title", "menu.llm.ollama_runtime.title"
local OFF_REASON = " (grey)"





-- =============================
-- =============================
-- ======= 1/ Whole Menu =======
-- =============================
-- =============================

helpers.describe("AI submenu", function()
	helpers.it("draws every row in order while the AI is on", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local item = world.build()
			helpers.assert_eq(item.checked, true)
			helpers.assert_eq(item.action, nil)
			helpers.assert_eq(outline(item.submenu), {
				"menu.llm.enable [x] >", "common.restore_recommended >", "-", "page-caption >", "profile-label",
				"menu.llm.test_prediction >", "-", "menu.llm.header_settings (grey)", "menu.llm.trigger_menu_title",
				"menu.llm.generation_menu_title", "menu.llm.display_menu_title", "menu.llm.nav_menu_title", "-",
				"menu.llm.ollama_runtime.title",
			})
			helpers.assert_eq(world.logged("error"), {})
			helpers.assert_eq(world.logged("debug")[4], "Building LLM menu item (build_item)…")
			helpers.assert_eq(world.logged("debug")[5],
				"Menu state: paused=false, llm_enabled=true, is_disabled=false")
			helpers.assert_eq(world.logged("debug")[6], "Building prediction count menu…")
		end)
	end)

	helpers.it("grays every setting while the AI is off, and none for a pause", function()
		with_root({}, function(world)
			local item = world.build()
			helpers.assert_eq(item.checked, nil)
			local greyed = {}
			for _, row in ipairs(item.submenu) do
				if row.disabled then
					greyed[#greyed + 1] = row.title:match("^[^ ]+")
					-- A caption is no choice: it owes no reason
					local why = greyed[#greyed] == "menu.llm.header_settings" and "" or " — menu.category_off_reason"
					helpers.assert_eq(row.title, greyed[#greyed] .. why)
				end
			end
			helpers.assert_eq(greyed, { "common.restore_recommended", "page-caption", "profile-label",
				"menu.llm.test_prediction", "menu.llm.header_settings", "menu.llm.trigger_menu_title", "menu.llm.generation_menu_title", "menu.llm.display_menu_title",
				"menu.llm.nav_menu_title", "menu.llm.ollama_runtime.title" })
			world.state.llm_enabled, world.paused = true, true
			local paused = {}
			for _, row in ipairs(world.build().submenu) do
				if row.disabled then paused[#paused + 1] = row.title end
			end
			helpers.assert_eq(paused, { "menu.llm.header_settings" })
		end)
	end)

	helpers.it("asks the row policy about each row with the pause", function()
		local asked = {}
		with_root({ prepare = function()
			package.loaded["ai.ui.menu.layout"] = {
				row_disabled = function(id, paused)
					asked[#asked + 1] = { id, paused }
					return nil
				end,
				title_health_dot = function() return "dot" end,
			}
		end }, function(world)
			world.paused = true
			world.build()
			local expected = {}
			for _, id in ipairs({ "llm_model", "llm_profile", "llm_trigger", "llm_generation_settings", "llm_display",
				"llm_navigation", "llm_ollama_runtime" }) do expected[#expected + 1] = { id, true } end
			helpers.assert_eq(asked, expected)
			world.answers["control.is_paused"] = nil
			world.state.llm_enabled, world.deps.script_control = true, nil
			world.build()
			helpers.assert_eq(asked[8], { "llm_model", false })
		end)
	end)
end)

helpers.describe("AI submenu guards and panels", function()
	helpers.it("grays the submenus that write config.toml with the file's cause", function()
		with_root({ state = { llm_enabled = true }, answers = { ["migrate.read_only_reason"] = "refused",
			["migrate.read_only_status"] = "newer" } }, function(world)
			world.build()
			local row = world.row("profile-label")
			helpers.assert_eq(row.title, "profile-label — menu.read_only.newer_schema")
			helpers.assert_eq(row.disabled, true)
			helpers.assert_eq(row.menu[1].fn(), false)
			helpers.assert_eq(world.count("profile.child"), 0)
			for _, title in ipairs({ "menu.llm.enable", "common.restore_recommended" }) do
				helpers.assert_eq(world.row(title).title, title .. " — menu.read_only.newer_schema")
				helpers.assert_eq(world.row(title).disabled, true)
			end
			world.answers["migrate.read_only_status"] = "unsupported"
			world.build()
			for _, title in ipairs({ "menu.llm.enable", "common.restore_recommended" }) do
				helpers.assert_eq(world.row(title).title, title .. " — menu.read_only.older_schema")
			end
			world.answers["migrate.read_only_status"] = "other"
			world.build()
			for _, title in ipairs({ "menu.llm.enable", "common.restore_recommended" }) do
				helpers.assert_eq(world.row(title).title, title .. " — menu.llm.save_unavailable")
			end
			helpers.assert_eq(world.last("migrate.read_only_status")[1], "/config/config.toml")
			for _, call in ipairs(world.calls("paths.get")) do helpers.assert_eq(call[1], "ConfigTomlPath") end
		end)
	end)

	helpers.it("keeps the owners' native children and hands them their ports", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			helpers.assert_eq(outline(submenu(world, "menu.llm.trigger_menu_title")), { "trigger-child" })
			helpers.assert_eq(outline(submenu(world, "menu.llm.display_menu_title")), { "display-child" })
			helpers.assert_eq(submenu(world, "profile-label")[1].fn(), "picked")
			for name, is_paused in pairs({ trigger_panel = world.script_control.is_paused,
				stream_panel = world.script_control.is_paused, temperature_panel = false }) do
				local ctx = world.last(name .. ".build")[1]
				for key, value in pairs({ state = world.state, keymap = world.keymap, is_disabled = false,
					save_prefs = world.deps.save_prefs, update_menu = world.deps.update_menu,
					settings_mgr = world.settings, is_paused = is_paused or nil }) do
					helpers.assert_true(rawequal(ctx[key], value), name .. " lost " .. key)
				end
			end
			world.state.llm_enabled, world.deps.script_control = false, nil
			world.build()
			for _, name in ipairs({ "trigger_panel", "stream_panel", "temperature_panel" }) do
				helpers.assert_eq(world.last(name .. ".build")[1].is_disabled, true)
				helpers.assert_eq(world.last(name .. ".build")[1].is_paused, nil)
			end
		end)
	end)
end)

helpers.describe("AI submenu refusals", function()
	helpers.it("draws no AI row when the generation panel is unavailable", function()
		with_root({ answers = { ["temperature_panel.build"] = false } }, function(world)
			helpers.assert_eq(world.build(), {})
			helpers.assert_eq(world.count("stream_panel.build"), 0)
		end)
	end)

	helpers.it("draws no AI row when the renderer refuses a declared section", function()
		with_root({ state = { llm_enabled = true, llm_num_predictions = 5 },
			answers = { ["models.get_model_info"] = { emojis = "🧠💭" } } }, function(world)
			local renderer = package.loaded["menu.engine.manifest_menu"]
			local template_rows = renderer.template_rows
			for _, section in ipairs({ "llm_thinking_info", "llm_generation_count_control",
				"llm_generation_count_reset_control", "llm_generation_word_controls",
				"llm_generation_context_controls" }) do
				renderer.template_rows = function(key, ...)
					if key == section then return nil end
					return template_rows(key, ...)
				end
				helpers.assert_eq(world.build(), {}, section)
			end
		end)
	end)

	helpers.it("omits a panel that built nothing", function()
		with_root({ state = { llm_enabled = true }, answers = { ["trigger_panel.build"] = false } }, function(world)
			world.build()
			helpers.assert_eq(world.row("menu.llm.trigger_menu_title"), nil)
			helpers.assert_true(world.row("menu.llm.display_menu_title") ~= nil)
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 2/ Generation =======
-- =============================
-- =============================

helpers.describe("AI generation submenu", function()
	helpers.it("shows the values and hides every reset while they are the defaults", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local rows = submenu(world, GENERATION)
			helpers.assert_eq(outline(rows), { "menu.llm.num_predictions_label 3", "menu.llm.min_words_label 2 >",
				"menu.llm.max_words_label 24 >", "menu.llm.auto_raise_temp [x] >", "-",
				"menu.llm.context_length_label 4096 >", "menu.llm.reset_on_nav [x] >" })
			helpers.assert_eq(outline(rows[1].menu), {
				"menu.llm.prediction_count_label_one 1 [ ] >", "menu.llm.prediction_count_label_other 2 [ ] >",
				"menu.llm.prediction_count_label_other 3 [x] >", "menu.llm.prediction_count_label_other 4 [ ] >",
				"menu.llm.prediction_count_label_other 5 [ ] >", "menu.llm.prediction_count_label_other 6 [ ] >",
				"menu.llm.prediction_count_label_other 7 [ ] >", "menu.llm.prediction_count_label_other 8 [ ] >",
				"menu.llm.prediction_count_label_other 9 [ ] >", "menu.llm.prediction_count_label_other 10 [ ] >" })
			helpers.assert_eq(#world.last("temperature_panel.build")[2], 3)
		end)
	end)

	helpers.it("offers each reset with its default once a value differs", function()
		with_root({ state = { llm_enabled = true, llm_num_predictions = 5, llm_min_words = 4, llm_max_words = 60,
			llm_context_length = 100, llm_reset_on_nav = false } }, function(world)
			local rows = submenu(world, GENERATION)
			helpers.assert_eq(outline(rows), { "menu.llm.num_predictions_label 5", "menu.llm.reset_label 3 >",
				"menu.llm.min_words_label 4 >", "menu.llm.reset_label 2 >", "menu.llm.max_words_label 60 >",
				"menu.llm.reset_label 24 >", "menu.llm.auto_raise_temp [x] >", "-",
				"menu.llm.context_length_label 100 >", "menu.llm.reset_label 4096 >", "menu.llm.reset_on_nav [ ] >" })
			local clicks = { [3] = "set_min_words", [4] = "reset_min_words", [5] = "set_max_words",
				[6] = "reset_max_words", [9] = "set_context_length", [10] = "reset_context_length" }
			for index, name in pairs(clicks) do
				world.forget()
				rows[index].fn()
				helpers.assert_eq(world.count("settings." .. name), 1, name)
				helpers.assert_eq(#world.trace, 1)
			end
		end)
	end)

	helpers.it("stores the count, its reset and the navigation reset through one transaction", function()
		with_root({ state = { llm_enabled = true, llm_num_predictions = 5 } }, function(world)
			local rows = submenu(world, GENERATION)
			helpers.assert_eq(rows[1].menu[7].fn(), "settings.apply_setting_transaction")
			helpers.assert_eq(world.last("settings.apply_setting_transaction")[1], { key = "llm_num_predictions",
				value = 7, runtime_fn = "set_llm_num_predictions", publish_setting = false })
			helpers.assert_eq(world.logged("info"), { "Changing number of predictions -> 7" })
			helpers.assert_eq(rows[2].fn(), "settings.apply_setting_transaction")
			helpers.assert_eq(world.last("settings.apply_setting_transaction")[1], { key = "llm_num_predictions",
				value = 3, runtime_fn = "set_llm_num_predictions", publish_setting = false })
			local navigation = rows[#rows]
			helpers.assert_eq(navigation.fn(), "settings.apply_setting_transaction")
			helpers.assert_eq(world.last("settings.apply_setting_transaction")[1], { key = "llm_reset_on_nav",
				value = false, runtime_fn = "set_llm_reset_on_nav", publish_setting = false })
			world.state.llm_reset_on_nav = false
			navigation.fn()
			helpers.assert_eq(world.last("settings.apply_setting_transaction")[1].value, true)
		end)
	end)
end)

helpers.describe("AI generation submenu: limits and graying", function()
	helpers.it("shows unusable word limits as one word and unlimited", function()
		with_root({ state = { llm_enabled = true, llm_min_words = 0, llm_max_words = 0 } }, function(world)
			local rows = submenu(world, GENERATION)
			helpers.assert_eq(rows[2].title, "menu.llm.min_words_label 1")
			helpers.assert_eq(rows[4].title, "menu.llm.max_words_label menu.llm.unlimited")
			world.state.llm_min_words, world.state.llm_max_words = "text", "text"
			rows = submenu(world, GENERATION)
			helpers.assert_eq(rows[2].title, "menu.llm.min_words_label 1")
			helpers.assert_eq(rows[4].title, "menu.llm.max_words_label menu.llm.unlimited")
			world.state.llm_min_words, world.state.llm_max_words = "1", "1"
			rows = submenu(world, GENERATION)
			helpers.assert_eq(rows[2].title, "menu.llm.min_words_label 1")
			helpers.assert_eq(rows[4].title, "menu.llm.max_words_label 1")
			world.engine.DEFAULT_STATE.llm_max_words = 1
			world.state.llm_max_words = 2
			helpers.assert_eq(submenu(world, GENERATION)[5].title, "menu.llm.reset_label 1")
			for _, default in ipairs({ 0, false }) do
				world.engine.DEFAULT_STATE.llm_max_words = default or nil
				rows = submenu(world, GENERATION)
				helpers.assert_eq(rows[5].title, "menu.llm.reset_label menu.llm.unlimited")
			end
			world.engine.DEFAULT_STATE.llm_max_words = 9
			helpers.assert_eq(submenu(world, GENERATION)[5].title, "menu.llm.reset_label 9")
		end)
	end)

	helpers.it("shows the default count when none is stored", function()
		with_root({ state = { llm_enabled = true },
			prepare = function(world) world.state.llm_num_predictions = nil end }, function(world)
			helpers.assert_eq(submenu(world, GENERATION)[1].title, "menu.llm.num_predictions_label 3")
		end)
	end)

	helpers.it("grays its values while the AI is off", function()
		with_root({ state = { llm_num_predictions = 5 } }, function(world)
			world.build()
			local group = world.hand_off.groups.llm_generation_settings()
			helpers.assert_nil(group.disabled, "the shared renderer grays it, with the reason")
			local rows = group.items
			for _, index in ipairs({ 1, 2, 3, 4, #rows - 1, #rows }) do
				helpers.assert_eq(rows[index].disabled, true, "row " .. index)
			end
		end)
	end)
end)





-- =============================
-- =============================
-- ======= 3/ Navigation =======
-- =============================
-- =============================

helpers.describe("AI navigation submenu", function()
	--- The two shortcut captions for the stored modifiers and count.
	local function captions(state)
		local titles = nil
		state.llm_enabled = true
		with_root({ state = state }, function(world) titles = outline(submenu(world, NAVIGATION)) end)
		return titles
	end

	helpers.it("names the modifiers, the bare keys or the disabled shortcut", function()
		helpers.assert_eq(captions({}), { "menu.llm.nav_label: ⌃ key_name.ctrl + menu.llm.arrows",
			"menu.llm.val_label 1-3: ⌥ key_name.option + menu.llm.digits" })
		helpers.assert_eq(captions({ llm_nav_modifiers = {}, llm_val_modifiers = {} }),
			{ "menu.llm.nav_label: menu.llm.arrows_only", "menu.llm.val_label 1-3: menu.llm.digits_only" })
		helpers.assert_eq(captions({ llm_nav_modifiers = { "none" }, llm_val_modifiers = { "ctrl", "none" } }),
			{ "menu.llm.nav_label: common.disabled", "menu.llm.val_label 1-3: common.disabled" })
	end)

	helpers.it("opens each shortcut's own picker", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local rows = submenu(world, NAVIGATION)
			helpers.assert_eq({ rows[1].menu[1].title, rows[2].menu[1].title }, { "nav-child", "val-child" })
		end)
	end)

	helpers.it("falls back to the default modifiers for an unreadable value", function()
		helpers.assert_eq(captions({ llm_nav_modifiers = "alt", llm_val_modifiers = "ctrl" }),
			{ "menu.llm.nav_label: ⌃ key_name.ctrl + menu.llm.arrows",
				"menu.llm.val_label 1-3: ⌥ key_name.option + menu.llm.digits" })
	end)

	helpers.it("shows a shortcut as disabled when its default is unreadable too", function()
		with_root({ state = { llm_enabled = true, llm_nav_modifiers = "alt" } }, function(world)
			world.engine.DEFAULT_STATE.llm_nav_modifiers = "ctrl"
			helpers.assert_eq(submenu(world, NAVIGATION)[1].title, "menu.llm.nav_label: common.disabled")
		end)
	end)

	helpers.it("numbers the digits after the count and grays them under two suggestions", function()
		helpers.assert_eq(captions({ llm_num_predictions = 10 })[2],
			"menu.llm.val_label 1-0: ⌥ key_name.option + menu.llm.digits")
		helpers.assert_eq(captions({ llm_num_predictions = "text" })[2],
			"menu.llm.val_label 1-3: ⌥ key_name.option + menu.llm.digits")
		helpers.assert_eq(captions({ llm_num_predictions = 2 }), {
			"menu.llm.nav_label: ⌃ key_name.ctrl + menu.llm.arrows",
			"menu.llm.val_label 1-2: ⌥ key_name.option + menu.llm.digits" })
		helpers.assert_eq(captions({ llm_num_predictions = 1 }), {
			"menu.llm.nav_label: ⌃ key_name.ctrl + menu.llm.arrows" .. OFF_REASON,
			"menu.llm.val_label 1-1: ⌥ key_name.option + menu.llm.digits" .. OFF_REASON })
	end)

	helpers.it("draws only the declared shortcuts it knows, with a caption", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local renderer = package.loaded["menu.engine.manifest_menu"]
			local get_array = renderer.get_array
			renderer.get_array = function(key)
				if key ~= "llm_navigation_rows" then return get_array(key) end
				local id = "llm_nav_modifiers"
				return { 5, { type = "check", id = id, i18n = "check" }, { type = "list", id = id },
					{ type = "list", id = id, i18n = "" }, { type = "list", id = "other", i18n = "other" },
					{ type = "list", id = id, i18n = "kept" } }
			end
			helpers.assert_eq(outline(submenu(world, NAVIGATION)), { "kept: ⌃ key_name.ctrl + menu.llm.arrows" })
		end)
	end)

	helpers.it("grays both shortcuts and the profile while the AI is off", function()
		with_root({}, function(world)
			world.build()
			local rows = world.hand_off.groups.llm_navigation().items
			helpers.assert_eq({ rows[1].disabled, rows[2].disabled }, { true, true })
			helpers.assert_nil(world.hand_off.lists.llm_profile()[1].disabled, "the shared renderer grays it, with the reason")
			helpers.assert_eq(world.hand_off.lists.llm_profile()[1].disabled_reason_key, nil)
		end)
	end)
end)





-- =================================
-- =================================
-- ======= 4/ Managed Ollama =======
-- =================================
-- =================================

helpers.describe("AI managed Ollama submenu", function()
	helpers.it("offers the install only without a runtime, the rest only with one", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local rows = submenu(world, OLLAMA)
			local greyed = {}
			for index, row in ipairs(rows) do greyed[index] = row.disabled == true end
			helpers.assert_eq(greyed, { true, false, false, false, false, false })
			world.answers["install.is_installed"] = "unknown"
			rows = submenu(world, OLLAMA)
			for index, row in ipairs(rows) do greyed[index] = row.disabled == true end
			helpers.assert_eq(greyed, { false, true, true, true, false, true })
			helpers.assert_eq(world.last("install.is_installed"), { "ollama", false, n = 2 })
			helpers.assert_eq(rows[1].fn(), true)
			helpers.assert_eq(world.last("install.select_ollama"), { nil, n = 1 })
			world.answers["install.select_ollama"] = "asked"
			helpers.assert_eq(rows[1].fn(), false)
		end)
	end)

	helpers.it("issue-122: asks for the runtime's files only while the AI is off", function()
		with_root({ state = { llm_enabled = false } }, function(world) submenu(world, OLLAMA)
			helpers.assert_eq(world.last("install.is_installed"), { "ollama", true, n = 2 })
		end)
	end)

	helpers.it("starts and repairs through the dependency check", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local rows = submenu(world, OLLAMA)
			helpers.assert_eq({ rows[2].fn(), rows[3].fn() }, { true, true })
			world.answers["ollama.check_and_install_deps"] = "started"
			helpers.assert_eq({ rows[2].fn(), rows[3].fn() }, { false, false })
			helpers.assert_eq(world.calls("ollama.check_and_install_deps"),
				{ { nil, n = 1 }, { nil, n = 1 }, { nil, n = 1 }, { nil, n = 1 } })
		end)
	end)

	helpers.it("deletes the selected model once the user confirms it by name", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local delete = submenu(world, OLLAMA)[4].fn
			helpers.assert_eq(delete(), false, "the cancel button keeps the model")
			helpers.assert_eq(world.last("dialog.block_alert"), { "menu.llm.delete_model_title",
				"menu.llm.delete_model_body gemma", "button.delete", "button.cancel", "warning", n = 5 })
			world.answers["dialog.block_alert"] = function() error("button.delete", 0) end
			helpers.assert_eq(delete(), false)
			helpers.assert_eq(world.count("models.delete_ollama_model"), 0)
			world.answers["dialog.block_alert"] = "button.delete"
			helpers.assert_eq(delete(), true)
			helpers.assert_eq(world.last("models.backend_actual_model_name"), { "ollama", "gemma", n = 2 })
			helpers.assert_eq(world.last("models.delete_ollama_model"), { "actual:gemma", n = 1 })
			world.answers["models.delete_ollama_model"] = "deleting"
			helpers.assert_eq(delete(), false)
			helpers.assert_eq(world.count("notify"), 0)
		end)
	end)

	helpers.it("says when no model is selected", function()
		for _, model in ipairs({ "", 5 }) do
			with_root({ state = { llm_enabled = true } }, function(world)
				local delete = submenu(world, OLLAMA)[4].fn
				world.state.llm_model = model
				helpers.assert_eq(delete(), false)
				helpers.assert_eq(world.calls("notify"), { { "menu.llm.ollama_runtime.title",
					"menu.llm.ollama_runtime.no_model", "warning", n = 3 } })
				helpers.assert_eq(world.count("dialog.block_alert"), 0)
				world.answers["notify"] = function() error("no center", 0) end
				helpers.assert_eq(delete(), false)
			end)
		end
	end)
end)

helpers.describe("AI managed Ollama uninstall", function()
	helpers.it("uninstalls through the shared sequence with this menu's dialogs", function()
		with_root({ state = { llm_enabled = true } }, function(world)
			local uninstall = submenu(world, OLLAMA)[6].fn
			local runtime = package.loaded["ai.ui.menu.ollama_runtime"]
			local seen = nil
			runtime.uninstall = function(ui) seen = ui; return "uninstalling" end
			helpers.assert_eq(uninstall(), "uninstalling")
			helpers.assert_eq(seen.block_alert("title"), "button.cancel")
			helpers.assert_eq(world.last("dialog.block_alert"), { "title", n = 1 })
			seen.notify("done", "body", "success")
			helpers.assert_eq(world.last("notify"), { "done", "body", "success", n = 3 })
			world.answers["notify"] = function() error("no center", 0) end
			seen.notify("done", "body", "success")
			helpers.assert_eq(world.count("notify"), 2)
			helpers.assert_eq(seen.i18n_get("button.delete"), "button.delete")
		end)
	end)
end)
