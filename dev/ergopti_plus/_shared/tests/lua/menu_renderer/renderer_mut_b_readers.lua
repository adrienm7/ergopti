--- _shared/tests/lua/menu_renderer/renderer_mut_b_readers.lua

--- ==============================================================================
--- MODULE: Renderer Declaration Reader Contract
--- DESCRIPTION:
--- Pins what the renderer answers from the manifest without building a menu:
--- the raw root and arrays, the Dynamic families, the two row predicates, one
--- declared checkbox and the master categories.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local function noop() end


local function cases_manifest_data()
	h.it("answers the manifest and its arrays by identity", function()
		local root = { menu = { { id = "a" } }, text = "text" }
		local renderer, lines = Fixture.bind(root)
		h.assert_true(rawequal(renderer.get_root(), root))
		h.assert_true(rawequal(renderer.get_array("menu"), root.menu))
		h.assert_eq(lines, {})
		h.assert_eq(renderer.get_array("text"), {})
		h.assert_eq(lines, { "warn|menu key 'text' not found in manifest." })
		local unreadable, reported = Fixture.bind(nil)
		h.assert_nil(unreadable.get_root())
		h.assert_eq(reported, { "error|Failed to parse menu_manifest.json." })
		h.assert_eq(unreadable.get_array("menu"), {})
	end)

	h.it("answers independent copies of the Dynamic families in order", function()
		local first = { id = "a", section = "s", i18n = "k", legacy_key = "l", linux_section = "x", nested = { 1 } }
		local rows = { first, { separator = true }, { id = "b", section = "s2", i18n = "k2", legacy_key = "l2" } }
		local renderer = Fixture.bind({ dynamic_hotstring_families = { rows = rows } })
		local families = renderer.get_dynamic_hotstring_families()
		h.assert_eq(families, rows)
		families[1].nested[1] = 2
		h.assert_eq(first.nested, { 1 }, "a caller changes its own copy only")
	end)

	h.it("refuses malformed Dynamic families, blaming the caller's line", function()
		local good = { id = "a", section = "s", i18n = "k", legacy_key = "l" }
		local function changed(changes) return { rows = { with(good, changes) } } end
		local MISSING = "Dynamic hotstring families require their shared menu declaration"
		local LINUX = "Dynamic hotstring Linux section must be a nonempty string"
		local cases = {
			{ nil, MISSING }, { "x", MISSING }, { { rows = {} }, MISSING }, { { rows = "x" }, MISSING }, { 5, MISSING },
			{ { rows = { 3 } }, "Dynamic hotstring family must be a record" },
			{ { rows = { { separator = true, id = "a" } } }, "Dynamic separator cannot also be a family" },
			{ { rows = { good, good } }, "Duplicate Dynamic hotstring family: a" },
			{ changed({ separator = "yes", id = NONE }), "Dynamic hotstring family requires id" },
			{ changed({ id = NONE }), "Dynamic hotstring family requires id" },
			{ changed({ id = "" }), "Dynamic hotstring family requires id" },
			{ changed({ section = 2 }), "Dynamic hotstring family requires section" },
			{ changed({ section = "" }), "Dynamic hotstring family requires section" },
			{ changed({ i18n = NONE }), "Dynamic hotstring family requires i18n" },
			{ changed({ legacy_key = "" }), "Dynamic hotstring family requires legacy_key" },
			{ changed({ linux_section = "" }), LINUX }, { changed({ linux_section = 1 }), LINUX },
		}
		local function blamed(renderer, message)
			local function call()
				local families = renderer.get_dynamic_hotstring_families()
				return families
			end
			local ok, failure = pcall(call)
			h.assert_eq(ok, false, message)
			h.assert_eq(failure:match("^.-:%d+: (.*)$"), message)
			h.assert_contains(failure, "renderer_mut_b_readers.lua:", "the caller's line is blamed")
		end
		for _, case in ipairs(cases) do blamed(Fixture.bind({ dynamic_hotstring_families = case[1] }), case[2]) end
		blamed(Fixture.bind(nil), MISSING)
	end)
end


