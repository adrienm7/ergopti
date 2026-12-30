--- _shared/tests/lua/menu_renderer/renderer_mut_b_templates.lua

--- ==============================================================================
--- MODULE: Renderer Child Template Contract
--- DESCRIPTION:
--- Pins template_rows() and status_rows(): every row type a child template may
--- hold, its includes and their omission policy, the native data it takes, and
--- the declarations that refuse the whole template.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Shared = require("tests.lua.menu_renderer.renderer_mut_b_template_fixture")
local noop = Shared.noop
local END = Shared.END
local END_ROW = Shared.END_ROW
local callable = Shared.callable
local template = Shared.template
local refused = Shared.refused

local function cases_declared_rows()
	h.it("supplies each row type in order", function()
		local child = { { label = "Child" } }
		local supplied = { { label = "Listed", action = noop }, { separator = true }, { separator = false, label = "Bar" } }
		local rows, lines = template({ menu = {
			{ type = "label", id = "note", i18n = "Note" },
			{ type = "---" },
			{ type = "section_header", i18n = "Head" },
			{ type = "check", id = "tick", i18n = "Tick", checked_when = { "on" } },
			{ type = "group", id = "tools", i18n = "Tools" },
			{ type = "group", id = "lazy", i18n = "Lazy" },
			{ type = "list", id = "files", platforms = { "linux" }, unavailable = "hide", reason_key = "why" },
		} }, {
			commands = { tick = noop }, getters = { on = answers(true) },
			children = { tools = child, lazy = function(...)
				h.assert_eq(select("#", ...), 0)
				return child
			end, files = function() return supplied end },
		})
		h.assert_eq(lines, {})
		h.assert_eq(with(rows[4], { action = NONE }), { label = "Tick", checked = true })
		rows[4] = "check"
		h.assert_eq(rows, {
			{ label = "Note", disabled = true }, { separator = true }, { label = "[Head]", disabled = true }, "check",
			{ label = "Tools", items = child }, { label = "Lazy", items = child },
			{ label = "Listed", action = noop }, { separator = true }, { separator = false, label = "Bar" },
		})
		h.assert_true(rawequal(rows[5].items, child))
		h.assert_true(not rawequal(rows[6].items, child), "a supplied list is copied")
		h.assert_true(rawequal(rows[7], supplied[1]))
	end)

	h.it("supplies a declared command that runs its owner", function()
		local calls = {}
		local rows, _, renderer = template({ menu = { { type = "command", id = "go", i18n = "Go" } } },
			{ commands = { go = function(value) calls[#calls + 1] = value end } })
		h.assert_eq(rows[1].label, "Go")
		rows[1].action(4)
		h.assert_eq(calls, { 4 })
		h.assert_eq(renderer.row_ref(rows[1]), "menu/go")
	end)

	h.it("needs no commands, readers or children for inert rows", function()
		h.assert_eq(template({ menu = { END } }), { END_ROW })
		refused({ type = "command", id = "go", i18n = "Go" }, "warn|No command 'go' registered for 'menu.go' — item skipped.")
		refused({ type = "check", id = "go", i18n = "Go" }, "warn|No command 'go' registered for 'menu.go' — item skipped.")
		refused({ type = "group", id = "go", i18n = "Go" },
			"error|Missing child data or unsupported row in template 'menu' — provider rows refused.")
		refused({ type = "label", id = "go", i18n = "Go %s", caption_getter = "a" },
			"error|Invalid caption getter in template 'menu' — provider rows refused.")
		refused({ type = "label", id = "go", i18n = "Go %s", caption_getters = { "a" } })
	end)

	h.it("skips a row of another platform and draws a greyed header in its place", function()
		local mac = { "hs" }
		local rows, lines = template({ menu = {
			{ type = "label", id = "a", i18n = "A", platforms = mac }, { type = "wat", platforms = mac },
			{ type = "group", id = "b", i18n = "B", platforms = mac, unavailable = "grey", reason_key = "why" },
			{ type = "section_header", i18n = "C", platforms = mac, unavailable = "hide" },
			{ type = "section_header", i18n = "D", platforms = mac, unavailable = "grey", reason_key = "why" }, END,
		} }, { texts = { why = "Not here: later", D = "Dee" } })
		h.assert_eq(lines, {})
		h.assert_eq(rows, { { label = "Dee — Not here", disabled = true, tooltip = "Not here: later" }, END_ROW })
	end)
end

local function cases_declared_rows_2()
	h.it("refuses a template that is missing, empty or made of another type", function()
		local EMPTY = "error|Missing or cyclic child template 'menu' — provider rows refused."
		local rows, lines = template({ menu = {} })
		h.assert_nil(rows)
		h.assert_eq(lines, { EMPTY })
		local none, reported = template({})
		h.assert_nil(none)
		h.assert_eq(reported, { "warn|menu key 'menu' not found in manifest.", EMPTY })
		refused({ type = "toggle", id = "x", i18n = "X" },
			"error|Missing child data or unsupported row in template 'menu' — provider rows refused.")
		refused({ type = "toggle", id = "x", i18n = "X" },
			"error|Missing child data or unsupported row in template 'menu' — provider rows refused.", { children = { x = {} } })
		refused({ type = "group", id = "x", i18n = "X" },
			"error|Missing child data or unsupported row in template 'menu' — provider rows refused.", { children = { x = 5 } })
		refused(5, "error|Invalid literal command prefix in 'menu' — rows refused.")
		refused({ type = "label", id = "x", i18n = "X", label_prefix = "> " },
			"error|Invalid literal command prefix in 'menu' — rows refused.")
		refused({ type = "label", id = "x", i18n = "X", on_refusal = "omit_presentation" },
			"error|Invalid presentation omission policy in 'menu' — rows refused.")
	end)

	h.it("refuses a malformed inert label", function()
		local LABEL = "error|Invalid inert label in template 'menu' — provider rows refused."
		for _, change in ipairs({ { id = NONE }, { id = "" }, { id = 5 }, { i18n = NONE }, { i18n = "" }, { i18n = 5 },
			{ unavailable = "grey" }, { command = "x" }, { caption_getter = "" }, { caption_getter = 5 } }) do
			refused(with({ type = "label", id = "x", i18n = "X %s" }, change), LABEL,
				{ getters = { [""] = answers("v"), [5] = answers("v") }, texts = { [""] = "%s", [5] = "%s" } })
		end
		h.assert_eq(template({ menu = { { type = "label", id = "x", i18n = "X", platforms = { "linux" }, unavailable = "hide" } } }),
			{ { label = "X", disabled = true } })
	end)

	h.it("refuses a malformed section header", function()
		local HEADER = "error|Invalid section header in template 'menu' — provider rows refused."
		local good = { type = "section_header", id = "x", i18n = "X %s", caption_getter = "v" }
		local options = { getters = { v = answers("v"), [""] = answers("v"), [5] = answers("v") },
			texts = { [""] = "%s", [5] = "%s" } }
		for _, change in ipairs({ { id = "" }, { id = 5 }, { id = NONE }, { i18n = NONE }, { i18n = "" }, { i18n = 5 },
			{ unavailable = "show" }, { unavailable = "grey" }, { reason_key = 5 }, { reason_key = "" },
			{ reason_key = "why", unavailable = "hide" }, { command = "x" }, { caption_getter = "" }, { caption_getter = 5 } }) do
			refused(with(good, change), HEADER, options)
		end
		for _, change in ipairs({ {}, { unavailable = "hide" }, { unavailable = "grey", reason_key = "why" }, { reason_key = "why" },
			{ platforms = { "linux" } } }) do
			h.assert_eq(template({ menu = { with(good, change) } }, options), { { label = "[X v]", disabled = true } })
		end
		for _, id in ipairs({ "", 5 }) do refused({ type = "section_header", id = id, i18n = "X" }, HEADER) end
		h.assert_eq(template({ menu = { { type = "section_header", i18n = "X" } } }), { { label = "[X]", disabled = true } })
	end)

	h.it("greys a group that is not ready and passes its reason on", function()
		local group = { type = "group", id = "tools", i18n = "Tools", disabled_when = { "ready" }, disabled_reason_key = "why" }
		local function row(value)
			return template({ menu = { group } }, { children = { tools = {} }, getters = { ready = answers(value) } })[1]
		end
		h.assert_eq(row(false), { label = "Tools", items = {}, disabled = true, disabled_reason_key = "why" })
		h.assert_eq(row(true), { label = "Tools", items = {} })
		local plain = { type = "group", id = "tools", i18n = "Tools" }
		local rows, lines = template({ menu = { plain, plain } }, { children = { tools = {} } })
		h.assert_eq(rows, { { label = "Tools", items = {} }, { label = "Tools", items = {} } })
		h.assert_eq(lines, {}, "a group without a condition asks for none")
	end)
end

local function cases_declared_rows_3()
	h.it("refuses a group or a list whose supplied data is malformed", function()
		local INVALID = "error|Invalid native child provider 'menu.x' — template rows refused."
		local row = { label = "A" }
		local bad = { "text", 5, false, { [1] = row, [3] = row }, { [0] = row, [2] = row }, { row, x = row }, { "text" }, { 5 },
			{ { label = "" } }, { { label = 5 } }, { {} }, { with(row, { title = "A" }) }, { with(row, { fn = noop }) },
			{ with(row, { menu = {} }) }, { with(row, { separator = "yes" }) }, { with(row, { separator = 1 }) },
			{ { separator = false } }, { [1] = row, [1.5] = row, [3] = row }, { [0] = row, [1] = row, [3] = row } }
		for index, supplied in ipairs(bad) do
			for _, item in ipairs({ { type = "group", id = "x", i18n = "X" }, { type = "list", id = "x" } }) do
				local rows, lines = template({ menu = { item, END } }, { children = { x = function() return supplied end } })
				h.assert_nil(rows, "data " .. index)
				h.assert_eq(lines, { INVALID }, "data " .. index)
			end
		end
		local list = { type = "list", id = "x" }
		refused(list, INVALID, { children = { x = function() error({ row }, 0) end } })
		refused(list, INVALID, { children = { x = { row } } })
		refused(list, INVALID, { children = { x = callable({ row }) } })
		refused(list, INVALID)
		refused({ type = "list" }, "error|Invalid native child provider 'menu.nil' — template rows refused.")
		refused({ type = "list", id = "" }, "error|Invalid native child provider 'menu.' — template rows refused.",
			{ children = { [""] = function() return { row } end } })
		refused({ type = "list", id = 5 }, "error|Invalid native child provider 'menu.5' — template rows refused.",
			{ children = { [5] = function() return { row } end } })
		refused({ type = "list", id = "x", i18n = "X" }, "error|Invalid child-template list in 'menu' — rows refused.",
			{ children = { x = function() return { row } end } })
		h.assert_eq(template({ menu = { list, END } }, { children = { x = function() return {} end } }), { END_ROW })
	end)
end

local function label(item, value, texts)
	local rows, lines = template({ menu = { item } }, { texts = texts, commands = { x = noop }, children = { x = {} },
		getters = { v = answers(value or "50%s"), w = answers("two") } })
	h.assert_eq(lines, {})
	return rows[1].label
end

local function cases_captions()
	h.it("fills the one-value format of every row type", function()
		for _, kind in ipairs({ "label", "command", "check", "group" }) do
			h.assert_eq(label({ type = kind, id = "x", i18n = "X %s 100%%", caption_getter = "v" }), "X 50%s 100%", kind)
		end
		h.assert_eq(label({ type = "section_header", id = "x", i18n = "X %s", caption_getter = "v" }), "[X 50%s]")
		h.assert_eq(label({ type = "command", id = "x", i18n = "X %s", caption_getter = "v", label_prefix = "> " }),
			"> X 50%s")
		h.assert_eq(label({ type = "command", id = "x", i18n = "X", caption_getter = "v" }), "X", "a command needs no slot")
	end)

	h.it("keeps the caption the other formats already built", function()
		h.assert_eq(label({ type = "group", id = "x", caption_source = "native", caption_getter = "v", unavailable = "hide" }),
			"50%s")
		h.assert_eq(label({ type = "group", id = "x", i18n = "k", caption_format = "numbered", caption_getter = "v" }, nil,
			{ k = "Run {1} %s" }), "Run 50%s %s")
		h.assert_eq(label({ type = "command", id = "x", i18n = "%s-%s", caption_getters = { "v", "w" } }), "50%s-two")
		h.assert_eq(label({ type = "group", id = "x", i18n = "%s-%s", caption_getters = { "v", "w" } }), "50%s-two")
		h.assert_eq(label({ type = "command", id = "x", i18n = "%s-%s", caption_getters = { "v", "w" }, label_prefix = "> " }),
			"> 50%s-two")
		for _, kind in ipairs({ "label", "command", "group" }) do
			h.assert_eq(label({ type = kind, id = "x", i18n = "k", caption_layout = "suffix", caption_joiner = " ",
				caption_getter = "v" }, nil, { k = "Key" }), "50%s Key", kind)
		end
		h.assert_eq(label({ type = "command", id = "x", i18n = "k", caption_layout = "prefix", caption_joiner = " ",
			caption_getter = "v", label_prefix = "> " }, nil, { k = "Key" }), "> Key 50%s")
	end)

	h.it("counts a group of a template", function()
		local policy = { value_getter = "n", present_getter = "p", format = "%s (%s)", maximum = 100,
			visibility = { ahk = "always", hs = "always", linux = "always" },
			style = { ahk = "decimal", hs = "decimal", linux = "decimal" } }
		local item = { type = "group", id = "x", i18n = "k", caption_count_policy = policy }
		local function counted(total)
			return template({ menu = { item } }, { texts = { k = "Rolls" }, children = { x = {} },
				getters = { n = answers(total), p = answers(true) } })
		end
		refused(with(item, { platforms = { "hs" }, caption_count_policy = {} }))
		h.assert_eq(counted(5), { { label = "Rolls (5)", items = {} } })
		local rows, lines = counted("5")
		h.assert_nil(rows)
		h.assert_eq(lines, {})
	end)

	h.it("refuses an inert title without a slot, or with one beside a layout", function()
		local FORMAT = "error|Invalid inert caption format in template 'menu' — provider rows refused."
		local getters = { v = answers("v") }
		for _, kind in ipairs({ "label", "section_header" }) do
			refused({ type = kind, id = "x", i18n = "X", caption_getter = "v" }, FORMAT, { getters = getters })
			refused({ type = kind, id = "x", i18n = "X", caption_getter = "v" }, FORMAT, { getters = getters, texts = { X = 5 } })
			refused({ type = kind, id = "x", i18n = "X", caption_getter = "v" }, FORMAT, { getters = {} })
			refused({ type = kind, id = "x", i18n = "X", caption_getter = "v" }, FORMAT, { getters = {}, texts = { X = "Key" } })
		end
		local affix = { type = "label", id = "x", i18n = "k", caption_layout = "prefix", caption_joiner = "", caption_getter = "v" }
		for _, text in ipairs({ "K %s", "", "k", 5 }) do
			refused(affix, FORMAT, { getters = getters, texts = { k = text } })
		end
		refused(affix, "error|Invalid explicit caption receipt — row refused.",
			{ getters = { v = answers(5) }, texts = { k = "K" } })
		refused({ type = "section_header", id = "x", i18n = "X %s", caption_getter = "v" }, FORMAT, {
			getters = getters, i18n = { get = function(key) return key end, section = function() return "[none]" end } })
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	Shared.use(helpers)
	h.describe("renderer templates: declared rows", cases_declared_rows)
	h.describe("renderer templates: declared rows", cases_declared_rows_2)
	h.describe("renderer templates: declared rows", cases_declared_rows_3)
	h.describe("renderer templates: captions", cases_captions)
	require("tests.lua.menu_renderer.renderer_mut_b_includes").register(helpers)
end

return M
