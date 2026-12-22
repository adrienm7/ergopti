--- tests/unit/menu/ui/hotstrings/test_parameter_frames.lua

--- ==============================================================================
--- MODULE: Hotstrings Parameter Frames
--- DESCRIPTION:
--- Exercises complete native parameter providers with canonical frame data and
--- private category sources. Caption, order and refusal expectations are authored
--- independently of the declarations and preserve the original callback owners.
--- ==============================================================================

local helpers = require("tests.helpers")
local OutputFixture = require("tests.support.settings.toml_output_fixture")

local function with_frame(body, paused)
	local translator = require("core.i18n.engine.i18n")
	return helpers.with_stub_scope({ "core.logger.engine.logger", "menu.engine.manifest_menu",
		"hotstrings.engine.catalogue.config", "hotstrings.ui.menu.management" }, function()
		helpers.load_with_stubs("core.logger.engine.logger")
		package.loaded["core.i18n.engine.i18n"] = translator
		local renderer = assert(require("menu.engine.renderer").new({ platform = "hs",
			manifest_path = function() return require("core.fs.engine.paths").shared("menu/data/menu_manifest.json") end,
			json_decode = require("core.fs.adapters.json_codec").decode, i18n = translator,
			logger = require("core.logger.engine.logger"),
		}))
		package.loaded["menu.engine.manifest_menu"] = renderer
		return OutputFixture.with_output(function(path)
			local source = '[_meta]\ndelay = 0.25\n'
			local file = assert(io.open(path, "wb")); assert(file:write(source)); assert(file:close())
			return OutputFixture.with_output(function(override)
				local empty = assert(io.open(override, "wb")); assert(empty:write("")); assert(empty:close())
				local config = require("hotstrings.engine.catalogue.config")
				assert(config.init({ override_path = override, toml_resolver = function() return path end }) == true)
				helpers.assert_eq(config.resolve("magickey", nil).delay, 0.25)
				local calls = { writes = 0, redraws = 0, notices = 0 }
				local context = {
					state = { expansion_delay = 0.1, delays = { llm_prediction = 0.3, dynamichotstrings = 0.4 },
						trigger_char = "★", terminator_states = {},
						preview_star_enabled = true, preview_autocorrect_enabled = false,
						preview_ai_enabled = true, preview_colored_tooltips = false,
						preview_category_glyphs = true, preview_announcements = false,
						custom_terminators = { { key = "custom_test", char = "¤", consume = false } } },
					paused = paused == true,
					keymap = {
						DEFAULT_STATE = { expansion_delay = 0.1 },
						DELAYS_DEFAULT = { STAR_TRIGGER = 0.1, autocorrection = 0.1,
							llm_prediction = 0.3, dynamichotstrings = 0.4 },
						get_terminator_defs = function() return {
							{ key = "space", label_key = "terminators.label_space" },
							{ type = "separator" }, { key = "tab", label_key = "terminators.label_tab" } } end,
						is_terminator_enabled = function(key) return key == "space" or key == "custom_test" end,
					},
					applyTriggerChar = function(value) return value end,
					save_prefs = function() calls.writes = calls.writes + 1; return true end,
					updateMenu = function() calls.redraws = calls.redraws + 1 end,
					notify_feature = function() calls.notices = calls.notices + 1 end,
				}
				local owner = require("hotstrings.ui.menu.management")
				local ok, err = pcall(body, { build = function() return owner.build_management(context) end,
					root = renderer.get_root(), context = context, captions = translator.get, calls = calls })
				local read = assert(io.open(path, "rb")); local actual = read:read("*a"); assert(read:close())
				helpers.assert_eq(actual, source, "presentation does not change the genuine category source")
				if not ok then error(err, 0) end
			end)
		end)
	end)
end

local function children(frame, key)
	for _, row in ipairs(frame.menu) do
		if row.title == key then return assert(row.menu) end
	end
	error("missing complete parameter parent: " .. key, 0)
end

