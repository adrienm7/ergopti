--- _shared/tests/lua/layouts/manager/manager_bridge_editor_contract.lua

--- ==============================================================================
--- MODULE: Layout Editor Bridge Contract
--- DESCRIPTION:
--- The layout editor half of layouts/engine/manager_bridge.lua: opening the
--- editor and its window, its files, its composer, the navigation layer save and
--- the emulation without install.
---
--- FEATURES & RATIONALE:
--- 1. Each message is sent complete once, then with one field missing or of the
---    wrong type: the page is not trusted, and only the refusal separates the
---    two.
--- ==============================================================================

local M = {}

local World = require("tests.lua.layouts.manager.manager_bridge_world")

local LAST_SOURCE = { filename = "mine.toml", text = "x" }

--- Registers what the page learns when it opens.
--- @param helpers table The driver's test helpers.
local function register_offers(helpers)
	--- The offers of a page's initData.
	local function offers(options)
		local world = World.new(options)
		helpers.assert_eq(world.send({ action = "ready" }), true)
		local first = world.take()[1]
		helpers.assert_eq({ first[1], first[2].strings, first[2].state.platform }, { "initData", { title = "Titre" }, "linux" })
		first[2].strings, first[2].state = nil, nil
		return first[2]
	end

	--- The complete offers, all on but the named ones.
	local function expected(editor_window, absent)
		local all = { source_editor = true, source_pick = true, source_export = true, nav_apply = true, emulate = true }
		for _, name in ipairs({ "keystats", "studio_store", "studio_workspace", "lua_export", "setup_stub",
			"studio_hotstrings", "studio_corpus_text", "source_saved" }) do all[name] = editor_window end
		for _, name in ipairs(absent or {}) do all[name] = false end
		return all
	end

	helpers.describe("layout editor offers (shared contract)", function()
		helpers.it("offers the Studio's tools in the editor window alone", function()
			helpers.assert_eq(offers({ editor_window = true }), expected(true))
			helpers.assert_eq(offers({}), expected(false))
			helpers.assert_eq(offers({ editor_window = "yes" }), expected(false), "only true makes an editor window")
		end)

		helpers.it("offers nothing a host cannot answer", function()
			local needs = {
				source_open = "source_editor", source_save = "source_editor", pick_source = "source_pick",
				source_export = "source_export", apply_nav = "nav_apply", emulate = "emulate", composer_emulate = "emulate",
				read_keystats = "keystats", studio_list = "studio_store", studio_save = "studio_store",
				studio_remove = "studio_store", studio_profile_load = "studio_store", studio_profile_save = "studio_store",
				studio_workspace_load = "studio_workspace", studio_workspace_save = "studio_workspace",
				source_export_step = "lua_export", studio_setup_stub = "setup_stub", read_hotstrings = "studio_hotstrings",
				read_corpus_text = "studio_corpus_text", source_saved = "source_saved",
			}
			for collaborator, offer in pairs(needs) do
				helpers.assert_eq(offers({ editor_window = true, without = { collaborator } }), expected(true, { offer }), collaborator)
			end
		end)
	end)
end

