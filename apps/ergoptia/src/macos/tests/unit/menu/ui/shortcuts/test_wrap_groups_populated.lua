--- tests/unit/menu/ui/shortcuts/test_wrap_groups_populated.lua

--- ==============================================================================
--- MODULE: Regression — every wrap-symbol group opens a populated submenu
--- DESCRIPTION:
--- The wrap-symbols tree is provider DATA rendered by the shared renderer, which
--- reads a row's subtree from `items`. Each symbol group hung its rows on
--- `menu`, a field the renderer never reads on a provider row, so every group of
--- Shortcuts > wrap symbols opened empty. This renders the real Shortcuts row
--- through the tray's own call and opens every group.
--- ==============================================================================

local helpers = require("tests.helpers")

helpers.describe("Shortcuts wrap-symbol groups are populated", function()
	helpers.it("every group under the wrap-symbols row has rows", function()
		local shortcuts = helpers.load_with_stubs("shortcuts.ui.menu.shortcuts")
		local ManifestMenu = require("menu.engine.manifest_menu")
		local item = shortcuts.build({
			state      = { shortcuts = true },
			save_prefs = function() return true end,
			updateMenu = function() end,
			shortcuts  = {
				list_shortcuts        = function() return {} end,
				is_enabled            = function() return true end,
				set_wrap_pairs_getter = function() end,
			},
		})
		helpers.assert_true(type(item) == "table", "menu_shortcuts.build must return a row")
		local row = ManifestMenu.render_rows({ item }, "top_level")[1]
		helpers.assert_true(type(row) == "table" and type(row.menu) == "table", "Shortcuts must render a submenu")

		local wrap
		for _, entry in ipairs(row.menu) do
			if type(entry.title) == "string" and entry.title:find("Wrapping symbols (", 1, true) == 1 then wrap = entry end
		end
		helpers.assert_true(wrap ~= nil and type(wrap.menu) == "table", "the wrap-symbols row must render")

		local groups = 0
		for _, entry in ipairs(wrap.menu) do
			if entry.menu ~= nil then
				groups = groups + 1
				helpers.assert_true(type(entry.menu) == "table" and #entry.menu > 0,
					"wrap-symbol group '" .. tostring(entry.title) .. "' opened empty — its rows must be `items`")
			end
		end
		helpers.assert_true(groups > 0, "the manifest's wrap-symbol groups must render, or this test measures nothing")
	end)

	-- « Symboles encadrants (n) » (maintainer, 2026-12-21): the title counts the
	-- symbols that wrap now, the catalogue pairs switched on plus the ones added.
	helpers.it("counts the enabled and user-added wrap symbols in its title (wrap-symbol-count)", function()
		local shortcuts = helpers.load_with_stubs("shortcuts.ui.menu.shortcuts")
		local ManifestMenu = require("menu.engine.manifest_menu")
		local WrapPair = require("keyboard.engine.wrap_pair")
		local groups = require("shortcuts.engine.actions.text").WRAP_GROUPS
		local function title(state)
			state.shortcuts = true
			local item = shortcuts.build({
				state      = state,
				save_prefs = function() return true end,
				updateMenu = function() end,
				shortcuts  = {
					list_shortcuts        = function() return {} end,
					is_enabled            = function() return true end,
					set_wrap_pairs_getter = function() end,
				},
			})
			for _, entry in ipairs(ManifestMenu.render_rows({ item }, "top_level")[1].menu) do
				if type(entry.title) == "string" and entry.title:find("Wrapping symbols (", 1, true) == 1 then
					return entry.title
				end
			end
			error("the wrap-symbols row did not render", 0)
		end
		local enabled, first = 0, nil
		for _, group in ipairs(groups) do
			for _, pair in ipairs(group.pairs) do
				if WrapPair.is_enabled(pair, {}) then
					enabled = enabled + 1
					first = first or pair
				end
			end
		end
		helpers.assert_true(first ~= nil, "the catalogue enables a pair by default")
		helpers.assert_eq(title({}), "Wrapping symbols (" .. enabled .. ")")
		local states = {}
		WrapPair.set_enabled(states, first, false)
		helpers.assert_eq(title({ wrap_symbol_states = states }), "Wrapping symbols (" .. (enabled - 1) .. ")",
			"a pair switched off leaves the count")
		helpers.assert_eq(title({ wrap_symbol_states = states, custom_wrap_symbols = { { left = "§", right = "§" } } }),
			"Wrapping symbols (" .. enabled .. ")", "a user-added symbol is counted")
	end)
end)


local WrapJson = require("core.text.engine.json")
local wrap_file = assert(io.open(helpers.shared("tests/corpus/menus/wrap_symbol_controls.json"), "rb"))
local wrap_expectations = assert(WrapJson.decode(wrap_file:read("*a")))
wrap_file:close()