helpers.describe("hotstrings parameter complete shared frames", function()
	helpers.it("retains Mac delay, preview and catalogue order with real category values", function()
		with_frame(function(f)
			-- The macOS rows of _shared/tests/corpus/menus/hotstrings_parameter_frames.json.
			local corpus = require("core.fs.adapters.json_codec").decode(require("tests.support.source_file").read(
				helpers.shared("tests/corpus/menus/hotstrings_parameter_frames.json")))
			local menu = assert(f.build())
			local delays = children(menu, f.captions(corpus.parents.delays))
			helpers.assert_eq(#delays, #corpus.delays.hs)
			local delay_index = 0
			for index, id in ipairs(corpus.delays.hs) do
				local name = id:match("^parameter_delay_(.+)$")
				if id == "separator" or name == "category_boundary" then
					helpers.assert_eq(delays[index].title, "-", id)
				elseif corpus.captions[name] then
					local caption = f.captions(corpus.captions[name])
					helpers.assert_eq(delays[index].title:sub(1, #caption), caption, id)
					delay_index = delay_index + 1
					helpers.assert_true(delays[index].title:find(
						tostring(corpus.mac_delays_ms[delay_index]) .. " ms", 1, true) ~= nil, id)
				end
			end
			helpers.assert_eq(delay_index, #corpus.mac_delays_ms, "every delay row carries its value")
			helpers.assert_eq(delays[1].title:sub(1, #f.captions("menu.hotstrings.config_item")),
				f.captions("menu.hotstrings.config_item"))
			local preview = children(menu, f.captions(corpus.parents.preview))
			-- Every frame slot draws one row but presence, which draws one per
			-- control the shipped manifest declares for it.
			local shipped = require("core.fs.adapters.json_codec").decode(require("tests.support.source_file").read(
				helpers.shared("menu/data/menu_manifest.json")))
			local presence = #shipped.preview_presence_controls
			helpers.assert_true(presence > 0, "the shipped manifest declares the presence controls")
			local expected_preview = 0
			for _, id in ipairs(corpus.preview.hs) do
				expected_preview = expected_preview + (id == "parameter_preview_presence" and presence or 1)
			end
			helpers.assert_eq(#preview, expected_preview, "the presence provider draws each declared native row")
			local states = {}
			for _, row in ipairs(preview) do
				if row.title ~= "-" then states[#states + 1] = row.checked == true end
			end
			helpers.assert_eq(states, corpus.preview_states)
			for index, key in ipairs({ "tooltip_magic", "tooltip_autocorrect", "tooltip_ai" }) do
				helpers.assert_eq(preview[index].title, f.captions("menu.hotstrings." .. key))
			end
			helpers.assert_eq(preview[4].title, "-")
			helpers.assert_eq(preview[5].title, f.captions("menu.hotstrings.tooltip_colored"))
			helpers.assert_eq(preview[6].title, f.captions("menu.hotstrings.tooltip_glyphs"))
			-- The screen-reader switch has its own section (2026-11-21).
			helpers.assert_eq(preview[7].title, "-")
			helpers.assert_eq(preview[8].title, f.captions("menu.hotstrings.tooltip_announcements"))
			local word = children(menu, f.captions(corpus.parents.word_expander))
			helpers.assert_eq(#word, 11)
			-- Built-in rows resolve their locale key; a literal catalogue label
			-- showed French to every user.
			helpers.assert_eq(word[5].title, f.captions("terminators.label_space"))
			helpers.assert_true(word[5].title ~= "terminators.label_space")
			helpers.assert_eq(word[6].title, "-")
			helpers.assert_eq(word[7].title, f.captions("terminators.label_tab"))
			helpers.assert_eq(word[8].title, f.captions("menu.hotstrings.consumed_delimiters"))
			helpers.assert_eq(word[8].menu[1].title, f.captions("terminators.label_space"))
			helpers.assert_eq(word[9].title, "-")
			helpers.assert_eq(word[10].menu[1].title, f.captions("menu.hotstrings.delete_delimiter"))
			helpers.assert_eq(word[11].title, f.captions("menu.hotstrings.add_delimiter"))
			helpers.assert_eq(f.calls.writes, 0); helpers.assert_eq(f.calls.redraws, 0)
		end)
	end)
	-- A pause stops typing, not configuration (EDD-1): the preview, delay and
	-- word expander parents stay reachable.
	helpers.it("keeps preview, delay and word expander parents reachable while paused (edd1-paused-writes)", function()
		with_frame(function(f)
			local menu = assert(f.build())
			for _, row in ipairs(menu.menu) do
				if row.title == f.captions("menu.hotstrings.preview_bubbles")
					or row.title == f.captions("menu.hotstrings.delays_colors")
					or row.title == f.captions("menu.hotstrings.word_expanders") then
					helpers.assert_true(row.disabled ~= true, row.title)
				end
			end
			local preview = children(menu, f.captions("menu.hotstrings.preview_bubbles"))
			helpers.assert_true(preview[1].disabled ~= true)
		end, true)
	end)
	helpers.it("reads all five canonical caption fields instead of retained native labels", function()
		with_frame(function(f)
			for key in pairs(f.root.hotstrings_delay_captions) do f.root.hotstrings_delay_captions[key] = "button.ok" end
			local delays = children(assert(f.build()), f.captions("menu.hotstrings.delays_colors"))
			for _, index in ipairs({ 3, 4, 5, 7, 8 }) do
				helpers.assert_eq(delays[index].title:sub(1, #f.captions("button.ok")), f.captions("button.ok"))
			end
		end)
	end)
	for _, mode in ipairs({ "missing", "foreign", "wrong_type", "wrong_case" }) do
		helpers.it("refuses " .. mode .. " caption policies before returning parent rows", function()
			with_frame(function(f)
				if mode == "missing" then f.root.hotstrings_delay_captions.default = nil
				elseif mode == "foreign" then f.root.hotstrings_delay_captions.unrelated = "button.ok"
				elseif mode == "wrong_case" then
					f.root.hotstrings_delay_captions.Default = f.root.hotstrings_delay_captions.default
					f.root.hotstrings_delay_captions.default = nil
				else f.root.hotstrings_delay_captions.default = false end
				helpers.assert_eq(f.build(), nil)
				helpers.assert_eq(f.calls.writes, 0); helpers.assert_eq(f.calls.redraws, 0)
			end)
		end)
	end
	helpers.it("refuses an unbound native child identity and repairs the declaration", function()
		with_frame(function(f)
			local actual = f.root.hotstrings_delays_frame[1].id
			f.root.hotstrings_delays_frame[1].id = "unrelated_provider"
			helpers.assert_eq(f.build(), nil)
			f.root.hotstrings_delays_frame[1].id = actual
			helpers.assert_type(f.build(), "table")
		end)
	end)
	helpers.it("restores exact genuine owners after a raised scenario", function()
		local names = { "core.i18n.engine.i18n", "menu.engine.manifest_menu", "hotstrings.engine.catalogue.config",
			"hotstrings.ui.menu.management", "core.fs.engine.paths" }
		local before = {}; for _, name in ipairs(names) do before[name] = package.loaded[name] end
		local ok, err = pcall(function()
			with_frame(function(f) assert(f.build()); error("parameter frame scenario sentinel", 0) end)
		end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("parameter frame scenario sentinel", 1, true) ~= nil)
		for _, name in ipairs(names) do helpers.assert_true(rawequal(package.loaded[name], before[name])) end
	end)
	for _, section in ipairs({ "hotstrings_word_expander_frame", "hotstrings_preview_frame", "hotstrings_delays_frame" }) do
		helpers.it("withdraws and repairs the actual " .. section .. " declaration", function()
			with_frame(function(f)
				local actual = f.root[section]; f.root[section] = nil
				helpers.assert_eq(f.build(), nil)
				f.root[section] = actual
				helpers.assert_type(f.build(), "table")
			end)
		end)
	end
end)



-- The sole actual registered consumer receives genuine parameter children and actual counter results.
helpers.describe("fixed feature parent: actual Mac Hotstrings (fixed-feature-parent-native)", function()
	for _, vector in ipairs({{total = 0, present = false, suffix = ""},
		{total = 0, present = true, suffix = " (0)"}, {total = 1234, present = true, suffix = " (1 234)"}}) do
		local contract = vector
		for _, enabled in ipairs({true, false}) do
			local state = enabled
			for _, paused in ipairs({true, false}) do
				local posture = paused
				helpers.it("keeps original count " .. contract.total .. "/" .. tostring(contract.present) .. " and master " .. tostring(state)
					.. " paused " .. tostring(posture) .. " in actual native Hotstrings consumer (fixed-feature-parent-native)", function()
					with_frame(function(f)
						return helpers.with_stub_scope({"menu.ui.builder.builder", "hotstrings.ui.menu.counter"}, function()
							local manifest = require("menu.engine.manifest_menu")
							local management = require("hotstrings.ui.menu.management")
							local counter = require("hotstrings.ui.menu.counter")
							local actual_counter, actual_parent = counter.count_all, manifest.group_row
							local reads, completed = 0, nil
							counter.count_all = function(...) reads = reads + 1; return actual_counter(...) end
							manifest.group_row = function(section, id, child, getters)
								if section == "top_level" and id == "hotstrings" then completed = child end
								return actual_parent(section, id, child, getters)
							end
							local ok, detail = xpcall(function()
								local ctx = f.context
								ctx.state.keymap = state
								ctx.hotfiles = {"autocorrection"}; ctx.extension_packs = {}
								ctx.get_group_name = function(name) return name end
								-- Original source data receipts; the production counter itself remains the owner.
								ctx.keymap.get_sections = function(name)
									if name == "autocorrection" and contract.present then return {{name = "names", count = contract.total}} end
									return {}
								end
								ctx.keymap.is_group_enabled = function() return true end
								ctx.keymap.is_section_enabled = function() return true end
								local builder = require("menu.ui.builder.builder")
								local owner, index, matches = nil, 1, 0
								while true do
									local name, candidate = debug.getupvalue(builder.generate, index)
									if name == nil then break end
									if name == "build_hotstrings_rows" then owner, matches = candidate, matches + 1 end
									index = index + 1
								end
								assert(matches == 1 and type(owner) == "function", "the sole actual registered native consumer is required")
								local rows = owner(ctx, {hotstrings = {build_management = management.build_management}})
								helpers.assert_eq(#rows, 1); helpers.assert_eq(reads, 1)
								helpers.assert_eq(rows[1].label, f.captions("menu.hotstrings.title") .. contract.suffix)
								helpers.assert_true(rawequal(rows[1].submenu, completed)); helpers.assert_nil(rows[1].action)
								helpers.assert_true(#completed > 0)
								if state then helpers.assert_eq(rows[1].checked, true) else helpers.assert_nil(rows[1].checked) end
								local parameters
								local caption = f.captions("menu.hotstrings.params")
								for _, row in ipairs(completed) do
									if type(row.title) == "string" and row.title:sub(1, #caption) == caption then parameters = row end
								end
								helpers.assert_type(parameters, "table")
								if state then
									helpers.assert_eq(parameters.title, caption)
									helpers.assert_type(parameters.menu, "table")
									local delays = children({menu = parameters.menu}, f.captions("menu.hotstrings.delays_colors"))
									helpers.assert_eq(#delays, 8)
								else
									-- Category-off rule: with Hotstrings off its parameters are greyed and open nothing.
									helpers.assert_true(parameters.disabled == true)
									helpers.assert_nil(parameters.menu)
								end
								helpers.assert_eq(f.calls.writes, 0); helpers.assert_eq(f.calls.redraws, 0); helpers.assert_eq(f.calls.notices, 0)
							end, debug.traceback)
							counter.count_all, manifest.group_row = actual_counter, actual_parent
							if not ok then error(detail, 0) end
						end)
					end, posture)
				end)
			end
		end
	end
	for _, mode in ipairs({"wrong kind", "count declaration withdrawn", "bad count presence", "foreign platform"}) do
		local case = mode
		helpers.it("refuses " .. case .. " before the actual Mac counter and parameter producer (fixed-feature-parent-native)", function()
			with_frame(function(f)
				return helpers.with_stub_scope({"menu.ui.builder.builder", "hotstrings.ui.menu.counter"}, function()
					local counter, manifest = require("hotstrings.ui.menu.counter"), require("menu.engine.manifest_menu")
					local actual = counter.count_all; local reads, produces = 0, 0
					counter.count_all = function(...) reads = reads + 1; return actual(...) end
					local selected
					for _, row in ipairs(f.root.top_level) do if row.id == "hotstrings" then selected = row end end
					assert(selected)
					local kind, policy, platforms = selected.type, selected.caption_count_policy, selected.platforms
					local presence = policy.present_getter
					local ok, detail = xpcall(function()
						if case == "wrong kind" then selected.type = "command"
						elseif case == "count declaration withdrawn" then selected.caption_count_policy = {value_getter = "hotstrings_parent_total"}
						elseif case == "bad count presence" then policy.present_getter = ""
						else selected.platforms = {"linux", "ahk"} end
						local builder = require("menu.ui.builder.builder")
						local owner, matches, index = nil, 0, 1
						while true do
							local name, candidate = debug.getupvalue(builder.generate, index)
							if name == nil then break end
							if name == "build_hotstrings_rows" then owner, matches = candidate, matches + 1 end
							index = index + 1
						end
						assert(matches == 1 and type(owner) == "function")
						local management = require("hotstrings.ui.menu.management")
						local modules = {hotstrings = {build_management = function(...)
							produces = produces + 1; return management.build_management(...)
						end}}
						helpers.assert_eq(#owner(f.context, modules), 0)
						helpers.assert_eq(reads, 0); helpers.assert_eq(produces, 0)
						selected.type, selected.caption_count_policy, selected.platforms = kind, policy, platforms
						policy.present_getter = presence
						helpers.assert_eq(#owner(f.context, modules), 1)
						helpers.assert_eq(reads, 1); helpers.assert_eq(produces, 1)
					end, debug.traceback)
					selected.type, selected.caption_count_policy, selected.platforms = kind, policy, platforms
					policy.present_getter, counter.count_all = presence, actual
					if not ok then error(detail, 0) end
				end)
			end)
		end)
	end
end)

--- Runs the actual sole consumer, observing its real native producer delivery.
local function with_parameter_parent_consumer(f, body)
	return helpers.with_fresh_modules({ "menu.ui.builder.builder" }, function()
		local builder = require("menu.ui.builder.builder")
		local consumer
		local index = 1
		while true do
			local name, value = debug.getupvalue(builder.generate, index)
			if not name then break end
			if name == "build_hotstrings_rows" then
				assert(consumer == nil, "the actual parameter-parent consumer must have one registration")
				consumer = value
			end
			index = index + 1
		end
		assert(type(consumer) == "function", "the actual sole parameter-parent consumer must be registered")
		local owner = require("hotstrings.ui.menu.management")
		local completed, calls = nil, 0
		local modules = { hotstrings = { build_management = function(context)
			calls = calls + 1
			completed = owner.build_management(context)
			return completed
		end } }
		local context = {}; for key, value in pairs(f.context) do context[key] = value end
		context.config, context.base_dir, context.hotfiles = { log_level = 2 }, helpers.driver_root(), {}
		-- The Hotstrings master is on: an off category greys its parameter parent.
		context.state = {}; for key, value in pairs(f.context.state) do context.state[key] = value end
		context.state.keymap = true
		local function build(expected_caption)
			completed, calls = nil, 0
			local roots = consumer(context, modules)
			assert(type(roots) == "table" and #roots == 1 and type(roots[1].submenu) == "table")
			local parent, matches = nil, 0
			for _, row in ipairs(roots[1].submenu) do
				if row.title == expected_caption then parent, matches = row, matches + 1 end
			end
			assert(matches == 1 and type(parent) == "table", "the actual consumer must publish one canonical parameter parent")
			return parent, completed, calls
		end
		return body(build)
	end)
end

helpers.describe("parameter parent is owned only by its existing shared consumer", function()
	for _, paused in ipairs({ false, true }) do
		helpers.it("publishes the completed native tree through the sole consumer, paused " .. tostring(paused), function()
			with_frame(function(f)
				with_parameter_parent_consumer(f, function(build)
					local parent, completed, calls = build(f.captions("menu.hotstrings.params"))
					helpers.assert_eq(calls, 1, "the native producer is invoked exactly once by its actual group callback")
					helpers.assert_nil(completed.title, "native children carry no second fixed parent caption")
					helpers.assert_true(rawequal(parent.menu, completed.menu), "the actual consumer retains completed child identity")
					helpers.assert_nil(parent.fn, "the rendered canonical group is not clickable")
					local preview = children(completed, f.captions("menu.hotstrings.preview_bubbles"))
					helpers.assert_eq(preview[1].disabled == true, false, "a pause does not grey the preview rows")
					helpers.assert_eq(f.calls.writes, 0); helpers.assert_eq(f.calls.redraws, 0)
				end)
			end, paused)
		end)
	end
	helpers.it("reads a changed canonical parent through the same sole consumer and restores it", function()
		with_frame(function(f)
			local declaration
			for _, row in ipairs(f.root.hotstrings_menu) do
				if row.id == "hotstrings_params" then assert(declaration == nil); declaration = row end
			end
			assert(type(declaration) == "table")
			local previous = declaration.i18n
			local called, detail = xpcall(function()
				declaration.i18n = "button.ok"
				with_parameter_parent_consumer(f, function(build)
					local parent, completed, calls = build(f.captions("button.ok"))
					helpers.assert_eq(calls, 1)
					helpers.assert_nil(completed.title, "the old native caption cannot shadow the changed shared owner")
					helpers.assert_true(rawequal(parent.menu, completed.menu))
				end)
			end, debug.traceback)
			declaration.i18n = previous
			if not called then error(detail, 0) end
			with_parameter_parent_consumer(f, function(build)
				local parent = build(f.captions("menu.hotstrings.params"))
				helpers.assert_eq(parent.title, f.captions("menu.hotstrings.params"))
			end)
		end)
	end)
end)

-- The word-reset rows (hotstrings.idle_reset_seconds, click_resets_word,
-- arrow_resets_word and shortcut_resets_word): the shared renderer draws the
-- presets, the free entry and the checkboxes, and this driver answers with the
-- keymap setters and the native prompt. tap_hold_resets_word is greyed here.
local function with_word_reset(body, idle_seconds, prompt_answer)
	with_frame(function(f)
		local keymap, set = f.context.keymap, {}
		local idle, click = idle_seconds, true
		keymap.get_idle_reset_seconds = function() return idle end
		keymap.set_idle_reset_seconds = function(value) set[#set + 1] = { "idle", value }; idle = value; return true end
		local cascade = 3
		keymap.get_cascade_max_arrows = function() return cascade end
		keymap.set_cascade_max_arrows = function(value) set[#set + 1] = { "cascade", value }; cascade = value; return true end
		local reminder = "off"
		keymap.get_reminder_mode = function() return reminder end
		keymap.set_reminder_mode = function(value) set[#set + 1] = { "reminder", value }; reminder = value; return true end
		keymap.is_click_resets_word_enabled = function() return click end
		keymap.set_click_resets_word = function(value) set[#set + 1] = { "click", value }; click = value; return true end
		local arrow, shortcut = true, false
		keymap.is_arrow_resets_word_enabled = function() return arrow end
		keymap.set_arrow_resets_word = function(value) set[#set + 1] = { "arrow", value }; arrow = value; return true end
		keymap.is_shortcut_resets_word_enabled = function() return shortcut end
		keymap.set_shortcut_resets_word = function(value)
			set[#set + 1] = { "shortcut", value }; shortcut = value; return true
		end
		local tap_hold = true
		keymap.is_tap_hold_resets_word_enabled = function() return tap_hold end
		keymap.set_tap_hold_resets_word = function(value)
			set[#set + 1] = { "tap_hold", value }; tap_hold = value; return true
		end
		f.context.do_reload = function() return true end
		local dialog = require("core.ui.engine.dialog_util")
		local prompt, alert = dialog.text_prompt, dialog.block_alert
		local alerts = 0
		dialog.text_prompt = function() return f.captions("button.ok"), prompt_answer end
		dialog.block_alert = function() alerts = alerts + 1 end
		local ok, err = pcall(body, f, set, function() return alerts end)
		dialog.text_prompt, dialog.block_alert = prompt, alert
		if not ok then error(err, 0) end
	end)
end

--- A label joined to its value by the catalogue's own template (common.label_value).
local function joined(f, label, value)
	return (f.captions("common.label_value"):gsub("{([12])}", function(slot)
		return slot == "1" and label or value
	end))
end

local function word_reset_rows(f)
	local idle_caption = f.captions("menu.hotstrings.idle_reset")
	local idle_row, click_row
	for _, row in ipairs(assert(f.build()).menu) do
		if type(row.title) == "string" and row.title:sub(1, #idle_caption) == idle_caption then idle_row = row end
		if row.title == f.captions("menu.hotstrings.click_resets_word") then click_row = row end
	end
	return assert(idle_row, "the idle-reset choice must be drawn"), assert(click_row, "the click checkbox must be drawn")
end

helpers.describe("hotstrings word-reset rows", function()
	helpers.it("lists the presets, ticks the stored one and sets a preset", function()
		with_word_reset(function(f, set)
			local idle, click = word_reset_rows(f)
			local unit = f.captions("menu.hotstrings.idle_reset_unit")
			helpers.assert_eq(idle.title, joined(f, f.captions("menu.hotstrings.idle_reset"), "3 " .. unit))
			local titles = {}
			for index, row in ipairs(idle.menu) do titles[index] = row.title end
			helpers.assert_eq(titles, { f.captions("menu.hotstrings.idle_reset_off"), "1 " .. unit, "2 " .. unit,
				"3 " .. unit, "5 " .. unit, "10 " .. unit, "-", f.captions("menu.hotstrings.idle_reset_custom") })
			helpers.assert_eq(idle.menu[4].checked, true)
			helpers.assert_true(idle.menu[8].checked ~= true, "a preset in force leaves the free entry unticked")
			helpers.assert_eq(click.checked, true)
			idle.menu[1].fn()
			helpers.assert_eq(set, { { "idle", 0 } })
			helpers.assert_eq(f.context.state.idle_reset_seconds, 0)
			click.fn()
			helpers.assert_eq(set[2], { "click", false })
			helpers.assert_eq(f.context.state.click_resets_word, false)
			helpers.assert_eq(f.calls.writes, 2, "each change is saved once")
		end, 3)
	end)

	helpers.it("ticks the free entry for a value outside the presets and names it", function()
		with_word_reset(function(f)
			local idle = word_reset_rows(f)
			helpers.assert_eq(idle.title, joined(f, f.captions("menu.hotstrings.idle_reset"),
				"4.5 " .. f.captions("menu.hotstrings.idle_reset_unit")))
			helpers.assert_eq(idle.menu[8].checked, true)
			for index = 1, 6 do helpers.assert_true(idle.menu[index].checked ~= true) end
		end, 4.5)
	end)

	helpers.it("stores a free value typed with a decimal comma", function()
		with_word_reset(function(f, set, alerts)
			local idle = word_reset_rows(f)
			idle.menu[8].fn()
			helpers.assert_eq(set, { { "idle", 1.5 } })
			helpers.assert_eq(f.context.state.idle_reset_seconds, 1.5)
			helpers.assert_eq(alerts(), 0)
		end, 3, " 1,5 ")
	end)

	helpers.it("draws the arrow and shortcut checkboxes from the keymap and toggles each", function()
		with_word_reset(function(f, set)
			local arrow_row, shortcut_row
			for _, row in ipairs(assert(f.build()).menu) do
				if row.title == f.captions("menu.hotstrings.arrow_resets_word") then arrow_row = row end
				if row.title == f.captions("menu.hotstrings.shortcut_resets_word") then shortcut_row = row end
			end
			assert(arrow_row, "the arrow checkbox must be drawn")
			assert(shortcut_row, "the shortcut checkbox must be drawn")
			helpers.assert_eq(arrow_row.checked, true, "the arrow row reads the keymap's live value")
			helpers.assert_true(shortcut_row.checked ~= true, "the shortcut row reads the keymap's live value")
			helpers.assert_true(arrow_row.disabled ~= true and shortcut_row.disabled ~= true,
				"both options are live on macOS")
			arrow_row.fn()
			helpers.assert_eq(set, { { "arrow", false } })
			helpers.assert_eq(f.context.state.arrow_resets_word, false)
			shortcut_row.fn()
			helpers.assert_eq(set[2], { "shortcut", true })
			helpers.assert_eq(f.context.state.shortcut_resets_word, true)
			helpers.assert_eq(f.calls.writes, 2, "each change is saved once")
		end, 3)
	end)

	helpers.it("draws the cascade arrow choice from the keymap, ticks the live count and sets a preset", function()
		with_word_reset(function(f, set)
			local caption = f.captions("menu.hotstrings.cascade_max_arrows")
			local row
			for _, candidate in ipairs(assert(f.build()).menu) do
				if type(candidate.title) == "string" and candidate.title:sub(1, #caption) == caption then
					row = candidate
				end
			end
			assert(row, "the cascade arrow choice must be drawn")
			local unit = f.captions("menu.hotstrings.cascade_max_arrows_unit")
			helpers.assert_eq(row.title, joined(f, caption, "3 " .. unit))
			local titles = {}
			for index, entry in ipairs(row.menu) do titles[index] = entry.title end
			local expected = { "1 " .. f.captions("menu.hotstrings.cascade_max_arrows_single") }
			for arrows = 2, 10 do expected[arrows] = arrows .. " " .. unit end
			helpers.assert_eq(titles, expected, "1 to 10 arrows are offered")
			helpers.assert_eq(row.menu[3].checked, true, "the live arrow count is ticked")
			row.menu[2].fn()
			helpers.assert_eq(set, { { "cascade", 2 } })
			helpers.assert_eq(f.context.state.cascade_max_arrows, 2)
			helpers.assert_eq(f.calls.writes, 1, "the change is saved once")
		end, 3)
	end)

	helpers.it("draws the reminder choice from the keymap, ticks the live mode and sets another (hotstring-reminder)", function()
		with_word_reset(function(f, set)
			local caption = f.captions("menu.hotstrings.reminder_mode")
			local row
			for _, candidate in ipairs(assert(f.build()).menu) do
				if type(candidate.title) == "string" and candidate.title:sub(1, #caption) == caption then
					row = candidate
				end
			end
			assert(row, "the reminder choice must be drawn")
			local titles, ticked = {}, {}
			for index, entry in ipairs(row.menu) do
				titles[index] = entry.title
				if entry.checked then ticked[#ticked + 1] = index end
			end
			helpers.assert_eq(titles, { f.captions("menu.hotstrings.reminder_mode.off"),
				f.captions("menu.hotstrings.reminder_mode.reminder"), f.captions("menu.hotstrings.reminder_mode.strict") })
			helpers.assert_eq(ticked, { 1 }, "the live mode alone is ticked")
			row.menu[3].fn()
			helpers.assert_eq(set, { { "reminder", "strict" } })
			helpers.assert_eq(f.context.state.reminder_mode, "strict")
			helpers.assert_eq(f.calls.writes, 1, "the change is saved once")
		end, 3)
	end)

	helpers.it("draws the tap-hold row live from the keymap and saves its change (macos-tap-hold-word-reset)", function()
		with_word_reset(function(f, set)
			local label = f.captions("menu.hotstrings.tap_hold_resets_word")
			local found
			for _, row in ipairs(assert(f.build()).menu) do
				if type(row.title) == "string" and row.title:sub(1, #label) == label then found = row end
			end
			assert(found, "the tap-hold row must be drawn")
			helpers.assert_true(found.disabled ~= true, "Karabiner marks the tap-hold output: the row is live")
			helpers.assert_eq(found.checked, true, "the row reads the keymap's live value")
			found.fn()
			helpers.assert_eq(set, { { "tap_hold", false } })
			helpers.assert_eq(f.context.state.tap_hold_resets_word, false)
			helpers.assert_eq(f.calls.writes, 1, "the change is saved once")
		end, 3)
	end)

	-- A blank answer resets the setting to its manifest default, 3 s
	-- (maintainer decision PCK-13); any other unreadable answer is refused.
	helpers.it("resets a blank free value to the default without an alert (PCK-13)", function()
		with_word_reset(function(f, set, alerts)
			local idle = word_reset_rows(f)
			idle.menu[8].fn()
			helpers.assert_eq(set, { { "idle", 3 } })
			helpers.assert_eq(f.context.state.idle_reset_seconds, 3)
			helpers.assert_eq(alerts(), 0)
			helpers.assert_eq(f.calls.writes, 1, "the reset is saved once")
		end, 4.5, "")
	end)

	for _, answer in ipairs({ "-1", "abc", "inf" }) do
		helpers.it("refuses the free value '" .. answer .. "' with an alert", function()
			with_word_reset(function(f, set, alerts)
				local idle = word_reset_rows(f)
				helpers.assert_eq(idle.menu[8].fn(), false)
				helpers.assert_eq(set, {})
				helpers.assert_eq(alerts(), 1)
				helpers.assert_eq(f.calls.writes, 0)
			end, 3, answer)
		end)
	end
end)

-- The Backspace undo rows (hotstrings.backspace_restore_enabled and
-- hotstrings.backspace_restore_window_ms): a checkbox and a choice of the
-- feature's presets plus a free entry, answered with the keymap setters.
--- Stubs the keymap's Backspace restore owner for one body.
--- @param f table The frame fixture.
--- @param set table The setter call log.
--- @param window number The live window, in milliseconds.
local function stub_backspace_restore(f, set, window)
	local keymap, enabled = f.context.keymap, true
	keymap.is_backspace_restore_enabled = function() return enabled end
	keymap.set_backspace_restore_enabled = function(value)
		set[#set + 1] = { "backspace_restore", value }; enabled = value; return true
	end
	keymap.get_backspace_restore_window_ms = function() return window end
	keymap.set_backspace_restore_window_ms = function(value)
		set[#set + 1] = { "backspace_restore_window", value }; window = value; return true
	end
end

--- Finds the Backspace undo checkbox and its window choice in the built menu.
--- @return table check_row, table window_row
local function backspace_restore_rows(f)
	local check_caption = f.captions("menu.hotstrings.backspace_restore_enabled")
	local window_caption = f.captions("menu.hotstrings.backspace_restore_window")
	local check_row, window_row
	for _, row in ipairs(assert(f.build()).menu) do
		if row.title == check_caption then check_row = row end
		if type(row.title) == "string" and row.title:sub(1, #window_caption) == window_caption then window_row = row end
	end
	return assert(check_row, "the Backspace undo checkbox must be drawn"),
		assert(window_row, "the Backspace undo window choice must be drawn")
end

helpers.describe("hotstrings Backspace undo rows (backspace-restore-menu)", function()
	helpers.it("ticks the live option and window, toggles the option and sets a preset", function()
		with_word_reset(function(f, set)
			stub_backspace_restore(f, set, 500)
			local check, window = backspace_restore_rows(f)
			helpers.assert_eq(check.checked, true, "the checkbox reads the keymap's live value")
			local unit = f.captions("hs_config.unit_ms")
			helpers.assert_eq(window.title, joined(f, f.captions("menu.hotstrings.backspace_restore_window"), "500 " .. unit))
			local titles = {}
			for index, row in ipairs(window.menu) do titles[index] = row.title end
			helpers.assert_eq(titles, { "250 " .. unit, "500 " .. unit, "1000 " .. unit, "2000 " .. unit, "-",
				f.captions("menu.hotstrings.backspace_restore_window_custom") })
			helpers.assert_eq(window.menu[2].checked, true, "the live window is ticked")
			check.fn()
			helpers.assert_eq(set, { { "backspace_restore", false } })
			helpers.assert_eq(f.context.state.backspace_restore_enabled, false)
			window.menu[4].fn()
			helpers.assert_eq(set[2], { "backspace_restore_window", 2000 })
			helpers.assert_eq(f.context.state.backspace_restore_window_ms, 2000)
			helpers.assert_eq(f.calls.writes, 2, "each change is saved once")
		end, 3)
	end)

	helpers.it("stores a free window typed in the prompt", function()
		with_word_reset(function(f, set, alerts)
			stub_backspace_restore(f, set, 500)
			local _, window = backspace_restore_rows(f)
			window.menu[6].fn()
			helpers.assert_eq(set, { { "backspace_restore_window", 750 } })
			helpers.assert_eq(f.context.state.backspace_restore_window_ms, 750)
			helpers.assert_eq(alerts(), 0)
		end, 3, " 750 ")
	end)

	-- A blank answer resets the window to its manifest default, 500 ms
	-- (maintainer decision PCK-13); out-of-range answers stay refused.
	helpers.it("resets a blank free window to the default without an alert (PCK-13)", function()
		with_word_reset(function(f, set, alerts)
			stub_backspace_restore(f, set, 1000)
			local _, window = backspace_restore_rows(f)
			window.menu[6].fn()
			helpers.assert_eq(set, { { "backspace_restore_window", 500 } })
			helpers.assert_eq(f.context.state.backspace_restore_window_ms, 500)
			helpers.assert_eq(alerts(), 0)
			helpers.assert_eq(f.calls.writes, 1, "the reset is saved once")
		end, 3, "")
	end)

	for _, answer in ipairs({ "10", "20000", "abc" }) do
		helpers.it("refuses the free window '" .. answer .. "' outside the declared range with an alert", function()
			with_word_reset(function(f, set, alerts)
				stub_backspace_restore(f, set, 500)
				local _, window = backspace_restore_rows(f)
				helpers.assert_eq(window.menu[6].fn(), false)
				helpers.assert_eq(set, {})
				helpers.assert_eq(alerts(), 1)
				helpers.assert_eq(f.calls.writes, 0)
			end, 3, answer)
		end)
	end
end)

-- The magic key, the repeat key and the word-reset rows write state the
-- expander reads at each key: they used to reload Hammerspoon after every
-- click, ten seconds without hotstrings (menu-live-apply-2026-12-09).
local function find_row(rows, prefix)
	for _, row in ipairs(rows or {}) do
		if type(row.title) == "string" and row.title:sub(1, #prefix) == prefix then return row end
		local nested = type(row.menu) == "table" and find_row(row.menu, prefix) or nil
		if nested then return nested end
	end
	return nil
end

helpers.describe("hotstrings parameter commands apply live (menu-live-apply-2026-12-09)", function()
	helpers.it("word-reset, repeat and magic-key commands never reload and redraw the menu", function()
		with_word_reset(function(f, set)
			local reloads = 0
			f.context.do_reload = function() reloads = reloads + 1; return true end
			local repeat_on, magic, dynamic_magic = true, "★", "★"
			f.context.keymap.is_repeat_feature_enabled = function() return repeat_on end
			f.context.keymap.set_repeat_feature_enabled = function(value) repeat_on = value; return true end
			f.context.keymap.set_trigger_char = function(value) magic = value; return true end
			f.context.personal_info = { set_trigger_char = function(value) dynamic_magic = value; return true end }
			local dialog = require("core.ui.engine.dialog_util")
			local prompt = dialog.text_prompt
			dialog.text_prompt = function() return f.captions("button.ok"), "§" end
			local ok, err = pcall(function()
				local idle, click = word_reset_rows(f)
				idle.menu[1].fn()
				click.fn()
				local root = assert(f.build()).menu
				assert(find_row(root, f.captions("menu.hotstrings.repeat_key_toggle")), "the repeat row is drawn").fn()
				helpers.assert_eq(repeat_on, false, "the repeat key follows at once")
				local magic_row = find_row(root, f.captions("menu.hotstrings.magic_key_prefix"))
				helpers.assert_eq(assert(magic_row, "the magic key row is drawn").fn(), true)
				helpers.assert_eq(magic, "§", "the expander takes the new magic key")
				helpers.assert_eq(dynamic_magic, "§", "the dynamic hotstrings take it too, as a reload gave it them")
				helpers.assert_eq(f.context.state.trigger_char, "§")
			end)
			dialog.text_prompt = prompt
			if not ok then error(err, 0) end
			helpers.assert_eq(set[1], { "idle", 0 })
			helpers.assert_eq(reloads, 0, "no command reloads Hammerspoon")
			helpers.assert_eq(f.calls.redraws, 4, "each command redraws the menu once")
		end, 3)
	end)

	helpers.it("a magic key the dynamic hotstrings refuse is rolled back in the expander", function()
		with_word_reset(function(f)
			local magic = "★"
			f.context.keymap.set_trigger_char = function(value) magic = value; return true end
			f.context.personal_info = { set_trigger_char = function() return false end }
			local dialog = require("core.ui.engine.dialog_util")
			local prompt = dialog.text_prompt
			dialog.text_prompt = function() return f.captions("button.ok"), "§" end
			local ok, err = pcall(function()
				local row = find_row(assert(f.build()).menu, f.captions("menu.hotstrings.magic_key_prefix"))
				helpers.assert_eq(assert(row).fn(), false)
			end)
			dialog.text_prompt = prompt
			if not ok then error(err, 0) end
			helpers.assert_eq(magic, "★", "the expander is back on the previous key")
			helpers.assert_eq(f.context.state.trigger_char, "★")
			helpers.assert_eq(f.calls.writes, 0, "nothing is saved")
		end, 3)
	end)
end)

return true
