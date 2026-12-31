--- tests/unit/menu/hotstrings/test_bulk_checkboxes.lua

--- ==============================================================================
--- MODULE: Regression — explicit category commands and scope checkboxes
--- DESCRIPTION:
--- Standard categories dispatch the requested full-enable/full-disable posture
--- through one owner, including dynamic families. Language controls retain their separate
--- checkbox behavior; the Hotstrings menu has no whole-tree « all sections » row.
--- The whole tray is built from the real builder over a recording config, so the
--- tick and the write each click sends are what is asserted.
--- ==============================================================================

local helpers = require("tests.helpers")

local LANGUAGE_CATEGORY = "en_typos"

--- A hotstrings config double: two neutral categories and one language pack,
--- each with two sections.
--- @param gates_on boolean Every category gate.
--- @param sections_on boolean Every section tick.
--- @return table config, table log
local function fake_config(gates_on, sections_on)
	local log = { set_categories_sections = {}, scoped = {}, toggled = {} }
	local categories = {}
	for _, id in ipairs({ "autocorrection", "rolls", LANGUAGE_CATEGORY }) do
		categories[id] = {
			id = id, count = 3, sections_order = { "first", "second" },
			sections = { first = { count = 1, description = "first" }, second = { count = 2, description = "second" } },
		}
	end
	return {
		get_groups = function() return { "autocorrection", "rolls", LANGUAGE_CATEGORY } end,
		get_categories = function() return categories end,
		get_category = function(id) return categories[id] end,
		language_packs = function()
			return { { id = "en", locale = "en", categories = { "typos" } } }
		end,
		any_enabled = function() return gates_on end,
		is_group_enabled = function() return gates_on end,
		is_section_enabled = function() return gates_on and sections_on end,
		is_section_checked = function() return sections_on end,
		active_count = function() return 0 end,
		toggle_group = function(id) log.toggled[#log.toggled + 1] = id end,
		set_category_scope_enabled = function(ids, on)
			log.scoped[#log.scoped + 1] = { ids = ids, on = on }
			return true
		end,
		set_categories_sections = function(ids, on)
			local copy = {}
			for _, id in ipairs(ids) do copy[#copy + 1] = id end
			table.sort(copy)
			log.set_categories_sections[#log.set_categories_sections + 1] = { ids = copy, on = on }
			return true
		end,
		enable_all = function() end,
		disable_all = function() end,
		resolve = function() return { delay = 0.75, color = "#1e88e5", has_override = false } end,
		get_base_delay = function() return 0.75 end,
		has_base_delay_override = function() return false end,
	}, log
end

--- A dynamic-hotstrings manager double with two rule families.
--- @param on boolean The category gate.
--- @param families_on boolean Every family.
--- @return table dyn, table log
local function fake_dyn(on, families_on)
	local log = { set_enabled = {}, rules = {}, scoped = {} }
	return {
		is_enabled = function() return on end,
		-- Two active hotstrings while the gate is open: a family counting none
		-- is drawn unchecked (family-check-not-zero).
		active_count = function() return on and 2 or 0 end,
		set_enabled = function(value) log.set_enabled[#log.set_enabled + 1] = value end,
		set_scope_enabled = function(value, config)
			log.scoped[#log.scoped + 1] = { on = value, config = config }
			return true
		end,
		rule_families = function()
			return {
				{ section = "dates", label = "Dates", enabled = families_on },
				{ section = "tags", label = "Tags", enabled = families_on },
			}
		end,
		set_rule_enabled = function(section, value) log.rules[#log.rules + 1] = { section = section, on = value } end,
		-- The programmable row reads the source problem when it is drawn.
		user_code_problem = function() return nil end,
	}, log
end

--- The Hotstrings submenu of the whole tray.
--- @param config table
--- @param dyn table|nil Dynamic-hotstrings manager double.
--- @return table|nil
local function hotstrings_menu(config, dyn, paused, snapshot_paused)
	local mb = helpers.load_module("menu.ui.builder.builder")
	local i18n = require("core.i18n.engine.i18n")
	local title = i18n.get("menu.hotstrings.title")
	local ctx = { config = config, _version = "9.9.9", dyn_hotstrings = dyn or fake_dyn(true, true),
		-- A live getter can change after the menu snapshot was constructed.
		paused = snapshot_paused == true, is_paused = function() return paused == true end,
		on_toggle_pause = function() error("dynamic bulk selection must not toggle capture") end }
	for _, item in ipairs(mb.build(ctx) or {}) do
		if type(item.title) == "string" and item.title:sub(1, #title) == title then
			return item.menu, item
		end
	end
	return nil
end

--- The row of `rows` titled with the translation of `key`, or whose title
--- starts with it.
--- @param rows table
--- @param key string
--- @return table|nil
local function row_for(rows, key)
	local text = require("core.i18n.engine.i18n").get(key)
	for _, row in ipairs(rows or {}) do
		if type(row.title) == "string" and row.title:sub(1, #text) == text then return row end
	end
	return nil
end

--- Asserts that no row of the tree still draws a retired label.
--- @param rows table
local function assert_no_retired(rows)
	local i18n = require("core.i18n.engine.i18n")
	local retired = {}
	for _, key in ipairs({ "menu.hotstrings.category_on", "menu.hotstrings.category_off",
		"menu.hotstrings.enable_all", "menu.hotstrings.disable_all" }) do
		retired[i18n.get(key)] = key
	end
	local seen = 0
	local function walk(list)
		for _, row in ipairs(list or {}) do
			if type(row.title) == "string" then
				seen = seen + 1
				helpers.assert_nil(retired[row.title], "the tray still draws the retired row " .. tostring(retired[row.title]))
			end
			walk(row.menu)
		end
	end
	walk(rows)
	helpers.assert_true(seen > 10, "the walk must have seen the tree, or the absence proves nothing")
end

helpers.describe("word delimiter admission", function()
	helpers.it("reports an existing delimiter instead of silently refusing it", function()
		local config = fake_config(true, true)
		local menu = hotstrings_menu(config)
		local function find(rows)
			for _, row in ipairs(rows or {}) do
				if row.title == require("core.i18n.engine.i18n").get("menu.hotstrings.add_delimiter") then return row end
				local found = find(row.menu); if found then return found end
			end
		end
		local add = find(menu)
		helpers.assert_true(add ~= nil)
		-- The entry is asynchronous (the daemon keeps reading the keyboard while it
		-- is open): its answer arrives later; the question and the error are modal.
		local Shell = require("core.process.adapters.shell_runner")
		local modal = require("core.ui.ui.modal")
		local previous, execute, calls, command, answer = modal.run, os.execute, 0, nil, nil
		os.execute = function(text) command = text; return true end
		modal.run = function(fn)
			calls = calls + 1
			if calls == 2 then return fn() end
			return true
		end
		Shell._set_async_runner(function(_, _, _, callback)
			answer = callback
			return { cancel = function() end, on_settled = function() end }
		end)
		local ok, err = pcall(function()
			helpers.assert_true(add.fn(), "the entry dialog opens")
			helpers.assert_type(answer, "function", "the entry answers through its callback")
			answer({ ok = true, code = 0, stdout = ",\n" })
		end)
		Shell._reset_async_runner()
		modal.run, os.execute = previous, execute
		assert(ok, err)
		helpers.assert_eq(calls, 2, "consumption question, then error dialog")
		helpers.assert_true(command:find(string.format(require("core.i18n.engine.i18n").get("editor.hotstrings.err_id_exists"), ","), 1, true) ~= nil)
	end)
end)

helpers.describe("hotstring bulk controls are one checkbox each (linux)", function()
	for _, posture in ipairs({ true, false }) do
		for _, enabled in ipairs({ true, false }) do
			helpers.it("bulk checkbox: category command " .. tostring(enabled)
				.. " with previous gate " .. tostring(posture), function()
				local config, log = fake_config(posture, not posture)
				local menu = hotstrings_menu(config)
				local category = row_for(menu, "category.autocorrection") or row_for(menu, "autocorrection")
				helpers.assert_true(category ~= nil and type(category.menu) == "table")
				local row = category.menu[enabled and 1 or 2]
				helpers.assert_eq(row.title, require("core.i18n.engine.i18n").get(enabled
					and "menu.hotstrings.scope_enable_all" or "menu.hotstrings.scope_disable_all"))
				helpers.assert_nil(row.checked)
				row.fn()
				helpers.assert_eq(log.scoped, { { ids = { "autocorrection" }, on = enabled } })
				helpers.assert_eq(log.set_categories_sections, {}, "one scope owner replaces both old mutations")
				helpers.assert_eq(log.toggled, {})
			end)
		end

		helpers.it("bulk checkbox:a language opens with one checkbox, ticked " .. tostring(posture), function()
			local config, log = fake_config(posture, posture)
			local menu = hotstrings_menu(config)
			local language
			for _, row in ipairs(menu) do
				if type(row.menu) == "table" and row_for(row.menu, "menu.hotstrings.enable_all_sections")
					and row_for(row.menu, "menu.hotstrings.enable_all_sections") == row.menu[1] then
					language = row
				end
			end
			helpers.assert_true(language ~= nil, "a language submenu must open with its « all sections » checkbox")
			local all = language.menu[1]
			helpers.assert_eq(all.checked, posture, "ticked exactly when every category and section is on")
			all.fn()
			helpers.assert_eq(#log.set_categories_sections, 1, "one click is one write for the whole language")
			helpers.assert_eq(log.set_categories_sections[1].ids, { LANGUAGE_CATEGORY })
			helpers.assert_eq(log.set_categories_sections[1].on, not posture)
		end)

		for _, enabled in ipairs({ true, false }) do
			for _, paused in ipairs({ true, false }) do
				helpers.it("dynamic bulk menu: explicit " .. tostring(enabled) .. " from " .. tostring(posture)
					.. " paused " .. tostring(paused), function()
					-- The other categories read on, so the Hotstrings switch does while
					-- the dynamic category is off: an off switch greys the whole submenu.
					local config = fake_config(true, true)
					local dyn, log = fake_dyn(posture, not posture)
					local menu = hotstrings_menu(config, dyn, paused)
					local category = row_for(menu, "category.dynamic_hotstrings")
					helpers.assert_true(category ~= nil and type(category.menu) == "table")
					helpers.assert_eq(category.checked, posture, "effective category state stays visible")
					for index, key in ipairs({ "menu.hotstrings.scope_enable_all", "menu.hotstrings.scope_disable_all" }) do
						helpers.assert_eq(category.menu[index].title, require("core.i18n.engine.i18n").get(key))
						helpers.assert_nil(category.menu[index].checked, "explicit requests are commands")
						helpers.assert_eq(category.menu[index].disabled == true, false, "the bulk request is independent of its closed category gate")
					end
					helpers.assert_nil(row_for(category.menu, "menu.hotstrings.category_enable"), "no duplicate category gate")
					helpers.assert_nil(row_for(category.menu, "menu.hotstrings.enable_all_sections"), "no multi-write family checkbox")
					helpers.assert_not_nil(row_for(category.menu, "menu.shortcuts.edit_personal_info"), "personal editor remains available")
					category.menu[enabled and 1 or 2].fn()
					helpers.assert_eq(log.scoped, { { on = enabled, config = config } }, "one request to the transactional owner")
					helpers.assert_eq(log.set_enabled, {}, "no separate master write")
					helpers.assert_eq(log.rules, {}, "no loop of per-family writes")
				end)
			end
		end

		-- hotstrings-menu-no-whole-tree-2026-10-17: the top-level checkbox switched
		-- on the packs of every language at once.
		helpers.it("bulk checkbox:the Hotstrings menu has no whole-tree checkbox, from " .. tostring(posture), function()
			local config, log = fake_config(posture, posture)
			local menu = hotstrings_menu(config)
			helpers.assert_nil(row_for(menu, "menu.hotstrings.enable_all_sections"),
				"the top of the menu must not switch every language at once")
			helpers.assert_eq(log.set_categories_sections, {}, "building the menu writes nothing")
			assert_no_retired(menu)
		end)
	end
end)

helpers.describe("dynamic bulk menu: pause ownership", function()
	-- A pause stops typing, not configuration (EDD-1, maintainer decision 2026-11-12).
	helpers.it("dynamic bulk menu: a paused tray keeps the menu without starting capture (edd1-paused-writes)", function()
		local config = fake_config(false, true)
		local dyn, log = fake_dyn(true, true)
		local menu, row = hotstrings_menu(config, dyn, true, true)
		helpers.assert_true(type(menu) == "table", "a paused tray keeps the Hotstrings submenu")
		helpers.assert_true(row.disabled ~= true)
		helpers.assert_eq(log.scoped, {})
		helpers.assert_eq(log.rules, {})
		helpers.assert_eq(log.set_enabled, {})
	end)
end)

helpers.describe("dynamic category tick (dynamic-family-check)", function()
	-- After « Restaurer les valeurs conseillées » the dynamic switch is on and
	-- every family off (their manifest rows recommend off): the row read
	-- « Hotstrings dynamiques (0) » ticked here, unticked on Windows and macOS.
	helpers.it("dynamic-family-check: an open switch with no active family is not ticked", function()
		local dyn = fake_dyn(true, false)
		dyn.active_count = function() return 0 end
		local category = assert(row_for(hotstrings_menu(fake_config(true, true), dyn), "category.dynamic_hotstrings"))
		helpers.assert_true(category.title:match("%(0%)$") ~= nil, category.title)
		helpers.assert_eq(category.checked, false, "never « checked (0) »")
	end)

	helpers.it("dynamic-family-check: one active family ticks the row, a closed switch does not", function()
		local partial = fake_dyn(true, false)
		partial.active_count = function() return 3 end
		local on = assert(row_for(hotstrings_menu(fake_config(true, true), partial), "category.dynamic_hotstrings"))
		helpers.assert_eq(on.checked, true, "a family is active, as a partly ticked category")
		local off = assert(row_for(hotstrings_menu(fake_config(true, true), fake_dyn(false, true)),
			"category.dynamic_hotstrings"))
		helpers.assert_eq(off.checked, false, "the switch is off")
	end)
end)


--- Records the existing keyboard-released dialog owner and restores all wrappers.
local function with_bulk_error_receipts(body)
	local Modal = require("core.ui.ui.modal")
	local modal_run, execute = Modal.run, os.execute
	local inside, notices, releases = false, {}, 0
	Modal.run = function(callback)
		releases = releases + 1
		inside = true
		local ok, first, second, third = pcall(callback)
		inside = false
		if not ok then error(first, 0) end
		return first, second, third
	end
	os.execute = function(command)
		if type(command) == "string" and command:match("dialog_host%.lua' %-%-error") then
			notices[#notices + 1] = { command = command, keyboard_released = inside }
			return 0
		end
		return execute(command)
	end
	local before_builder = package.loaded["menu.ui.builder.builder"]
	local ok, err = pcall(body, notices, function() return releases end)
	Modal.run, os.execute = modal_run, execute
	package.loaded["menu.ui.builder.builder"] = before_builder
	if not ok then error(err, 0) end
end

--- Selects the actual language-provider row.
local function aggregate_row(menu, kind)
	assert(kind == "language", "only a language owns an aggregate checkbox")
	for _, row in ipairs(menu) do
		if type(row.menu) == "table" and row_for(row.menu, "menu.hotstrings.enable_all_sections") == row.menu[1] then
			return row.menu[1]
		end
	end
end

helpers.describe("aggregate hotstring checkbox acknowledges the durable owner", function()
	for _, kind in ipairs({ "language" }) do
		for _, verdict in ipairs({ "false", "nil", "throw", "truthy", "true" }) do
			helpers.it("aggregate " .. kind .. " callback requires exact receipt " .. verdict, function()
				with_bulk_error_receipts(function(notices, releases)
					local config = fake_config(false, false)
					local calls, requested = 0, nil
					config.set_categories_sections = function(ids, enabled)
						calls = calls + 1
						requested = { ids = ids, enabled = enabled }
						if verdict == "throw" then error("owned aggregate refusal") end
						if verdict == "nil" then return nil end
						if verdict == "truthy" then return 2 end
						return verdict == "true"
					end
					local row = assert(aggregate_row(hotstrings_menu(config), kind))
					local committed = row.fn()
					-- Observations are asserted after the actual callback/production
					-- catches and the native dialog callback have both returned.
					helpers.assert_eq(committed, verdict == "true")
					helpers.assert_eq(calls, 1)
					helpers.assert_eq(requested.enabled, true)
					helpers.assert_eq(row.checked, false, "no optimistic checkbox publication")
					helpers.assert_eq(#notices, verdict == "true" and 0 or 1)
					helpers.assert_eq(releases(), verdict == "true" and 0 or 1)
					if notices[1] then
						helpers.assert_eq(notices[1].keyboard_released, true)
						local rendered = notices[1].command:gsub("'\\''", "'")
						helpers.assert_true(rendered:find(require("core.i18n.engine.i18n").get("dialog.bulk_toggle.save_failed"), 1, true) ~= nil)
					end
				end)
			end)
		end
	end
end)

helpers.describe("aggregate menu preserves actual private choices and native publication", function()
	for _, kind in ipairs({ "language" }) do
		for _, refusal in ipairs({ "false", "nil", "throw", "truthy" }) do
			helpers.it("aggregate " .. kind .. " retains the actual owner after writer " .. refusal, function()
				local old_loader = package.loaded["hotstrings.engine.loader"]
				local old_config = package.loaded["hotstrings.engine.catalogue.config"]
				local view = fake_config(false, false)
				local categories = view.get_categories()
				package.loaded["hotstrings.engine.loader"] = { load_catalogue = function()
					return { committed = true, errors = 0, categories = categories, mappings = {
						{ trigger = "a", replacement = "A", group = "autocorrection", section = "first" },
						{ trigger = "e", replacement = "E", group = LANGUAGE_CATEGORY, section = "first" },
					} }
				end }
				local ok, err = pcall(function()
					local Config = helpers.load_module("hotstrings.engine.catalogue.config")
					local Choices = require("tests.support.hotstrings.choices")
					local source = '[category_enabled]\nhotstrings = false\n[hotstrings]\n'
						.. 'groups = { autocorrection = false, rolls = false, en_typos = false }\n'
						.. '[private]\nfuture = "retained foreign source"\n'
					Choices.with_file(Config, source, function(path)
						local published = {}
						local engine = require("hotstrings.engine.matcher").new()
						local load = engine.load_mappings
						engine.load_mappings = function(self, mappings)
							local committed = load(self, mappings)
							if committed then published[#published + 1] = mappings end
							return committed
						end
						Config.init(engine, "virtual.toml", nil)
						local _, initial = Config.load_all()
						helpers.assert_eq(initial, true)
						view.set_categories_sections = Config.set_categories_sections
						view.is_group_enabled = Config.is_group_enabled
						view.is_section_enabled = Config.is_section_enabled
						view.is_section_checked = Config.is_section_checked
						with_bulk_error_receipts(function(notices)
							local row = assert(aggregate_row(hotstrings_menu(view), kind))
							local Writer = require("core.text.engine.toml_codec.writer")
							local batch_write, writes = Writer.batch_write, 0
							Writer.batch_write = function()
								writes = writes + 1
								if refusal == "throw" then error("actual writer refusal") end
								if refusal == "nil" then return nil end
								if refusal == "truthy" then return 2 end
								return false
							end
							local called, committed = pcall(row.fn)
							Writer.batch_write = batch_write
							helpers.assert_eq(called, true)
							helpers.assert_eq(committed, false)
							helpers.assert_eq(writes, 1)
							helpers.assert_eq(Choices.read(path), source)
							helpers.assert_eq(Config.is_group_enabled("autocorrection"), false)
							helpers.assert_eq(Config.is_group_enabled(LANGUAGE_CATEGORY), false)
							helpers.assert_eq(#published[#published], 0, "the retained native catalogue remains empty")
							helpers.assert_eq(#notices, 1)
						end)
					end)
				end)
				package.loaded["hotstrings.engine.loader"] = old_loader
				package.loaded["hotstrings.engine.catalogue.config"] = old_config
				if not ok then error(err, 0) end
			end)
		end
	end
end)

--- Runs the actual dynamic preference and rule owners over private native files.
local function with_dynamic_family_owners(body)
	local saved = {}
	for name, value in pairs(package.loaded) do saved[name] = value end
	local path = os.tmpname()
	local personal = path .. ".personal.toml"
	local source = '[hotstrings.dynamic]\nenabled = true\n[private]\nfuture = "independent retained neighbor"\n'
	local function write(file_path, bytes)
		local file = assert(io.open(file_path, "wb"))
		assert(file:write(bytes)); assert(file:close())
	end
	local function read(file_path)
		local file = assert(io.open(file_path, "rb"))
		local bytes = assert(file:read("*a")); assert(file:close()); return bytes
	end
	write(path, source)
	write(personal, '[info]\nphone = "0000000000"\n[letters]\np = "phone"\n')
	local Writer = require("core.text.engine.toml_codec.writer")
	local batch_write = Writer.batch_write
	local Preferences
	local called, failure = pcall(function()
		Preferences = helpers.load_module("hotstrings.engine.matcher.preferences")
		assert(Preferences._set_file_for_test(path))
		package.loaded["hotstrings.engine.dynamic.core"] = nil
		package.loaded["hotstrings.engine.dynamic.prefix_rules"] = nil
		local dynamic = helpers.load_module("hotstrings.engine.dynamic.manager")
		assert(dynamic.init({ personal_info_path = personal, trigger_char = "★" }))
		assert(dynamic.is_enabled() == true)
		body({ dynamic = dynamic, preferences = Preferences, writer = Writer,
			batch_write = batch_write, path = path, source = source, read = read, write = write })
	end)
	Writer.batch_write = batch_write
	if Preferences then Preferences._set_file_for_test(nil) end
	assert(os.remove(path)); assert(os.remove(personal))
	os.remove(path .. ".tmp")
	for name in pairs(package.loaded) do if saved[name] == nil then package.loaded[name] = nil end end
	for name, value in pairs(saved) do package.loaded[name] = value end
	if not called then error(failure, 0) end
end

--- Finds one real rendered family row and retains its actual menu context.
local function dynamic_family_row(dynamic, section)
	local config = fake_config(false, false)
	local seen = { reloads = 0, refreshes = 0 }
	config.reload = function() seen.reloads = seen.reloads + 1; return 0, true end
	local context = { config = config, _version = "9.9.9", dyn_hotstrings = dynamic,
		paused = false, is_paused = function() return false end,
		on_menu_changed = function() seen.refreshes = seen.refreshes + 1 end }
	local builder = helpers.load_module("menu.ui.builder.builder")
	local title = require("core.i18n.engine.i18n").get("category.dynamic_hotstrings")
	local label
	for _, family in ipairs(dynamic.rule_families()) do
		if family.section == section then label = family.label end
	end
	assert(type(label) == "string")
	local found, matches = nil, 0
	local function walk(rows)
		for _, row in ipairs(rows or {}) do
			if type(row.title) == "string" and row.title:sub(1, #title) == title then
				for _, child in ipairs(row.menu or {}) do
					if child.title == label or (type(child.title) == "string"
						and child.title:sub(1, #label + 2) == label .. " (") then
						found, matches = child, matches + 1
					end
				end
			end
			walk(row.menu)
		end
	end
	walk(builder.build(context))
	assert(matches == 1 and type(found.fn) == "function", "one actual actionable family row is required")
	return found, seen, context
end

helpers.describe("dynamic family menu acknowledges its actual owner", function()
	for _, section in ipairs({ "date", "phoneprefixes" }) do
		for _, verdict in ipairs({ "false", "nil", "throw", "truthy" }) do
			helpers.it("dynamic family " .. section .. " preserves source and retries after publisher " .. verdict, function()
				with_dynamic_family_owners(function(owner)
					with_bulk_error_receipts(function(notices)
						local row, seen = dynamic_family_row(owner.dynamic, section)
						local writes = 0
						owner.writer.batch_write = function()
							writes = writes + 1
							if verdict == "throw" then error("controlled dynamic publisher refusal") end
							if verdict == "nil" then return nil end
							if verdict == "truthy" then return 2 end
							return false
						end
						local called, committed = pcall(row.fn)
						owner.writer.batch_write = owner.batch_write
						helpers.assert_eq(called, true)
						helpers.assert_eq(writes, 1)
						helpers.assert_eq(owner.read(owner.path), owner.source)
						helpers.assert_eq(owner.dynamic.is_rule_enabled(nil, section), false)
						helpers.assert_eq(row.checked, false)
						helpers.assert_eq(seen, { reloads = 0, refreshes = 0 })
						helpers.assert_eq(committed, false)
						helpers.assert_eq(#notices, 1)
						helpers.assert_eq(notices[1].keyboard_released, true)
						local retry_called, retry_committed = pcall(row.fn)
						helpers.assert_eq(retry_called, true)
						helpers.assert_eq(retry_committed, true)
						helpers.assert_eq(owner.dynamic.is_rule_enabled(nil, section), true)
						helpers.assert_eq(seen, { reloads = section == "phoneprefixes" and 1 or 0, refreshes = 1 })
						local document = require("core.text.engine.toml_codec").decode(owner.read(owner.path))
						helpers.assert_eq(document.private.future, "independent retained neighbor")
						helpers.assert_true(owner.preferences.refresh())
						helpers.assert_eq(owner.dynamic.is_rule_enabled(nil, section), true, "actual disk reload owns the new choice")
					end)
				end)
			end)
		end
	end

	for _, verdict in ipairs({ "number", "text" }) do
		helpers.it("dynamic family rejects direct truthy owner receipt " .. verdict, function()
			with_dynamic_family_owners(function(owner)
				with_bulk_error_receipts(function(notices)
					local row, seen = dynamic_family_row(owner.dynamic, "phoneprefixes")
					local calls = 0
					owner.dynamic.set_rule_enabled = function()
						calls = calls + 1
						return verdict == "number" and 2 or "ack"
					end
					local called, committed = pcall(row.fn)
					helpers.assert_eq(called, true)
					helpers.assert_eq(calls, 1); helpers.assert_eq(seen, { reloads = 0, refreshes = 0 })
					helpers.assert_eq(committed, false)
					helpers.assert_eq(owner.read(owner.path), owner.source); helpers.assert_eq(#notices, 1)
				end)
			end)
		end)
	end

	helpers.it("dynamic family toggles the current choice instead of the captured checkmark", function()
		with_dynamic_family_owners(function(owner)
			local row, seen = dynamic_family_row(owner.dynamic, "date")
			assert(owner.dynamic.set_rule_enabled("date", true))
			local called, committed = pcall(row.fn)
			helpers.assert_eq(called, true)
			helpers.assert_eq(row.checked, false); helpers.assert_eq(owner.dynamic.is_rule_enabled(nil, "date"), false)
			helpers.assert_eq(committed, true)
			helpers.assert_eq(seen, { reloads = 0, refreshes = 1 })
		end)
	end)

	for _, refusal in ipairs({ "off", "foreign", "missing_setter", "missing_getter", "missing_family", "duplicate_family", "wrong_id", "bad_boolean", "throwing_getter", "reentrant_owner" }) do
		helpers.it("dynamic family retires held delivery after current owner " .. refusal, function()
			with_dynamic_family_owners(function(owner)
				with_bulk_error_receipts(function(notices)
					local row, seen, context = dynamic_family_row(owner.dynamic, "phoneprefixes")
					local native_families = owner.dynamic.rule_families
					if refusal == "off" then owner.dynamic.is_enabled = function() return false end end
					if refusal == "foreign" then context.dyn_hotstrings = {} end
					if refusal == "missing_setter" then owner.dynamic.set_rule_enabled = nil end
					if refusal == "missing_getter" then owner.dynamic.is_rule_enabled = nil end
					if refusal == "throwing_getter" then owner.dynamic.is_rule_enabled = function() error("controlled getter refusal") end end
					if refusal == "reentrant_owner" then
						local native_get = owner.dynamic.is_rule_enabled
						owner.dynamic.is_rule_enabled = function(group, section)
							local result = native_get(group, section)
							context.dyn_hotstrings = {}
							return result
						end
					end
					if refusal == "missing_family" or refusal == "duplicate_family" or refusal == "wrong_id" or refusal == "bad_boolean" then
						owner.dynamic.rule_families = function()
							local rows = native_families()
							for index, family in ipairs(rows) do
								if family.section == "phoneprefixes" then
									if refusal == "missing_family" then table.remove(rows, index) end
									if refusal == "duplicate_family" then rows[#rows + 1] = family end
									if refusal == "wrong_id" then family.id = "foreign_family" end
									if refusal == "bad_boolean" then family.enabled = 2 end
									break
								end
							end
							return rows
						end
					end
					local called, committed = pcall(row.fn)
					helpers.assert_eq(called, true)
					helpers.assert_eq(owner.read(owner.path), owner.source)
					helpers.assert_eq(seen, { reloads = 0, refreshes = 0 })
					helpers.assert_eq(committed, false); helpers.assert_eq(#notices, 1)
				end)
			end)
		end)
	end

	helpers.it("dynamic family validates the live shared declaration before publication", function()
		with_dynamic_family_owners(function(owner)
			with_bulk_error_receipts(function(notices)
				local row, seen = dynamic_family_row(owner.dynamic, "date")
				local Menu = require("menu.engine.manifest_menu")
				local get = Menu.get_dynamic_hotstring_families
				Menu.get_dynamic_hotstring_families = function() return {} end
				local called, committed = pcall(row.fn)
				Menu.get_dynamic_hotstring_families = get
				helpers.assert_eq(called, true)
				helpers.assert_eq(owner.read(owner.path), owner.source)
				helpers.assert_eq(seen, { reloads = 0, refreshes = 0 })
				helpers.assert_eq(committed, false); helpers.assert_eq(#notices, 1)
			end)
		end)
	end)

	helpers.it("dynamic prefix publication remains acknowledged when its later reload refuses", function()
		with_dynamic_family_owners(function(owner)
			local row, seen, context = dynamic_family_row(owner.dynamic, "phoneprefixes")
			context.config.reload = function() seen.reloads = seen.reloads + 1; return 0, false end
			local called, committed = pcall(row.fn)
			helpers.assert_eq(called, true); helpers.assert_eq(committed, true, "this receipt owns preference publication, not the separate prefix catalogue")
			helpers.assert_eq(owner.dynamic.is_rule_enabled(nil, "phoneprefixes"), true)
			helpers.assert_eq(seen, { reloads = 1, refreshes = 1 })
			helpers.assert_true(owner.preferences.refresh()); helpers.assert_eq(owner.dynamic.is_rule_enabled(nil, "phoneprefixes"), true)
		end)
	end)
end)


--- Retains the actual engine and installs a fresh genuine renderer cohort.
local function with_dynamic_section_frame(body)
	with_dynamic_family_owners(function(owner)
		local names = { "menu.engine.manifest_menu", "menu.ui.builder.builder" }
		local saved = {}; for _, name in ipairs(names) do saved[name] = package.loaded[name] end
		local called, detail = xpcall(function()
			local translator = require("core.i18n.engine.i18n")
			local renderer = assert(require("menu.engine.renderer").new({ platform = "linux",
				manifest_path = function() return require("core.fs.engine.paths").shared("menu/_generated/menu_manifest.json") end,
				json_decode = require("core.text.engine.json").decode, i18n = translator, logger = require("core.logger.engine.shim"),
			}))
			package.loaded["menu.engine.manifest_menu"] = renderer
			local root = renderer.get_root()
			assert(type(root) == "table" and type(root.hotstrings_parameter_boundary) == "table")
			body({ root = root, owner = owner, build = function()
				local rows = hotstrings_menu(fake_config(false, false), owner.dynamic)
				return row_for(rows, "category.dynamic_hotstrings")
			end })
		end, debug.traceback)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		if not called then error(detail, 0) end
	end)
end

helpers.describe("dynamic families consume the genuine shared boundaries", function()
	helpers.it("retains both old boundary positions and inert native delivery", function()
		with_dynamic_section_frame(function(f)
			local category = assert(f.build())
			local children = assert(category.menu)
			helpers.assert_eq(children[4].title, require("core.i18n.engine.i18n").get("menu.shortcuts.edit_personal_info"))
			for _, index in ipairs({ 5, 12 }) do
				helpers.assert_eq(children[index].title, "-", "the independent old family order fixes this boundary")
				helpers.assert_nil(children[index].fn); helpers.assert_nil(children[index].menu)
			end
			helpers.assert_type(children[6].fn, "function", "the date owner remains actionable")
			helpers.assert_type(children[13].fn, "function", "the personal-info family retains its native owner")
			helpers.assert_eq(f.owner.read(f.owner.path), f.owner.source, "rendering preserves exact preferences")
		end)
	end)
	for _, damage in ipairs({ "absent", "empty", "duplicate", "label" }) do
		helpers.it("withdraws only dynamic construction after " .. damage .. " boundary and recovers", function()
			with_dynamic_section_frame(function(f)
				assert(f.build(), "the genuine category must exist before withdrawal")
				local saved = f.root.hotstrings_parameter_boundary
				local called, detail = xpcall(function()
					if damage == "absent" then f.root.hotstrings_parameter_boundary = nil
					elseif damage == "empty" then f.root.hotstrings_parameter_boundary = {}
					elseif damage == "duplicate" then f.root.hotstrings_parameter_boundary = { { type = "---" }, { type = "---" } }
					else f.root.hotstrings_parameter_boundary = { { type = "label", i18n = "common.cancel" } } end
					helpers.assert_nil(f.build(), "a malformed shared boundary cannot be replaced by native separators")
					helpers.assert_eq(f.owner.read(f.owner.path), f.owner.source, "refused presentation cannot write preferences")
				end, debug.traceback)
				f.root.hotstrings_parameter_boundary = saved
				if not called then error(detail, 0) end
				helpers.assert_type(f.build(), "table", "restoring the genuine shared declaration recovers construction")
			end)
		end)
	end
end)


--- True when a chunk source is the file require loads for a module name, so
--- the check follows the module wherever the structure steps move it.
--- @param source string debug.getinfo(...).source of a function.
--- @param module_name string Dotted module name.
--- @return boolean
local function is_module_file(source, module_name)
	local file = assert(helpers.driver_module_path(module_name), "driver module required: " .. module_name)
	local tail = file:sub(#helpers.driver_root() + 1)
	return source:sub(-#tail) == tail
end

--- Retains the real dynamic engine, manifest binding and genuine Hotstrings constructor/category subtree.
local function with_personal_info_leaf(body)
	with_dynamic_family_owners(function(owner)
		local translator = require("core.i18n.engine.i18n")
		package.loaded["menu.engine.manifest_menu"] = nil
		local renderer = assert(require("menu.engine.manifest_menu"))
		local builder = helpers.load_module("menu.ui.builder.builder")
		-- Receive the real Hotstrings parent only: a withdrawn template must not
		-- dispatch unrelated full-tray producers before the leaf assertions.
		local get_upvalue = assert(debug.getupvalue)
		local source = debug.getinfo(builder.build, "S").source
		assert(is_module_file(source, "menu.ui.builder.builder"), "actual native builder file required")
		local build_hotstrings, matches = nil, 0
		for index = 1, math.huge do
			local name, value = get_upvalue(builder.build, index)
			if name == nil then break end
			if name == "_build_hotstrings" then build_hotstrings, matches = value, matches + 1 end
		end
		assert(matches == 1 and type(build_hotstrings) == "function", "unique original native Hotstrings constructor required")
		-- The root binds the constructor from its own module.
		assert(rawequal(build_hotstrings, require("hotstrings.ui.menu.hotstrings").build),
			"constructor must be the one the actual builder binds")
		assert(is_module_file(debug.getinfo(build_hotstrings, "S").source, "hotstrings.ui.menu.hotstrings"),
			"constructor must belong to the actual Hotstrings module")
		local opened = {}
		local config, changes = fake_config(false, false)
		local ctx = { config = config, _version = "9.9.9", dyn_hotstrings = owner.dynamic,
			paused = false, is_paused = function() return false end,
			webview = { show = function(name) opened[#opened + 1] = name end },
			on_toggle_pause = function() error("editor leaf never toggles capture") end }
		body({ renderer = renderer, root = renderer.get_root(), context = ctx, owner = owner,
			opened = opened, changes = changes, build = function()
				assert(rawequal(debug.getupvalue, get_upvalue), "actual upvalue reader must remain owned")
				local parent = assert(build_hotstrings(ctx), "actual retained native Hotstrings parent required")
				local title = translator.get("menu.hotstrings.title")
				assert(type(parent.label) == "string" and parent.label:sub(1, #title) == title,
					"genuine declared parent caption required")
				return row_for(parent.submenu, "category.dynamic_hotstrings")
			end })
	end)
end

helpers.describe("personal-info editor original declared leaf (Linux)", function()
	helpers.it("personal-info Linux leaf: retains original callback, native delivery and family order", function()
		with_personal_info_leaf(function(f)
			local template, supplied = f.renderer.template_rows, nil
			local called, detail = xpcall(function()
				f.renderer.template_rows = function(key, ...)
					local rows = template(key, ...)
					if key == "personal_info_editor_frame" then supplied = rows end
					return rows
				end
				local category = assert(f.build())
				local command = assert(row_for(category.menu, "menu.shortcuts.edit_personal_info"))
				helpers.assert_true(rawequal(command, category.menu[4]), "original control/editor/boundary order remains")
				helpers.assert_eq(category.menu[5].title, "-")
				helpers.assert_true(rawequal(command.fn, supplied[1].action), "actual provider callback reaches native delivery")
				helpers.assert_nil(command.checked); helpers.assert_nil(command.disabled); helpers.assert_nil(command.menu)
				helpers.assert_eq(f.opened, {})
				command.fn(); helpers.assert_eq(f.opened, { "personal_info_editor" })
				f.context.webview = nil
				local ok = pcall(command.fn); helpers.assert_eq(ok, true, "original missing-webview refusal remains contained")
				helpers.assert_eq(f.opened, { "personal_info_editor" })
				helpers.assert_eq(f.changes, { set_categories_sections = {}, scoped = {}, toggled = {} })
				helpers.assert_eq(f.owner.read(f.owner.path), f.owner.source, "editor presentation and click do not write preference neighbors")
			end, debug.traceback)
			f.renderer.template_rows = template
			if not called then error(detail, 0) end
		end)
	end)

	helpers.it("personal-info Linux leaf: refuses a held callback after source withdrawal and accepts exact repair", function()
		with_personal_info_leaf(function(f)
			local command = assert(row_for(assert(f.build()).menu, "menu.shortcuts.edit_personal_info"))
			local source = assert(f.root.personal_info_editor_frame)
			local called, detail = xpcall(function()
				f.root.personal_info_editor_frame = nil
				helpers.assert_eq(command.fn(), false)
				local category = assert(f.build())
				helpers.assert_nil(row_for(category.menu, "menu.shortcuts.edit_personal_info"))
				helpers.assert_eq(f.opened, {})
				helpers.assert_eq(f.owner.read(f.owner.path), f.owner.source)
			end, debug.traceback)
			f.root.personal_info_editor_frame = source
			if not called then error(detail, 0) end
			command.fn(); helpers.assert_eq(f.opened, { "personal_info_editor" })
		end)
	end)

	for _, damage in ipairs({ "array", "record", "platform", "template" }) do
		helpers.it("personal-info Linux leaf: refuses actual-template withdrawal " .. damage .. " and repairs", function()
			with_personal_info_leaf(function(f)
				local template, source = f.renderer.template_rows, assert(f.root.personal_info_editor_frame)
				local declaration, platforms = source[1], source[1].platforms
				local caption, platform = declaration.i18n, platforms[1]
				local called, detail = xpcall(function()
					f.renderer.template_rows = function(key, ...)
						local rows = template(key, ...)
						if key == "personal_info_editor_frame" then
							if damage == "array" then f.root.personal_info_editor_frame = nil
							elseif damage == "record" then declaration.i18n = "common.cancel"
							elseif damage == "platform" then platforms[1] = "ahk"
							else f.renderer.template_rows = nil end
						end
						return rows
					end
					local category = assert(f.build())
					helpers.assert_nil(row_for(category.menu, "menu.shortcuts.edit_personal_info"))
					helpers.assert_eq(f.opened, {})
					helpers.assert_eq(f.owner.read(f.owner.path), f.owner.source)
				end, debug.traceback)
				f.renderer.template_rows, f.root.personal_info_editor_frame = template, source
				declaration.i18n, platforms[1] = caption, platform
				if not called then error(detail, 0) end
				helpers.assert_type(row_for(assert(f.build()).menu, "menu.shortcuts.edit_personal_info").fn,
					"function", "actual descriptor repair restores genuine projection")
			end)
		end)
	end
end)


helpers.describe("hotstring sections keep the catalogue order", function()
	--- Whether any row of `rows` opens a submenu that lists `title`: the shape the
	--- retired section-order control had (one child per section to move).
	--- @param rows table
	--- @param title string
	--- @return boolean
	local function nested_listing(rows, title)
		for _, row in ipairs(rows or {}) do
			for _, child in ipairs(type(row.menu) == "table" and row.menu or {}) do
				if child.title == title then return true end
			end
		end
		return false
	end

	--- Index of the row titled `title` in `rows`.
	--- @param rows table
	--- @param title string
	--- @return number|nil
	local function index_of(rows, title)
		for index, row in ipairs(rows or {}) do if row.title == title then return index end end
		return nil
	end

	helpers.it("retired-section-order: a stale override neither reorders nor adds a submenu, and nothing is written", function()
		local preferences = require("hotstrings.engine.matcher.preferences")
		helpers.assert_nil(rawget(preferences, "section_order_snapshot"), "preferences no longer read a section order")
		helpers.assert_nil(rawget(preferences, "set_section_order"), "preferences no longer write a section order")
		local stale = '[hotstrings.order_overrides]\nautocorrection = ["second", "-", "first"]\ndynamichotstrings = ["tags", "dates"]\n'
		local path = os.tmpname()
		local file = assert(io.open(path, "wb")); file:write(stale); file:close()
		local ok, detail = xpcall(function()
			preferences._set_file_for_test(path)
			local marked = {}
			preferences.mark_config_reads(require("core.text.engine.toml_codec").decode(stale), function(...)
				marked[#marked + 1] = table.concat({ ... }, ".")
			end)
			helpers.assert_eq(marked, {}, "a stale order is not claimed as a read leaf, so the cleanup offers it")

			local config = fake_config(true, true)
			local get_category = config.get_category
			config.get_category = function(id)
				local category = get_category(id)
				if id == "autocorrection" then category.sections_order = { "first", "-", "second" } end
				return category
			end
			local menu = assert(hotstrings_menu(config))
			local category = assert(row_for(menu, "category.autocorrection") or row_for(menu, "autocorrection"))
			local first = assert(index_of(category.menu, "first (1)"), "the first section is drawn")
			helpers.assert_eq(category.menu[first + 1].title, "-", "the declared boundary stays in place")
			helpers.assert_eq(category.menu[first + 2].title, "second (2)", "the catalogue order wins over the stale override")
			helpers.assert_eq(nested_listing(category.menu, "first (1)"), false, "no submenu lists the sections to move")

			local dynamic = assert(row_for(menu, "category.dynamic_hotstrings"))
			local dates = assert(index_of(dynamic.menu, "Dates"), "the dates family is drawn")
			helpers.assert_eq(dynamic.menu[dates + 1].title, "Tags", "families keep the manager's order")
			helpers.assert_eq(nested_listing(dynamic.menu, "Dates"), false, "no submenu lists the families to move")

			local written = assert(io.open(path, "rb")); local content = written:read("*a"); written:close()
			helpers.assert_eq(content, stale, "building the menu writes nothing")
		end, debug.traceback)
		preferences._set_file_for_test(nil)
		os.remove(path)
		assert(ok, detail)
	end)
end)
