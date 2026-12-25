--- _shared/tests/lua/menu_renderer/renderer_mut_a_instance.lua

--- ==============================================================================
--- MODULE: Renderer Instance Contract
--- DESCRIPTION:
--- Pins what one renderer instance is before it draws a menu: what new()
--- refuses and with which words, how the manifest is read and cached, the row
--- references, the platform filter, the declared predicates and the accessors.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local NONE, answers = Fixture.NONE, Fixture.answers

--- Runs a body while the logger new() reports to is recorded.
--- @param body function Receives the lines.
local function with_boot_lines(body)
	local Boot = require("core.logger.engine.shim")
	local previous, lines = Boot.error, {}
	Boot.error = Fixture.logger(lines).error
	local ok, failure = pcall(body, lines)
	Boot.error = previous
	if not ok then error(failure, 0) end
end

local function complete()
	return {
		platform = "linux",
		manifest_path = function() return Fixture.SOURCE end,
		json_decode = function() return {} end,
		i18n = Fixture.i18n(),
		logger = Fixture.logger({}),
	}
end


local function cases_new()
	h.it("refuses each malformed dependency with its own words", function()
		local noop = function() end
		local cases = {
			{ "platform", NONE, "deps.platform must be a non-empty string", "deps.platform missing" },
			{ "platform", "", "deps.platform must be a non-empty string", "deps.platform missing" },
			{ "platform", 3, "deps.platform must be a non-empty string", "deps.platform missing" },
			{ "manifest_path", "/menu.json", "deps.manifest_path must be a function", "deps.manifest_path missing" },
			{ "json_decode", NONE, "deps.json_decode must be a function", "deps.json_decode missing" },
			{ "i18n", NONE, "deps.i18n must expose get() and section()", "deps.i18n missing" },
			{ "i18n", { get = noop }, "deps.i18n must expose get() and section()", "deps.i18n missing" },
			{ "i18n", { section = noop }, "deps.i18n must expose get() and section()", "deps.i18n missing" },
			{ "logger", NONE, "deps.logger must expose warn() and error()", "deps.logger missing" },
			{ "logger", { warn = noop }, "deps.logger must expose warn() and error()", "deps.logger missing" },
			{ "logger", { error = noop }, "deps.logger must expose warn() and error()", "deps.logger missing" },
			{ "command_unavailable", "no", "deps.command_unavailable must be a function",
				"deps.command_unavailable invalid" },
		}
		for _, case in ipairs(cases) do
			with_boot_lines(function(lines)
				local renderer, reason = require("menu.engine.renderer").new(
					Fixture.with(complete(), { [case[1]] = case[2] }))
				h.assert_nil(renderer, case[1])
				h.assert_eq(reason, case[4])
				h.assert_eq(lines, { "error|new(): " .. case[3] .. " — renderer not created." })
			end)
		end
	end)

	h.it("refuses a call without a table", function()
		with_boot_lines(function(lines)
			local renderer, reason = require("menu.engine.renderer").new("linux")
			h.assert_nil(renderer)
			h.assert_eq(reason, "deps must be a table")
			h.assert_eq(lines, { "error|new(): deps must be a table — renderer not created." })
		end)
	end)

	h.it("answers a renderer and no reason for a complete binding", function()
		with_boot_lines(function(lines)
			local renderer, reason = require("menu.engine.renderer").new(
				Fixture.with(complete(), { command_unavailable = function() end }))
			h.assert_type(renderer.build, "function")
			h.assert_nil(reason)
			h.assert_eq(lines, {})
		end)
	end)
end


