--- _shared/tests/lua/menu_renderer/renderer_mut_b_parents.lua

--- ==============================================================================
--- MODULE: Renderer Declared Parent Contract
--- DESCRIPTION:
--- Pins the declared parent of a native subtree: group_row(), the receiver
--- group_receiver() captures for it, the group with a declared reason that
--- build() draws, and the receiver of the top-level separators. Each captured
--- owner that changes before the row is published refuses the row.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local RowFaults = require("tests.lua.menu_renderer.renderer_mut_row_faults")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Shared = require("tests.lua.menu_renderer.renderer_mut_b_parent_fixture")
local noop = Shared.noop
local owned = Shared.owned
local reloadable = Shared.reloadable
local capture_changes = Shared.capture_changes
local change_names = Shared.change_names

local GROUP = { type = "group", id = "tools", i18n = "key" }

local REFUSED = "error|Missing or invalid declared parent 'menu.tools' — provider row refused."

local TEXTS = { key = "Key", run = "Run {1}", slot = "Has %s, 100%%" }

local function parent(entries, getters, child, id)
	local renderer, lines = Fixture.bind({ menu = entries }, { texts = TEXTS })
	return renderer.group_row("menu", id or "tools", child or {}, getters), lines
end

local function refused(entries, expected, getters, child, id)
	local row, lines = parent(entries, getters, child, id)
	h.assert_nil(row)
	h.assert_eq(lines, expected)
end

local function cases_group_row()
	h.it("hangs the finished subtree by identity", function()
		local child = { { title = "Child" } }
		local row, lines = parent({ { type = "---" }, GROUP, { type = "group", id = "other", i18n = "Other" } }, nil, child)
		h.assert_eq(row, { label = "Key", submenu = child })
		h.assert_true(rawequal(row.submenu, child))
		h.assert_eq(lines, {})
	end)

	h.it("refuses an identity that is not text", function()
		local INVALID = { "error|Invalid declared parent identity — provider row refused." }
		local rows = { GROUP, with(GROUP, { id = "" }), with(GROUP, { id = 5 }) }
		local renderer, lines = Fixture.bind({ menu = rows, [""] = rows, [5] = rows })
		for _, names in ipairs({ { "", "tools" }, { 5, "tools" }, { "menu", "" }, { "menu", 5 } }) do
			h.assert_nil(renderer.group_row(names[1], names[2], {}, {}))
			h.assert_eq(lines, INVALID)
			lines[1] = nil
		end
	end)

	h.it("refuses a parent that is missing, repeated or not a drawable group", function()
		refused({}, { REFUSED })
		refused({ GROUP, GROUP }, { REFUSED })
		for _, change in ipairs({ { type = "command" }, { label_prefix = "" }, { platforms = { "hs" } }, { i18n = NONE }, { i18n = "" },
			{ i18n = 5 }, { i18n = "", caption_source = "other" } }) do
			refused({ with(GROUP, change) }, { REFUSED })
		end
		refused({ GROUP }, { REFUSED }, {}, "text")
	end)

	h.it("greys a parent that is not ready and hands its reason on", function()
		local gated = with(GROUP, { disabled_when = { "ready" }, disabled_reason_key = "why" })
		h.assert_eq(parent({ gated }, { ready = answers(false) }), { label = "Key", submenu = {}, disabled = true, disabled_reason_key = "why" })
		h.assert_eq(parent({ gated }, { ready = answers(true) }), { label = "Key", submenu = {} })
	end)

	h.it("ticks a parent by its state, and leaves a lone unanswered state out", function()
		local one, two = with(GROUP, { checked_when = { "a" } }), with(GROUP, { checked_when = { "a", "b" } })
		local function tick(entry, a, b)
			local row, lines = parent({ entry }, { a = answers(a), b = answers(b) })
			h.assert_eq(lines, {})
			return row
		end
		h.assert_eq(tick(one, true), { label = "Key", submenu = {}, checked = true })
		h.assert_eq(tick(one, false), { label = "Key", submenu = {}, checked = false })
		h.assert_eq(tick(one, nil), { label = "Key", submenu = {} })
		h.assert_eq(tick(two, true, true).checked, true)
		h.assert_eq(tick(two, true, nil).checked, false)
		h.assert_eq(tick(two, false, true).checked, false)
		h.assert_eq(tick(with(GROUP, { checked_when = {} })).checked, false)
		h.assert_eq(tick(with(GROUP, { checked_when = "a" }), true), { label = "Key", submenu = {} })
		local row, lines = parent({ one }, {})
		h.assert_eq(row, { label = "Key", submenu = {}, checked = false })
		h.assert_eq(lines, { "error|No getter for checked_when key 'a' on item 'menu.tools' — treating as unchecked." })
	end)

	h.it("names a parent by each declared caption, and refuses one it cannot read", function()
		local policy = RowFaults.COUNT_POLICY
		local cases = {
			{ { caption_count_policy = policy }, "Key (4)", {} },
			{ { i18n = "run", caption_format = "numbered", caption_getter = "v" }, "Run val", {} },
			{ { i18n = NONE, caption_source = "native", caption_getter = "v", unavailable = "hide" }, "val", {} },
			{ { i18n = "slot", caption_getters = { "v" } }, false, {} },
			{ { i18n = "%s!", caption_getters = { "v" } }, "val!", {} },
			{ { caption_layout = "suffix", caption_joiner = " ", caption_getter = "v" }, "val Key",
				{ "error|Invalid explicit caption receipt — row refused." } },
			{ { i18n = "slot", caption_getter = "v" }, "Has val, 100%", { "error|Invalid declared parent caption receipt — provider row refused." } },
		}
		for index, case in ipairs(cases) do
			local entry = with(GROUP, case[1])
			local row, lines = parent({ entry }, { n = answers(4), p = answers(false), v = answers("val") })
			h.assert_eq(row, { label = case[2] or "Has val, 100%", submenu = {} }, "case " .. index)
			h.assert_eq(lines, {}, "case " .. index)
			refused({ entry }, case[3], { n = answers("4"), p = answers(true), v = answers(5) })
		end
	end)