--- Executes the actual Shortcuts provider and renderer over bounded native ports.
local function with_wrap_controls(options, callback)
	options = options or {}
	return helpers.with_stub_scope({
		"shortcuts.ui.menu.shortcuts", "menu.engine.wrap_mutation", "menu.engine.manifest_menu", "core.i18n.engine.i18n", "core.fs.engine.paths",
		"core.logger.engine.logger", "core.ui.engine.dialog_util", "shortcuts.engine.actions.text",
		"menu.ui.builder.utils", "layouts.ui.menu.keyboard_slots", "shortcuts.ui.menu.utils",
		"tap_hold.ui.menu_tap_keys", "menu.engine.manifest_reader",
	}, function()
		local renderer = helpers.load_with_stubs("menu.engine.manifest_menu")
		-- Keys read as themselves, except the label-value join, the French
		-- template, and the wrap row, whose count policy refuses a key caption.
		local translations = { ["common.label_value"] = "{1} : {2}", ["menu.shortcuts.wrap_symbols"] = "Wrapping symbols" }
		package.loaded["core.i18n.engine.i18n"].get = function(key) return translations[key] or key end
		local calls = { saves = 0, updates = 0, prompts = 0 }
		local responses = options.responses or {}
		package.loaded["core.ui.engine.dialog_util"] = {
			symbol_prompt = function()
				calls.prompts = calls.prompts + 1
				local response = assert(responses[calls.prompts], "unexpected native prompt")
				return response[1], response[2]
			end,
			block_alert = function() return true end,
		}
		local text = require("shortcuts.engine.actions.text")
		if options.empty_catalogue then text.WRAP_GROUPS = {} end
		local menu = require("shortcuts.ui.menu.shortcuts")
		local state = {
			shortcuts = true, chatgpt_url = "https://example.test", wrap_symbol_states = { ["("] = false },
			custom_wrap_symbols = options.custom or {},
		}
		local ctx = {
			state = state, paused = options.paused,
			shortcuts = { list_shortcuts = function() return {} end, is_enabled = function() return true end,
				set_wrap_pairs_getter = function() end },
			save_prefs = function()
				calls.saves = calls.saves + 1
				if options.receipt_kind == "nil" then return nil end
				if options.receipt_kind == "false" then return false end
				if options.receipt_kind == "truthy" then return "accepted" end
				return true
			end,
			updateMenu = function() calls.updates = calls.updates + 1 end,
		}
		local function build()
			local item = menu.build(ctx)
			for _, row in ipairs(item.submenu) do
				if type(row.title) == "string" and row.title:find("Wrapping symbols (", 1, true) == 1 then return row end
			end
			error("actual wrap-symbol provider did not render", 0)
		end
		callback({ build = build, renderer = renderer, state = state, calls = calls,
			ctx = ctx, text = text, translations = translations })
	end)
end

