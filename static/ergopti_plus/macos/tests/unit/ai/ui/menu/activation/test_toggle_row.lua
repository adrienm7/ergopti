--- tests/unit/ai/ui/menu/activation/test_toggle_row.lua

--- ==============================================================================
--- MODULE: Regression — the IA submenu carries its own on/off row
--- DESCRIPTION:
--- Builds the real IA menu item, hands the context it gives the renderer to the
--- real shared renderer, and requires the manifest's `llm_toggle` row, wired to
--- the same activation transaction as the parent.
---
--- WHY IT EXISTS: the macOS menu registered no command for `llm_toggle`, so the
--- shared renderer skipped the row and only the checked parent was left to
--- toggle. A macOS menu item that opens a submenu never sends its action, and
--- the renderer drops a provider row's action when the row has a submenu, so
--- the IA suggestions could not be switched on from the menu bar at all. The
--- parent now carries no action at all, and the row stays drawn — greyed — while
--- the switch cannot run.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_activation = require("tests.support.llm_activation_fixture")

--- Builds the real IA item for one enabled state.
--- @param enabled boolean The IA preference while the menu is built.
--- @param paused boolean|nil Whether the script is paused while it is built.
--- @return table item, table|nil render_ctx
local function build_item(enabled, paused)
	local item, render_ctx
	with_activation("ollama", { true }, nil, function(_action, state, calls)
		state.llm_enabled = enabled
		if paused then calls.set_paused(true) end
		item = calls.handler.build_item()
		render_ctx = calls.render_ctx
	end)
	return item, render_ctx
end

--- Renders the IA submenu through the real shared renderer.
--- @param render_ctx table The context the IA menu handed to the renderer.
--- @return table Rendered hs.menubar rows.
local function render(render_ctx)
	return helpers.with_fresh_modules({ "menu.engine.manifest_menu", "menu.engine.renderer" }, function()
		local ManifestMenu = helpers.load_with_stubs("menu.engine.manifest_menu")
		-- Every dynamic row answers with nothing: only the gate is under test here.
		local handlers = setmetatable({}, { __index = function() return function() end end })
		return ManifestMenu.build("llm_menu", "LLM", handlers, nil, render_ctx, {})
	end)
end