local function cases_the_manifest()
	h.it("reads the whole file once, closes it and hands its text to the decoder", function()
		local native, steps = io.open, {}
		local decoded = {}
		local root = { menu = { "row" } }
		io.open = function(path, mode)
			steps[#steps + 1] = "open " .. path .. " " .. mode
			return {
				read = function(_, what) steps[#steps + 1] = "read " .. what; return "TEXT" end,
				close = function() steps[#steps + 1] = "close" end,
			}
		end
		local ok, failure = pcall(function()
			local lines = {}
			local renderer = require("menu.engine.renderer").new(Fixture.with(complete(), {
				manifest_path = function() return "/menu.json" end,
				json_decode = function(text) decoded[#decoded + 1] = text; return root end,
				logger = Fixture.logger(lines),
			}))
			h.assert_true(rawequal(renderer.get_root(), root))
			h.assert_true(rawequal(renderer.get_root(), root))
			h.assert_eq(steps, { "open /menu.json r", "read *a", "close" }, "one read serves every call")
			h.assert_eq(decoded, { "TEXT" })
			renderer.invalidate_cache()
			h.assert_true(rawequal(renderer.get_root(), root))
			h.assert_eq(#decoded, 2, "an invalidated cache reads the file again")
			h.assert_eq(lines, {})
		end)
		io.open = native
		if not ok then error(failure, 0) end
	end)

	h.it("reports a file it cannot open, naming the path", function()
		local lines, calls = {}, 0
		local paths = { "/nonexistent/ergopti/menu.json", nil }
		local renderer = require("menu.engine.renderer").new(Fixture.with(complete(), {
			manifest_path = function() calls = calls + 1; return paths[calls] end,
			logger = Fixture.logger(lines),
		}))
		h.assert_nil(renderer.get_root())
		h.assert_nil(renderer.get_root())
		h.assert_eq(lines, {
			"error|Cannot open menu_manifest.json at '/nonexistent/ergopti/menu.json'.",
			"error|Cannot open menu_manifest.json at ''.",
		})
	end)

	h.it("reports an opener that raises instead of raising itself", function()
		local native, lines = io.open, {}
		local renderer = require("menu.engine.renderer").new(Fixture.with(complete(), {
			manifest_path = function() return "/menu.json" end, logger = Fixture.logger(lines),
		}))
		io.open = function() error("closed", 0) end
		local ok, root = pcall(renderer.get_root)
		io.open = native
		h.assert_eq(ok, true)
		h.assert_nil(root)
		h.assert_eq(lines, { "error|Cannot open menu_manifest.json at '/menu.json'." })
	end)
end

local function cases_the_manifest_2()
	h.it("reports a text the decoder refuses or answers without a table, and caches neither", function()
		local lines, answer = {}, "raise"
		local renderer = require("menu.engine.renderer").new(Fixture.with(complete(), {
			json_decode = function()
				if answer == "raise" then error("bad json", 0) end
				if answer == "raise a table" then error({ menu = {} }, 0) end
				return answer
			end,
			logger = Fixture.logger(lines),
		}))
		h.assert_nil(renderer.get_root())
		answer = "text"
		h.assert_nil(renderer.get_root())
		answer = "raise a table"
		h.assert_nil(renderer.get_root(), "an error value is not a manifest")
		h.assert_eq(lines, {
			"error|Failed to parse menu_manifest.json.",
			"error|Failed to parse menu_manifest.json.", "error|Failed to parse menu_manifest.json.",
		})
		answer = { menu = {} }
		h.assert_true(rawequal(renderer.get_root(), answer))
	end)

	h.it("answers a menu array, or an empty one with a warning", function()
		local rows = { { id = "a" } }
		local renderer, lines = Fixture.bind({ menu = rows, word = "x" })
		h.assert_true(rawequal(renderer.get_array("menu"), rows))
		h.assert_eq(lines, {})
		h.assert_eq(renderer.get_array("absent"), {})
		h.assert_eq(renderer.get_array("word"), {})
		h.assert_eq(lines, {
			"warn|menu key 'absent' not found in manifest.", "warn|menu key 'word' not found in manifest.",
		})
	end)

	h.it("answers an empty menu array without a second report when the manifest is unreadable", function()
		local renderer, lines = Fixture.bind(nil)
		h.assert_eq(renderer.get_array("menu"), {})
		h.assert_eq(lines, { "error|Failed to parse menu_manifest.json." })
	end)
end


local function cases_row_references()
	h.it("names a drawn row and carries the name to a rebuilt one", function()
		local renderer = Fixture.bind({ menu = { { type = "command", id = "go", i18n = "go.label" } } })
		local row = renderer.command_row("menu", "go", { go = function() end }, {})
		h.assert_eq(renderer.row_ref(row), "menu/go")
		local rebuilt = {}
		h.assert_true(rawequal(renderer.carry_row_ref(rebuilt, row), rebuilt))
		h.assert_eq(renderer.row_ref(rebuilt), "menu/go")
	end)

	h.it("names nothing for a foreign value, and a row rebuilt from an unnamed one takes no name", function()
		local renderer = Fixture.bind({ menu = { { type = "command", id = "go", i18n = "go.label" } } })
		local row = renderer.command_row("menu", "go", { go = function() end }, {})
		h.assert_nil(renderer.row_ref({}))
		h.assert_nil(renderer.row_ref(nil))
		local refs = require("menu.engine.rows.row_refs")
		local answer = renderer.carry_row_ref("text", row)
		local leaked = refs.text
		refs.text = nil
		h.assert_eq(answer, "text")
		h.assert_nil(leaked, "a target that is no row takes no name")
		h.assert_true(rawequal(renderer.carry_row_ref(row, nil), row))
		h.assert_eq(renderer.row_ref(row), "menu/go", "no source leaves the name")
		h.assert_true(rawequal(renderer.carry_row_ref(row, {}), row))
		h.assert_nil(renderer.row_ref(row), "the target reads as its source, which has no name")
	end)

	h.it("reads no name of a value that is not a row, even one the shared table holds", function()
		local renderer = Fixture.bind({})
		local refs = require("menu.engine.rows.row_refs")
		refs.loose = "menu/loose"
		local target = {}
		local read, carried = renderer.row_ref("loose"), renderer.carry_row_ref(target, "loose")
		local copied = refs[target]
		renderer.carry_row_ref("other", "loose")
		local text_target = refs.other
		refs.loose, refs.other = nil, nil
		h.assert_nil(read)
		h.assert_true(rawequal(carried, target))
		h.assert_nil(copied)
		h.assert_nil(text_target)
	end)

	h.it("resolves a reference on its own platform", function()
		local root = { menu = { { type = "command", id = "go", i18n = "go.label", platforms = { "linux" } } } }
		local here = Fixture.bind(root, { platform = "linux" })
		local there = Fixture.bind(root, { platform = "hs" })
		local resolved = here.resolve_menu_ref("menu/go")
		h.assert_eq(resolved.available, true)
		h.assert_true(rawequal(resolved.item, root.menu[1]))
		h.assert_eq(there.resolve_menu_ref("menu/go").available, false)
		local none, code = here.resolve_menu_ref("menu/absent")
		h.assert_nil(none)
		h.assert_eq(code, "unknown_item")
	end)

	h.it("answers the manifest code when the manifest is unreadable", function()
		local renderer = Fixture.bind(nil)
		local none, code = renderer.resolve_menu_ref("menu/go")
		h.assert_nil(none)
		h.assert_eq(code, "manifest")
	end)

	h.it("lists every row a reference may name", function()
		local item = { type = "check", id = "tick", i18n = "tick.label" }
		local renderer = Fixture.bind({ menu = { item, { type = "label", id = "text" } } })
		local entries = renderer.bindable_menu_rows()
		h.assert_eq(entries, { { menu_key = "menu", row = "tick", item = item } })
	end)
end


local root = { menu = {
	5,
	{ id = "free" },
	{ id = "empty", disabled_when = {}, checked_when = {} },
	{ id = "word", disabled_when = "ready", checked_when = "ready" },
	{ id = "both", disabled_when = { "ready", "open" }, checked_when = { "ready", "open" } },
	{ id = "one", checked_when = { "ready" } },
	{ id = "mac", platforms = { "ahk", "hs" } },
	{ id = "late", platforms = { "ahk", "linux" } },
	{ id = "nowhere", platforms = {} },
	{ id = "everywhere", platforms = "linux" },
	{ id = "twin" }, { id = "twin" },
	{ id = "split", platforms = { "hs" }, disabled_when = { "no" } }, { id = "split" },
	{ id = "" }, { id = 7 },
}, [7] = { { id = "free" } }, [""] = { { id = "free" } } }

local function cases_declared_predicates()
	h.it("greys unless every declared getter answers truthy", function()
		local renderer, lines = Fixture.bind(root)
		local function read(id, getters) return renderer.resolve_disabled_when("menu", id, getters) end
		h.assert_eq(read("free", nil), false)
		h.assert_eq(read("empty", nil), false)
		h.assert_eq(read("word", nil), false)
		h.assert_eq(read("both", { ready = answers(true), open = answers(1) }), false)
		h.assert_eq(read("both", { ready = answers(true), open = answers(false) }), true)
		h.assert_eq(read("both", { ready = answers(nil), open = answers(true) }), true)
		h.assert_eq(lines, {})
	end)

	h.it("greys a row whose getter is missing and says which", function()
		local renderer, lines = Fixture.bind(root)
		h.assert_eq(renderer.resolve_disabled_when("menu", "both", { ready = answers(true) }), true)
		h.assert_eq(renderer.resolve_disabled_when("menu", "both", nil), true)
		h.assert_eq(renderer.resolve_disabled_when("menu", "both", { ready = true, open = answers(true) }), true)
		h.assert_eq(lines, {
			"error|No getter for disabled_when key 'open' on item 'menu.both' — treating as disabled.",
			"error|No getter for disabled_when key 'ready' on item 'menu.both' — treating as disabled.",
			"error|No getter for disabled_when key 'ready' on item 'menu.both' — treating as disabled.",
		})
	end)

	h.it("ticks only when every declared getter answers truthy", function()
		local renderer, lines = Fixture.bind(root)
		local function read(id, getters) return renderer.resolve_checked_when("menu", id, getters) end
		h.assert_eq(read("free", nil), false)
		h.assert_eq(read("empty", nil), false)
		h.assert_eq(read("word", nil), false)
		h.assert_eq(read("both", { ready = answers(true), open = answers(1) }), true)
		h.assert_eq(read("both", { ready = answers(true), open = answers(false) }), false)
		h.assert_eq(read("one", { ready = answers(nil) }), false)
		h.assert_eq(read("one", { ready = answers(true) }), true)
		h.assert_eq(lines, {})
	end)

	h.it("leaves a row unticked when a getter is missing and says which", function()
		local renderer, lines = Fixture.bind(root)
		h.assert_eq(renderer.resolve_checked_when("menu", "both", { ready = answers(true) }), false)
		h.assert_eq(renderer.resolve_checked_when("menu", "both", nil), false)
		h.assert_eq(renderer.resolve_checked_when("menu", "both", { ready = 1, open = answers(true) }), false)
		h.assert_eq(lines, {
			"error|No getter for checked_when key 'open' on item 'menu.both' — treating as unchecked.",
			"error|No getter for checked_when key 'ready' on item 'menu.both' — treating as unchecked.",
			"error|No getter for checked_when key 'ready' on item 'menu.both' — treating as unchecked.",
		})
	end)

	h.it("finds a row only where this platform draws exactly one", function()
		local renderer, lines = Fixture.bind(root)
		h.assert_eq(renderer.resolve_disabled_when("menu", "late", {}), false)
		h.assert_eq(renderer.resolve_disabled_when("menu", "everywhere", {}), false)
		h.assert_eq(renderer.resolve_disabled_when("menu", "split", {}), false, "the visible twin decides")
		h.assert_eq(lines, {})
		for _, id in ipairs({ "mac", "nowhere", "twin", "absent", "" }) do
			h.assert_eq(renderer.resolve_disabled_when("menu", id, {}), true)
			h.assert_eq(renderer.resolve_checked_when("menu", id, {}), false)
		end
		local expected = {}
		for _, id in ipairs({ "mac", "nowhere", "twin", "absent", "" }) do
			expected[#expected + 1] = "error|No manifest item 'menu." .. id .. "' — treating as disabled."
			expected[#expected + 1] = "error|No manifest item 'menu." .. id .. "' — treating as unchecked."
		end
		h.assert_eq(lines, expected)
	end)

	h.it("refuses an identity that is not a pair of nonempty names, without reading the manifest", function()
		local renderer, lines = Fixture.bind(root)
		h.assert_eq(renderer.resolve_disabled_when(7, "free", {}), true)
		h.assert_eq(renderer.resolve_disabled_when("", "free", {}), true)
		h.assert_eq(renderer.resolve_disabled_when("menu", 7, {}), true)
		h.assert_eq(lines, {
			"error|No manifest item '7.free' — treating as disabled.",
			"error|No manifest item '.free' — treating as disabled.",
			"error|No manifest item 'menu.7' — treating as disabled.",
		})
	end)
end


local function cases_manifest_data()
	h.it("answers the master category of a sub-category", function()
		local renderer = Fixture.bind({ master_gates = {
			hotstring_sub_categories = { "First", "Second" }, master_categories = { "Layout", "Other" },
		} })
		h.assert_eq(renderer.resolve_master_gate("First"), "Hotstrings")
		h.assert_eq(renderer.resolve_master_gate("Second"), "Hotstrings")
		h.assert_eq(renderer.resolve_master_gate("Rolls"), "Rolls", "the declared list replaces the fallback")
		h.assert_eq(renderer.resolve_master_gate(""), "")
		h.assert_eq(renderer.resolve_master_gate(nil), "")
		h.assert_eq(renderer.get_master_categories(), { "Layout", "Other" })
	end)

	h.it("falls back to the built-in hotstring sub-categories when the list is absent", function()
		local renderer = Fixture.bind({ master_gates = {} })
		for _, name in ipairs({ "Autocorrection", "DistancesReduction", "SFBsReduction", "Rolls", "MagicKey",
			"DynamicHotstrings", "Personal" }) do
			h.assert_eq(renderer.resolve_master_gate(name), "Hotstrings", name)
		end
		h.assert_eq(renderer.resolve_master_gate("Layout"), "Layout")
		h.assert_eq(renderer.get_master_categories(), { "Layout", "Shortcuts", "Hotstrings", "TapHolds" })
	end)

	h.it("answers the category itself and the built-in masters without gates or manifest", function()
		for _, root in ipairs({ {}, { master_gates = "x" } }) do
			local renderer = Fixture.bind(root)
			h.assert_eq(renderer.resolve_master_gate("Rolls"), "Rolls")
			h.assert_eq(renderer.get_master_categories(), { "Layout", "Shortcuts", "Hotstrings", "TapHolds" })
		end
		local unreadable = Fixture.bind(nil)
		h.assert_eq(unreadable.resolve_master_gate("Rolls"), "Rolls")
		h.assert_eq(unreadable.get_master_categories(), { "Layout", "Shortcuts", "Hotstrings", "TapHolds" })
	end)

	h.it("answers no master for an empty category without reading the manifest", function()
		local renderer, lines = Fixture.bind(nil)
		h.assert_eq(renderer.resolve_master_gate(""), "")
		h.assert_eq(renderer.resolve_master_gate(nil), "")
		h.assert_eq(lines, {})
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer instance: new()", cases_new)
	h.describe("renderer instance: the manifest", cases_the_manifest)
	h.describe("renderer instance: the manifest", cases_the_manifest_2)
	h.describe("renderer instance: row references", cases_row_references)
	h.describe("renderer instance: declared predicates", cases_declared_predicates)
	h.describe("renderer instance: manifest data", cases_manifest_data)
end

return M
