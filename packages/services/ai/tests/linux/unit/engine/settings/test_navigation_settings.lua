--- tests/unit/ai/engine/settings/test_navigation_settings.lua

--- ==============================================================================
--- MODULE: Linux LLM Validation Navigation
--- DESCRIPTION:
--- Proves durable modifier matching and lossless suppression of an accepted
--- digit through the real evdev dispatch path.
--- ==============================================================================

local helpers = require("tests.helpers")
local PreferencesFixture = require("tests.support.ai.preferences_fixture")

helpers.describe("LLM navigation settings", function()
	helpers.it("reads the manifest default and matches the exact held chord", function()
		local previous = package.loaded["ai.engine.preferences"]
		package.loaded["ai.engine.preferences"] = PreferencesFixture.new()
		local settings = helpers.load_module("ai.engine.settings.navigation_settings")
		settings._reset()
		helpers.assert_eq(settings.get(), {}, "a bare digit accepts by default")
		helpers.assert_true(settings.matches({}))
		helpers.assert_eq(settings.matches({ alt = true }), false, "Alt+1 is not the default chord")
		helpers.assert_eq(settings.matches({ shift = true }), false, "Shift+1 is a character")
		helpers.assert_true(settings.set({ "alt" }))
		helpers.assert_true(settings.matches({ alt = true }), "the menu can require Alt")
		helpers.assert_eq(settings.matches({}), false, "and then a bare digit types")
		package.loaded["ai.engine.preferences"] = previous
	end)

	helpers.it("persists a canonical chord before publishing it", function()
		local previous = package.loaded["ai.engine.preferences"]
		local storage = PreferencesFixture.new()
		package.loaded["ai.engine.preferences"] = storage
		local settings = helpers.load_module("ai.engine.settings.navigation_settings")
		settings._reset()
		helpers.assert_true(settings.set({ "shift", "ctrl" }))
		helpers.assert_eq(settings.get(), { "ctrl", "shift" })
		helpers.assert_eq(storage.get("llm.navigation.val_modifiers"), { "ctrl", "shift" })
		helpers.assert_eq(settings.set({ "alt", "alt" }), false)
		for _, malformed in ipairs({ { [1] = "ctrl", [3] = "shift" }, { "ctrl", extra = "alt" } }) do
			helpers.assert_eq(settings.set(malformed), false, "a partial or mixed chord must not be persisted")
			helpers.assert_eq(settings.get(), { "ctrl", "shift" })
			helpers.assert_eq(storage.get("llm.navigation.val_modifiers"), { "ctrl", "shift" })
		end
		package.loaded["ai.engine.preferences"] = previous
	end)

	helpers.it("returns detached validation and navigation chords", function()
		local previous = package.loaded["ai.engine.preferences"]
		package.loaded["ai.engine.preferences"] = PreferencesFixture.new()
		local settings = helpers.load_module("ai.engine.settings.navigation_settings")
		local ok, err = pcall(function()
			settings._reset()
			helpers.assert_true(settings.set({ "alt" }))
			helpers.assert_true(settings.set_navigation({ "ctrl" }))
			local validation, navigation = settings.get(), settings.get_navigation()
			validation[1], navigation[1] = "shift", "cmd"
			helpers.assert_true(settings.matches({ alt = true }))
			helpers.assert_true(settings.matches_navigation({ ctrl = true }))
		end)
		package.loaded["ai.engine.preferences"] = previous
		if not ok then error(err, 0) end
	end)

	helpers.it("keeps a navigation chord of its own, bare by default (llm-tooltip-chords-consumed)", function()
		local previous = package.loaded["ai.engine.preferences"]
		local storage = PreferencesFixture.new()
		package.loaded["ai.engine.preferences"] = storage
		local settings = helpers.load_module("ai.engine.settings.navigation_settings")
		settings._reset()
		helpers.assert_eq(settings.get_navigation(), {}, "bare Up and Down navigate by default")
		helpers.assert_true(settings.matches_navigation({}))
		helpers.assert_eq(settings.matches_navigation({ shift = true }), false, "Shift+Down is the application's")
		helpers.assert_true(settings.set_navigation({ "shift", "ctrl" }))
		helpers.assert_eq(settings.get_navigation(), { "ctrl", "shift" })
		helpers.assert_eq(storage.get("llm.navigation.nav_modifiers"), { "ctrl", "shift" })
		helpers.assert_eq(settings.get(), {}, "the validation chord is a separate setting")
		helpers.assert_true(settings.matches_navigation({ ctrl = true, shift = true }))
		helpers.assert_eq(settings.matches_navigation({ ctrl = true, shift = true, alt = true }), false)
		helpers.assert_eq(settings.set_navigation({ "win" }), false, "only the four chord modifiers exist")
		package.loaded["ai.engine.preferences"] = previous
	end)
end)