end

local function cases_group_row_2()
	h.it("refuses a one-value caption without its slot, translation or reader", function()
		local CAPTION = { "error|Missing or invalid declared parent caption — provider row refused." }
		local getters = { v = answers("val"), [""] = answers("val"), [5] = answers("val") }
		local entry = with(GROUP, { i18n = "slot", caption_getter = "v" })
		for _, change in ipairs({ { caption_getter = "" }, { caption_getter = 5 }, { i18n = "key" }, { i18n = "raw %s" } }) do
			refused({ with(entry, change) }, CAPTION, getters)
		end
		refused({ entry }, CAPTION, {})
		refused({ entry }, CAPTION, { v = "val" })
		refused({ entry }, CAPTION, 5)
		refused({ entry }, CAPTION, nil)
		refused({ with(GROUP, { i18n = "slot", caption_getters = { "v" } }) }, {}, nil)
	end)
end

local function entries()
	return { { type = "command", id = "go", i18n = "Go" },
		{ type = "group", id = "tools", i18n = "Tools", disabled_when = { "ready" } } }
end

local function admitted(rows, id, before)
	local renderer, lines = Fixture.bind({ menu = rows })
	if before then before(renderer) end
	local receive = renderer.group_receiver("menu", id or "tools")
	h.assert_eq(lines, {})
	return receive
end