--- Asks one predicate about the row `x` of the menu `menu`.
local function resolve(name, field, keys, getters)
	local renderer, lines = Fixture.bind({ menu = { { id = "x", [field] = keys } } })
	return renderer[name]("menu", "x", getters), lines
end

local function cases_row_predicates()
	h.it("disables a row unless every declared state holds", function()
		local function disabled(keys, getters) return resolve("resolve_disabled_when", "disabled_when", keys, getters) end
		local getters = { yes = answers(true), text = answers("on"), no = answers(false), none = answers(nil) }
		for _, keys in ipairs({ { "yes" }, { "yes", "text" }, {} }) do h.assert_eq(disabled(keys, getters), false) end
		h.assert_eq(disabled(nil, nil), false)
		h.assert_eq(disabled("yes", nil), false)
		for _, keys in ipairs({ { "no" }, { "none" }, { "yes", "no" }, { "no", "yes" } }) do
			local answer, lines = disabled(keys, getters)
			h.assert_eq(answer, true)
			h.assert_eq(lines, {})
		end
		for _, case in ipairs({ {}, false, 5, { gone = "text" } }) do
			local answer, lines = disabled({ "gone" }, case or nil)
			h.assert_eq(answer, true)
			h.assert_eq(lines, { "error|No getter for disabled_when key 'gone' on item 'menu.x' — treating as disabled." })
		end
		local renderer, lines = Fixture.bind({ menu = {} })
		h.assert_eq(renderer.resolve_disabled_when("menu", "x", getters), true)
		h.assert_eq(lines, { "error|No manifest item 'menu.x' — treating as disabled." })
	end)

	h.it("ticks a row only when every declared state holds", function()
		local function checked(keys, getters) return resolve("resolve_checked_when", "checked_when", keys, getters) end
		local getters = { yes = answers(true), text = answers("on"), no = answers(false), none = answers(nil) }
		for _, keys in ipairs({ { "yes" }, { "yes", "text" } }) do h.assert_eq(checked(keys, getters), true) end
		for _, keys in ipairs({ {}, { "no" }, { "none" }, { "yes", "no" }, { "no", "yes" }, "yes" }) do
			local answer, lines = checked(keys, getters)
			h.assert_eq(answer, false)
			h.assert_eq(lines, {})
		end
		h.assert_eq(checked(nil, nil), false)
		for _, case in ipairs({ {}, false, 5, { gone = "text" } }) do
			local answer, lines = checked({ "gone" }, case or nil)
			h.assert_eq(answer, false)
			h.assert_eq(lines, { "error|No getter for checked_when key 'gone' on item 'menu.x' — treating as unchecked." })
		end
		local renderer, lines = Fixture.bind({ menu = {} })
		h.assert_eq(renderer.resolve_checked_when("menu", "x", getters), false)
		h.assert_eq(lines, { "error|No manifest item 'menu.x' — treating as unchecked." })
	end)
end


local TICK = { type = "check", id = "tick", i18n = "Tick", checked_when = { "on" }, disabled_when = { "ready" } }