local function wrap_row(rows, title)
	for _, row in ipairs(rows) do if row.title == title then return row end end
	-- A catalogue group is titled with its name and the count of its symbols
	-- switched on, then its sample symbols.
	local prefix = title .. " ("
	for _, row in ipairs(rows) do
		if type(row.title) == "string" and row.title:sub(1, #prefix) == prefix then return row end
	end
	error("actual native row missing: " .. title, 0)
end

helpers.describe("declared fixed wrap-symbol controls", function()
	helpers.it("renders the handwritten complete control order and original catalogue groups (wrap-controls)", function()
		with_wrap_controls({ custom = { { left = "a", right = "b" }, { left = "c", right = "c" } } }, function(f)
			local wrap = f.build()
			helpers.assert_eq(#wrap.menu, wrap_expectations.counts.with_two_custom)
			helpers.assert_eq(wrap.menu[1].title, "menu.shortcuts.wrap_symbols_check_all")
			helpers.assert_eq(wrap.menu[2].title, "menu.shortcuts.wrap_symbols_uncheck_all")
			helpers.assert_eq(wrap.menu[3].title, "common.restore_recommended")
			helpers.assert_eq(wrap.menu[4].title, "-")
			for index, expected in ipairs(wrap_expectations.catalogue_groups) do
				local group = wrap.menu[index + 4]
				-- The name with the count of its symbols switched on, the rows it
				-- ticks (maintainer, 2026-12-21), then sample symbols generated
				-- from the group's own pairs.
				local on = 0
				for row_index = wrap_expectations.counts.group_controls + 1, #group.menu do
					if group.menu[row_index].checked == true then on = on + 1 end
				end
				helpers.assert_eq(group.title, require("keyboard.engine.wrap_pair").group_label(
					expected.i18n .. " (" .. on .. ")", f.text.WRAP_GROUPS[index].pairs))
				helpers.assert_eq(group.menu[1].title, "menu.shortcuts.wrap_symbols_check_all")
				helpers.assert_eq(group.menu[2].title, "menu.shortcuts.wrap_symbols_uncheck_all")
				helpers.assert_eq(group.menu[3].title, "-")
				helpers.assert_eq(#group.menu, #expected.lefts + wrap_expectations.counts.group_controls)
				for pair_index, left in ipairs(expected.lefts) do
					helpers.assert_eq(f.text.WRAP_GROUPS[index].pairs[pair_index].left, left)
				end
			end
			-- The separator after the four global rows and every catalogue group,
			-- then the custom section's disabled title.
			local custom_separator = 4 + #wrap_expectations.catalogue_groups + 1
			helpers.assert_eq(wrap.menu[custom_separator].title, "-")
			local header = wrap.menu[custom_separator + 1]
			helpers.assert_true(header.title:find("menu.shortcuts.wrap_symbols_custom_header", 1, true) ~= nil, header.title)
			helpers.assert_true(header.title ~= "menu.shortcuts.wrap_symbols_custom_header", "the title is framed as a section")
			helpers.assert_eq(header.disabled, true, "the section title is not a command")
			for index, title in ipairs(wrap_expectations.custom_labels) do
				local custom = wrap.menu[index + custom_separator + 1]
				helpers.assert_eq(custom.title, title, "a custom row shows just its symbol")
				helpers.assert_eq(custom.menu[1].title, wrap_expectations.custom_child_label)
				helpers.assert_type(custom.menu[1].fn, "function", "declared custom delete is actually reachable")
			end
			-- The add row comes directly under the custom rows, no separator before it.
			local add = custom_separator + 1 + #wrap_expectations.custom_labels + 1
			helpers.assert_eq(wrap.menu[add].title, "menu.shortcuts.wrap_symbols_add_custom")
			helpers.assert_eq(#wrap.menu, add)
		end)
	end)

	helpers.it("keeps separator normalization correct with no custom rows or catalogue (wrap-controls)", function()
		with_wrap_controls({}, function(f)
			helpers.assert_eq(#f.build().menu, wrap_expectations.counts.without_custom)
		end)
		with_wrap_controls({ empty_catalogue = true }, function(f)
			local rows = f.build().menu
			helpers.assert_eq(#rows, wrap_expectations.counts.rendered_without_catalogue_or_custom)
			helpers.assert_eq(rows[4].title, "-")
			helpers.assert_true(rows[5].title:find("menu.shortcuts.wrap_symbols_custom_header", 1, true) ~= nil,
				"the custom section is drawn with no custom symbol too")
			helpers.assert_eq(rows[6].title, "menu.shortcuts.wrap_symbols_add_custom")
		end)
	end)

	for _, action in ipairs({ "menu.shortcuts.wrap_symbols_check_all", "menu.shortcuts.wrap_symbols_uncheck_all", "common.restore_recommended" }) do
		helpers.it("runs the real global mutation owner " .. action .. " (wrap-controls)", function()
			with_wrap_controls({ custom = { { left = "a", right = "b" } } }, function(f)
				wrap_row(f.build().menu, action).fn()
				helpers.assert_eq(f.calls.saves, 1)
				helpers.assert_eq(f.calls.updates, 1)
				if action == "common.restore_recommended" then
					helpers.assert_eq(f.state.wrap_symbol_states, {})
					helpers.assert_eq(f.state.custom_wrap_symbols, {})
				else
					for _, group in ipairs(wrap_expectations.catalogue_groups) do
						for _, left in ipairs(group.lefts) do
							helpers.assert_eq(f.state.wrap_symbol_states[left], action == "menu.shortcuts.wrap_symbols_check_all")
						end
					end
				end
			end)
		end)
	end

	for _, receipt in ipairs({ "false", "nil", "truthy" }) do
		helpers.it("requires the unchanged exact native save receipt " .. receipt .. " (wrap-controls)", function()
			with_wrap_controls({ receipt_kind = receipt }, function(f)
				helpers.assert_eq(wrap_row(f.build().menu, "menu.shortcuts.wrap_symbols_check_all").fn(), false)
				helpers.assert_eq(f.calls.saves, 1)
				helpers.assert_eq(f.calls.updates, 0)
			end)
		end)
	end

	helpers.it("captures each group payload while using current native state (wrap-controls)", function()
		with_wrap_controls({}, function(f)
			local rows = f.build().menu
			local first = wrap_row(rows, "menu.shortcuts.wrap_group_delimiters")
			local second = wrap_row(rows, "menu.shortcuts.wrap_group_quotes")
			f.state.wrap_symbol_states = { ["sentinel"] = true }
			first.menu[2].fn()
			for _, left in ipairs(wrap_expectations.catalogue_groups[1].lefts) do helpers.assert_eq(f.state.wrap_symbol_states[left], false) end
			for _, left in ipairs(wrap_expectations.catalogue_groups[2].lefts) do helpers.assert_nil(f.state.wrap_symbol_states[left]) end
			second.menu[1].fn()
			for _, left in ipairs(wrap_expectations.catalogue_groups[2].lefts) do helpers.assert_eq(f.state.wrap_symbol_states[left], true) end
			helpers.assert_eq(f.state.wrap_symbol_states.sentinel, true)
			helpers.assert_eq(f.calls.saves, 2)
			helpers.assert_eq(f.calls.updates, 2)
		end)
	end)

	helpers.it("invokes the actual rendered custom delete on current native data (wrap-controls)", function()
		with_wrap_controls({ custom = { { left = "a", right = "b" }, { left = "c", right = "c" } } }, function(f)
			local row = wrap_row(f.build().menu, wrap_expectations.custom_labels[2])
			helpers.assert_eq(row.menu[1].title, "button.delete")
			f.state.custom_wrap_symbols = { { left = "x", right = "y" }, { left = "z", right = "z" } }
			row.menu[1].fn()
			helpers.assert_eq(f.state.custom_wrap_symbols, { { left = "x", right = "y" } })
			helpers.assert_eq(f.calls.saves, 1)
			helpers.assert_eq(f.calls.updates, 1)
		end)
	end)

	helpers.it("preserves the actual add-custom prompt and native save owner (wrap-controls)", function()
		with_wrap_controls({ responses = { { "button.ok", "a" }, { "button.ok", "" } } }, function(f)
			helpers.assert_eq(wrap_row(f.build().menu, "menu.shortcuts.wrap_symbols_add_custom").fn(), true)
			helpers.assert_eq(f.state.custom_wrap_symbols, { { left = "a", right = "a" } })
			helpers.assert_eq(f.calls.prompts, 2)
			helpers.assert_eq(f.calls.saves, 1)
			helpers.assert_eq(f.calls.updates, 1)
		end)
	end)

	-- A pause stops typing, not configuration (EDD-1): the paused typing tap
	-- reads the pairs live, so the rows commit and apply on resume.
	helpers.it("keeps the paused management rows available (wrap-controls, edd1-paused-writes)", function()
		with_wrap_controls({ paused = true }, function(f)
			local wrap = f.build()
			helpers.assert_true(wrap.disabled ~= true)
			for _, index in ipairs({ 1, 2, 3, #wrap.menu }) do
				helpers.assert_true(wrap.menu[index].disabled ~= true)
			end
			helpers.assert_eq(wrap.menu[1].fn(), true, "a paused control commits")
			helpers.assert_eq(f.calls.saves, 1)
		end)
	end)

	helpers.it("consumes declaration order and caption mutations in the actual provider (wrap-controls)", function()
		with_wrap_controls({}, function(f)
			local def = f.renderer.get_array("wrap_symbols_global_controls")
			local old_first, old_second, old_key = def[1], def[2], def[1].i18n
			local ok, err = pcall(function()
				def[1].i18n = "independent.wrap.label"
				f.translations["independent.wrap.label"] = "literal 100% {1}"
				def[1], def[2] = def[2], def[1]
				local rows = f.build().menu
				helpers.assert_eq(rows[1].title, "menu.shortcuts.wrap_symbols_uncheck_all")
				helpers.assert_eq(rows[2].title, "literal 100% {1}")
				rows[2].fn()
				helpers.assert_eq(f.state.wrap_symbol_states["("], true)
			end)
			def[1], def[2] = old_first, old_second
			old_first.i18n = old_key
			if not ok then error(err, 0) end
		end)
	end)

	helpers.it("honors platform hiding and refuses missing native command ownership (wrap-controls)", function()
		with_wrap_controls({}, function(f)
			local def = f.renderer.get_array("wrap_symbols_global_controls")
			local old_platforms, old_id = def[1].platforms, def[2].id
			local ok, err = pcall(function()
				def[1].platforms = { "ahk" }
				local rows = f.build().menu
				helpers.assert_eq(rows[1].title, "menu.shortcuts.wrap_symbols_uncheck_all")
				def[2].id = "unowned.wrap.command"
				helpers.assert_eq(f.build().menu, {}, "missing native owner refuses the complete picker")
			end)
			def[1].platforms, def[2].id = old_platforms, old_id
			if not ok then error(err, 0) end
		end)
	end)
end)


local function wrap_find_nested(rows, title)
	for _, row in ipairs(rows or {}) do
		if row.title == title then return row end
		if row.menu then
			local found = wrap_find_nested(row.menu, title)
			if found then return found end
		end
	end
end

helpers.describe("independent complete fixed wrap declaration coverage", function()
	helpers.it("pins each published section field and hides every control on Linux (wrap-controls)", function()
		with_wrap_controls({}, function(f)
			local Renderer = require("menu.engine.renderer")
			for _, platform in ipairs({ "ahk", "hs", "linux" }) do
				local renderer = assert(Renderer.new({ platform = platform,
					manifest_path = function() return helpers.shared("menu/_generated/menu_manifest.json") end, json_decode = WrapJson.decode,
					i18n = package.loaded["core.i18n.engine.i18n"], logger = helpers.make_logger_stub() }))
				for _, section in ipairs(wrap_expectations.sections) do
					local definitions = renderer.get_array(section.section)
					helpers.assert_eq(#definitions, #section.rows)
					local commands = {}
					for index, expected in ipairs(section.rows) do
						local actual = definitions[index]
						helpers.assert_eq(actual.type, expected.section_header and "section_header"
							or expected.separator and "---" or "command")
						helpers.assert_eq(actual.id, expected.id)
						helpers.assert_eq(actual.i18n, expected.i18n)
						helpers.assert_eq(actual.disabled_when, expected.disabled_when)
						-- Declared for every driver: Linux manages its pairs too.
						helpers.assert_eq(actual.platforms, nil)
						helpers.assert_eq(actual.unavailable, nil)
						if expected.id then commands[expected.id] = function() error("projection must not deliver a native effect", 0) end end
					end
					local rows = assert(renderer.template_rows(section.section, commands, { wrap_symbols_ready = function() return true end }))
					helpers.assert_eq(#rows, #section.rows)
					for index, expected in ipairs(section.rows) do
						if expected.separator then helpers.assert_eq(rows[index], { separator = true })
						elseif expected.section_header then
							helpers.assert_eq(rows[index].label, require("menu.engine.labels").decorate_section(expected.i18n))
						else helpers.assert_eq(rows[index].label, expected.i18n) end
					end
				end
			end
		end)
	end)

	helpers.it("materializes all existing translated captions in all 21 published locales (wrap-controls)", function()
		with_wrap_controls({ custom = { { left = "a", right = "b" } } }, function(f)
			local count = 0
			for _, code in ipairs(wrap_expectations.locales) do
				local file = assert(io.open(helpers.shared("core/i18n/data/locales/" .. code .. ".json"), "rb"))
				local translated = assert(WrapJson.decode(file:read("*a")))
				file:close()
				for _, section in ipairs(wrap_expectations.sections) do
					for _, expected in ipairs(section.rows) do
						if expected.i18n then f.translations[expected.i18n] = assert(translated[expected.i18n]) end
					end
				end
				local wrap = f.build()
				for _, section in ipairs(wrap_expectations.sections) do
					for _, expected in ipairs(section.rows) do
						if expected.i18n then
							-- A section title goes through i18n.section, which the stub
							-- frames from the key; the locale must still translate it.
							local caption = translated[expected.i18n]
							if expected.section_header then
								helpers.assert_true(type(caption) == "string" and caption ~= "", code .. ": section title")
								caption = package.loaded["core.i18n.engine.i18n"].section(expected.i18n)
							end
							helpers.assert_true(wrap_find_nested(wrap.menu, caption) ~= nil,
								"actual provider caption in " .. code .. ": " .. expected.i18n)
						end
					end
				end
				count = count + 1
			end
			helpers.assert_eq(count, 21, "every published locale was executed")
		end)
	end)

	for _, section in ipairs(wrap_expectations.sections) do
		local first_command
		for _, row in ipairs(section.rows) do if row.id then first_command = row; break end end
		if first_command then
			helpers.it("consumes actual native child caption metadata " .. section.section .. " (wrap-controls)", function()
				with_wrap_controls({ custom = { { left = "a", right = "b" } } }, function(f)
					local definition
					for _, row in ipairs(f.renderer.get_array(section.section)) do if row.id == first_command.id then definition = row end end
					local original = definition.i18n
					local ok, err = pcall(function()
						definition.i18n = "mutated.wrap.child"
						f.translations[definition.i18n] = "literal %s 100% {1}"
						helpers.assert_true(wrap_find_nested(f.build().menu, "literal %s 100% {1}") ~= nil)
					end)
					definition.i18n = original
					if not ok then error(err, 0) end
				end)
			end)
		end
	end
end)


helpers.describe("every fixed wrap mutation retains its exact native receipt", function()
	local commands = {
		{ name = "global disable", title = "menu.shortcuts.wrap_symbols_uncheck_all" },
		{ name = "global restore", title = "common.restore_recommended" },
		{ name = "group enable", group = "menu.shortcuts.wrap_group_delimiters", index = 1 },
		{ name = "group disable", group = "menu.shortcuts.wrap_group_delimiters", index = 2 },
		{ name = "custom delete", custom = true },
		{ name = "add custom", title = "menu.shortcuts.wrap_symbols_add_custom" },
	}
	for _, command in ipairs(commands) do
		for _, receipt in ipairs({ "false", "nil", "truthy" }) do
			helpers.it("refuses " .. command.name .. " save receipt " .. receipt .. " (wrap-controls)", function()
				with_wrap_controls({ receipt_kind = receipt, custom = { { left = "a", right = "b" } },
					responses = { { "button.ok", "x" }, { "button.ok", "y" } } }, function(f)
					local rows = f.build().menu
					local row
					if command.group then row = wrap_row(rows, command.group).menu[command.index]
					elseif command.custom then row = wrap_row(rows, wrap_expectations.custom_labels[1]).menu[1]
					else row = wrap_row(rows, command.title) end
					helpers.assert_eq(row.fn(), false)
					helpers.assert_eq(f.calls.saves, 1)
					helpers.assert_eq(f.calls.updates, 0, "existing native owner never advertises an unacknowledged save")
				end)
			end)
		end
	end
end)


helpers.describe("native wrap-control eligibility ignores the pause value", function()
	helpers.it("keeps the controls available under a truthy native pause value (wrap-controls)", function()
		with_wrap_controls({ paused = "native pause claim" }, function(f)
			local wrap = f.build()
			helpers.assert_true(wrap.disabled ~= true and wrap.disabled ~= "native pause claim")
			for _, index in ipairs({ 1, 2, 3, #wrap.menu }) do
				helpers.assert_true(wrap.menu[index].disabled ~= true)
			end
		end)
	end)
end)

helpers.describe("independent rendered custom-delete persistence refusal", function()
 for _, receipt in ipairs({"false", "nil", "truthy"}) do
  helpers.it("preserves custom model after " .. receipt .. " save refusal", function()
   with_wrap_controls({custom={{left="a",right="b"}},receipt_kind=receipt}, function(f)
    local row=wrap_row(f.build().menu,"a … b")
    helpers.assert_eq(row.menu[1].fn(),false)
    helpers.assert_eq(f.calls.saves,1)
    helpers.assert_eq(f.calls.updates,0)
    helpers.assert_eq(f.state.custom_wrap_symbols,{{left="a",right="b"}},"refusal must retain native model")
   end)
  end)
  helpers.it("preserves live wrap pair after " .. receipt .. " save refusal", function()
   with_wrap_controls({custom={{left="a",right="b"}},receipt_kind=receipt}, function(f)
    local live
    f.ctx.shortcuts.set_wrap_pairs_getter=function(getter)live=getter end
    local row=wrap_row(f.build().menu,"a … b")
    helpers.assert_eq(live().a,{left="a",right="b"})
    helpers.assert_eq(row.menu[1].fn(),false)
    helpers.assert_eq(live().a,{left="a",right="b"},"refusal must retain eventtap's active wrapping pair")
   end)
  end)
 end
end)


helpers.describe("acknowledged native Wrap mutations", function()
	local function callback(f, action)
		local rows = f.build().menu
		if action == "delete" then return wrap_row(rows, "a … b").menu[1].fn end
		if action == "group" then return wrap_row(rows, "menu.shortcuts.wrap_group_delimiters").menu[2].fn end
		if action == "symbol" then return wrap_row(wrap_row(rows, "menu.shortcuts.wrap_group_delimiters").menu, "( … )").fn end
		return wrap_row(rows, action).fn
	end
	local function custom()
		return { { left = "a", right = "b", future = { note = "retain" } }, { left = "c", right = "d" } }
	end
	local actions = { "delete", "group", "symbol", "menu.shortcuts.wrap_symbols_check_all",
		"menu.shortcuts.wrap_symbols_uncheck_all", "common.restore_recommended", "menu.shortcuts.wrap_symbols_add_custom" }
	for _, action in ipairs(actions) do
		for _, receipt in ipairs({ "false", "nil", "truthy", "throw" }) do
			helpers.it("retains model and real input for " .. action .. " after " .. receipt .. " refusal", function()
				with_wrap_controls({ custom = custom(), responses = { { "button.ok", "x" }, { "button.ok", "y" } } }, function(f)
					local live, observed
					f.ctx.shortcuts.set_wrap_pairs_getter = function(getter) live = getter end
					local run = callback(f, action)
					local prior_symbols, prior_custom = f.state.wrap_symbol_states, f.state.custom_wrap_symbols
					f.state.private = { note = "retain" }
					f.ctx.save_prefs = function()
						f.calls.saves = f.calls.saves + 1
						observed = live()
						f.state.private.note = "independent successor"
						if receipt == "throw" then error("controlled Wrap persistence failure", 0) end
						if receipt == "false" then return false end
						if receipt == "truthy" then return "accepted" end
					end
					helpers.assert_eq(run(), false)
					helpers.assert_eq(f.calls.saves, 1)
					helpers.assert_eq(f.calls.updates, 0)
					helpers.assert_eq(f.state.wrap_symbol_states, { ["("] = false })
					helpers.assert_eq(f.state.custom_wrap_symbols, custom())
					helpers.assert_true(rawequal(f.state.wrap_symbol_states, prior_symbols))
					helpers.assert_true(rawequal(f.state.custom_wrap_symbols, prior_custom))
					helpers.assert_eq(f.state.private.note, "independent successor")
					helpers.assert_eq(observed.a, { left = "a", right = "b" }, "pending writer cannot change active custom input")
					helpers.assert_nil(observed["("], "pending writer cannot enable a disabled built-in symbol")
					helpers.assert_eq(live().a, { left = "a", right = "b" })
					helpers.assert_nil(live()["("])
				end)
			end)
		end
	end
	for _, receipt in ipairs({ "false", "nil", "truthy", "throw" }) do
		helpers.it("retained Delete retries after " .. receipt .. " without a second mutation on refusal", function()
			with_wrap_controls({ custom = custom() }, function(f)
				local run = callback(f, "delete")
				f.ctx.save_prefs = function()
					f.calls.saves = f.calls.saves + 1
					if f.calls.saves > 1 then return true end
					if receipt == "throw" then error("controlled refusal", 0) end
					if receipt == "false" then return false end
					if receipt == "truthy" then return "accepted" end
				end
				helpers.assert_eq(run(), false)
				helpers.assert_eq(f.state.custom_wrap_symbols, custom())
				helpers.assert_eq(run(), true)
				helpers.assert_eq(f.state.custom_wrap_symbols, { { left = "c", right = "d" } })
				helpers.assert_eq(f.calls.saves, 2)
				helpers.assert_eq(f.calls.updates, 1)
			end)
		end)
	end
	for _, sibling in ipairs(actions) do
		helpers.it("refuses actual reentrant " .. sibling .. " during Delete publication", function()
			with_wrap_controls({ custom = custom(), responses = { { "button.ok", "x" }, { "button.ok", "y" } } }, function(f)
				local run, nested = callback(f, "delete"), callback(f, sibling)
				local observed, after_nested
				f.ctx.save_prefs = function()
					f.calls.saves = f.calls.saves + 1
					observed = nested()
					after_nested = { customs = f.state.custom_wrap_symbols, symbols = f.state.wrap_symbol_states }
					return false
				end
				helpers.assert_eq(run(), false)
				helpers.assert_eq(observed, false)
				helpers.assert_eq(f.calls.saves, 1, "no nested writer admitted")
				helpers.assert_eq(f.calls.updates + f.calls.prompts, 0, "reentrant Add cannot acquire a native dialog")
				helpers.assert_eq(after_nested.customs, { { left = "c", right = "d" } }, "nested callback cannot mutate the owned candidate")
				helpers.assert_eq(after_nested.symbols, { ["("] = false })
				helpers.assert_eq(f.state.custom_wrap_symbols, custom())
			end)
		end)
	end
	helpers.it("a rebuilt menu cannot escape the retained Delete field claim", function()
		with_wrap_controls({ custom = custom() }, function(f)
			local run = callback(f, "delete")
			local nested_result
			f.ctx.save_prefs = function()
				f.calls.saves = f.calls.saves + 1
				local rows = f.build().menu
				nested_result = wrap_row(rows, "c … d").menu[1].fn()
				return false
			end
			helpers.assert_eq(run(), false)
			helpers.assert_eq(nested_result, false)
			helpers.assert_eq(f.calls.saves, 1)
			helpers.assert_eq(f.state.custom_wrap_symbols, custom())
		end)
	end)
	helpers.it("refused Delete preserves a replacement successor and unrelated future fields", function()
		with_wrap_controls({ custom = custom() }, function(f)
			local run = callback(f, "delete")
			local successor = { { left = "x", right = "y", future = "successor" } }
			f.ctx.save_prefs = function()
				f.calls.saves = f.calls.saves + 1
				f.state.custom_wrap_symbols = successor
				f.state.private = { future = "successor" }
				return false
			end
			helpers.assert_eq(run(), false)
			helpers.assert_true(rawequal(f.state.custom_wrap_symbols, successor))
			helpers.assert_eq(f.state.private, { future = "successor" })
			helpers.assert_eq(f.state.wrap_symbol_states, { ["("] = false })
			helpers.assert_eq(f.calls.updates, 0)
		end)
	end)
	helpers.it("an out-of-range retained Delete cannot mutate a successor list", function()
		with_wrap_controls({ custom = custom() }, function(f)
			local rows = f.build().menu
			local run = wrap_row(rows, "c … d").menu[1].fn
			local successor = { { left = "x", right = "y" } }
			f.state.custom_wrap_symbols = successor
			helpers.assert_eq(run(), false)
			helpers.assert_true(rawequal(f.state.custom_wrap_symbols, successor))
			helpers.assert_eq(f.calls.saves + f.calls.updates, 0)
		end)
	end)
end)

--- Runs the real outer Shortcuts renderer with the actual localized shared source.
local function with_shortcut_presentation(language, scenario)
	local names = {
		"shortcuts.ui.menu.shortcuts", "menu.engine.manifest_menu", "menu.ui.builder.utils",
		"layouts.ui.menu.keyboard_slots", "shortcuts.ui.menu.utils", "tap_hold.ui.menu_tap_keys",
		"core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core", "menu.engine.renderer", "core.logger.engine.logger",
		"core.ui.engine.dialog_util", "core.fs.engine.paths", "shortcuts.engine", "menu.engine.row_dialect",
	}
	return helpers.with_fresh_modules(names, function()
		helpers.load_with_stubs("menu.engine.manifest_menu")
		package.loaded["core.i18n.engine.i18n"], package.loaded["core.i18n.engine.locale"] = nil, nil
		local locale = require("core.i18n.engine.locale")
		local native_i18n = require("core.i18n.engine.i18n")
		native_i18n.set_locale_injector(function(code) locale.set_locale(code) end)
		native_i18n.init()
		local owner = { pending = function() return false end }
		assert(native_i18n.scope_acquire(owner))
		local receipt = assert(native_i18n.scope_capture(owner))
		assert(native_i18n.scope_apply(owner, receipt, language))
		assert(native_i18n.scope_release(owner))
		assert(native_i18n.scope_forget(owner, receipt))
		package.loaded["menu.engine.manifest_menu"] = nil
		local renderer = require("menu.engine.manifest_menu")
		local effects = { saves = 0, updates = 0, prompts = 0, urls = {}, catalogue_wires = 0 }
		package.loaded["core.ui.engine.dialog_util"] = {
			text_prompt = function()
				effects.prompts = effects.prompts + 1
				return native_i18n.get("button.ok"), "https://hand.changed/"
			end,
			block_alert = function() return true end,
		}
		local menu = require("shortcuts.ui.menu.shortcuts")
		local active_url = "https://hand.original/"
		local context = {
			state = { shortcuts = true, chatgpt_url = "https://hand.original/", wrap_symbol_states = {}, custom_wrap_symbols = {} },
			shortcuts = {
				-- No fixed Ctrl chord remains (schema v20): the editor heads the Ctrl group alone.
				list_shortcuts = function() return {} end,
				is_enabled = function() return true end,
				set_wrap_pairs_getter = function() effects.catalogue_wires = effects.catalogue_wires + 1 end,
				set_chatgpt_url = function(url) effects.urls[#effects.urls + 1] = url; active_url = url; return true end,
				get_chatgpt_url = function() return active_url end,
			},
			applyTriggerChar = function(value) return value end,
			save_prefs = function() effects.saves = effects.saves + 1; return true end,
			updateMenu = function() effects.updates = effects.updates + 1 end,
			notify_feature = function() end,
		}
		local owner = require("menu.ui.llm_chatgpt_url_transaction").new({
			state = context.state, shortcuts = context.shortcuts,
			paused = function() return false end,
			admission = function(_, callback) return callback() end,
			save_prefs = function() return context.save_prefs() end,
		})
		context.commit_chatgpt_url = owner.set
		local function build()
			local item = menu.build(context)
			return item and renderer.render_rows({ item }, "top_level")[1] or nil
		end
		scenario({ build = build, ctx = context, renderer = renderer, effects = effects, i18n = native_i18n })
	end)
end

local function shortcut_nested_row(rows, label)
	for _, row in ipairs(rows or {}) do
		if row.title == label then return row end
		local found = shortcut_nested_row(row.menu, label)
		if found then return found end
	end
end

-- « Symboles encadrants (n) »: the wrap row is its caption, then the count.
local function shortcut_counted_row(rows, label)
	for _, row in ipairs(rows or {}) do
		if type(row.title) == "string" and row.title:sub(1, #label + 2) == label .. " (" then return row end
		local found = shortcut_counted_row(row.menu, label)
		if found then return found end
	end
end

helpers.describe("complete declared Shortcut presentation", function()
	for _, language in ipairs({ "en", "fr" }) do
		helpers.it("keeps the original wrap and ChatGPT URL editor hierarchy in " .. language, function()
			with_shortcut_presentation(language, function(f)
				local file = assert(io.open(helpers.shared("tests/corpus/menus/shortcut_presentation_frames.json"), "rb"))
				local raw = assert(file:read("*a")); assert(file:close())
				local hand = assert(require("core.fs.adapters.json_codec").decode(raw))[language]
				local actual = assert(f.build())
				local wrap = assert(shortcut_counted_row(actual.menu, hand.lua_wrap))
				helpers.assert_true(type(wrap.menu) == "table" and #wrap.menu > 0)
				helpers.assert_nil(wrap.disabled)
				local editor = assert(shortcut_nested_row(actual.menu, hand.mac_url))
				helpers.assert_type(editor.fn, "function")
				helpers.assert_nil(editor.disabled)
				helpers.assert_eq(f.effects.saves + f.effects.updates + f.effects.prompts, 0)
				helpers.assert_eq(#f.effects.urls, 0)
				editor.fn()
				helpers.assert_eq(f.effects.prompts, 1)
				helpers.assert_eq(f.effects.urls, { "https://hand.changed/" })
				helpers.assert_eq(f.ctx.state.chatgpt_url, "https://hand.changed/")
				helpers.assert_eq(f.effects.saves, 1)
				helpers.assert_eq(f.effects.updates, 1)
			end)
		end)
	end

	helpers.it("edits an empty saved URL whose live value is the default", function()
		with_shortcut_presentation("en", function(f)
			f.ctx.state.chatgpt_url = ""
			local active = "https://chat.openai.com"
			f.ctx.shortcuts.set_chatgpt_url = function(url) active = url; return true end
			f.ctx.shortcuts.get_chatgpt_url = function() return active end
			local file = assert(io.open(helpers.shared("tests/corpus/menus/shortcut_presentation_frames.json"), "rb"))
			local raw = assert(file:read("*a")); assert(file:close())
			local hand = assert(require("core.fs.adapters.json_codec").decode(raw)).en
			local editor = assert(shortcut_nested_row(assert(f.build()).menu, hand.mac_url))
			editor.fn()
			helpers.assert_eq(f.ctx.state.chatgpt_url, "https://hand.changed/")
			helpers.assert_eq(active, "https://hand.changed/")
		end)
	end)

	helpers.it("keeps the live ChatGPT URL when preference admission is refused", function()
		with_shortcut_presentation("en", function(f)
			local active = "https://hand.original/"
			f.ctx.shortcuts.set_chatgpt_url = function(url) active = url; return true end
			f.ctx.shortcuts.get_chatgpt_url = function() return active end
			f.ctx.save_prefs = function() return false end
			local file = assert(io.open(helpers.shared("tests/corpus/menus/shortcut_presentation_frames.json"), "rb"))
			local raw = assert(file:read("*a")); assert(file:close())
			local hand = assert(require("core.fs.adapters.json_codec").decode(raw)).en
			local editor = assert(shortcut_nested_row(assert(f.build()).menu, hand.mac_url))
			editor.fn()
			helpers.assert_eq(f.ctx.state.chatgpt_url, "https://hand.original/")
			helpers.assert_eq(active, "https://hand.original/")
		end)
	end)

	helpers.it("withdraws the true wrap declaration before native child construction and repairs it", function()
		with_shortcut_presentation("en", function(f)
			local root = f.renderer.get_root()
			local original = root.shortcut_wrap_frame
			local ok, detail = xpcall(function()
				local initial = assert(f.build())
				helpers.assert_not_nil(shortcut_counted_row(initial.menu, "Wrapping symbols"))
				local wires = f.effects.catalogue_wires
				root.shortcut_wrap_frame = nil
				local withdrawn = assert(f.build())
				helpers.assert_nil(shortcut_counted_row(withdrawn.menu, "Wrapping symbols"))
				helpers.assert_eq(f.effects.catalogue_wires, wires)
				root.shortcut_wrap_frame = original
				helpers.assert_not_nil(shortcut_counted_row(assert(f.build()).menu, "Wrapping symbols"))
				helpers.assert_eq(f.effects.catalogue_wires, wires + 1)
				helpers.assert_eq(f.effects.saves + f.effects.updates + f.effects.prompts, 0)
			end, debug.traceback)
			root.shortcut_wrap_frame = original
			if not ok then error(detail, 0) end
		end)
	end)

	helpers.it("withdraws a retained declared editor callback without replacing its native command", function()
		with_shortcut_presentation("en", function(f)
			local root = f.renderer.get_root()
			local original = root.shortcut_chatgpt_editor_frame
			local ok, detail = xpcall(function()
				local editor = assert(shortcut_nested_row(assert(f.build()).menu, "   ↳ Edit ChatGPT URL…"))
				root.shortcut_chatgpt_editor_frame = nil
				helpers.assert_eq(editor.fn(), false)
				helpers.assert_nil(f.build(), "no undeclared fixed editor row is fabricated")
				helpers.assert_eq(f.effects.saves + f.effects.updates + f.effects.prompts, 0)
				root.shortcut_chatgpt_editor_frame = original
				editor.fn()
				helpers.assert_eq(f.effects.prompts, 1)
				helpers.assert_eq(f.effects.saves, 1)
			end, debug.traceback)
			root.shortcut_chatgpt_editor_frame = original
			if not ok then error(detail, 0) end
		end)
	end)

	helpers.it("keeps the wrap rows and the ChatGPT URL editor available while paused (edd1-paused-writes)", function()
		with_shortcut_presentation("en", function(f)
			f.ctx.paused = "native pause claim"
			local actual = assert(f.build())
			local wrap = assert(shortcut_counted_row(actual.menu, "Wrapping symbols"))
			helpers.assert_true(wrap.disabled ~= true and wrap.disabled ~= f.ctx.paused)
			local editor = assert(shortcut_nested_row(actual.menu, "   ↳ Edit ChatGPT URL…"))
			helpers.assert_true(editor.disabled ~= true)
			helpers.assert_type(editor.fn, "function")
		end)
	end)
end)
