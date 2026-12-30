--- _shared/tests/lua/settings_documents/obsolete_parents_mutation_contract.lua

--- ==============================================================================
--- MODULE: Obsolete Assignment Parents Refusals Contract
--- DESCRIPTION:
--- Names the exact refusal of every malformed request, and tells apart the
--- parents that block an operation from the sources that keep it. The accepted
--- source kinds are replayed by obsolete_parents_contract.lua.
--- ==============================================================================

local helpers

local Parents = require("settings.engine.migration.obsolete_parents")
local KEYBOARD = { { "shortcuts", "keyboard" } }
local LEGACY = '[shortcuts]\nkeyboard = "legacy"\n'

--- An assertion's text, without the position some Lua builds put before it.
local function unplaced(message) return (tostring(message):gsub("^[^\n]-%.lua:%d+: ", "")) end

--- The refusal of one request.
local function refusal(content, updates, namespaces)
	return unplaced(helpers.assert_throws(function() Parents.preserve(content, updates, namespaces) end))
end
local function deletion(section, key) return { section = section, key = key, delete = true } end
local function setting(section, key, value) return { section = section, key = key, value = value } end

--- Registers the cases of "assignment namespaces".
local function cases_assignment_namespaces()
	helpers.it("names both native owners, or the ones asked for in order", function()
		helpers.assert_eq(Parents.SHORTCUT_CONTAINERS, { "keyboard", "tap_keys" })
		helpers.assert_eq(Parents.shortcut_namespaces(), { { "shortcuts", "keyboard" }, { "shortcuts", "tap_keys" } })
		helpers.assert_eq(Parents.shortcut_namespaces({ "tap_keys" }), { { "shortcuts", "tap_keys" } })
		helpers.assert_eq(Parents.shortcut_namespaces({ "tap_keys", "keyboard" }),
			{ { "shortcuts", "tap_keys" }, { "shortcuts", "keyboard" } })
		helpers.assert_eq(Parents.shortcut_namespaces({}), {})
	end)

	helpers.it("refuses a container no native owner has", function()
		local message = helpers.assert_throws(function() Parents.shortcut_namespaces({ "keyboard", "future" }) end)
		helpers.assert_eq(unplaced(message), "shortcut container has no native assignment owner")
		for _, containers in ipairs({ "keyboard", { [2] = "keyboard" }, { name = "keyboard" }, { [0] = "keyboard" },
			{ [1.5] = "keyboard" }, { "keyboard", [3] = "tap_keys" } }) do
			message = helpers.assert_throws(function() Parents.shortcut_namespaces(containers) end)
			helpers.assert_eq(unplaced(message), "shortcut containers must be a dense array")
		end
	end)

	helpers.it("counts the entries themselves, never what a metatable answers", function()
		local containers = setmetatable({ [2] = "keyboard" }, { __index = function() return "tap_keys" end })
		local message = helpers.assert_throws(function() Parents.shortcut_namespaces(containers) end)
		helpers.assert_eq(unplaced(message), "shortcut containers must be a dense array")
	end)
end