local function cases_one_declared_checkbox()
	h.it("supplies the checkbox and asks its readiness again at each click", function()
		local ready, calls = true, {}
		local renderer, lines = Fixture.bind({ menu = { TICK } })
		local row = renderer.check_row("menu", "tick", { tick = function(...)
			calls[#calls + 1] = { ... }
			return "ran"
		end }, { on = answers(true), ready = function() return ready end })
		h.assert_eq(with(row, { action = NONE }), { label = "Tick", checked = true })
		h.assert_eq(renderer.row_ref(row), "menu/tick")
		h.assert_eq(row.action("a", "b"), "ran")
		ready = false
		h.assert_eq(row.action("c"), false)
		h.assert_eq(calls, { { "a", "b" } })
		h.assert_eq(lines, {})
	end)

	h.it("greys the checkbox, with the reason it declares", function()
		local getters = { on = answers(false), ready = answers(false) }
		local plain = Fixture.bind({ menu = { TICK } }).check_row("menu", "tick", { tick = noop }, getters)
		h.assert_eq(with(plain, { action = NONE }), { label = "Tick", checked = false, disabled = true })
		h.assert_eq(plain.action(), false)
		local renderer = Fixture.bind({ menu = { with(TICK, { disabled_reason_key = "why" }) } }, { texts = { why = "Off: turn it on" } })
		h.assert_eq(renderer.check_row("menu", "tick", { tick = noop }, getters),
			{ label = "Tick — Off", disabled = true, tooltip = "Off: turn it on" })
	end)

	h.it("refuses a row that is absent, no checkbox or without its command", function()
		local renderer, lines = Fixture.bind({ menu = { TICK, { type = "command", id = "go", i18n = "Go" } } })
		h.assert_nil(renderer.check_row("menu", "absent"))
		h.assert_nil(renderer.check_row("menu", "go", { go = noop }))
		h.assert_nil(renderer.check_row("menu", "tick"))
		h.assert_eq(lines, { "error|Missing declared checkbox 'menu.absent' — provider row refused.",
			"error|Missing declared checkbox 'menu.go' — provider row refused.",
			"warn|No command 'tick' registered for 'menu.tick' — item skipped." })
	end)

	h.it("reads no state when the driver gives none", function()
		local renderer, lines = Fixture.bind({ menu = { { type = "check", id = "tick", i18n = "Tick" } } })
		local row = renderer.check_row("menu", "tick", { tick = noop })
		h.assert_eq(with(row, { action = NONE }), { label = "Tick", checked = false })
		h.assert_eq(lines, {})
		local counted = Fixture.bind({ menu = { { type = "check", id = "tick", i18n = "%s", caption_getters = { "n" } } } })
		h.assert_nil(counted.check_row("menu", "tick", { tick = noop }), "a caption without its reader refuses the row")
	end)
end


local SHIPPED = { "Layout", "Shortcuts", "Hotstrings", "TapHolds" }

local function cases_master_categories()
	h.it("answers the declared list, or the shipped one when it cannot be read", function()
		local list = { "One" }
		h.assert_true(rawequal(Fixture.bind({ master_gates = { master_categories = list } }).get_master_categories(), list))
		for _, gates in ipairs({ 5, "text", {}, { master_categories = "text" } }) do
			h.assert_eq(Fixture.bind({ master_gates = gates }).get_master_categories(), SHIPPED)
		end
		h.assert_eq(Fixture.bind({}).get_master_categories(), SHIPPED)
		h.assert_eq(Fixture.bind(nil).get_master_categories(), SHIPPED)
	end)

	h.it("names the master of a category", function()
		local declared = Fixture.bind({ master_gates = { hotstring_sub_categories = { "Mine", "Other" } } })
		h.assert_eq(declared.resolve_master_gate("Mine"), "Hotstrings")
		h.assert_eq(declared.resolve_master_gate("Other"), "Hotstrings")
		h.assert_eq(declared.resolve_master_gate("Rolls"), "Rolls")
		local empty, lines = Fixture.bind(nil)
		h.assert_eq(empty.resolve_master_gate(nil), "")
		h.assert_eq(empty.resolve_master_gate(""), "")
		h.assert_eq(lines, {}, "no category needs no manifest")
		h.assert_eq(empty.resolve_master_gate("Rolls"), "Rolls", "an unreadable manifest names no master")
		for _, root in ipairs({ {}, { master_gates = 5 }, { master_gates = "text" } }) do
			h.assert_eq(Fixture.bind(root).resolve_master_gate("Rolls"), "Rolls")
		end
		for _, gates in ipairs({ {}, { hotstring_sub_categories = "text" } }) do
			local renderer = Fixture.bind({ master_gates = gates })
			for _, category in ipairs({ "Autocorrection", "DistancesReduction", "SFBsReduction", "Rolls", "MagicKey", "DynamicHotstrings",
				"Personal" }) do
				h.assert_eq(renderer.resolve_master_gate(category), "Hotstrings", category)
			end
			h.assert_eq(renderer.resolve_master_gate("Layout"), "Layout")
		end
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer readers: manifest data", cases_manifest_data)
	h.describe("renderer readers: row predicates", cases_row_predicates)
	h.describe("renderer readers: one declared checkbox", cases_one_declared_checkbox)
	h.describe("renderer readers: master categories", cases_master_categories)
end

return M
