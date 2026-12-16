--- tests/unit/menu/hotstrings/test_extension_hotstrings.lua

--- ==============================================================================
--- MODULE: Hotstrings Menu — Extension Submenus (Linux)
--- DESCRIPTION:
--- The Hotstrings menu lists the hotstrings an extension brings under one
--- « Hotstrings <extension> » submenu in its extensions section. The Ergopti
--- layout extension binds SFB reduction and rolls there, under their historical
--- ids, instead of a « Disposition Ergopti » section of their own; without the
--- extension they are not listed.
--- ==============================================================================

local helpers = require("tests.helpers")
local manifest_file = assert(io.open(helpers.driver_root() .. "/../../../" .. require("core.text.engine.repo_paths").ids["layouts.registry"] .. "/ergopti/manifest.toml", "r"))
local shipped = require("core.text.engine.toml_codec.codec").decode(assert(manifest_file:read("*a"))).extension
assert(manifest_file:close())

--- Reads one menus corpus of _shared/tests/corpus/menus/.
--- @param name string The corpus file stem.
--- @return table corpus
local function read_corpus(name)
	local file = assert(io.open(require("core.fs.engine.paths").shared("tests/corpus/menus/" .. name .. ".json"), "rb"))
	local text = assert(file:read("*a"))
	assert(file:close())
	return assert(require("core.text.engine.json").decode(text))
end