helpers.describe("IA submenu on/off row", function()
	helpers.it("draws the declared toggle first, wired to the activation transaction", function()
		local item, render_ctx = build_item(false)
		helpers.assert_type(render_ctx, "table", "the IA menu must hand the renderer a context")
		helpers.assert_nil(item.action, "the IA parent opens a submenu, so it must carry no action")
		local toggle = render_ctx.commands and render_ctx.commands["llm_toggle"]
		helpers.assert_type(toggle, "function", "the llm_toggle command must be registered")
		local rows = render(render_ctx)
		helpers.assert_true(type(rows[1]) == "table" and rows[1].fn == toggle,
			"the IA submenu must open with its on/off row")
		helpers.assert_nil(rows[1].disabled, "a ready switch is live")
		helpers.assert_eq(rows[1].title, "menu.llm.enable", "the IA switch is labelled by its one key")
		helpers.assert_eq(rows[1].checked, false, "a disabled IA shows an unticked switch")
	end)

	helpers.it("lets an enabled switch turn the AI off while paused (EDD-1)", function()
		local _, render_ctx = build_item(true, true)
		local rows = render(render_ctx)
		helpers.assert_eq(rows[1] and rows[1].title, "menu.llm.enable")
		helpers.assert_true(rows[1].disabled ~= true, "turning the AI off only stops work")
		helpers.assert_type(rows[1].fn, "function")
	end)

	helpers.it("turns the AI off while paused through the real transaction (EDD-1)", function()
		with_activation("ollama", { true }, nil, function(_action, state, calls)
			state.llm_enabled = true
			calls.set_paused(true)
			calls.handler.build_item()
			helpers.assert_eq(calls.render_ctx.commands.llm_toggle(), true)
			helpers.assert_eq(state.llm_enabled, false, "the paused switch turned the AI off")
			helpers.assert_eq(calls.saves, 1, "the off state is saved once")
			helpers.assert_eq(calls.bootstrap, 0, "turning it off starts nothing")
		end)
	end)

	helpers.it("keeps an off switch drawn, greyed, while the script is paused", function()
		local _, render_ctx = build_item(false, true)
		local rows = render(render_ctx)
		helpers.assert_eq(rows[1] and rows[1].title, "menu.llm.enable — menu.llm.save_unavailable",
			"the paused switch remains drawn with its declared unavailability reason")
		helpers.assert_eq(rows[1].disabled, true, "and be greyed, since it cannot run its transaction")
		helpers.assert_nil(rows[1].fn, "the disabled native row carries no click callback")
		helpers.assert_eq(render_ctx.commands.llm_toggle(), false, "a direct command that still reaches it is refused")
	end)

	helpers.it("ticks the same switch once the suggestions are on", function()
		local _, render_ctx = build_item(true)
		local rows = render(render_ctx)
		helpers.assert_eq(rows[1] and rows[1].title, "menu.llm.enable")
		helpers.assert_eq(rows[1] and rows[1].checked, true)
	end)

	-- ai-menu-no-clear: « Tout effacer (comportement du système) » sat under the
	-- switch and cleared a section with nothing for the system to do in its
	-- place; the maintainer retired it, and « Restaurer les valeurs conseillées »
	-- stays the only row between the switch and the separator.
	helpers.it("draws the restore row under the switch and no clear row", function()
		local _, render_ctx = build_item(true)
		helpers.assert_nil(render_ctx.commands["scope_clear"], "the AI menu registers no clear command")
		local rows = render(render_ctx)
		helpers.assert_eq(rows[2] and rows[2].title, "common.restore_recommended",
			"the restore row follows the switch")
		helpers.assert_eq(type(rows[2].fn), "function", "the restore row runs its scope command")
		for index, row in ipairs(rows) do
			helpers.assert_true(row.title ~= "common.clear_to_system",
				"row " .. index .. " of the AI submenu is a clear row")
		end
	end)

	-- A configuration saved by a newer version is read-only for the session:
	-- the switch and the restore named only the generic "resume or open
	-- Diagnostics" cause, which neither action can lift, and a restore row kept
	-- from an earlier build still ran its scope transaction.
	helpers.it("names a newer configuration on its greyed persistence rows and refuses their retained commands", function()
		with_activation("ollama", { true }, nil, function(_action, _state, calls)
			local read_only, scoped = false, 0
			package.loaded["settings.engine.migration.migrate"] = {
				read_only_reason = function() return read_only and "newer schema" or nil end,
				read_only_status = function() return read_only and "newer" or nil end,
			}
			calls.root_deps.apply_preference_scope = function()
				scoped = scoped + 1
				return true
			end
			calls.handler.build_item()
			local retained = calls.render_ctx
			read_only = true
			helpers.assert_eq(retained.commands.scope_restore(), false, "a retained restore rechecks the configuration")
			helpers.assert_eq(retained.commands.llm_toggle(), false, "a retained switch rechecks the configuration")
			helpers.assert_eq(scoped, 0, "no scope transaction runs on a read-only configuration")
			helpers.assert_eq(calls.saves, 0, "no preference save runs on a read-only configuration")

			calls.handler.build_item()
			local rows = render(calls.render_ctx)
			for index, label in ipairs({ "menu.llm.enable", "common.restore_recommended" }) do
				helpers.assert_eq(rows[index] and rows[index].title, label .. " — menu.read_only.newer_schema",
					label .. " names the newer configuration as its cause")
				helpers.assert_eq(rows[index].disabled, true, label .. " is greyed")
				helpers.assert_nil(rows[index].fn, label .. " has nothing to run")
			end
		end)
	end)
end)