local function cases_group_receiver()
	h.it("supplies the row of its parent around a finished child", function()
		local child, getters = { { title = "Child", fn = noop } }, { ready = answers(true) }
		local renderer, lines, box = reloadable({ menu = entries() })
		local original, calls = renderer.group_row, {}
		renderer.group_row = function(...)
			calls[#calls + 1] = { ... }
			return original(...)
		end
		local receive = renderer.group_receiver("menu", "tools")
		h.assert_eq(calls, {}, "admission reads no native state")
		local row = receive(child, getters)
		h.assert_eq(row, { label = "Tools", submenu = child })
		h.assert_true(rawequal(row.submenu, child))
		h.assert_eq(#calls, 1)
		h.assert_eq(#calls[1], 4)
		h.assert_eq({ calls[1][1], calls[1][2] }, { "menu", "tools" })
		h.assert_true(rawequal(calls[1][3], child))
		h.assert_true(rawequal(calls[1][4], getters))
		h.assert_eq(receive({}, { ready = answers(false) }), { label = "Tools", submenu = {}, disabled = true })
		h.assert_eq(lines, {})
		h.assert_eq(#box.root.menu, 2)
	end)

	h.it("admits only one drawable group of a plain menu", function()
		local group = entries()[2]
		h.assert_eq(type(admitted({ group })), "function")
		h.assert_nil(admitted({ group }, "absent"))
		h.assert_nil(admitted({ group, with(group) }))
		h.assert_nil(admitted({ with(group, { id = "" }) }, ""))
		h.assert_nil(admitted({ with(group, { id = 5 }) }, 5))
		for index, change in ipairs({ { type = "command" }, { platforms = { "hs" } }, { i18n = NONE }, { i18n = "" }, { i18n = 5 },
			{ caption_count_policy = {} } }) do
			h.assert_nil(admitted({ with(group, change) }), "change " .. index)
		end
		h.assert_nil(admitted({ group, 5 }))
		h.assert_nil(admitted({ group, owned() }))
		h.assert_nil(admitted({ group, { type = "---", platforms = owned() } }))
		h.assert_nil(admitted({ group }, nil, function(renderer) renderer.group_row = 5 end))
		h.assert_nil(admitted({ group }, nil, function(renderer) setmetatable(renderer, {}) end))
		local policy = { value_getter = "n", present_getter = "p", format = "%s (%s)", maximum = 9,
			visibility = { ahk = "always", hs = "always", linux = "always" },
			style = { ahk = "space", hs = "space", linux = "decimal" } }
		h.assert_eq(type(admitted({ with(group, { caption_count_policy = policy }) })), "function")
	end)

	h.it("refuses a child or state that is no plain table", function()
		local renderer, lines = Fixture.bind({ menu = entries() })
		local receive = renderer.group_receiver("menu", "tools")
		local asked = 0
		local function ready() asked = asked + 1; return true end
		local getters = { ready = ready }
		h.assert_nil(receive("text", getters))
		h.assert_nil(receive({}, "text"))
		h.assert_nil(receive({}, nil))
		h.assert_nil(receive(nil, getters))
		h.assert_nil(receive({ owned() }, getters))
		h.assert_nil(receive({}, { ready = ready, more = owned() }))
		h.assert_eq(asked, 0, "a refused argument is refused before any reader runs")
		h.assert_eq(lines, {})
		h.assert_eq(receive({}, getters), { label = "Tools", submenu = {} })
	end)

	h.it("asks nothing once its source or owner changed", function()
		for _, name in ipairs(change_names({ "group_row" })) do
			local renderer, _, box = reloadable({ menu = entries() })
			local receive, asked = renderer.group_receiver("menu", "tools"), 0
			capture_changes(renderer, box, "menu", { "group_row" })[name]()
			h.assert_nil(receive({}, { ready = function() asked = asked + 1; return true end }), name)
			h.assert_eq(asked, 0, name)
		end
	end)
end

local function cases_group_receiver_2()
	h.it("publishes nothing when a reader changes what was captured", function()
		local names = change_names({ "group_row" })
		for _, name in ipairs(names) do
			local renderer, _, box = reloadable({ menu = entries() })
			local receive, asked = renderer.group_receiver("menu", "tools"), 0
			local row = receive({}, { ready = function()
				asked = asked + 1
				capture_changes(renderer, box, "menu", { "group_row" })[name]()
				return true
			end })
			h.assert_eq(asked, 1, name)
			-- The renderer's own metatable is read at admission and delivery only.
			if name == "a metatable on the renderer" then h.assert_eq(row, { label = "Tools", submenu = {} })
			else h.assert_nil(row, name) end
		end
		local renderer = Fixture.bind({ menu = entries() })
		local receive = renderer.group_receiver("menu", "tools")
		local child, getters = {}, {}
		getters.ready = function() child[1] = { title = "Late" }; return true end
		h.assert_nil(receive(child, getters), "a changed child")
		getters.ready = function() getters.late = noop; return true end
		h.assert_nil(receive({}, getters), "a changed state")
	end)

	h.it("answers nothing when the parent itself is refused", function()
		local renderer = Fixture.bind({ menu = entries() })
		renderer.group_row = function() return nil end
		h.assert_nil(renderer.group_receiver("menu", "tools")({}, {}))
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer parents: group_row", cases_group_row)
	h.describe("renderer parents: group_row", cases_group_row_2)
	h.describe("renderer parents: group_receiver", cases_group_receiver)
	h.describe("renderer parents: group_receiver", cases_group_receiver_2)
	require("tests.lua.menu_renderer.renderer_mut_b_named_parents").register(helpers)
end

return M