--- A hotstrings config double whose loaded categories name their extension.
--- @param with_ergopti boolean Whether the Ergopti extension supplied its categories.
--- @return table
local function fake_config(with_ergopti)
	local ergopti = { id = shipped.id, name = shipped.name }
	local categories = {
		magickey = { id = "magickey", count = 3, sections_order = { "symbols" },
			sections = { symbols = { count = 3, description = "Symbols" } } },
	}
	if with_ergopti then
		categories.magickey.count = 17
		categories.magickey.sections_order = { "repeat_corrections", "symbols" }
		categories.magickey.sections.repeat_corrections = { count = 14, extension = ergopti,
			description = "Repeat corrections" }
		categories.sfbsreduction = { id = "sfbsreduction", count = 5, extension = ergopti,
			description = { en = "SFB reduction", fr = "SFB reduction" },
			sections_order = { "comma" }, sections = { comma = { count = 5, description = "Comma" } } }
		categories.rolls = { id = "rolls", count = 7, extension = ergopti,
			sections_order = { "hc" }, sections = { hc = { count = 7, description = "Rolls" } } }
	end
	return {
		get_groups = function()
			local out = { "magickey" }
			if with_ergopti then out[#out + 1] = "rolls"; out[#out + 1] = "sfbsreduction" end
			return out
		end,
		-- Every category is on, so is the Hotstrings switch (category-off rule).
		any_enabled = function() return true end,
		is_group_enabled = function() return true end,
		toggle_group = function() end,
		enable_all = function() end,
		disable_all = function() end,
		is_section_enabled = function() return true end,
		get_category = function(id) return categories[id] end,
		get_categories = function() return categories end,
		language_packs = function() return {} end,
		resolve = function() return { delay = 0.75, color = "#1e88e5", has_override = false } end,
		get_base_delay = function() return 0.75 end,
		has_base_delay_override = function() return false end,
	}
end

--- Every row title of a built tree, depth first.
--- @param items table
--- @param out table|nil
--- @return table
local function titles(items, out)
	out = out or {}
	for _, item in ipairs(items or {}) do
		if type(item.title) == "string" then out[#out + 1] = item end
		if type(item.menu) == "table" then titles(item.menu, out) end
	end
	return out
end

--- The first row whose title starts with `prefix`.
--- @param items table
--- @param prefix string
--- @return table|nil
local function row_starting(items, prefix)
	for _, row in ipairs(titles(items)) do
		if row.title:sub(1, #prefix) == prefix then return row end
	end
	return nil
end

helpers.describe("Hotstrings menu (linux): extension submenus", function()
	helpers.it("(ergopti-hotstrings-ext) lists SFB reduction and rolls in a Hotstrings Ergopti submenu", function()
		local mb = helpers.load_module("menu.ui.builder.builder")
		local i18n = require("core.i18n.engine.i18n")
		local label = string.format(i18n.get("menu.extensions.hotstrings_of"), "Ergopti+")
		local row = row_starting(mb.build({ config = fake_config(true), _version = "9.9.9" }), label)
		helpers.assert_true(row ~= nil, "the « " .. label .. " » submenu must be drawn")
		local inside = {}
		for _, child in ipairs(row.menu or {}) do inside[#inside + 1] = child.title end
		local text = table.concat(inside, "|")
		-- The rows are the categories' own submenus, labelled by their category.
		helpers.assert_true(text:find(" (7)", 1, true) ~= nil, "rolls: " .. text)
		helpers.assert_true(text:find(" (5)", 1, true) ~= nil, "SFB reduction: " .. text)
		helpers.assert_true(text:find("Repeat corrections (14)", 1, true) ~= nil, "repeat corrections: " .. text)
		-- The menu manifest's order, which Windows walks too and every driver
		-- listed before the move, although rolls loads first here.
		helpers.assert_true(text:find(" (5)", 1, true) < text:find(" (7)", 1, true),
			"SFB reduction comes before rolls: " .. text)
	end)

	helpers.it("(ergopti-hotstrings-ext) takes the repeat corrections out of the magic key submenu", function()
		local mb = helpers.load_module("menu.ui.builder.builder")
		local built = mb.build({ config = fake_config(true), _version = "9.9.9" })
		local label = string.format(require("core.i18n.engine.i18n").get("menu.extensions.hotstrings_of"), "Ergopti+")
		local seen = 0
		for _, row in ipairs(titles(built)) do
			if row.title:find("Repeat corrections", 1, true) then seen = seen + 1 end
		end
		helpers.assert_eq(seen, 1, "the section is drawn once, in the Ergopti submenu")
		helpers.assert_true(row_starting(built, label) ~= nil)
		local symbols = row_starting(built, "Symbols (3)")
		helpers.assert_true(symbols ~= nil, "the magic key keeps its own sections")
	end)

	helpers.it("(ergopti-hotstrings-ext) draws no Ergopti submenu when the extension is not installed", function()
		local mb = helpers.load_module("menu.ui.builder.builder")
		local i18n = require("core.i18n.engine.i18n")
		local label = string.format(i18n.get("menu.extensions.hotstrings_of"), "Ergopti+")
		local row = row_starting(mb.build({ config = fake_config(false), _version = "9.9.9" }), label)
		helpers.assert_eq(row == nil, read_corpus("hotstring_extension_frames").linux_without_extensions_returns_nil)
	end)
end)


-- Capture only the fixture's actual renderer/consumer cohort and restore exact owners.
local function with_extension_frame(body, paused)
	local names = { "menu.engine.manifest_menu", "menu.ui.builder.builder" }
	local saved = {}; for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	local ok, err = pcall(function()
		local translator = require("core.i18n.engine.i18n")
		local renderer = assert(require("menu.engine.renderer").new({ platform = "linux",
			manifest_path = function() return require("core.fs.engine.paths").shared("menu/data/menu_manifest.json") end,
			json_decode = require("core.text.engine.json").decode, i18n = translator, logger = require("core.logger.engine.shim"),
		}))
		package.loaded["menu.engine.manifest_menu"] = renderer
		local owner = helpers.load_module("menu.ui.builder.builder")
		local context = { config = fake_config(true), paused = paused == true, _version = "9.9.9" }
		context.is_paused = function() return context.paused end
		local label = string.format(translator.get("menu.extensions.hotstrings_of"), "Ergopti+")
		body({ root = renderer.get_root(), translator = translator, context = context,
			build = function() return row_starting(owner.build(context), label) end })
	end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

helpers.describe("complete installed extension shared frames (Linux)", function()
	helpers.it("retains the full command, category and bound-section order", function()
		-- The Linux order of _shared/tests/corpus/menus/hotstring_extension_frames.json.
		-- The corpus writes the native rows in English: a category row is its
		-- translated name, so the whole frame is drawn in that locale.
		local corpus = read_corpus("hotstring_extension_frames")
		local bulk = { enable = corpus.captions.extension_enable_all, disable = corpus.captions.extension_disable_all }
		-- An earlier module can leave the cached i18n and locale modules out of
		-- step (run after tests.unit.core.i18n.test_persistence, the frame drew
		-- in French while the expectation read English). The frame gets one fresh i18n, locale and
		-- core, restored afterwards. i18n settles its own locale on first
		-- use; settle it first, so the build cannot switch the frame back.
		local owners = { "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core" }
		local cached = {}
		for _, name in ipairs(owners) do cached[name] = package.loaded[name]; package.loaded[name] = nil end
		require("core.i18n.engine.i18n").init()
		local Locale = require("core.i18n.engine.locale")
		Locale.set_locale("en")
		local ok, err = pcall(with_extension_frame, function(f)
			local rows = assert(f.build()).menu
			local titles, expected = {}, {}
			for index, row in ipairs(rows) do titles[index] = row.title end
			for index, entry in ipairs(corpus.native_order.linux) do
				if bulk[entry] then expected[index] = Locale.get(bulk[entry])
				elseif entry == "separator" then expected[index] = "-"
				else expected[index] = entry end
			end
			helpers.assert_eq(titles, expected)
			helpers.assert_eq(rows[#rows].checked, true)
			local writes = 0
			f.context.config.set_extension_sections_enabled = function() writes = writes + 1; return true end
			-- A pause stops typing, not configuration (EDD-1, edd1-paused-writes).
			f.context.paused = true
			helpers.assert_true(rows[1].fn()); helpers.assert_true(rows[2].fn())
			helpers.assert_eq(writes, 2)
		end)
		for _, name in ipairs(owners) do package.loaded[name] = cached[name] end
		if not ok then error(err, 0) end
	end)
	helpers.it("keeps the extension children in a paused tray (edd1-paused-writes)", function()
		with_extension_frame(function(f)
			helpers.assert_type(f.build(), "table")
		end, true)
	end)
	for _, section in ipairs({ "hotstring_extension_bulk_controls", "hotstring_extension_content_frame", "hotstrings_parameter_boundary" }) do
		helpers.it("withdraws and repairs missing " .. section .. " in the real installed provider", function()
			with_extension_frame(function(f)
				local saved = f.root[section]; f.root[section] = nil
				helpers.assert_eq(f.build(), nil)
				f.root[section] = saved
				helpers.assert_type(f.build(), "table")
			end)
		end)
	end
	helpers.it("refuses an unbound child slot and restores the current declaration", function()
		with_extension_frame(function(f)
			local row = f.root.hotstring_extension_content_frame[5]
			local saved = row.id; row.id = "foreign_extension_bound_rows"
			helpers.assert_eq(f.build(), nil)
			row.id = saved
			helpers.assert_type(f.build(), "table")
		end)
	end)
	helpers.it("reads both declared bulk captions through the authentic native provider", function()
		with_extension_frame(function(f)
			f.root.hotstring_extension_bulk_controls[2].i18n = "button.ok"
			f.root.hotstring_extension_bulk_controls[3].i18n = "button.cancel"
			local rows = assert(f.build()).menu
			helpers.assert_eq(rows[1].title, f.translator.get("button.ok"))
			helpers.assert_eq(rows[2].title, f.translator.get("button.cancel"))
		end)
	end)
	helpers.it("restores the genuine Linux cohort after a raised provider scenario", function()
		local names = { "menu.engine.manifest_menu", "menu.ui.builder.builder" }
		local before = {}; for _, name in ipairs(names) do before[name] = package.loaded[name] end
		local ok, err = pcall(function()
			with_extension_frame(function(f) assert(f.build()); error("extension frame scenario sentinel", 0) end)
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("extension frame scenario sentinel", 1, true) ~= nil)
		for _, name in ipairs(names) do helpers.assert_true(rawequal(package.loaded[name], before[name]), name) end
	end)
end)


-- The standard-category empty marker is inert presentation owned by its live list.
local function read_standard_empty_json(path)
	local file = assert(io.open(path, "rb"))
	local value = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	return value
end

local StandardEmptyCorpus = read_standard_empty_json(require("core.fs.engine.paths").shared("tests/corpus/menus/linux_standard_category_empty_status.json"))

--- Observes the real registered provider while forwarding the full public build.
--- @param callback function Receives native build, captured data and genuine binding.
local function with_standard_empty(callback, locale)
	local old_builder = package.loaded["menu.ui.builder.builder"]
	local binding = require("menu.engine.manifest_menu")
	local i18n = require("core.i18n.engine.i18n")
	local old_build, old_status, old_get, old_locale = binding.build, binding.status_rows, i18n.get, i18n.get_locale
	local owner
	for _, row in ipairs(binding.get_array(StandardEmptyCorpus.section)) do
		if row.id == StandardEmptyCorpus.provider then
			helpers.assert_nil(owner, "the standard provider must have one actual declaration")
			owner = row
		end
	end
	assert(owner, "the real standard-category list declaration is required")
	local old_statuses = owner.status_rows
	local state = { loaded = false, data = nil, delivered = nil, writes = {} }
	local categories = {
		magickey = { id = "magickey", description = { en = "Native magic" }, count = 3, sections_order = {}, sections = {} },
		autocorrection = { id = "autocorrection", description = { en = "Native corrections" }, count = 2, sections_order = {}, sections = {} },
	}
	local config = {
		get_groups = function() return state.loaded and { "magickey", "autocorrection" } or {} end,
		get_categories = function() return state.loaded and categories or {} end,
		get_category = function(id) return state.loaded and categories[id] or nil end,
		active_count = function(id) return categories[id] and categories[id].count or 0 end,
		is_group_enabled = function() return true end,
		is_section_enabled = function() return true end,
		any_enabled = function() return state.loaded end,
		language_packs = function() return {} end,
		resolve = function() return { delay = 0.75, color = "#1e88e5", has_override = false } end,
		get_base_delay = function() return 0.75 end,
		has_base_delay_override = function() return false end,
		set_category_scope_enabled = function(ids, enabled)
			state.writes[#state.writes + 1] = { ids = ids, enabled = enabled }
			return true
		end,
	}
	local ok, detail = xpcall(function()
		local catalogue = read_standard_empty_json(require("core.fs.engine.paths").shared("core/i18n/data/locales/" .. (locale or "en") .. ".json"))
		i18n.get = function(key) return catalogue[key] or key end
		i18n.get_locale = function() return locale or "en" end
		binding.build = function(key, category, dynamic, builders, ctx, providers)
			if key == StandardEmptyCorpus.section then
				local provider = assert(providers[StandardEmptyCorpus.provider], "actual standard provider registered")
				providers[StandardEmptyCorpus.provider] = function(...)
					state.data = provider(...)
					return state.data
				end
			end
			local rows = old_build(key, category, dynamic, builders, ctx, providers)
			if key == StandardEmptyCorpus.section then state.delivered = rows end
			return rows
		end
		local module = helpers.load_module("menu.ui.builder.builder")
		local function build()
			state.data, state.delivered = nil, nil
			local items = module.build({ config = config, _version = "9.9.9" })
			local title = i18n.get("menu.hotstrings.title")
			for _, row in ipairs(items or {}) do
				if type(row.title) == "string" and row.title:sub(1, #title) == title then
					helpers.assert_true(rawequal(row.menu, state.delivered), "real full tray publishes the completed Hotstrings menu")
					helpers.assert_type(state.data, "table", "actual list provider was consumed")
					local first, last
					for index, child in ipairs(row.menu) do
						if child.title == i18n.section("menu.hotstrings.header_common") then
							helpers.assert_nil(first, "one actual common-category header")
							first = index
						elseif child.title == i18n.section("menu.hotstrings.header_languages") then
							helpers.assert_nil(last, "one actual language header")
							last = index
						end
					end
					helpers.assert_not_nil(first); helpers.assert_not_nil(last)
					helpers.assert_true(first < last, "actual provider publication stays in its declared block")
					local standard = {}
					for index = first + 1, last - 1 do
						if row.menu[index].title ~= "-" then standard[#standard + 1] = row.menu[index] end
					end
					return standard
				end
			end
			error("the actual public builder must publish Hotstrings")
		end
		callback(build, state, binding, owner, catalogue)
	end, debug.traceback)
	owner.status_rows = old_statuses
	binding.build, binding.status_rows, i18n.get, i18n.get_locale = old_build, old_status, old_get, old_locale
	package.loaded["menu.ui.builder.builder"] = old_builder
	if not ok then error(detail, 0) end
end

local function count_standard_empty(rows, caption)
	local count = 0
	for _, row in ipairs(rows or {}) do
		if row.title == caption then
			count = count + 1
			helpers.assert_eq(row.disabled, true)
			helpers.assert_nil(row.fn)
			helpers.assert_nil(row.menu)
		end
	end
	return count
end

helpers.describe("shared Linux standard-category empty status", function()
	for locale, expected in pairs(StandardEmptyCorpus.captions) do
		helpers.it("(standard-category-empty-status) retains the native inert caption in " .. locale, function()
			with_standard_empty(function(build, state, _, owner, catalogue)
				helpers.assert_eq(catalogue[StandardEmptyCorpus.row.i18n], expected)
				helpers.assert_eq(owner.status_rows[StandardEmptyCorpus.status], { StandardEmptyCorpus.row })
				local rows = build()
				helpers.assert_eq(state.data, { { label = expected, disabled = true } })
				helpers.assert_eq(count_standard_empty(rows, expected), 1)
				helpers.assert_eq(#state.writes, 0)
			end, locale)
		end)
	end

	helpers.it("(standard-category-empty-status) consumes a changed shared caption through the actual provider", function()
		with_standard_empty(function(build, state, _, owner, catalogue)
			local replacement = "menu.layout.no_bundle"
			owner.status_rows = { [StandardEmptyCorpus.status] = { { type = "label", i18n = replacement } } }
			local rows = build()
			helpers.assert_eq(state.data, { { label = catalogue[replacement], disabled = true } })
			helpers.assert_eq(count_standard_empty(rows, catalogue[replacement]), 1)
			helpers.assert_eq(count_standard_empty(rows, StandardEmptyCorpus.captions.en), 0)
			helpers.assert_eq(#state.writes, 0)
		end)
	end)

	for _, invalid in ipairs({ "missing_status", "missing_statuses", "empty", "command", "effectful_label" }) do
		helpers.it("(standard-category-empty-status) refuses inert publication after " .. invalid, function()
			with_standard_empty(function(build, state, _, owner)
				helpers.assert_eq(count_standard_empty(build(), StandardEmptyCorpus.captions.en), 1)
				local bad = {
					empty = {}, command = { { type = "command", id = "foreign", i18n = StandardEmptyCorpus.row.i18n } },
					effectful_label = { { type = "label", i18n = StandardEmptyCorpus.row.i18n, action = function() state.writes[#state.writes + 1] = "forbidden" end } },
				}
				if invalid == "missing_statuses" then owner.status_rows = nil
				else owner.status_rows = { [StandardEmptyCorpus.status] = bad[invalid] } end
				local rows = build()
				helpers.assert_eq(state.data, {})
				helpers.assert_eq(count_standard_empty(rows, StandardEmptyCorpus.captions.en), 0)
				helpers.assert_eq(#state.writes, 0)
			end)
		end)
	end

	helpers.it("(standard-category-empty-status) refuses an unavailable status port without native fallback", function()
		with_standard_empty(function(build, state, binding)
			helpers.assert_eq(count_standard_empty(build(), StandardEmptyCorpus.captions.en), 1)
			binding.status_rows = nil
			helpers.assert_eq(count_standard_empty(build(), StandardEmptyCorpus.captions.en), 0)
			helpers.assert_eq(state.data, {})
			helpers.assert_eq(#state.writes, 0)
		end)
	end)

	helpers.it("(standard-category-empty-status) preserves loaded order, ticks and genuine category callbacks", function()
		with_standard_empty(function(build, state, _, owner)
			state.loaded = true
			owner.status_rows = nil
			local rows = build()
			helpers.assert_eq(#state.data, 2)
			helpers.assert_eq(state.data[1].label, "Native magic (3)")
			helpers.assert_eq(state.data[2].label, "Native corrections (2)")
			local first, second
			for index, row in ipairs(rows) do
				if row.title == "Native magic (3)" then first = index end
				if row.title == "Native corrections (2)" then second = index end
			end
			helpers.assert_not_nil(first); helpers.assert_eq(second, first + 1)
			for index, position in ipairs({ first, second }) do
				local native, data = rows[position], state.data[index]
				helpers.assert_eq(native.checked, true)
				helpers.assert_true(rawequal(native.menu, data.submenu))
				helpers.assert_eq(native.menu[1].fn(), true)
				helpers.assert_eq(native.menu[2].fn(), true)
			end
			helpers.assert_eq(state.writes, {
				{ ids = { "magickey" }, enabled = true }, { ids = { "magickey" }, enabled = false },
				{ ids = { "autocorrection" }, enabled = true }, { ids = { "autocorrection" }, enabled = false },
			})
			helpers.assert_eq(count_standard_empty(rows, StandardEmptyCorpus.captions.en), 0)
		end)
	end)
end)


-- Independent caption oracle comes from the original native marker's 21 locale files.
local ExtensionEmptyCorpus = read_standard_empty_json(require("core.fs.engine.paths").shared("tests/corpus/menus/linux_extension_empty_status.json"))

local function with_extension_empty(callback, locale)
	local old_builder = package.loaded["menu.ui.builder.builder"]
	local binding, i18n = require("menu.engine.manifest_menu"), require("core.i18n.engine.i18n")
	local old_build, old_status, old_get, old_locale = binding.build, binding.status_rows, i18n.get, i18n.get_locale
	local owner
	for _, row in ipairs(binding.get_array(ExtensionEmptyCorpus.section)) do
		if row.id == ExtensionEmptyCorpus.provider then
			helpers.assert_nil(owner, "one actual extension provider declaration")
			owner = row
		end
	end
	assert(owner, "actual extension list required")
	local old_statuses = owner.status_rows
	local state = { loaded = false, data = nil, delivered = nil, writes = {} }
	local ok, detail = xpcall(function()
		local catalogue = read_standard_empty_json(require("core.fs.engine.paths").shared("core/i18n/data/locales/" .. (locale or "en") .. ".json"))
		i18n.get = function(key) return catalogue[key] or key end
		i18n.get_locale = function() return locale or "en" end
		binding.build = function(key, category, dynamic, builders, ctx, providers)
			if key == ExtensionEmptyCorpus.section then
				local provider = assert(providers[ExtensionEmptyCorpus.provider], "actual extension handler registered")
				providers[ExtensionEmptyCorpus.provider] = function(...)
					state.data = provider(...)
					return state.data
				end
			end
			local rows = old_build(key, category, dynamic, builders, ctx, providers)
			if key == ExtensionEmptyCorpus.section then state.delivered = rows end
			return rows
		end
		local module = helpers.load_module("menu.ui.builder.builder")
		local function build()
			state.data, state.delivered = nil, nil
			local config = fake_config(state.loaded)
			config.set_extension_sections_enabled = function(packs, sections, enabled)
				state.writes[#state.writes + 1] = { packs = packs, sections = sections, enabled = enabled }
				return true
			end
			local items = module.build({ config = config, _version = "9.9.9" })
			local title = i18n.get("menu.hotstrings.title")
			for _, row in ipairs(items or {}) do
				if type(row.title) == "string" and row.title:sub(1, #title) == title then
					helpers.assert_true(rawequal(row.menu, state.delivered), "completed Hotstrings rows reach the genuine public tray")
					helpers.assert_type(state.data, "table", "actual extension handler returned its rows")
					return row.menu
				end
			end
			error("the public tray must publish Hotstrings")
		end
		callback(build, state, binding, owner, catalogue)
	end, debug.traceback)
	owner.status_rows = old_statuses
	binding.build, binding.status_rows, i18n.get, i18n.get_locale = old_build, old_status, old_get, old_locale
	package.loaded["menu.ui.builder.builder"] = old_builder
	if not ok then error(detail, 0) end
end

local function count_extension_empty(rows, caption)
	local count = 0
	for _, row in ipairs(rows or {}) do
		if row.title == caption then
			count = count + 1
			helpers.assert_eq(row.disabled, true)
			helpers.assert_nil(row.fn)
			helpers.assert_nil(row.menu)
			helpers.assert_nil(row.checked)
		end
	end
	return count
end

helpers.describe("shared Linux empty extension status", function()
	for locale, expected in pairs(ExtensionEmptyCorpus.captions) do
		helpers.it("(extension-empty-status) returns and publishes the original inert caption in " .. locale, function()
			with_extension_empty(function(build, state, _, owner, catalogue)
				helpers.assert_eq(catalogue[ExtensionEmptyCorpus.row.i18n], expected)
				helpers.assert_eq(owner.status_rows[ExtensionEmptyCorpus.status], { ExtensionEmptyCorpus.row })
				local rows = build()
				helpers.assert_eq(state.data, { { label = expected, disabled = true } })
				helpers.assert_eq(count_extension_empty(rows, expected), 1)
				local header
				for index, row in ipairs(rows) do
					if row.title == require("core.i18n.engine.i18n").section("menu.extensions.header") then header = index end
				end
				helpers.assert_not_nil(header)
				helpers.assert_eq(rows[header + 1].title, expected)
				helpers.assert_eq(#state.writes, 0)
			end, locale)
		end)
	end
	for _, invalid in ipairs({ "missing_status", "missing_statuses", "empty", "command", "effectful_label" }) do
		helpers.it("(extension-empty-status) refuses inert delivery after " .. invalid, function()
			with_extension_empty(function(build, state, _, owner)
				helpers.assert_eq(count_extension_empty(build(), ExtensionEmptyCorpus.captions.en), 1)
				local bad = {
					empty = {}, command = { { type = "command", id = "foreign", i18n = ExtensionEmptyCorpus.row.i18n } },
					effectful_label = { { type = "label", i18n = ExtensionEmptyCorpus.row.i18n, action = function() state.writes[#state.writes + 1] = "forbidden" end } },
				}
				if invalid == "missing_statuses" then owner.status_rows = nil
				else owner.status_rows = { [ExtensionEmptyCorpus.status] = bad[invalid] } end
				helpers.assert_eq(count_extension_empty(build(), ExtensionEmptyCorpus.captions.en), 0)
				helpers.assert_eq(state.data, {})
				helpers.assert_eq(#state.writes, 0)
			end)
		end)
	end
	helpers.it("(extension-empty-status) consumes a changed actual declaration caption", function()
		with_extension_empty(function(build, state, _, owner, catalogue)
			local replacement = "menu.layout.no_bundle"
			owner.status_rows = { [ExtensionEmptyCorpus.status] = { { type = "label", i18n = replacement } } }
			local rows = build()
			helpers.assert_eq(state.data, { { label = catalogue[replacement], disabled = true } })
			helpers.assert_eq(count_extension_empty(rows, catalogue[replacement]), 1)
			helpers.assert_eq(count_extension_empty(rows, ExtensionEmptyCorpus.captions.en), 0)
		end)
	end)
	helpers.it("(extension-empty-status) refuses a withdrawn status port without native fallback", function()
		with_extension_empty(function(build, state, binding)
			helpers.assert_eq(count_extension_empty(build(), ExtensionEmptyCorpus.captions.en), 1)
			binding.status_rows = nil
			helpers.assert_eq(count_extension_empty(build(), ExtensionEmptyCorpus.captions.en), 0)
			helpers.assert_eq(state.data, {})
			helpers.assert_eq(#state.writes, 0)
		end)
	end)
	helpers.it("(extension-empty-status) retains installed order and genuine acknowledged callbacks", function()
		with_extension_empty(function(build, state, _, owner)
			state.loaded, owner.status_rows = true, nil
			local rows = build()
			helpers.assert_eq(#state.data, 1)
			helpers.assert_eq(count_extension_empty(rows, ExtensionEmptyCorpus.captions.en), 0)
			local extension = assert(row_starting(rows, string.format(require("core.i18n.engine.i18n").get("menu.extensions.hotstrings_of"), "Ergopti+")))
			helpers.assert_eq(#extension.menu, 7)
			helpers.assert_eq(extension.menu[4].title, "SFB reduction (5)")
			helpers.assert_eq(extension.menu[5].title, require("core.i18n.engine.i18n").get("category.rolls") .. " (7)")
			helpers.assert_eq(extension.menu[7].title, "Repeat corrections (14)")
			helpers.assert_eq(extension.menu[1].fn(), true)
			helpers.assert_eq(extension.menu[2].fn(), true)
			helpers.assert_eq(state.writes, {
				{ packs = { "sfbsreduction", "rolls" }, sections = { { group = "magickey", section = "repeat_corrections" } }, enabled = true },
				{ packs = { "sfbsreduction", "rolls" }, sections = { { group = "magickey", section = "repeat_corrections" } }, enabled = false },
			})
		end)
	end)
	helpers.it("(extension-empty-status) restores exact native owners after a failed scenario", function()
		local binding, translator = require("menu.engine.manifest_menu"), require("core.i18n.engine.i18n")
		local before = { binding.build, binding.status_rows, translator.get, translator.get_locale, package.loaded["menu.ui.builder.builder"] }
		local ok, detail = pcall(function() with_extension_empty(function(build) build(); error("extension empty sentinel", 0) end) end)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(detail):find("extension empty sentinel", 1, true) ~= nil)
		local after = { binding.build, binding.status_rows, translator.get, translator.get_locale, package.loaded["menu.ui.builder.builder"] }
		for index = 1, 5 do helpers.assert_true(rawequal(before[index], after[index]), "restored actual owner " .. index) end
	end)
end)