helpers.describe("keyboard hook validation consumption", function()
	helpers.it("suppresses the accepted digit down, repeat, and release only in intercept mode", function()
		local hook = helpers.load_module("platform.input.keyboard_hook")
		local emitted = {}
		local chars = {}
		local consumed = 0
		hook._test_drive({
			{ type = 1, code = 2, value = 1 },
			{ type = 1, code = 2, value = 2 },
			{ type = 1, code = 2, value = 0 },
			{ type = 1, code = 3, value = 1 },
		}, {
			onConsume = function(detail)
				if detail.key == "1" or detail.char == "1" then consumed = consumed + 1; return true end
				return false
			end,
			onChar = function(char) chars[#chars + 1] = char end,
			onEmitRaw = function(code, value)
				emitted[#emitted + 1] = string.format("%d:%d", code, value)
				return true
			end,
		}, true)
		helpers.assert_eq(consumed, 1, "autorepeat must remain owned by the accepted down event")
		helpers.assert_eq(emitted, { "3:1" })
		helpers.assert_eq(chars, { "2" })
	end)
end)


helpers.describe("tray (linux): shared prediction modifier rows", function()
	local Sandbox = require("tests.lua.settings.unused_keys_contract").sandbox
	local Json = require("core.text.engine.json")
	local SOURCE = '# private independent neighbor\n[llm.navigation]\nfuture = "retain" # unknown\n[other]\nvalue = 42\n'
	local function with_native_navigation(variant, body)
		Sandbox.with_config(type(variant) == "table" and variant.source or SOURCE, function(path)
			local names = { "settings.engine.paths", "ai.engine.preferences", "ai.engine.settings.navigation_settings", "ai.engine.settings.trigger_settings", "ai.engine.settings.display_settings", "ai.engine.settings.profile_settings", "menu.engine.manifest_menu", "menu.ui.builder.builder", "core.fs.adapters.storage", "diagnostics.ui.error_dialog", "onboarding.ui.menu_start_at_login", "core.i18n.engine.i18n" }
			local saved = {}; for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
			local previous_execute, previous_rename = os.execute, os.rename
			local notices, changed, refused_publications = 0, 0, 0
			local ok, failure = xpcall(function()
				package.loaded["settings.engine.paths"] = { config = function() return path end,
					state = function(name) return path .. "-" .. name end,
					config_home = function() return assert(path:match("^(.*)/[^/]+$")) end,
					-- The storage adapter keeps storage.json in the default configuration folder.
					default_config_dir = function() return assert(path:match("^(.*)/[^/]+$")) .. "/" .. require("core.fs._generated.app_dirs").linux.folder_name end }
				package.loaded["onboarding.ui.menu_start_at_login"] = {
					enabled = function() return false end,
					command_available = function() return true end,
					snapshot = function() return { enabled = false, command_available = true } end,
				}
				local i18n = require("core.i18n.engine.i18n")
				if type(variant) == "table" and type(variant.translate) == "function" then
					local localized = {}; for key, value in pairs(i18n) do localized[key] = value end
					localized.get = variant.translate
					package.loaded["core.i18n.engine.i18n"], i18n = localized, localized
				end
				local native_menu = assert(require("menu.engine.renderer").new({
					platform = "linux", manifest_path = function() return helpers.driver_root() .. "/../common/menu/_generated/menu_manifest.json" end,
					json_decode = function(raw)
						local root = assert(Json.decode(raw))
						if variant == "reverse" then root.llm_navigation_rows[1], root.llm_navigation_rows[2] = root.llm_navigation_rows[2], root.llm_navigation_rows[1]; root.llm_navigation_rows[1].i18n = "button.cancel" end
						if variant == "absent" then root.llm_navigation_rows = {} end
						if variant == "invalid" then root.llm_navigation_rows[1].i18n = 2 end
						if type(variant) == "table" and variant.parent_id then
							for index, row in ipairs(root.llm_menu) do
								if row.id == variant.parent_id then
									if variant.parent_absent then table.remove(root.llm_menu, index)
									else
										if variant.parent_label then row.i18n = variant.parent_label end
										if variant.parent_type then row.type = variant.parent_type end
										if variant.parent_first then table.remove(root.llm_menu, index); table.insert(root.llm_menu, 1, row) end
									end
									break
								end
							end
						end
						return root
					end,
					i18n = i18n, logger = require("core.logger.engine.shim"),
				}))
				package.loaded["menu.engine.manifest_menu"] = native_menu
				os.execute = function(command)
					if command:find("dialog_host.lua' --error", 1, true) then notices = notices + 1; return true end
					if command:find("start_at_login.sh", 1, true) then return false end
					return previous_execute(command)
				end
				local settings = require("ai.engine.settings.navigation_settings")
				local context = { is_paused = function() return type(variant) == "table" and variant.paused == true or false end, llm = { is_enabled = function() return not (type(variant) == "table" and variant.off) end,
					get_backend = function() return "ollama" end, streaming_revision = function() return 0 end }, on_quit = function() end,
					on_menu_changed = function() changed = changed + 1 end }
				local function full()
					local items = require("menu.ui.builder.builder").build(context)
					for _, item in ipairs(items) do
						if item.title == i18n.get("menu.llm.title") then return item.menu end
					end
					error("the actual tray AI owner is absent")
				end
				local function build()
					local items = require("menu.ui.builder.builder").build(context)
					for _, item in ipairs(items) do
						if item.title == i18n.get("menu.llm.title") then
							for _, child in ipairs(item.menu or {}) do if child.title == i18n.get("menu.llm.nav_menu_title") then return child.menu end end
						end
					end
					error("the actual tray navigation subtree is absent")
				end
				body({ path = path, build = build, full = full, settings = settings, i18n = i18n,
					changed = function() return changed end, notices = function() return notices end,
					refused_publications = function() return refused_publications end,
					fault = function(mode)
						os.rename = function(source, destination)
							-- Refuse only the real forward staging rename, preserving the inverse ACK.
							if source == helpers.stage_path(path) and destination == path then
								refused_publications = refused_publications + 1
								if mode == "throw" then error("controlled native publication refusal") end
								if mode == "nil" then return nil, "refused" end
								return mode == "number" and 2 or false
							end
							return previous_rename(source, destination)
						end
					end,
					clear_fault = function() os.rename = previous_rename end,
				})
			end, debug.traceback)
			os.execute, os.rename = previous_execute, previous_rename
			for _, name in ipairs(names) do package.loaded[name] = saved[name] end
			if not ok then error(failure, 0) end
		end)
	end
	helpers.it("(llm-nav-shared) consumes reordered native submenu labels and shared absence", function()
		with_native_navigation("reverse", function(fixture)
			local rows = fixture.build()
			helpers.assert_eq(#rows, 2)
			helpers.assert_eq(rows[1].title, fixture.i18n.get("button.cancel"))
			helpers.assert_true(rows[2].title:find(fixture.i18n.get("menu.llm.nav_label"), 1, true) == 1)
			helpers.assert_eq(#rows[1].menu, #fixture.settings.options(), "the real validation choices remain intact")
			helpers.assert_eq(#rows[2].menu, #fixture.settings.options(), "the real navigation choices remain intact")
		end)
		with_native_navigation("absent", function(fixture) helpers.assert_eq(#fixture.build(), 0) end)
		with_native_navigation("invalid", function(fixture) helpers.assert_eq(#fixture.build(), 1) end)
	end)
	helpers.it("(llm-nav-shared) renders all twenty-one real locale captions through the actual tray", function()
		local root = helpers.driver_root() .. "/../common/"
		local input = assert(io.open(root .. "core/i18n/data/locale_order.json", "r"))
		local locales = assert(Json.decode(input:read("*a"))).order; input:close()
		helpers.assert_eq(#locales, 21)
		local manifest_file = assert(io.open(helpers.driver_root() .. "/../common/menu/_generated/menu_manifest.json", "r"))
		local definitions = assert(Json.decode(manifest_file:read("*a"))).llm_navigation_rows; manifest_file:close()
		local corpus_file = assert(io.open(helpers.driver_root() .. "/../common/tests/corpus/menus/llm_navigation_rows.json", "r"))
		local expected = assert(Json.decode(corpus_file:read("*a"))).rows; corpus_file:close()
		helpers.assert_eq(#definitions, 2, "both actual declared modifier providers must be present")
		helpers.assert_eq(#expected, 2, "the independent navigation corpus must be nonempty and complete")
		for index, definition in ipairs(definitions) do
			helpers.assert_eq({ definition.id, definition.type, definition.i18n },
				{ expected[index].id, expected[index].type, expected[index].i18n })
		end
		for _, locale in ipairs(locales) do
			local file = assert(io.open(root .. "core/i18n/data/locales/" .. locale .. ".json", "r"))
			local catalogue = assert(Json.decode(file:read("*a"))); file:close()
			local matched_paths = {}
			local function translated(key)
				local direct = catalogue[key]
				local value = catalogue
				local matched = 0
				for segment in key:gmatch("[^.]+") do
					matched = matched + 1
					value = type(value) == "table" and value[segment] or nil
				end
				matched_paths[#matched_paths + 1] = matched
				if direct ~= nil then return direct end
				return value or key
			end
			with_native_navigation({ translate = translated }, function(fixture)
				local before = Sandbox.read_bytes(fixture.path)
				local rows = fixture.build()
				helpers.assert_eq(#rows, 2)
				helpers.assert_eq(rows[1].title, translated("menu.llm.nav_label") .. " — " .. translated("menu.llm.arrows_only"))
				helpers.assert_eq(rows[2].title, string.format(translated("menu.llm.val_label"), translated("menu.settings.no_modifier")))
				helpers.assert_eq(rows[1].menu[1].title, translated("menu.llm.arrows_only"))
				helpers.assert_eq(rows[2].menu[1].title, translated("menu.settings.no_modifier"))
				helpers.assert_eq(type(rows[1].menu[2].fn), "function")
				helpers.assert_eq(Sandbox.read_bytes(fixture.path), before)
				helpers.assert_eq(fixture.changed(), 0)
			end)
			helpers.assert_true(#matched_paths > 0, "real locale lookups must execute")
			for _, matched in ipairs(matched_paths) do
				helpers.assert_true(matched > 0, "every actual locale lookup matches a nonempty key path")
			end
		end
	end)
	for _, mode in ipairs({ "false", "nil", "number", "throw" }) do
		for _, direction in ipairs({ "navigation", "validation" }) do
			helpers.it("(llm-nav-ack) retains native file and chord after " .. direction .. " " .. mode, function()
				with_native_navigation(nil, function(fixture)
					local rows = fixture.build()
					local target = direction == "navigation" and rows[1] or rows[2]
					local before = Sandbox.read_bytes(fixture.path)
					local callback = target.menu[2].fn -- the existing Alt choice
					fixture.fault(mode)
					local called, result = pcall(callback)
					fixture.clear_fault()
					helpers.assert_true(fixture.refused_publications() > 0, "the actual staging publication must reach the injected refusal")
					helpers.assert_eq({ called, result }, { true, false }, "the callback exposes actual publication refusal")
					helpers.assert_eq(Sandbox.read_bytes(fixture.path), before)
					helpers.assert_eq(fixture.settings.get(), {})
					helpers.assert_eq(fixture.settings.get_navigation(), {})
					helpers.assert_eq(fixture.changed(), 0)
					helpers.assert_eq(fixture.notices(), 1)
					helpers.assert_eq(callback(), true, "the same captured callback retries through the real native writer")
					helpers.assert_eq(fixture.changed(), 1)
					local document = require("core.text.engine.toml_codec").decode(Sandbox.read_bytes(fixture.path))
					helpers.assert_eq(document.llm.navigation[direction == "navigation" and "nav_modifiers" or "val_modifiers"], { "alt" })
					helpers.assert_eq(document.llm.navigation.future, "retain")
					helpers.assert_eq(document.other.value, 42)
				end)
			end)
		end
	end
	helpers.it("(llm-nav-ack) refuses a nonboolean setter without repaint or durable publication", function()
		with_native_navigation(nil, function(fixture)
			local before = Sandbox.read_bytes(fixture.path)
			local original = fixture.settings.set_navigation
			fixture.settings.set_navigation = function() return 2 end
			local rows = fixture.build()
			local called, result = pcall(rows[1].menu[2].fn)
			fixture.settings.set_navigation = original
			helpers.assert_eq({ called, result }, { true, false })
			helpers.assert_eq(fixture.changed(), 0)
			helpers.assert_eq(fixture.notices(), 1)
			helpers.assert_eq(Sandbox.read_bytes(fixture.path), before)
		end)
	end)
	local parents = {
		{id = "llm_trigger", key = "menu.llm.trigger_menu_title"},
		{id = "llm_display", key = "menu.llm.display_menu_title"},
		{id = "llm_navigation", key = "menu.llm.nav_menu_title"},
	}
	local function parent_named(rows, title)
		for _, row in ipairs(rows) do if row.title == title then return row end end
	end
	for _, parent in ipairs(parents) do
		helpers.it("shared group owns the actual Linux " .. parent.id .. " caption and callbacks", function()
			with_native_navigation({parent_id = parent.id, parent_label = "button.cancel"}, function(fixture)
				local before = Sandbox.read_bytes(fixture.path)
				local rows = fixture.full()
				local current = assert(parent_named(rows, fixture.i18n.get("button.cancel")))
				helpers.assert_nil(parent_named(rows, fixture.i18n.get(parent.key)))
				helpers.assert_nil(current.fn)
				helpers.assert_true(type(current.menu) == "table" and #current.menu > 0)
				helpers.assert_eq(Sandbox.read_bytes(fixture.path), before)
				helpers.assert_eq(fixture.changed(), 0)
			end)
		end)
		helpers.it("actual Linux " .. parent.id .. " withdrawal or wrong type never fabricates a parent", function()
			for _, variant in ipairs({{parent_absent = true}, {parent_type = "dynamic"}}) do
				variant.parent_id = parent.id
				with_native_navigation(variant, function(fixture)
					local before = Sandbox.read_bytes(fixture.path)
					local rows = fixture.full()
					helpers.assert_nil(parent_named(rows, fixture.i18n.get(parent.key)))
					helpers.assert_true(parent_named(rows, fixture.i18n.get("menu.llm.display_menu_title")) ~= nil
						or parent_named(rows, fixture.i18n.get("menu.llm.trigger_menu_title")) ~= nil)
					helpers.assert_eq(Sandbox.read_bytes(fixture.path), before)
					helpers.assert_eq(fixture.changed(), 0)
				end)
			end
		end)
	end
	helpers.it("the real Linux parent follows canonical order and remains grayed while off", function()
		with_native_navigation({parent_id = "llm_navigation", parent_first = true, off = true}, function(fixture)
			local before = Sandbox.read_bytes(fixture.path)
			local rows = fixture.full()
			-- The gray caption says why: « Navigation — Category off ».
			local reason = assert(fixture.i18n.get("menu.category_off_reason"):match("^(.-)%s*:"))
			local function grayed(key) return fixture.i18n.get(key) .. " — " .. reason end
			helpers.assert_eq(rows[1].title, grayed("menu.llm.nav_menu_title"))
			for _, parent in ipairs(parents) do
				local row = assert(parent_named(rows, grayed(parent.key)))
				helpers.assert_eq(row.disabled, true)
				-- Category-off rule: a grayed group of an off category opens nothing.
				helpers.assert_nil(row.menu)
			end
			helpers.assert_eq(Sandbox.read_bytes(fixture.path), before)
			helpers.assert_eq(fixture.changed(), 0)
		end)
	end)
	helpers.it("retains the independent complete original Linux parent and child hierarchy", function()
		local input = assert(io.open(helpers.driver_root() .. "/../common/tests/corpus/menus/llm_parent_groups.json", "rb"))
		local expected = assert(Json.decode(input:read("*a"))); assert(input:close())
		local source = SOURCE .. "[llm]\nenabled = true\n[llm.models]\nselected = \"ollama\"\n[llm.display]\nshow_info_bar = false\nstreaming = true\nstreaming_multi = true\npred_indent = 0\n[llm.profiles]\nnum_predictions = 3\n[llm.trigger]\ninstant_on_word_end = false\nafter_hotstring = false\n"
		with_native_navigation({source = source}, function(fixture)
			local before = Sandbox.read_bytes(fixture.path)
			local rows, selected = fixture.full(), {}
			for _, parent in ipairs(parents) do selected[#selected + 1] = assert(parent_named(rows, fixture.i18n.get(parent.key))) end
			helpers.assert_eq(require("tests.lua.menu.native_child_rows").hierarchy(selected), expected.linux)
			helpers.assert_eq(Sandbox.read_bytes(fixture.path), before)
			helpers.assert_eq(fixture.changed(), 0)
		end)
	end)

end)