--- Registers the cases of "malformed requests".
local function cases_malformed_requests()
	helpers.it("needs the exact source and dense arrays", function()
		helpers.assert_eq(refusal(nil, {}, KEYBOARD), "obsolete parent admission requires exact source bytes")
		helpers.assert_eq(refusal("", "rows", KEYBOARD), "obsolete parent operations must be a dense array")
		helpers.assert_eq(refusal("[shortcuts\n", {}, KEYBOARD), "obsolete parent source is malformed")
		helpers.assert_eq(refusal("", {}, "paths"), "obsolete parent namespaces must be a dense array")
		helpers.assert_eq(refusal("", {}, { "path" }), "obsolete parent path must be a dense array")
		helpers.assert_eq(refusal("", {}, { { "shortcuts" } }), "obsolete parent path needs a table and a key")
		for _, path in ipairs({ { "", "a" }, { "a", "" }, { "a", 5 }, { 5, "a" }, { "a", "b", "" } }) do
			helpers.assert_eq(refusal("", {}, { path }), "obsolete parent path segments must be strings")
		end
		helpers.assert_eq(refusal("", {}, { { "a", "b" }, { "a", "" } }), "obsolete parent path segments must be strings")
	end)

	helpers.it("needs each operation to set or delete one key", function()
		local shape = "obsolete parent operation needs a section and key"
		for _, row in ipairs({ "row", { key = "k", value = 1 }, { section = "", key = "k", value = 1 },
			{ section = 5, key = "k", value = 1 }, { section = "a", value = 1 }, { section = "a", key = "", value = 1 },
			{ section = "a", key = 5, value = 1 } }) do
			helpers.assert_eq(refusal("", { row }, KEYBOARD), shape)
		end
		for _, delete in ipairs({ false, 1, "yes" }) do
			helpers.assert_eq(refusal("", { { section = "a", key = "k", delete = delete } }, KEYBOARD),
				"obsolete parent deletion must be Boolean true")
		end
		helpers.assert_eq(refusal("", { { section = "a", key = "k", value = 1, literal_key = "yes" } }, KEYBOARD),
			"obsolete parent literal key must be Boolean")
		helpers.assert_eq(refusal("", { { section = "a", key = "k", value = false, delete = true } }, KEYBOARD),
			"obsolete parent deletion cannot also set a value")
		helpers.assert_eq(refusal("", { { section = "a", key = "k" } }, KEYBOARD),
			"obsolete parent operation must set or delete")
		helpers.assert_eq(refusal("", { setting("a..b", "k", 1) }, KEYBOARD),
			"obsolete parent operation section is malformed")
		helpers.assert_eq(refusal("", { { section = "a", key = "k", value = 1, source_shape = {} } }, KEYBOARD),
			"unowned TOML source-shape capability")
	end)

	helpers.it("checks a capability against the exact source it was prepared for", function()
		local LeafRows = require("core.text.engine.toml_codec.leaf_rows")
		local rows = LeafRows.prepare(LEGACY, { { path = { "other", "k" }, value = 1 } })
		helpers.assert_true(rawequal(Parents.preserve(LEGACY, rows, KEYBOARD)[1], rows[1]))
		helpers.assert_eq(refusal("", rows, KEYBOARD), "TOML source-shape capability belongs to another source")
	end)

	helpers.it("refuses two spellings of one logical key", function()
		local twin = "obsolete parent operation logical key is duplicated"
		helpers.assert_eq(refusal("", { setting("a", "k", 1), setting("a", "K", 2) }, KEYBOARD), twin)
		helpers.assert_eq(refusal("", { setting("a.b", "k", 1), setting('A."b"', "k", 2) }, KEYBOARD), twin)
		helpers.assert_eq(refusal("", { setting("a", "k", 1), setting("a", "j", 1), setting("a", "k", 2) }, KEYBOARD), twin)
		helpers.assert_eq(#Parents.preserve("", { setting("a", "k", 1), setting("b", "k", 1), setting("a", "j", 1) },
			KEYBOARD), 3)
	end)

	helpers.it("admits the unquoted colons of an extension owner's section", function()
		local row = setting("ext:demo", "k", 1)
		helpers.assert_true(rawequal(Parents.preserve("", { row }, KEYBOARD)[1], row))
	end)

	helpers.it("admits both spellings of the literal key flag", function()
		for _, flag in ipairs({ true, false }) do
			local row = { section = "a", key = "k", value = false, literal_key = flag }
			helpers.assert_true(rawequal(Parents.preserve("", { row }, KEYBOARD)[1], row))
		end
	end)
end


local function collision(parent)
	return "Configuration update collides with retained obsolete parent '" .. parent .. "'"
end

