--- _shared/tests/lua/menu_renderer/renderer_mut_a_caption_values.lua

--- ==============================================================================
--- MODULE: Renderer Caption Value Contract
--- DESCRIPTION:
--- The second half of the caption contract: counted values, affixes and formats.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Shared = require("tests.lua.menu_renderer.renderer_mut_a_caption_fixture")
local callable = Shared.callable
local owned = Shared.owned
local noop = Shared.noop
local template = Shared.template
local label = Shared.label
local refuses_inherited = Shared.refuses_inherited

local item = { type = "group", id = "go", caption_source = "native", caption_getter = "n", unavailable = "hide" }

local counted = with(item, { caption_count_getter = "c", caption_count_format = "%s: %s" })

local item, getters, command = Shared.command_item, Shared.command_getters, Shared.command_label

local NAN, HUGE = 0 / 0, 1 / 0

local function policy(changes)
	return with({ value_getter = "n", present_getter = "p", format = "%s (%s)", maximum = 10000000,
		visibility = { ahk = "always", hs = "available", linux = "positive" },
		style = { ahk = "decimal", hs = "space", linux = "space" } }, changes)
end

local item = { type = "group", id = "go", i18n = "k", caption_count_policy = policy() }

local texts = { k = "Rolls" }

local function counted(platform, total, present, changes, words)
	local renderer, lines = Fixture.bind({ menu = { with(item, { caption_count_policy = policy(changes) }) } },
		{ platform = platform, texts = words or texts })
	local row = renderer.group_row("menu", "go", {}, { n = answers(total), p = answers(present), word = "text" })
	h.assert_eq(lines, {})
	return row and row.label
end

local function cases_counted()
	h.it("shows the count by the platform's visibility", function()
		h.assert_eq(counted("ahk", 0, false), "Rolls (0)")
		h.assert_eq(counted("ahk", 5, false), "Rolls (5)")
		h.assert_eq(counted("hs", 0, true), "Rolls (0)")
		h.assert_eq(counted("hs", 5, false), "Rolls")
		h.assert_eq(counted("linux", 0, true), "Rolls")
		h.assert_eq(counted("linux", 5, true), "Rolls (5)")
		h.assert_eq(counted("linux", 5, false), "Rolls")
		h.assert_eq(counted("hs", -0.0, true), "Rolls (0)")
	end)

	h.it("groups the digits by the platform's style", function()
		h.assert_eq(counted("ahk", 1234567, true), "Rolls (1234567)")
		h.assert_eq(counted("hs", 1234567, true), "Rolls (1 234 567)")
		h.assert_eq(counted("hs", 123456, true), "Rolls (123 456)")
		h.assert_eq(counted("hs", 1234, true), "Rolls (1 234)")
		h.assert_eq(counted("hs", 999, true), "Rolls (999)")
		h.assert_eq(counted("hs", 10000000, true), "Rolls (10 000 000)", "the maximum itself is a count")
		h.assert_eq(counted("hs", 2 ^ 53 - 1, true, { maximum = 2 ^ 53 - 1 }), "Rolls (9 007 199 254 740 991)")
	end)

	h.it("refuses a total that is not a count up to the maximum", function()
		for _, total in ipairs({ "5", false, -1, 1.5, NAN, HUGE, 10000001 }) do
			h.assert_nil(counted("ahk", total, true), tostring(total))
		end
		h.assert_nil(counted("ahk", 5, "yes"))
		h.assert_nil(counted("ahk", 5, nil))
	end)

	h.it("refuses a reader that raises or is missing", function()
		local raise = function() error(5, 0) end
		local refuse = function() error(true, 0) end
		for _, getters in ipairs({ { n = raise, p = answers(true) }, { n = answers(1), p = refuse }, { n = answers(1) },
			{ p = answers(true) }, { n = callable(1), p = answers(true) }, { n = answers(1), p = callable(true) } }) do
			local renderer, lines = Fixture.bind({ menu = { item } }, { texts = texts })
			h.assert_nil(renderer.group_row("menu", "go", {}, getters))
			h.assert_eq(lines, {})
		end
		local renderer, lines = Fixture.bind({ menu = { item } }, { texts = texts })
		h.assert_nil(renderer.group_row("menu", "go", {}, 5))
		h.assert_eq(lines, {})
	end)

	h.it("refuses a title without a clean translation", function()
		for _, words in ipairs({ {}, { k = "" }, { k = 5 }, { k = "a\nb" }, { k = "a\127" }, { k = "\0" }, { k = "\255" } }) do
			h.assert_nil(counted("ahk", 5, true, nil, words))
		end
		h.assert_nil(counted("beos", 5, true), "a platform without a style has no count")
	end)