--- Registers how the editor and its window open.
--- @param helpers table The driver's test helpers.
local function register_opening(helpers)
	helpers.describe("layout editor opening (shared contract)", function()
		helpers.it("shows the last source as soon as the editor window's page is ready, once", function()
			local world = World.new({ editor_window = true })
			world.send({ action = "ready" })
			local events = world.take()
			helpers.assert_eq({ events[1][1], events[2], events[3], events[4], #events },
				{ "initData", { "take_tab" }, { "take_nav" }, { "source_open" }, 4 })
			World.assert_completed(helpers, world, "source_open", { LAST_SOURCE }, { { "sourceData", LAST_SOURCE } })
			world.send({ action = "ready" })
			helpers.assert_eq(#world.take(), 3, "a reloaded page keeps the source it is on")
		end)

		helpers.it("opens the editor of the manager's page once that page is ready", function()
			local world = World.new()
			helpers.assert_eq(world.controller.open_editor(), true)
			helpers.assert_eq(world.take(), {}, "a page that is not ready cannot show it")
			world.send({ action = "ready" })
			local events = world.take()
			helpers.assert_eq({ events[2], events[3], #events }, { { "refresh" }, { "source_open" }, 3 })
			helpers.assert_eq(world.controller.open_editor(), true)
			helpers.assert_eq(world.take(), { { "source_open" } }, "a ready page shows it at once")
			helpers.assert_eq(world.levels, {})
		end)

		helpers.it("opens no editor without the source operations", function()
			for _, missing in ipairs({ "source_open", "source_save" }) do
				local world = World.new({ without = { missing } })
				helpers.assert_eq(world.controller.open_editor(), false)
				helpers.assert_eq(world.levels, { "warn" })
				World.assert_refused(helpers, world, { action = "open_editor" }, missing)
			end
		end)

		helpers.it("opens the editor window the host has", function()
			local world = World.new()
			World.assert_taken(helpers, world, { action = "open_editor" }, { { "open_editor_window" } })
			world.returns.open_editor_window = false
			helpers.assert_eq(world.send({ action = "open_editor" }), false, "the host could not open it")
			World.assert_refused(helpers, World.new({ without = { "open_editor_window" } }), { action = "open_editor" }, "no window")
		end)
	end)
end

--- Registers the tab and the navigation layer an entry asks the Studio for.
--- @param helpers table The driver's test helpers.
local function register_entries(helpers)
	local cases = {
		{ show = "show_tab", take = "take_tab", answer = "studioTab", value = "edit" },
		{ show = "show_nav", take = "take_nav", answer = "studioNav", value = { text = "[layers]", hold = "caps" } },
	}
	helpers.describe("Studio entries (shared contract)", function()
		for _, case in ipairs(cases) do
			helpers.it("hands over what " .. case.take .. " holds once the page is ready", function()
				local world = World.new({ editor_window = true })
				world.returns[case.take] = case.value
				local show = world.controller[case.show]
				helpers.assert_eq(show(), false, "the page is not ready")
				helpers.assert_eq(world.take(), {}, "a pending entry is kept for the ready page")
				world.send({ action = "ready" })
				local pushed = 0
				for _, event in ipairs(world.take()) do
					if event[1] == case.answer then pushed = pushed + 1; helpers.assert_eq(event[2], case.value) end
				end
				helpers.assert_eq(pushed, 1)
				helpers.assert_eq(show(), true)
				helpers.assert_eq(world.take(), { { case.take }, { case.answer, case.value } })
				world.returns.push = false
				helpers.assert_eq(show(), false, "a page that refused it did not show it")
				world.returns.push, world.returns[case.take], world.events = nil, nil, {}
				helpers.assert_eq(show(), false, "nothing is pending")
				helpers.assert_eq(world.take(), { { case.take } })
			end)

			helpers.it("leaves " .. case.take .. " alone in another window or on another host", function()
				local manager = World.new()
				manager.returns[case.take] = case.value
				manager.send({ action = "ready" })
				manager.take()
				helpers.assert_eq(manager.controller[case.show](), false)
				helpers.assert_eq(manager.take(), {})
				local bare = World.new({ editor_window = true, without = { case.take } })
				bare.send({ action = "ready" })
				helpers.assert_eq(bare.controller[case.show](), false)
			end)
		end
	end)
end

--- Registers the editor's files and downloads.
--- @param helpers table The driver's test helpers.
local function register_files(helpers)
	local function refused(world, message, why) World.assert_refused(helpers, world, message, why) end

	helpers.describe("layout editor files (shared contract)", function()
		helpers.it("opens and saves a source through the registry", function()
			local world = World.new()
			World.assert_taken(helpers, world, { action = "source_open" }, { { "source_open" } })
			World.assert_completed(helpers, world, "source_open", { {} }, { { "sourceData", {} } })
			World.assert_taken(helpers, world, { action = "source_save", filename = "a.toml", text = "t", compiled = { "c" }, path = "/etc" },
				{ { "source_save", { filename = "a.toml", text = "t", compiled = { "c" } } } })
			World.assert_completed(helpers, world, "source_save", { true, nil, nil, "a.toml", n = 4 },
				{ { "sourceResult", { ok = true, filename = "a.toml" } } })
			World.assert_completed(helpers, world, "source_save", { false, "too_large", 12 },
				{ { "sourceResult", { ok = false, code = "too_large", detail = "12" } } })
			refused(world, { action = "source_save", text = "t" }, "no file name")
			refused(world, { action = "source_save", filename = "a.toml" }, "no text")
			for _, missing in ipairs({ "source_open", "source_save" }) do
				refused(World.new({ without = { missing } }), { action = "source_open" }, missing)
			end
		end)

		helpers.it("writes a download through the registry", function()
			local world = World.new()
			World.assert_taken(helpers, world, { action = "source_export", filename = "a.klc", data = "YQ==", path = "/etc" },
				{ { "source_export", { filename = "a.klc", data = "YQ==" } } })
			World.assert_completed(helpers, world, "source_export", { true, nil, nil, "/home/a.klc", n = 4 },
				{ { "exportResult", { ok = true, path = "/home/a.klc" } } })
			World.assert_completed(helpers, world, "source_export", { false, "write_failed", 28 },
				{ { "exportResult", { ok = false, code = "write_failed", detail = "28" } } })
			refused(world, { action = "source_export", data = "YQ==" }, "no file name")
			refused(world, { action = "source_export", filename = "a.klc" }, "no bytes")
			refused(World.new({ without = { "source_export" } }),
				{ action = "source_export", filename = "a.klc", data = "YQ==" }, "no operation")
		end)

		helpers.it("hands over the file picked in the native panel", function()
			local world = World.new()
			World.assert_taken(helpers, world, { action = "source_pick" }, { { "pick_source" } })
			World.assert_completed(helpers, world, "pick_source", { LAST_SOURCE }, { { "sourcePicked", LAST_SOURCE } })
			refused(World.new({ without = { "pick_source" } }), { action = "source_pick" }, "no panel")
		end)

		helpers.it("saves the navigation layer and answers what became of it", function()
			local world = World.new()
			World.assert_taken(helpers, world, { action = "nav_save", text = "[layers]" }, { { "apply_nav", "[layers]" } })
			local answers = {
				{ { saved = true, applied = true, errors = { "e" } }, { saved = true, applied = true, errors = { "e" } } },
				{ { saved = "yes", applied = 1, errors = "e" }, { saved = false, applied = false, errors = {} } },
				{ "refused", { saved = false, applied = false, errors = {} } },
				{ 5, { saved = false, applied = false, errors = {} } },
			}
			for _, answer in ipairs(answers) do
				World.assert_completed(helpers, world, "apply_nav", { answer[1] }, { { "navResult", answer[2] } })
			end
			refused(world, { action = "nav_save" }, "no text")
			refused(World.new({ without = { "apply_nav" } }), { action = "nav_save", text = "x" }, "no save")
		end)
	end)
end

--- Registers « Install and use » and « Emulate without installing ».
--- @param helpers table The driver's test helpers.
local function register_composer(helpers)
	--- A complete message, with the fields a case changes.
	local function message(action, changes)
		local built = { action = action, source = "s", keylayout = "k" }
		for name, value in pairs(changes or {}) do built[name] = value end
		return built
	end
	--- A composerResult and the state that follows it.
	local function ended(action, fields)
		local result = { action = action, ok = false, used = false, pending = false, consent = false }
		for name, value in pairs(fields) do result[name] = value end
		return { { "composerResult", result }, { "updateState" } }
	end
	--- A message is refused without its texts, or with a field of the wrong type.
	local function refuses(action, extra_fields)
		local world = World.new()
		for _, name in ipairs({ "source", "keylayout" }) do
			World.assert_refused(helpers, world, message(action, { [name] = 5 }), name .. " is not text")
		end
		for _, name in ipairs(extra_fields) do
			World.assert_refused(helpers, world, message(action, { [name] = 5 }), name .. " is not text")
		end
		World.assert_refused(helpers, world, message(action, { declaration = {} }), "a retired declaration")
		World.assert_refused(helpers, World.new({ without = { action } }), message(action), "a registry without it")
	end

	helpers.describe("layout composer messages (shared contract)", function()
		helpers.it("lists the composer's sources", function()
			local world = World.new()
			World.assert_taken(helpers, world, { action = "composer_open" }, { { "composer_open" } })
			World.assert_completed(helpers, world, "composer_open", { { "ergol" } }, { { "composerData", { "ergol" } } })
		end)

		helpers.it("installs a composed layout, then reloads the emulation of the composed one", function()
			local world = World.new()
			World.assert_taken(helpers, world, message("composer_save", { emulation = "e", target = "t", use = true }),
				{ { "composer_save", { source = "s", keylayout = "k", emulation = "e", target = "t", use = true } } })
			World.assert_taken(helpers, world, message("composer_save", { use = "yes" }),
				{ { "composer_save", { source = "s", keylayout = "k", use = false } } })
			local saved = ended("composer_save", { ok = true, used = true, pending = true, consent = true })
			table.insert(saved, 1, { "layout_changed", "composed" })
			World.assert_completed(helpers, world, "composer_save",
				{ true, nil, nil, true, { pending_activation = true, consent = true }, n = 5 }, saved)
			World.assert_completed(helpers, world, "composer_save", { false, "invalid", 3, "yes", "installed" },
				ended("composer_save", { code = "invalid", detail = "3" }))
			World.assert_completed(helpers, world, "composer_save", { false, "invalid", nil, nil, {}, n = 5 },
				ended("composer_save", { code = "invalid" }))
			refuses("composer_save", { "emulation", "target" })
		end)

		helpers.it("emulates a composed layout once its source is stored", function()
			local world = World.new()
			World.assert_taken(helpers, world, message("composer_emulate", { emulation = "e", target = "t", use = true }),
				{ { "composer_emulate", { source = "s", keylayout = "k", emulation = "e" } } })
			World.assert_taken(helpers, world, message("composer_emulate"),
				{ { "composer_emulate", { source = "s", keylayout = "k" } } })
			World.assert_completed(helpers, world, "composer_emulate", { true, nil, nil, "composed", n = 4 },
				{ { "emulate", "composed" } })
			World.assert_completed(helpers, world, "emulate", { true }, ended("composer_emulate", { ok = true, used = true }))
			World.assert_completed(helpers, world, "emulate", { false, "settings", 9 },
				ended("composer_emulate", { code = "settings", detail = "9" }))
			World.assert_completed(helpers, world, "emulate", { false }, ended("composer_emulate", { code = "emulate_failed" }))
			World.assert_completed(helpers, world, "composer_emulate", { false, "invalid", 4 },
				ended("composer_emulate", { code = "invalid", detail = "4" }))
			refuses("composer_emulate", { "emulation" })
			World.assert_refused(helpers, World.new({ without = { "emulate" } }), message("composer_emulate"), "no emulation")
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	register_offers(helpers)
	register_opening(helpers)
	register_entries(helpers)
	register_files(helpers)
	register_composer(helpers)
end

return M