--- Registers the cases of "retained source".
local function cases_retained_source()
	helpers.it("refuses every operation but a neutral deletion below the parent", function()
		helpers.assert_eq(refusal(LEGACY, { setting("shortcuts.keyboard", "k", 1) }, KEYBOARD),
			collision("shortcuts.keyboard"))
		helpers.assert_eq(refusal(LEGACY, { deletion("shortcuts", "keyboard") }, KEYBOARD),
			collision("shortcuts.keyboard"))
		helpers.assert_eq(refusal('[a.b]\nc = 1\n', { deletion("a", "b") }, { { "a", "b", "c" } }), collision("a.b.c"))
		helpers.assert_eq(refusal(LEGACY, { { section = "shortcuts.keyboard", key = "k", delete = true, intent = false } },
			KEYBOARD), "obsolete parent neutral deletion cannot carry nondelete assignment intent")
	end)

	helpers.it("names the outermost obsolete value on the way to a namespace", function()
		local deep = { { "a", "b", "c", "d" } }
		helpers.assert_eq(refusal("[a]\nb = 1\n", { setting("a", "b", 2) }, deep), collision("a.b"))
		helpers.assert_eq(refusal("[a]\nb = []\n", { setting("a", "b", 2) }, deep), collision("a.b"))
		helpers.assert_eq(refusal("a = false\n", { setting("a", "x", 2) }, deep), collision("a"))
		helpers.assert_eq(Parents.preserve("[a]\nb = 1\n", { deletion("a.b.c", "x"), deletion("a.b", "y") }, deep), {})
	end)

	helpers.it("keeps every operation of a source whose parent is absent or a table", function()
		for _, source in ipairs({ "", "[other]\nk = 1\n", "[shortcuts]\nenabled = true\n", "[shortcuts.keyboard]\nk = 1\n",
			"[shortcuts]\nkeyboard = {}\n" }) do
			local rows = { setting("shortcuts.keyboard", "k", 1), deletion("shortcuts.keyboard", "j"),
				{ section = "shortcuts.keyboard", key = "i", value = 1, intent = "assignment" } }
			local kept = Parents.preserve(source, rows, KEYBOARD)
			helpers.assert_eq(#kept, 3)
			for index = 1, 3 do helpers.assert_true(rawequal(kept[index], rows[index])) end
		end
	end)

	helpers.it("compares whole segments, so a sibling of the parent stays writable", function()
		local rows = { setting("shortcuts", "keyboards", 1), setting("shortcuts.tap_keys", "k", 1),
			setting("other.keyboard", "k", 1), deletion("shortcuts.keyboard", "gone"), setting("shortcuts", "enabled", true) }
		local kept = Parents.preserve(LEGACY, rows, KEYBOARD)
		helpers.assert_eq(kept, { rows[1], rows[2], rows[3], rows[5] })
	end)

	helpers.it("filters a deletion below either of two obsolete parents", function()
		local source = '[shortcuts]\nkeyboard = "old"\ntap_keys = []\n'
		local rows = { deletion("shortcuts.keyboard", "k"), deletion("shortcuts.tap_keys", "k"), setting("a", "k", 1) }
		helpers.assert_eq(Parents.preserve(source, rows, Parents.shortcut_namespaces()), { rows[3] })
		helpers.assert_eq(refusal(source, { rows[1], setting("shortcuts", "tap_keys", 1) }, Parents.shortcut_namespaces()),
			collision("shortcuts.tap_keys"))
	end)
end




--- Registers the contract on a driver's test helpers.
--- @param test_helpers table The driver's helpers module.
return function(test_helpers)
	helpers = test_helpers
	helpers.describe("obsolete parents: assignment namespaces", function()
		cases_assignment_namespaces()
	end)
	helpers.describe("obsolete parents: malformed requests", function()
		cases_malformed_requests()
	end)
	helpers.describe("obsolete parents: retained source", function()
		cases_retained_source()
	end)
end