end

local function cases_counted_2()
	h.it("refuses a malformed policy, even on a row this platform hides", function()
		local good = with(item, { platforms = { "hs" } })
		local after = { type = "---" }
		local function rows(declared)
			local renderer, lines = Fixture.bind({ menu = { declared, after } }, { texts = texts })
			local result = renderer.template_rows("menu", {}, {}, {})
			h.assert_eq(lines, {})
			return result
		end
		h.assert_eq(rows(good), { { separator = true } })
		for _, accepted in ipairs({ { maximum = 0 }, { maximum = 2 ^ 53 - 1 }, { format = "%s%%%s" }, { format = "é %s %s" } }) do
			h.assert_eq(rows(with(good, { caption_count_policy = policy(accepted) })), { { separator = true } })
		end
		for index, change in ipairs({
			{ type = "command" }, { id = NONE }, { id = "" }, { i18n = NONE }, { i18n = "" },
			{ caption_count_policy = "text" }, { caption_count_policy = 5 }, { caption_count_policy = owned(policy()) }, { caption_source = "native" },
			{ caption_format = "numbered" }, { caption_getter = "n" }, { caption_getters = { "n" } },
			{ caption_count_getter = "n" }, { caption_count_format = "%s %s" },
		}) do h.assert_nil(rows(with(good, change)), "row change " .. index) end
		local function map(changes) return with({ ahk = "always", hs = "available", linux = "positive" }, changes) end
		local function style(changes) return with({ ahk = "decimal", hs = "space", linux = "space" }, changes) end
		for index, change in ipairs({
			{ value_getter = NONE }, { value_getter = "" }, { value_getter = 5 }, { present_getter = NONE },
			{ present_getter = "" }, { present_getter = 5 }, { extra = true }, { maximum = NONE }, { maximum = "9" },
			{ maximum = NAN }, { maximum = -1 }, { maximum = 2 ^ 53 }, { maximum = 1.5 }, { maximum = HUGE },
			{ format = 5 }, { format = "%s" }, { format = "%s\n%s" }, { format = "%s\127%s" }, { format = "\0%s%s" },
			{ format = "%s %s \255" },
			{ format = "%s %s %s" }, { visibility = "always" }, { visibility = 5 }, { visibility = owned(map()) },
			{ visibility = map({ linux = NONE }) }, { visibility = map({ linux = "never" }) },
			{ visibility = map({ linux = NONE, beos = "always" }) }, { visibility = map({ beos = "always" }) },
			{ visibility = map({ linux = "space" }) },
			{ style = "space" }, { style = 5 }, { style = owned(style()) }, { style = style({ hs = NONE }) },
			{ style = style({ hs = "roman" }) }, { style = style({ hs = "always" }) },
		}) do h.assert_nil(rows(with(good, { caption_count_policy = policy(change) })), "policy change " .. index) end
	end)

	h.it("refuses a counted row that also declares an affix", function()
		refuses_inherited(item, { n = answers(1), p = answers(true) }, { texts = texts })
		for _, change in ipairs({ { caption_layout = "prefix" }, { caption_joiner = " " } }) do
			local renderer, lines = Fixture.bind({ menu = { with(item, change) } }, { texts = texts })
			h.assert_nil(renderer.group_row("menu", "go", {}, { n = answers(1), p = answers(true) }))
			h.assert_eq(lines, {})
		end
	end)
end

local item = { type = "command", id = "go", i18n = "k", caption_layout = "prefix", caption_joiner = " = ",
	caption_getter = "n" }

local texts = { k = "Key", slot = "Key %s", number = 5, empty = "" }

local INVALID = { "error|Invalid explicit caption source — row refused." }

local function command(changes, getters)
	local renderer, lines = Fixture.bind({ menu = { with(item, changes) } }, { texts = texts })
	getters = getters or { n = answers("50%1"), [""] = answers("empty"), [5] = answers("five") }
	local row = renderer.command_row("menu", "go", { go = noop }, getters)
	return row and row.label, lines
end

