--- tests/unit/hotstrings/ui/test_hotstrings_config_messages.lua

--- ==============================================================================
--- MODULE: Hotstring Settings Window Message Tests
--- DESCRIPTION:
--- What each message of the delay and color page writes, for built-in,
--- personal and extension categories, what the running engine is told, and
--- every message that is refused or fails.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_window = require("tests.support.hotstrings.config_window_fixture").with_window
local Files = require("hotstrings.engine.catalogue.personal_files")

local PERSONAL = Files.describe({ "mine.toml" }).id
local COMMON = { "magickey", "autocorrection", "rolls", "sfbsreduction", "distancesreduction", "personal" }





-- ===============================
-- ===============================
-- ======= 1/ Harness ============
-- ===============================
-- ===============================

--- Runs the real window controller over a recording store and engine.
local function with_store(run)
	with_window(function(window, state)
		local world = { window = window, state = state, writes = {}, applied = {}, delays = {},
			enabled = {}, refreshes = 0, resolved = {} }
		local config = package.loaded["hotstrings.engine.catalogue.config"]
		local function write(kind, ...)
			world.writes[#world.writes + 1] = { kind, ... }
			if world.on_write then world.on_write(kind, ...) end
			return world.refuse == nil or not world.refuse(kind, ...)
		end
		config.set_override = function(name, sec, field, value) return write("set", name, sec or "", field, value) end
		config.clear_override = function(name, sec, field) return write("clear", name, sec or "", field or "*") end
		config.get_sections = function() return { { name = "s", description = "S" } } end
		config.resolve = function(name)
			world.resolved[#world.resolved + 1] = tostring(name)
			return world.resolution or { delay = 0.4 }
		end
		local keymap = package.loaded["hotstrings.engine.expander"]
		keymap.DELAY_KEY_TO_CATEGORY = { k_roll = "rolls", k_roll2 = "rolls", k_magic = "magickey" }
		keymap.set_delay = function(key, delay) world.delays[#world.delays + 1] = { key, delay } end
		world.keymap = keymap
		package.loaded["settings.engine.preferences.personal_file_controls"].apply = function(binding, sec, field, value)
			world.applied[#world.applied + 1] = { binding.record.path, sec or "", field, value }
			return world.refuse == nil
		end
		package.loaded["hotstrings.ui.menu.language_rows"] = {
			disabled_entries_view = function() return {} end,
			enable_entry = function(key)
				world.enabled[#world.enabled + 1] = key
				return world.enable_answer
			end }
		window._on_config_changed = function() world.refreshes = world.refreshes + 1 end
		--- One message as the page posts it.
		function world.send(body) return window._on_message({ body = body }) end
		run(world)
	end)
end

--- Renders the page state once, which is what captures a personal file's binding.
local function adopt(world)
	package.loaded["hotstrings.engine.catalogue.personal_hotstrings"].adoptions = function()
		return { { owner = PERSONAL, path = "/p/mine.toml", source = { label = "Mine", components = {} } } }
	end
	package.loaded["settings.engine.preferences.personal_file_controls"].capture = function()
		return { record = { path = "/p/mine.toml", content = "" } }
	end
	package.loaded["core.text.engine.toml.reader"].parse = function() return {}, true end
	helpers.assert_eq(world.window.open(), true)
	world.state.options[1].on_navigation("didFinishNavigation")
end

--- The single write one message made.
local function only_write(world, body, committed)
	world.writes = {}
	helpers.assert_eq(world.send(body), committed ~= false)
	helpers.assert_eq(#world.writes, 1)
	return world.writes[1]
end

--- The actions of the page with what each writes on a section or a file.
local FIELD_ACTIONS = {
	{ body = { action = "set_delay", ms = 250 }, kind = "set", field = "delay", value = 0.25 },
	{ body = { action = "clear_delay" }, kind = "clear", field = "delay" },
	{ body = { action = "set_color", hex = "#ff0000" }, kind = "set", field = "color", value = "#ff0000" },
	{ body = { action = "clear_color" }, kind = "clear", field = "color" },
	{ body = { action = "set_tooltip", show_tooltip = false }, kind = "set", field = "show_tooltip", value = false },
	{ body = { action = "set_tooltip", show_tooltip = true }, kind = "set", field = "show_tooltip", value = true },
	{ body = { action = "clear_tooltip" }, kind = "clear", field = "show_tooltip" },
	{ body = { action = "set_priority", priority = 7 }, kind = "set", field = "priority", value = 7 },
	{ body = { action = "clear_priority" }, kind = "clear", field = "priority" },
}

local function message(base, extra)
	local body = {}
	for key, value in pairs(base) do body[key] = value end
	for key, value in pairs(extra) do body[key] = value end
	return body
end





-- ===============================
-- ===============================
-- ======= 2/ Writes =============
-- ===============================
-- ===============================

helpers.describe("hotstring settings window: what a change writes", function()
	helpers.it("writes built-in and extension settings under their override key", function()
		local targets = {
			{ extra = { group = "common", category = "rolls", section = "s" }, key = "rolls" },
			{ extra = { category = "rolls", section = "s" }, key = "rolls" },
			{ extra = { group = "ext:alpha", ext_id = "alpha", category = "ext:alpha:a", section = "s" },
				key = "ext.alpha" },
			{ extra = { group = "ext:alpha", category = "ext:alpha:a", section = "s" }, key = "ext:alpha:a" },
		}
		for _, target in ipairs(targets) do
			with_store(function(world)
				for _, action in ipairs(FIELD_ACTIONS) do
					local write = only_write(world, message(action.body, target.extra))
					helpers.assert_eq(write, { action.kind, target.key, "s", action.field, action.value })
				end
				helpers.assert_eq(world.refreshes, #FIELD_ACTIONS)
				helpers.assert_eq(#world.delays, 0, "a section delay waits for a reload")
			end)
		end
	end)

	helpers.it("lets the action decide, whatever else the message carries", function()
		with_store(function(world)
			adopt(world)
			local stray = { ms = 5, priority = 5, hex = "#000000", show_tooltip = true }
			for _, extra in ipairs({ { category = "rolls" }, { group = "ext:a", ext_id = "a", category = "x" },
				{ group = "personal", category = PERSONAL } }) do
				for _, action in ipairs({ "clear_delay", "clear_priority" }) do
					world.writes, world.applied = {}, {}
					world.send(message(message({ action = action }, stray), extra))
					local write = world.writes[1] or world.applied[1]
					helpers.assert_eq(write[1] == "set" or write[4] ~= nil and world.applied[1] ~= nil, false, action)
				end
			end
		end)
	end)

	helpers.it("patches a personal file with each change", function()
		with_store(function(world)
			adopt(world)
			for _, action in ipairs(FIELD_ACTIONS) do
				world.applied = {}
				helpers.assert_eq(world.send(message(action.body,
					{ group = "personal", category = PERSONAL, section = "My section" })), true)
				helpers.assert_eq(world.applied, { { "/p/mine.toml", "My section", action.field, action.value } })
			end
			helpers.assert_eq(#world.writes, 0)
			helpers.assert_eq(world.refreshes, #FIELD_ACTIONS)
			world.send({ action = "set_delay", ms = 100, group = "personal", category = PERSONAL, section = "" })
			helpers.assert_eq(#world.delays, 0, "the engine reads personal delays from the file")
		end)
	end)

	helpers.it("answers false and notifies nothing when a write is refused", function()
		with_store(function(world)
			adopt(world)
			world.refuse = function() return true end
			for _, extra in ipairs({ { group = "common", category = "rolls" },
				{ group = "ext:a", ext_id = "a", category = "x" }, { group = "personal", category = PERSONAL } }) do
				helpers.assert_eq(world.send(message({ action = "clear_delay" }, extra)), false)
			end
			helpers.assert_eq(world.refreshes, 0)
			helpers.assert_eq(#world.delays, 0)
		end)
	end)
end)

helpers.describe("hotstring settings window: what a change writes (2)", function()
	helpers.it("refuses an unknown action and an unknown personal file", function()
		with_store(function(world)
			helpers.assert_eq(world.send({ action = "clear_delay", group = "personal", category = PERSONAL }), false)
			helpers.assert_contains(world.state.errors[1], "unknown native category")
			adopt(world)
			for _, group in ipairs({ "common", "ext:a", "personal" }) do
				helpers.assert_eq(world.send({ action = "nonsense", group = group, category = PERSONAL }), false)
			end
			helpers.assert_eq({ #world.writes, #world.applied, world.refreshes }, { 0, 0, 0 })
		end)
	end)

	helpers.it("accepts the limits of a delay and a priority", function()
		with_store(function(world)
			local rolls = { category = "rolls" }
			for _, ms in ipairs({ 0, 3600000 }) do
				helpers.assert_eq(only_write(world, message({ action = "set_delay", ms = ms }, rolls))[5], ms / 1000)
			end
			for _, priority in ipairs({ 0, 100 }) do
				helpers.assert_eq(only_write(world,
					message({ action = "set_priority", priority = priority }, rolls))[5], priority)
			end
		end)
	end)
end)

helpers.describe("hotstring settings window: what a change writes (2)", function()
	helpers.it("refuses a malformed message before any write, saying why", function()
		with_store(function(world)
			local refused = {
				{ "section", { action = "clear_delay", section = "a.b" } },
				{ "section", { action = "clear_delay", group = "personal", category = "rolls", section = "a.b" } },
				{ "section", { action = "clear_delay", category = PERSONAL, section = "a.b" } },
				{ "section", { action = "clear_delay", group = "personal", category = PERSONAL, section = 4 } },
				{ "color", { action = "set_color", hex = "red" } },
				{ "color", { action = "set_color" } },
				{ "color", { action = "set_color", group = "personal", category = PERSONAL, hex = "red" } },
				{ "delay", { action = "set_delay" } },
				{ "delay", { action = "set_delay", ms = "250" } },
				{ "delay", { action = "set_delay", ms = 1.5 } },
				{ "delay", { action = "set_delay", ms = -1 } },
				{ "delay", { action = "set_delay", ms = 3600001 } },
				{ "priority", { action = "set_priority" } },
				{ "priority", { action = "set_priority", priority = 101 } },
				{ "priority", { action = "set_priority", priority = -1 } },
				{ "priority", { action = "set_priority", priority = 1.5 } },
				{ "tooltip", { action = "set_tooltip" } },
				{ "tooltip", { action = "set_tooltip", show_tooltip = "true" } },
			}
			for index, case in ipairs(refused) do
				case[2].category = case[2].category or "rolls"
				world.state.errors = {}
				world.state.errors[1] = nil
				helpers.assert_eq(world.send(case[2]), false, "case " .. index)
				local logged = world.state.errors[#world.state.errors]
				helpers.assert_contains(logged, "invalid " .. (case[1] == "tooltip" and "tooltip" or case[1]))
			end
			helpers.assert_eq({ #world.writes, world.refreshes }, { 0, 0 })
		end)
	end)

	helpers.it("ignores what is not a message", function()
		with_store(function(world)
			for _, raw in ipairs({ "x", {}, { body = "x" }, { body = {} }, { body = { action = 4 } } }) do
				helpers.assert_eq(world.window._on_message(raw), false)
			end
			helpers.assert_eq(world.window._on_message(nil), false)
			helpers.assert_eq({ #world.writes, #world.state.errors, world.refreshes }, { 0, 0, 0 })
		end)
	end)

	helpers.it("turns a never-corrected word back on and sends the new list", function()
		with_store(function(world)
			adopt(world)
			local view = world.state.views[1]
			local sent = view.javascript
			world.enable_answer = true
			helpers.assert_eq(world.send({ action = "enable_entry", key = "word" }), true)
			world.enable_answer = false
			helpers.assert_eq(world.send({ action = "enable_entry", key = "gone" }), false)
			helpers.assert_eq(world.enabled, { "word", "gone" })
			helpers.assert_eq(view.javascript, sent + 2)
			helpers.assert_eq(#world.writes, 0)
		end)
	end)
end)





-- ===============================
-- ===============================
-- ======= 3/ Bulk And Engine ====
-- ===============================
-- ===============================

helpers.describe("hotstring settings window: bulk changes and the engine", function()
	helpers.it("resets every built-in category and its sections, then the engine delays", function()
		with_store(function(world)
			helpers.assert_eq(world.send({ action = "reset_all" }), true)
			local expected = {}
			for _, name in ipairs(COMMON) do
				expected[#expected + 1] = { "clear", name, "", "*" }
				expected[#expected + 1] = { "clear", name, "s", "*" }
			end
			helpers.assert_eq(world.writes, expected)
			helpers.assert_eq(#world.delays, 2)
			helpers.assert_eq(world.refreshes, 1)
		end)
	end)

	helpers.it("grays every built-in category and drops the section colors", function()
		with_store(function(world)
			helpers.assert_eq(world.send({ action = "set_all_grey" }), true)
			local grey
			for _, preset in ipairs(require("core.ui._generated.native_theme_data").hotstring_palette) do
				if preset.name == "gray" then grey = preset.hex end
			end
			local expected = {}
			for _, name in ipairs(COMMON) do
				expected[#expected + 1] = { "set", name, "", "color", grey }
				expected[#expected + 1] = { "clear", name, "s", "color" }
			end
			helpers.assert_eq(world.writes, expected)
			helpers.assert_eq(world.refreshes, 1)
		end)
	end)

	helpers.it("stops a bulk change at the first refused write", function()
		for _, action in ipairs({ "reset_all", "set_all_grey" }) do
			for _, stop in ipairs({ 1, 2 }) do
				with_store(function(world)
					world.refuse = function() return #world.writes == stop end
					helpers.assert_eq(world.send({ action = action }), false)
					helpers.assert_eq({ #world.writes, world.refreshes }, { stop, 0 })
				end)
			end
		end
	end)

	helpers.it("stops writing once its window closed", function()
		local cases = { { "reset_all", 1 }, { "reset_all", 2 }, { "reset_all", 12 },
			{ "set_all_grey", 1 }, { "set_all_grey", 2 } }
		for _, case in ipairs(cases) do
			with_store(function(world)
				helpers.assert_eq(world.window.open(), true)
				world.on_write = function()
					if #world.writes == case[2] then world.window.close() end
				end
				helpers.assert_eq(world.state.callbacks[1]({ body = { action = case[1] } }), false)
				helpers.assert_eq({ #world.writes, world.refreshes, #world.delays }, { case[2], 0, 0 })
			end)
		end
		with_store(function(world)
			world.window.open()
			world.on_write = function() world.window.close() end
			local answer = world.state.callbacks[1]({ body = { action = "set_delay", ms = 5, category = "rolls" } })
			helpers.assert_eq({ answer, world.refreshes, #world.delays }, { false, 0, 0 })
		end)
	end)
end)

helpers.describe("hotstring settings window: bulk changes and the engine (2)", function()
	helpers.it("tells the engine a file-level delay once, with the resolved value", function()
		for _, action in ipairs({ { action = "set_delay", ms = 250 }, { action = "clear_delay" } }) do
			with_store(function(world)
				helpers.assert_eq(world.send(message(action, { category = "magickey" })), true)
				helpers.assert_eq(world.delays, { { "k_magic", 0.4 } })
				world.delays = {}
				world.send(message(action, { category = "rolls" }))
				helpers.assert_eq(#world.delays, 1)
				helpers.assert_eq(world.delays[1][2], 0.4)
			end)
		end
	end)

	helpers.it("leaves the engine alone when it cannot be told", function()
		local cases = {
			function(world) world.keymap.set_delay = nil end,
			function(world) world.keymap.DELAY_KEY_TO_CATEGORY = nil end,
			function(world) world.resolution = { delay = "1" } end,
			function(world) world.resolution = "none" end,
			function(world) world.keymap.set_delay = function() error("engine") end end,
			function() package.loaded["hotstrings.engine.expander"] = true end,
		}
		for _, arrange in ipairs(cases) do
			with_store(function(world)
				arrange(world)
				helpers.assert_eq(world.send({ action = "clear_delay", category = "rolls" }), true)
				helpers.assert_eq({ #world.delays, world.refreshes }, { 0, 1 })
			end)
		end
		with_store(function(world)
			world.send({ action = "clear_delay" })
			world.send({ action = "clear_delay", category = "" })
			world.send({ action = "clear_color", category = "rolls" })
			helpers.assert_eq(#world.resolved, 0, "no delay changed for a named category")
		end)
	end)

	helpers.it("closes the window when the page asks", function()
		with_store(function(world)
			world.window.open()
			helpers.assert_eq(world.state.callbacks[1]({ body = { action = "close" } }), true)
			helpers.assert_eq(world.state.views[1].deletes, 1)
			helpers.assert_eq(world.window.window(), nil)
		end)
	end)
end)