helpers.describe("Active download shortcut shared frame", function()
	helpers.it("retains all three actual task predicates and the held focus callback", function()
		with_activation("ollama", { true }, nil, function(_, _, calls)
			local predecessor = package.loaded["updater.ui.download_window"]
			local focused = 0
			local owner = { focus = function() focused = focused + 1 end }
			local ok, detail = xpcall(function()
				package.loaded["updater.ui.download_window"] = owner
				helpers.assert_nil(calls.handler.build_download_item())
				for _, task in ipairs({ "download", "download_tail", "install" }) do
					calls.root_deps.active_tasks[task] = true
					local row = calls.handler.build_download_item()
					helpers.assert_eq(row.title, "menu.llm.show_download_window")
					helpers.assert_type(row.fn, "function")
					helpers.assert_nil(row.disabled)
					helpers.assert_nil(row.menu)
					row.fn()
					calls.root_deps.active_tasks[task] = nil
				end
				helpers.assert_eq(focused, 3)
				helpers.assert_eq(calls.saves, 0)
				helpers.assert_eq(calls.updates, 0)
			end, debug.traceback)
			package.loaded["updater.ui.download_window"] = predecessor
			helpers.assert_eq(rawequal(package.loaded["updater.ui.download_window"], predecessor), true)
			if not ok then error(detail, 0) end
		end)
	end)
	helpers.it("refuses an unbound declaration without losing the active task or triggering effects", function()
		with_activation("ollama", { true }, nil, function(_, _, calls)
			local renderer = package.loaded["menu.engine.manifest_menu"]
			local rows = renderer.get_array("llm_download_shortcut_frame")
			local original = rows[1]
			helpers.assert_not_nil(original)
			calls.root_deps.active_tasks.download = true
			local before = calls.handler.build_download_item()
			helpers.assert_eq(before.title, "menu.llm.show_download_window")
			local ok, detail = xpcall(function()
				rows[1] = { type = "command", id = "missing_download_owner", i18n = "menu.llm.show_download_window" }
				helpers.assert_nil(calls.handler.build_download_item())
				helpers.assert_eq(calls.root_deps.active_tasks.download, true)
				helpers.assert_eq(calls.saves, 0)
				helpers.assert_eq(calls.updates, 0)
				helpers.assert_eq(calls.notifications, 0)
			end, debug.traceback)
			rows[1] = original
			if not ok then error(detail, 0) end
			local repaired = calls.handler.build_download_item()
			helpers.assert_eq(repaired.title, before.title)
			helpers.assert_type(repaired.fn, "function")
			calls.root_deps.active_tasks.download = nil
			helpers.assert_nil(calls.handler.build_download_item())
		end)
	end)
end)