local function cases_affix_layout()
	h.it("joins the title and the value on the declared side", function()
		h.assert_eq(command(), "Key = 50%1")
		h.assert_eq(command({ caption_layout = "suffix" }), "50%1 = Key")
		h.assert_eq(command({ caption_joiner = "" }), "Key50%1")
		for _, kind in ipairs({ "label", "group" }) do
			h.assert_eq(label(with(item, { type = kind }), { n = answers("v") }, { texts = texts }), "Key = v")
		end
	end)

	h.it("refuses a malformed affix and says so", function()
		for index, change in ipairs({
			{ caption_layout = NONE }, { caption_layout = "infix" }, { caption_joiner = NONE }, { caption_joiner = 5 },
			{ caption_joiner = "\n" }, { caption_getter = NONE }, { caption_getter = "" }, { caption_getter = 5 },
			{ caption_getter = "absent" }, { i18n = "slot" }, { i18n = "number" }, { i18n = "empty" }, { i18n = "untold" },
		}) do
			local text, lines = command(change)
			h.assert_nil(text, "change " .. index)
			h.assert_eq(lines, INVALID, "change " .. index)
		end
		local renderer, lines = Fixture.bind({ menu = { with(item, { type = "check" }) } }, { texts = texts })
		h.assert_nil(renderer.check_row("menu", "go", { go = noop }, { n = answers("v") }))
		h.assert_eq(lines, INVALID)
		local text, wrong = command(nil, 5)
		h.assert_nil(text)
		h.assert_eq(wrong, INVALID)
	end)

	h.it("refuses a value that is not text", function()
		local text, lines = command(nil, { n = answers(5) })
		h.assert_nil(text)
		h.assert_eq(lines, { "error|Invalid explicit caption receipt — row refused." })
	end)
end

local item = { type = "group", id = "go", i18n = "k", caption_getter = "n" }

local MISSING = { "error|Missing or invalid declared parent caption — provider row refused." }

local function parent(text, getters, changes)
	local renderer, lines = Fixture.bind({ menu = { with(item, changes) } }, { texts = { k = text } })
	local row = renderer.group_row("menu", "go", {}, getters or { n = answers("50%s") })
	return row and row.label, lines
end

local function cases_one_value_format()
	h.it("fills every slot, reads %% as one percent and leaves the rest", function()
		h.assert_eq(parent("%s, %s"), "50%s, 50%s")
		h.assert_eq(parent("100%% %s"), "100% 50%s")
		h.assert_eq(parent("%d %s %"), "%d 50%s %")
		h.assert_eq(parent("Words: %s"), "Words: 50%s")
		h.assert_eq(parent("%%s %s"), "%s 50%s", "an escaped percent opens no slot")
	end)

	h.it("refuses a parent whose title has no slot or whose getter is missing", function()
		for index, case in ipairs({ { "Plain" }, { "%%s" }, { "" }, { 5 }, { "%s", {} }, { "%s", { n = "v" } }, { "%s", 5 },
			{ "%s", nil, { caption_getter = "" } }, { "%s", { [5] = answers("v") }, { caption_getter = 5 } },
			{ "%s", nil, { i18n = "raw %s" } } }) do
			local text, lines = parent(case[1], case[2], case[3])
			h.assert_nil(text, "case " .. index)
			h.assert_eq(lines, MISSING, "case " .. index)
		end
		local text, lines = parent("%s", { n = answers(5) })
		h.assert_nil(text)
		h.assert_eq(lines, { "error|Invalid declared parent caption receipt — provider row refused." })
	end)
end

local function cases_literal_prefix()
	h.it("puts a command's literal prefix before its label", function()
		for _, prefix in ipairs({ "%s ", "", "é " }) do
			h.assert_eq(label({ type = "command", id = "go", i18n = "k", label_prefix = prefix }, {}, { texts = { k = "Go" } }),
				prefix .. "Go")
		end
	end)

	h.it("refuses a prefix that is not clean text on a command", function()
		for index, change in ipairs({ { label_prefix = 5 }, { label_prefix = "a\n" }, { label_prefix = "\127" },
			{ label_prefix = "\0" }, { label_prefix = "\255" }, { type = "label", label_prefix = "x" } }) do
			local rows, lines = template(with({ type = "command", id = "go", i18n = "k" }, change), {})
			h.assert_nil(rows, "change " .. index)
			h.assert_eq(lines, { "error|Invalid literal command prefix in 'menu' — rows refused." })
		end
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	Shared.use(helpers)
	h.describe("renderer captions: counted", cases_counted)
	h.describe("renderer captions: counted", cases_counted_2)
	h.describe("renderer captions: affix layout", cases_affix_layout)
	h.describe("renderer captions: one-value format", cases_one_value_format)
	h.describe("renderer captions: literal prefix", cases_literal_prefix)
end

return M
