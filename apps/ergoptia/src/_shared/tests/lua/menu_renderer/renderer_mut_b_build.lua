--- _shared/tests/lua/menu_renderer/renderer_mut_b_build.lua

--- ==============================================================================
--- MODULE: Renderer Menu Build Contract
--- DESCRIPTION:
--- Pins build(): the row each manifest entry type draws, what it asks its
--- driver owners, the separators between rows, the entries it refuses with
--- their exact report, and the two rules that grey a finished submenu.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Shared = require("tests.lua.menu_renderer.renderer_mut_b_build_fixture")
local noop = Shared.noop
local END = Shared.END
local END_ROW = Shared.END_ROW
local SEPARATOR = Shared.SEPARATOR
local callable = Shared.callable
local build = Shared.build
local skipped = Shared.skipped

local function cases_entries()
	h.it("draws nothing for an empty or absent menu", function()
		local rows, lines = build({})
		h.assert_eq(rows, {})
		h.assert_eq(lines, {})
		local renderer, reported = Fixture.bind({})
		h.assert_eq(renderer.build("menu"), {})
		h.assert_eq(reported, { "warn|menu key 'menu' not found in manifest." })
	end)

	h.it("needs no owner table to refuse the rows that need one", function()
		for _, ctx in ipairs({ false, 5, { commands = 5, state_getters = 5, feature_rows = 5, section_label = 5 }, {} }) do
			local rows, lines = build({
				{ type = "command", id = "go", i18n = "Go" }, { type = "action", id = "act" }, { type = "list", id = "list" },
				{ type = "group", id = "group", i18n = "G" }, { type = "feature", path = "a.b" },
				{ type = "section_header", i18n = "Head" },
				{ type = "group", id = "count", i18n = "Count", caption_getters = { "n" } },
			}, { ctx = ctx })
			h.assert_eq(rows, { { title = "[Head]", disabled = true } })
			h.assert_eq(lines, {
				"warn|No command 'go' registered for 'menu.go' — item skipped.",
				"warn|No 'action' handler registered for id 'act' in 'menu' — item skipped.",
				"warn|No 'list' provider registered for id 'list' in 'menu' — item skipped.",
				"warn|Unknown built-in group 'group' — skipped.",
			})
		end
	end)

	h.it("separates each type of row from the next, and draws no edge or doubled separator", function()
		local cases = {
			command = { type = "command", id = "x", i18n = "X" },
			check = { type = "check", id = "x", i18n = "X" },
			toggle = { type = "toggle", id = "x", i18n = "X" },
			feature = { type = "feature", path = "x" },
			action = { type = "action", id = "x" },
			section_header = { type = "section_header", i18n = "X" },
			group = { type = "group", id = "x", i18n = "X" },
			reasoned = { type = "group", id = "x", i18n = "X", disabled_reason_key = "why" },
			list = { type = "list", id = "x" },
			choice = { type = "choice", id = "x", i18n = "X", path = "p", choices = { { value = 1, label = "One" } } },
			grey = { type = "command", id = "x", i18n = "X", platforms = { "hs" }, unavailable = "grey", reason_key = "why" },
		}
		for name, entry in pairs(cases) do
			-- Every owner answers both identities; the second row is the first
			-- under another one, since a menu refuses a repeated identity.
			local function both(owner) return { x = owner, y = owner, z = owner, ["end"] = owner } end
			local options = { commands = both(noop), getters = { p = answers(1) },
				features = both(function() return { label = "X" } end),
				actions = both(function(rows) rows[#rows + 1] = { title = "X" } end),
				groups = both(function() return {} end), lists = both(function() return { { label = "X" } } end) }
			local again = with(entry, { id = "y", path = entry.path and "y" })
			options.getters.y = options.getters.p
			local bar = { type = "---" }
			local rows, lines = build({ bar, entry, bar, bar, END, with(END, { id = "z" }), bar, again, bar }, options)
			h.assert_eq(lines, {}, name)
			h.assert_eq(#rows, 6, name)
			h.assert_eq({ rows[2], rows[3], rows[4], rows[5] }, { SEPARATOR, END_ROW, END_ROW, SEPARATOR }, name)
			h.assert_true(rows[1].title:sub(1, 1) == "X" or rows[1].title == "[X]", name)
			h.assert_eq(rows[6].title, rows[1].title, name)
		end
	end)

	h.it("refuses an unknown type and a malformed prefix or count, and goes on", function()
		skipped({ type = "wat", id = "x" }, { "warn|Unknown item type 'wat' in 'menu' — skipped." })
		skipped({ id = "x" }, { "warn|Unknown item type 'nil' in 'menu' — skipped." })
		skipped({ type = "check", id = "x", i18n = "X", label_prefix = "> " },
			{ "error|Invalid literal command prefix in 'menu' — row refused." })
		skipped({ type = "command", id = "x", i18n = "X", caption_count_policy = {} }, {})
	end)
end

local function cases_entries_2()
	h.it("draws a stand-in only for a row another platform owns and declares grey", function()
		local mac = { type = "command", id = "x", i18n = "X", platforms = { "hs" }, reason_key = "why" }
		local texts = { why = "Later: soon" }
		skipped(mac, {}, { texts = texts })
		skipped(with(mac, { unavailable = "hide" }), {}, { texts = texts })
		skipped(with(mac, { unavailable = "grey", reason_key = NONE, label_prefix = "> " }),
			{ "error|Greyed row 'x' in 'menu' lacks its label or reason — not drawn." })
		local grey = with(mac, { unavailable = "grey" })
		local rows, lines, renderer = build({ grey, with(grey, { label_prefix = "> " }),
			with(grey, { type = "feature", path = "a.b" }), with(grey, { type = "feature" }), with(grey, { type = "choice", path = "a.b" }) },
			{ texts = texts })
		local plain = { title = "X — Later", disabled = true, tooltip = "Later: soon" }
		h.assert_eq(rows, { plain, with(plain, { title = "> X — Later" }), plain, plain, plain })
		h.assert_eq(lines, {})
		local refs = {}
		for index, row in ipairs(rows) do refs[index] = renderer.row_ref(row) end
		h.assert_eq(refs, { "menu/x", "menu/x", "menu/a.b", "menu/x", "menu/x" })
	end)

	h.it("draws a declared command, check and choice with their references", function()
		local set = {}
		local rows, lines, renderer = build({
			{ type = "command", id = "go", i18n = "Go" }, { type = "check", id = "tick", i18n = "Tick", checked_when = { "on" } },
			{ type = "choice", id = "pick", i18n = "Pick", path = "p", choices = { { value = 1, label = "One" }, { value = 2, label = "Two" } } },
		}, { commands = { go = noop, tick = noop, pick = function(value) set[#set + 1] = value end },
			getters = { on = answers(true), p = answers(2) } })
		h.assert_eq(lines, {})
		h.assert_eq({ rows[1], rows[2] }, { { title = "Go", fn = noop }, { title = "Tick", fn = noop, checked = true } })
		h.assert_eq(rows[3].title, "Pick")
		h.assert_eq({ rows[3].menu[1].checked, rows[3].menu[2].checked }, { false, true })
		rows[3].menu[2].fn()
		h.assert_eq(set, { 2 })
		h.assert_eq({ renderer.row_ref(rows[1]), renderer.row_ref(rows[2]), renderer.row_ref(rows[3]) },
			{ "menu/go", "menu/tick", "menu/pick" })
	end)

	h.it("draws no choice that is malformed or has no title", function()
		local choice = { type = "choice", id = "x", i18n = "Pick", path = "p", choices = { { value = 1, label = "One" } } }
		skipped(with(choice, { choices = NONE }), { "error|'choice' item in 'menu' needs id, i18n, path and choices — skipped." })
		skipped(choice, { "warn|List 'x' produced a row with no label — skipped." },
			{ texts = { Pick = "" }, getters = { p = answers(1) } })
	end)
end

local toggle = { type = "toggle", id = "master", i18n = "Master", checked_when = { "on" } }

local function cases_the_category_switch()
	h.it("draws a tick named by one key, run by its own or a named command", function()
		for value, expected in pairs({ [true] = true, [false] = false }) do
			local rows, lines, renderer = build({ toggle }, { commands = { master = noop }, getters = { on = answers(value) } })
			h.assert_eq(rows, { { title = "Master", fn = noop, checked = expected } })
			h.assert_eq(lines, {})
			h.assert_eq(renderer.row_ref(rows[1]), "menu/master")
		end
		local function other() end
		h.assert_eq(build({ with(toggle, { command = "flip" }) }, { commands = { flip = other, master = noop },
			getters = { on = answers(true) } }), { { title = "Master", fn = other, checked = true } })
		h.assert_eq(build({ with(toggle, { command = 5 }) }, { commands = { master = noop, [5] = other },
			getters = { on = answers(true) } }), { { title = "Master", fn = noop, checked = true } })
	end)

	h.it("falls back to the category name when it declares no id", function()
		for _, id in ipairs({ NONE, 5 }) do
			local rows, lines, renderer = build({ with(toggle, { id = id }) }, { commands = { category_toggle = noop } })
			h.assert_eq(rows, { { title = "Master", fn = noop, checked = false, disabled = true } })
			h.assert_eq(lines, { "error|No manifest item 'menu.category_toggle' — treating as disabled.",
				"error|No manifest item 'menu.category_toggle' — treating as unchecked." })
			h.assert_nil(renderer.row_ref(rows[1]))
		end
	end)

	h.it("reports a switch without its text or command", function()
		local TEXT = { "warn|'toggle' item in 'menu' declares no i18n — skipped." }
		local commands = { master = noop, ["end"] = noop }
		for _, key in ipairs({ NONE, "", 5 }) do skipped(with(toggle, { i18n = key }), TEXT, { commands = commands }) end
		local MISSING = { "error|No command 'master' for the 'menu' category switch — its submenu has no way to turn it on or off." }
		skipped(toggle, MISSING)
		skipped(toggle, MISSING, { commands = { master = callable(), ["end"] = noop } })
	end)

	h.it("greys a switch that is not ready, with the reason it declares", function()
		local gated = with(toggle, { disabled_when = { "ready" }, disabled_reason_key = "why" })
		local function drawn(entry, ready, newer)
			return build({ entry }, { commands = { master = noop }, texts = { why = "Off: turn it on", newer = "Newer: update" },
				getters = { on = answers(true), ready = answers(ready), newer = answers(newer) } })[1]
		end
		h.assert_eq(drawn(gated, false), { title = "Master — Off", checked = true, disabled = true, tooltip = "Off: turn it on" })
		h.assert_eq(drawn(gated, true), { title = "Master", fn = noop, checked = true })
		h.assert_eq(drawn(with(gated, { disabled_reason_key = NONE }), false),
			{ title = "Master", fn = noop, checked = true, disabled = true })
		h.assert_eq(drawn(with(gated, { disabled_reasons = { { when = "newer", reason_key = "newer" } } }), false, true),
			{ title = "Master — Newer", checked = true, disabled = true, tooltip = "Newer: update" })
	end)

	h.it("refuses a switch whose reason is malformed", function()
		local options = { commands = { master = noop, ["end"] = noop }, getters = { on = answers(true) } }
		for _, reason in ipairs({ "", 5 }) do
			skipped(with(toggle, { disabled_reason_key = reason }), { "error|Invalid disabled reason for toggle 'master' — skipped." },
				options)
		end
		options.getters.ready = answers(false)
		skipped(with(toggle, { disabled_when = { "ready" }, disabled_reason_key = "why", disabled_reasons = {} }),
			{ "error|Invalid disabled reasons on 'menu.master' — row refused." }, options)
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	Shared.use(helpers)
	h.describe("renderer build: entries", cases_entries)
	h.describe("renderer build: entries", cases_entries_2)
	h.describe("renderer build: the category switch", cases_the_category_switch)
	require("tests.lua.menu_renderer.renderer_mut_b_groups").register(helpers)
end

return M