helpers.describe("Genuine temperature fixture dependency", function()
	helpers.it("binds real callbacks and refuses withdrawn declarations before parent publication", function()
		with_activation("ollama", { true }, nil, function(_, state, calls)
			local panel = package.loaded["ai.ui.menu.panels.temperature_panel"]
			helpers.assert_eq(rawequal(panel.build, calls.temperature_builder), true)
			local sets, resets = 0, 0
			local set = function() sets = sets + 1; return true end
			local reset = function() resets = resets + 1; return true end
			local ctx = { state = state, is_disabled = false,
				settings_mgr = { set_temperature = set, reset_temperature = reset,
					apply_setting_transaction = function() error("construction must not apply") end } }
			local rows = {}
			helpers.assert_type(panel.build(ctx, rows), "table")
			helpers.assert_eq(#rows, 1)
			helpers.assert_type(rows[1].action, "function")
			helpers.assert_eq(rows[1].action(), true)
			helpers.assert_eq(sets, 1)
			helpers.assert_eq(resets, 0)
			local declaration = package.loaded["menu.engine.manifest_menu"].get_array("llm_generation_temperature_control")
			local original = declaration[1]
			local ok, detail = xpcall(function()
				declaration[1] = { type = "command", id = "missing_temperature_owner", i18n = original.i18n }
				local refused = {}
				helpers.assert_nil(panel.build(ctx, refused))
				helpers.assert_eq(refused, {})
				helpers.assert_eq(calls.handler.build_item(), {})
				helpers.assert_eq(sets, 1)
				helpers.assert_eq(resets, 0)
				helpers.assert_eq(calls.saves, 0)
				helpers.assert_eq(calls.updates, 0)
			end, debug.traceback)
			declaration[1] = original
			if not ok then error(detail, 0) end
			helpers.assert_type(calls.handler.build_item().submenu, "table")
			local repaired = {}
			helpers.assert_type(panel.build(ctx, repaired), "table")
			helpers.assert_eq(repaired[1].action(), true)
			helpers.assert_eq(sets, 2)
		end)
	end)
end)


helpers.describe("actual transient download producer reaches completed root composition", function()
	for _, task in ipairs({ "download", "download_tail", "install" }) do
		helpers.it("publishes the exact completed native row and held focus callback: " .. task, function()
			with_activation("ollama", { true }, nil, function(_, _, calls)
				local owner_before = package.loaded["updater.ui.download_window"]
				local task_before = calls.root_deps.active_tasks[task]
				local focused, resumed, observed = 0, 0, nil
				local native_build = calls.handler.build_download_item
				local ok, detail = xpcall(function()
					package.loaded["updater.ui.download_window"] = { focus = function() focused = focused + 1 end }
					calls.root_deps.active_tasks[task] = true
					-- Observe the actual producer's completed result; this wrapper supplies no invented row.
					calls.handler.build_download_item = function(...)
						observed = native_build(...)
						return observed
					end
					-- The activation fixture deliberately exposes a subset renderer and key-only i18n.
					-- Root construction needs the genuine native binding and complete locale owners.
					local activation_logger = package.loaded["core.logger.engine.logger"]
					local owned = { "menu.ui.builder.builder", "menu.ui.builder.canvas_badge", "menu.engine.manifest_menu",
						"menu.engine.renderer", "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core", "core.logger.engine.logger" }
					local previous = {}
					for index, name in ipairs(owned) do previous[index] = package.loaded[name] end
					helpers.with_fresh_modules(owned, function()
						-- Retain the fixture's closed log functions; only genuine native read facts are missing.
						local closed_logger = {}
						for name, value in pairs(activation_logger) do closed_logger[name] = value end
						closed_logger.LEVELS = require("core.logger.engine").LEVELS
						closed_logger.current_level = closed_logger.LEVELS.WARNING
						package.loaded["core.logger.engine.logger"] = closed_logger
						helpers.assert_true(rawequal(closed_logger.LEVELS, require("core.logger.engine").LEVELS))
						helpers.assert_eq(closed_logger.current_level, require("core.logger.engine").LEVELS.WARNING)
						for name, value in pairs(activation_logger) do
							helpers.assert_true(rawequal(closed_logger[name], value), "closed root logger retains " .. name)
						end
						local native_i18n = require("core.i18n.engine.i18n")
						local native_locale = require("core.i18n.engine.locale")
						native_i18n.set_locale_injector(native_locale.set_locale)
						native_i18n.set_locale_no_reload("en")
						local native_renderer = require("menu.engine.manifest_menu")
						helpers.assert_type(native_renderer.get_root, "function")
						helpers.assert_type(native_renderer.native_composition, "function")
						helpers.assert_type(native_i18n.section, "function")
						helpers.assert_eq(native_locale.current_locale(), native_i18n.get_locale())
						local builder = require("menu.ui.builder.builder")
						local menu = builder.generate({ config = { log_level = 2 }, llm_handler = calls.handler,
							script_control = { toggle = function() resumed = resumed + 1 end } }, {}, {
							reload = function() return "reload-ack" end, quit = function() return "quit-ack" end })
						helpers.assert_type(observed, "table", "the actual active-task producer returns a finished row")
						helpers.assert_eq(menu[1].title, "")
						helpers.assert_not_nil(menu[1].image)
						helpers.assert_eq(menu[2], { title = "-" })
						helpers.assert_true(rawequal(menu[3], observed), "composition preserves the actual finished producer object")
						helpers.assert_eq(menu[4], { title = "-" })
						helpers.assert_eq(focused, 0)
						helpers.assert_eq(resumed, 0)
						menu[3].fn()
						helpers.assert_eq(focused, 1)
						menu[1].fn()
						helpers.assert_eq(resumed, 1)
						helpers.assert_eq(calls.saves, 0)
					end)
					for index, name in ipairs(owned) do
						helpers.assert_true(rawequal(package.loaded[name], previous[index]), "fresh root fixture restores " .. name)
					end
				end, debug.traceback)
				calls.handler.build_download_item = native_build
				calls.root_deps.active_tasks[task] = task_before
				package.loaded["updater.ui.download_window"] = owner_before
				if not ok then error(detail, 0) end
			end)
		end)
	end
end)


-- The oracle contains original catalogue captions and raw native checked-field
-- presence, frozen before the parent starts consuming its canonical group.
local function outer_parent_corpus()
	local file = assert(io.open(helpers.shared("tests/corpus/menus/macos_llm_outer_parent.json"), "rb"))
	local raw = file:read("*a"); file:close()
	return assert(require("core.fs.adapters.json_codec").decode(raw))
end

local function with_genuine_outer_parent(calls, callback)
	-- The actual API backend has no local health probe; no refresh port is suppressed.
	helpers.assert_eq(calls.root_deps.state.llm_backend, "api")
	local port = package.loaded["menu.engine.manifest_menu"]
	local before_build, before_group = port.build, port.group_row
	local activation_logger = package.loaded["core.logger.engine.logger"]
	local owned = { "menu.engine.manifest_menu", "menu.engine.renderer", "core.i18n.engine.i18n", "core.i18n.engine.locale", "core.i18n.engine.core", "core.logger.engine.logger" }
	local previous = {}
	for index, name in ipairs(owned) do previous[index] = package.loaded[name] end
	local ok, detail = xpcall(function()
		helpers.with_fresh_modules(owned, function()
			local closed_logger = {}
			for name, value in pairs(activation_logger) do closed_logger[name] = value end
			closed_logger.LEVELS = require("core.logger.engine").LEVELS
			closed_logger.current_level = closed_logger.LEVELS.WARNING
			package.loaded["core.logger.engine.logger"] = closed_logger
			local native_i18n, native_locale = require("core.i18n.engine.i18n"), require("core.i18n.engine.locale")
			native_i18n.set_locale_injector(native_locale.set_locale)
			native_i18n.set_locale_no_reload("en")
			local native = require("menu.engine.manifest_menu")
			local capture = {}
			-- The producer requires this genuine table at call time. Observe that
			-- owner, rather than the older port captured by its outer constructor.
			local actual_build = native.build
			helpers.assert_type(actual_build, "function")
			native.build = function(...)
				local args = { ... }
				local child = actual_build(...)
				if args[1] == "llm_menu" then
					capture.render_ctx, capture.child = args[5], child
				end
				return child
			end
			port.group_row = native.group_row
			local observed_ok, observed_detail = xpcall(function()
				callback(native, native_i18n, capture)
			end, debug.traceback)
			native.build = actual_build
			helpers.assert_true(rawequal(native.build, actual_build))
			if not observed_ok then error(observed_detail, 0) end
		end)
	end, debug.traceback)
	port.build, port.group_row = before_build, before_group
	for index, name in ipairs(owned) do
		helpers.assert_true(rawequal(package.loaded[name], previous[index]), "outer parent scope restores " .. name)
	end
	helpers.assert_true(rawequal(port.build, before_build))
	helpers.assert_true(rawequal(port.group_row, before_group))
	if not ok then error(detail, 0) end
end

helpers.describe("genuine shared outer IA parent", function()
	local corpus = outer_parent_corpus()
	helpers.assert_eq(#corpus.captions, 21)
	helpers.assert_eq(#corpus.states, 3)
	for _, expected in ipairs(corpus.captions) do
		helpers.it("retains original title, optional checked field and native subtree: " .. expected.locale, function()
			with_activation("api", { true }, nil, function(_, state, calls)
				with_genuine_outer_parent(calls, function(_, native_i18n, capture)
					native_i18n.set_locale_no_reload(expected.locale)
					for _, vector in ipairs(corpus.states) do
						if vector.value == "nil" then state.llm_enabled = nil
						else state.llm_enabled = vector.value == "true" end
						local item = calls.handler.build_item()
						helpers.assert_type(item, "table")
						helpers.assert_eq(item.label, expected.title)
						helpers.assert_eq(rawget(item, "checked") ~= nil, vector.checked_present)
						helpers.assert_eq(item.checked, vector.checked)
						helpers.assert_nil(item.action)
						helpers.assert_nil(item.disabled)
						helpers.assert_true(rawequal(item.submenu, capture.child), "actual completed native child remains identical")
						helpers.assert_true(#item.submenu >= 2, "real llm_menu supplies its switch and restore rows")
						helpers.assert_true(rawequal(item.submenu[1].fn, capture.render_ctx.commands.llm_toggle))
						helpers.assert_eq(calls.saves, corpus.construction_saves)
						helpers.assert_eq(calls.updates, corpus.construction_updates)
						helpers.assert_eq(calls.notifications, corpus.construction_notifications)
					end
				end)
			end)
		end)
	end
	for _, scenario in ipairs({ "withdrawn", "duplicate", "command", "wrong-platform" }) do
		helpers.it("refuses actual canonical parent " .. scenario .. " and repairs without side effects", function()
			with_activation("api", { true }, nil, function(_, state, calls)
				with_genuine_outer_parent(calls, function(native)
					state.llm_enabled = true
					local root = native.get_root()
					local original = root.llm_native_parent
					helpers.assert_eq(#original, 1)
					local row = original[1]
					local before = calls.handler.build_item()
					helpers.assert_not_nil(before)
					local changed = {}
					for key, value in pairs(row) do changed[key] = value end
					if scenario == "withdrawn" then root.llm_native_parent = {}
					elseif scenario == "duplicate" then root.llm_native_parent = { row, row }
					elseif scenario == "command" then changed.type = "command"; root.llm_native_parent = { changed }
					else changed.platforms = { "linux" }; root.llm_native_parent = { changed } end
					local ok, detail = xpcall(function()
						helpers.assert_nil(calls.handler.build_item(), "unadmitted parent is never published")
						helpers.assert_eq(state.llm_enabled, true)
						helpers.assert_eq(calls.saves, 0)
						helpers.assert_eq(calls.updates, 0)
						helpers.assert_eq(calls.notifications, 0)
					end, debug.traceback)
					root.llm_native_parent = original
					if not ok then error(detail, 0) end
					local repaired = calls.handler.build_item()
					helpers.assert_eq(repaired.label, before.label)
					helpers.assert_eq(repaired.checked, true)
				end)
			end)
		end)
	end
	helpers.it("uses actual canonical caption policy rather than the former hardcoded parent key", function()
		with_activation("api", { true }, nil, function(_, _, calls)
			with_genuine_outer_parent(calls, function(native, native_i18n)
				local row = native.get_array("llm_native_parent")[1]
				local predecessor = row.i18n
				local ok, detail = xpcall(function()
					row.i18n = "common.restore_recommended"
					local item = calls.handler.build_item()
					helpers.assert_eq(item.label, native_i18n.get("common.restore_recommended"))
					helpers.assert_true(item.label ~= native_i18n.get("menu.llm.title"))
					helpers.assert_eq(calls.saves, 0)
					helpers.assert_eq(calls.updates, 0)
				end, debug.traceback)
				row.i18n = predecessor
				if not ok then error(detail, 0) end
			end)
		end)
	end)
end)

helpers.describe("actual outer IA parent reaches real tray transport", function()
	helpers.it("hands the genuine completed child and toggle into the actual Builder", function()
		with_activation("api", { true }, nil, function(_, state, calls)
			state.llm_enabled = true
			local original_build = calls.handler.build_item
			local observed
			local ok, detail = xpcall(function()
				with_genuine_outer_parent(calls, function(_, native_i18n, capture)
					calls.handler.build_item = function(...)
						observed = original_build(...)
						return observed
					end
					helpers.with_fresh_modules({ "menu.ui.builder.builder", "menu.ui.builder.canvas_badge" }, function()
						local actual = require("menu.ui.builder.builder").generate({ config = { log_level = 2 },
							llm_handler = calls.handler, script_control = { toggle = function() error("draw never resumes") end } },
							{}, { reload = function() error("draw never reloads") end, quit = function() error("draw never quits") end })
						helpers.assert_type(observed, "table")
						local published, matches = nil, 0
						for _, row in ipairs(actual) do
							if row.title == native_i18n.get("menu.llm.title") then published, matches = row, matches + 1 end
						end
						helpers.assert_eq(matches, 1)
						helpers.assert_true(rawequal(observed.submenu, capture.child))
						helpers.assert_true(rawequal(published.menu, observed.submenu))
						helpers.assert_true(rawequal(published.menu[1].fn, capture.render_ctx.commands.llm_toggle))
						helpers.assert_nil(published.fn)
						helpers.assert_eq(published.checked, true)
						helpers.assert_eq(calls.saves, 0)
						helpers.assert_eq(calls.updates, 0)
						helpers.assert_eq(calls.notifications, 0)
					end)
				end)
			end, debug.traceback)
			calls.handler.build_item = original_build
			if not ok then error(detail, 0) end
		end)
	end)
end)
-- These subjects retain actual template/native renderer results. They supply
-- no hand-authored native row and restore the exact captured owner descriptors.
local function with_download_projection(calls, callback)
	local facade = package.loaded["menu.engine.manifest_menu"]
	local template, render = facade.template_rows, facade.render_rows
	local root = facade.get_root()
	local source = root.llm_download_shortcut_frame
	local declaration, platforms = source[1], source[1].platforms
	local old_id, old_i18n, old_platform = declaration.id, declaration.i18n, platforms[1]
	local window_before = package.loaded["updater.ui.download_window"]
	local task_before = calls.root_deps.active_tasks.download
	local focused, successor_focused = 0, 0
	local captured = { template = template, render = render, root = root, source = source,
		declaration = declaration, platforms = platforms }
	local ok, detail = xpcall(function()
		package.loaded["updater.ui.download_window"] = { focus = function() focused = focused + 1 end }
		calls.root_deps.active_tasks.download = true
		callback(facade, captured, function() return focused, successor_focused end,
			{ focus = function() successor_focused = successor_focused + 1 end })
	end, debug.traceback)
	package.loaded["menu.engine.manifest_menu"] = facade
	facade.template_rows, facade.render_rows = template, render
	root.llm_download_shortcut_frame = source
	source[1] = declaration
	declaration.id, declaration.i18n, platforms[1] = old_id, old_i18n, old_platform
	package.loaded["updater.ui.download_window"] = window_before
	calls.root_deps.active_tasks.download = task_before
	if not ok then error(detail, 0) end
end

helpers.describe("Actual download native projection custody", function()
	helpers.it("returns the actual completed command and retains the pre-projection focus owner", function()
		with_activation("ollama", { true }, nil, function(_, _, calls)
			with_download_projection(calls, function(facade, captured, counts, successor)
				local rows, native
				facade.template_rows = function(...)
					rows = captured.template(...)
					return rows
				end
				facade.render_rows = function(...)
					native = captured.render(...)
					package.loaded["updater.ui.download_window"] = successor
					return native
				end
				local item = calls.handler.build_download_item()
				helpers.assert_type(native, "table")
				helpers.assert_true(rawequal(item, native[1]), "return the actual renderer object, without native reallocation")
				helpers.assert_true(rawequal(item.fn, rows[1].action), "retain the actual command callback identity")
				helpers.assert_eq(item.title, "menu.llm.show_download_window")
				helpers.assert_nil(item.disabled)
				helpers.assert_nil(item.checked)
				helpers.assert_nil(item.menu)
				helpers.assert_eq(counts(), 0)
				item.fn()
				local focused, successor_focused = counts()
				helpers.assert_eq(focused, 1)
				helpers.assert_eq(successor_focused, 0)
				helpers.assert_eq(calls.saves, 0)
				helpers.assert_eq(calls.updates, 0)
			end)
		end)
	end)

	helpers.it("refuses a renderer withdrawn by the actual template before invoking its replacement", function()
		with_activation("ollama", { true }, nil, function(_, _, calls)
			with_download_projection(calls, function(facade, captured, counts)
				local observed = 0
				facade.template_rows = function(...)
					local rows = captured.template(...)
					facade.render_rows = function() observed = observed + 1 end
					return rows
				end
				helpers.assert_nil(calls.handler.build_download_item())
				helpers.assert_eq(observed, 0)
				helpers.assert_eq(counts(), 0)
				helpers.assert_eq(calls.root_deps.active_tasks.download, true)
				helpers.assert_eq(calls.saves, 0)
				helpers.assert_eq(calls.updates, 0)
				helpers.assert_eq(calls.notifications, 0)
				facade.template_rows, facade.render_rows = captured.template, captured.render
				helpers.assert_type(calls.handler.build_download_item().fn, "function", "exact descriptor repair accepts genuine projection")
			end)
		end)
	end)

	for _, scenario in ipairs({ "facade", "array", "record", "platform" }) do
		helpers.it("refuses custody withdrawal during the actual native projection: " .. scenario, function()
			with_activation("ollama", { true }, nil, function(_, _, calls)
				with_download_projection(calls, function(facade, captured, counts)
					local native
					local old_id, old_platform = captured.declaration.id, captured.platforms[1]
					facade.render_rows = function(...)
						native = captured.render(...)
						if scenario == "facade" then package.loaded["menu.engine.manifest_menu"] = nil
						elseif scenario == "array" then captured.root.llm_download_shortcut_frame = nil
						elseif scenario == "record" then captured.declaration.id = "missing_download_owner"
						else captured.platforms[1] = "linux" end
						return native
					end
					helpers.assert_nil(calls.handler.build_download_item())
					helpers.assert_type(native, "table", "withdrawal follows actual native construction")
					helpers.assert_type(native[1].fn, "function")
					helpers.assert_eq(counts(), 0)
					helpers.assert_eq(calls.root_deps.active_tasks.download, true)
					helpers.assert_eq(calls.saves, 0)
					helpers.assert_eq(calls.updates, 0)
					helpers.assert_eq(calls.notifications, 0)
					package.loaded["menu.engine.manifest_menu"] = facade
					captured.root.llm_download_shortcut_frame = captured.source
					captured.declaration.id, captured.platforms[1] = old_id, old_platform
					facade.render_rows = captured.render
					helpers.assert_type(calls.handler.build_download_item().fn, "function", "source repair accepts the genuine native result")
				end)
			end)
		end)
	end
end)


helpers.describe("IA protected configuration admission", function()
	for _, protect_before_build in ipairs({ true, false }) do
		helpers.it("IA toggle refuses protected configuration before effects (protected-ai-toggle "
			.. (protect_before_build and "build" or "stale") .. ")", function()
			local Migrate = require("settings.engine.migration.migrate")
			local registry = assert(Migrate.load_registry(helpers.driver_root() .. "../_shared/settings/data/config_schema/migrations.toml"))
			local path = "/controlled/ergopti-protected-ai-" .. (protect_before_build and "build" or "stale") .. ".toml"
			local source = "[_meta]\nschema_version = " .. (registry.current + 1) .. "\n[llm]\nenabled = true\n"
			local function protect()
				local outcome = Migrate.boot({
					path = path, driver = "hs", registry = registry,
					read = function(target) helpers.assert_eq(target, path); return source, "ok" end,
					create_backup = function() error("future source cannot acquire a backup") end,
					publish = function() error("future source cannot publish") end,
				})
				helpers.assert_eq(outcome.status, "newer", outcome.detail)
				helpers.assert_eq(outcome.read_only, true)
				return Migrate.read_only_reason(path)
			end
			local prior = package.loaded["settings.ui.menu.paths"]
			package.loaded["settings.ui.menu.paths"] = { get = function(key)
				helpers.assert_eq(key, "ConfigTomlPath")
				return path
			end }
			local ok, failure = xpcall(function()
				local reason
				if protect_before_build then reason = protect() end
				with_activation("mlx", { true }, nil, function(action, state, calls)
					local ready = calls.render_ctx.state_getters.llm_toggle_ready
					if not protect_before_build then
						helpers.assert_eq(ready(), true, "the same captured callback was genuinely ready before protection")
						reason = protect()
					end
					helpers.assert_eq(ready(), false)
					helpers.assert_eq(action(), false)
					helpers.assert_eq(state.llm_enabled, false)
					helpers.assert_eq(calls.bootstrap, 0)
					helpers.assert_eq(calls.requirements, 0)
					helpers.assert_eq(calls.offers, 0)
					helpers.assert_eq(calls.saves, 0)
					helpers.assert_eq(calls.updates, 0)
					helpers.assert_eq(calls.keymap_states, {})
					helpers.assert_eq(Migrate.read_only_reason(path), reason, "refusal retains exact migration custody")
				end)
			end, debug.traceback)
			package.loaded["settings.ui.menu.paths"] = prior
			if not ok then error(failure, 0) end
		end)
	end
end)
