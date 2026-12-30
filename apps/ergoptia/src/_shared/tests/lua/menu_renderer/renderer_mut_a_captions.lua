--- _shared/tests/lua/menu_renderer/renderer_mut_a_captions.lua

--- ==============================================================================
--- MODULE: Renderer Caption Contract
--- DESCRIPTION:
--- Pins the caption a declared row may carry beside its translated label: the
--- numbered, native, ordered-values and counted captions, the physical affix
--- layout and the one-value format, with every declaration each one refuses.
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

--- Asserts that each change to a good item refuses it quietly, inside a
--- template and, for a group, as the one parent row a caller asks for. The
--- empty name and the number 5 have a reader and a text of their own, so only
--- the declaration's own rule can refuse them.
local function refuses(item, getters, options, changes)
	getters = with(getters, { [""] = answers("empty"), [5] = answers("five") })
	options = { texts = with(options and options.texts or {}, { [""] = "{1} empty", [5] = "{1} five" }) }
	h.assert_type(label(item, getters, options), "string", "the unchanged declaration is accepted")
	for index, change in ipairs(changes) do
		local changed = with(item, change)
		local rows, lines = template(changed, getters, options)
		h.assert_nil(rows, "change " .. index)
		h.assert_eq(lines, {}, "change " .. index)
		local grouped = with(item, { type = "group" })
		for key in pairs(change) do grouped[key] = changed[key] end
		if grouped.type == "group" and grouped.id == "go" and grouped.label_prefix == nil
			and (grouped.caption_source == "native" or (type(grouped.i18n) == "string" and grouped.i18n ~= "")) then
			local renderer, reported = Fixture.bind({ menu = { grouped } }, options)
			h.assert_nil(renderer.group_row("menu", "go", {}, getters), "parent change " .. index)
			h.assert_eq(reported, {}, "parent change " .. index)
		end
	end
end

local item = { type = "command", id = "go", i18n = "k", caption_format = "numbered", caption_getter = "n" }

local options = { texts = { k = "Run {1} of {1}" } }

local function cases_numbered()
	h.it("puts the literal value at every numbered slot", function()
		h.assert_eq(label(item, { n = answers("50%1") }, options), "Run 50%1 of 50%1")
		h.assert_eq(label(item, { n = answers("") }, options), "Run  of ")
		h.assert_eq(label(with(item, { type = "group" }), { n = answers("é") }, options), "Run é of é")
		h.assert_eq(label(item, { n = answers("v") }, { texts = { k = "é {1}" } }), "é v")
		h.assert_eq(label(item, { n = answers("v") }, { texts = { k = "{1}" } }), "v")
		h.assert_eq(label(item, { n = answers("v") }, { texts = { k = "{1} go" } }), "v go")
		refuses_inherited(with(item, { type = "group" }), { n = answers("v") }, options)
	end)

	h.it("refuses a declaration that mixes another caption or lacks a name", function()
		refuses(item, { n = answers("v"), m = answers("w") }, options, {
			{ caption_format = "roman" }, { type = "check" }, { type = "label" }, { type = NONE },
			{ id = NONE }, { id = "" }, { id = 5 }, { i18n = NONE }, { i18n = "" }, { i18n = 5 },
			{ caption_getter = NONE }, { caption_getter = "" }, { caption_getter = 5 }, { caption_getter = "absent" },
			{ caption_getters = { "n" } }, { caption_source = "native" }, { caption_layout = "prefix", caption_joiner = " " },
			{ label_prefix = "> " }, { reason_key = "why" }, { disabled_reason_key = "why" },
		})
	end)

	h.it("refuses a numbered caption beside a joiner or without readable getters", function()
		for _, getters in ipairs({ 5, {}, { n = "text" }, { n = callable("v") } }) do
			local rows, lines = template(item, getters, options)
			h.assert_nil(rows)
			h.assert_eq(lines, {})
		end
		local renderer, lines = Fixture.bind({ menu = {
			with(item, { type = "group", caption_joiner = " " }), with(item, { id = "tail", caption_layout = "suffix" }),
		} }, options)
		h.assert_nil(renderer.group_row("menu", "go", {}, { n = answers("v") }))
		h.assert_nil(renderer.command_row("menu", "tail", { tail = noop }, { n = answers("v") }))
		h.assert_eq(lines, {})
	end)

	h.it("refuses a translation that is not one clean numbered format", function()
		for _, text in ipairs({ false, 5, "Run", "Run {1}\n", "Run {1}\127", "\0{1}", "Run {1} \255", "Run {1} {2}",
			"Run {1} }", "{ {1}" }) do
			local rows, lines = template(item, { n = answers("v") }, { texts = { k = text } })
			h.assert_nil(rows, tostring(text))
			h.assert_eq(lines, {})
		end
		local rows = template(with(item, { i18n = "{1}" }), { n = answers("v") }, {})
		h.assert_nil(rows, "a key without translation is not a format")
	end)

	h.it("refuses a value that is not clean text", function()
		for _, value in ipairs({ false, 5, "a\nb", "a\127", "\0", "\31", "\255" }) do
			local rows, lines = template(item, { n = answers(value) }, options)
			h.assert_nil(rows)
			h.assert_eq(lines, {})
		end
		local rows, lines = template(item, { n = function() error("gone", 0) end }, options)
		h.assert_nil(rows)
		h.assert_eq(lines, {})
	end)
end

local item = { type = "group", id = "go", caption_source = "native", caption_getter = "n", unavailable = "hide" }

local counted = with(item, { caption_count_getter = "c", caption_count_format = "%s: %s" })

local getters = { n = answers("Fi%s"), c = answers("3%s"), word = callable("text"), go = answers(true) }

local function cases_native()
	h.it("uses the native text as it is", function()
		h.assert_eq(label(item, getters), "Fi%s")
		h.assert_eq(label(with(item, { type = "check" }), getters), "Fi%s")
		h.assert_eq(label(item, { n = answers("é") }), "é")
	end)

	h.it("adds the declared count around it", function()
		h.assert_eq(label(counted, getters), "Fi%s: 3%s")
		h.assert_eq(label(with(counted, { caption_count_format = "100%% %s %s" }), getters), "100% Fi%s 3%s")
	end)

	h.it("refuses any other declaration", function()
		refuses(item, getters, nil, {
			{ caption_source = "translated" }, { type = "command" }, { type = "label" }, { i18n = "k" },
			{ caption_getters = { "n" } }, { reason_key = "why" }, { disabled_reason_key = "why" },
			{ unavailable = NONE }, { unavailable = "grey" }, { caption_layout = "prefix", caption_joiner = " " },
			{ caption_getter = NONE }, { caption_getter = "" }, { caption_getter = 5 }, { caption_getter = "absent" },
			{ caption_getter = "word" }, { caption_count_getter = "c" }, { caption_count_format = "%s: %s" },
		})
		refuses(counted, getters, nil, {
			{ type = "check" }, { caption_count_getter = 5 }, { caption_count_getter = "" },
			{ caption_count_getter = "word" }, { caption_count_format = 5 }, { caption_count_format = "%s\n%s" },
			{ caption_count_format = "%s\127%s" }, { caption_count_format = "%s" }, { caption_count_format = "%s %s %s" },
			{ caption_count_format = "%s %d" }, { caption_count_format = "%s %s %" }, { caption_count_format = "%s%s\0" },
		})
	end)

	h.it("refuses a native text whose record inherits a prefix", function()
		refuses_inherited(item, getters)
	end)

	h.it("refuses a native text beside a lone layout or joiner", function()
		for _, change in ipairs({ { caption_layout = "prefix" }, { caption_joiner = " " } }) do
			local renderer, lines = Fixture.bind({ menu = { with(item, change) } })
			h.assert_nil(renderer.group_row("menu", "go", {}, getters))
			h.assert_eq(lines, {})
		end
	end)

	h.it("refuses a name or a count that is not clean text", function()
		for _, value in ipairs({ false, 5, "", "a\nb", "a\127", "\0", "\255" }) do
			for _, name in ipairs({ "n", "c" }) do
				local rows, lines = template(counted, with(getters, { [name] = answers(value) }))
				h.assert_nil(rows, name)
				h.assert_eq(lines, {})
			end
		end
		for _, name in ipairs({ "n", "c" }) do
			local rows, lines = template(counted, with(getters, { [name] = function() error("gone", 0) end }))
			h.assert_nil(rows, name)
			h.assert_eq(lines, {})
		end
		local rows, lines = template(item, 5)
		h.assert_nil(rows)
		h.assert_eq(lines, {})
	end)
end

local item, getters, options, command = Shared.command_item, Shared.command_getters, Shared.command_options,
	Shared.command_label

local function cases_ordered_values()
	h.it("fills the translated format in the declared order", function()
		h.assert_eq(command(), "1%s of 2, 100%")
		h.assert_eq(command({ caption_getters = { "b", "a" } }), "2 of 1%s, 100%")
		h.assert_eq(command({ i18n = "one", caption_getters = { "b" } }), "2")
		h.assert_eq(command({ i18n = "words", caption_getters = { "b" } }), "Words 2")
		h.assert_eq(command({ i18n = "three", caption_getters = { "b", "b", "a" } }), "2 2 1%s")
	end)

	h.it("fills a check, a group and an inert label the same way", function()
		for _, kind in ipairs({ "check", "group", "label" }) do
			h.assert_eq(label(with(item, { type = kind }), getters, options), "1%s of 2, 100%", kind)
		end
	end)

	h.it("refuses a malformed list of getters", function()
		local changes = {
			{ caption_getter = "a" }, { caption_getters = {} }, { caption_getters = "a" }, { caption_getters = 5 },
			{ caption_getters = owned({ "a", "b" }) }, { caption_getters = { "a", 5 } }, { caption_getters = { "a", "" } },
			{ caption_getters = { "a", "absent" } }, { caption_getters = { "a", "word" } },
			{ caption_getters = { [1] = "a", [3] = "b" } }, { caption_getters = { [0] = "a", [1] = "b" } },
			{ caption_getters = { "a", "b", x = "a" } }, { caption_getters = { "a", [1.5] = "b" } },
			{ caption_getters = { [2] = "a", [3] = "b" } },
			{ i18n = "one", caption_getters = { [1] = "a", [3] = "b" } },
			{ i18n = "one", caption_getters = { [0] = "a", [1] = "a", [3] = "b" } },
			{ i18n = "one", caption_getters = { [1] = "a", [1.5] = "a", [3] = "b" } },
			{ i18n = "one", caption_getters = { a = "a", [1] = "a" } },
			{ caption_layout = "prefix", caption_joiner = " ", caption_getter = "a" },
			{ i18n = "one" }, { i18n = "three" }, { i18n = "bad" }, { i18n = "tail" }, { i18n = "number" },
			{ caption_layout = "prefix" }, { caption_joiner = " " },
		}
		local readers = with(getters, { [""] = answers("empty"), [5] = answers("five") })
		for index, change in ipairs(changes) do
			h.assert_nil(command(change, readers), "change " .. index)
			local renderer, lines = Fixture.bind({ menu = { with(with(item, { type = "group" }), change) } }, options)
			if change.type == nil then h.assert_nil(renderer.group_row("menu", "go", {}, readers), "parent " .. index) end
			if change.type == nil then h.assert_eq(lines, {}, "parent " .. index) end
		end
		h.assert_nil(command(nil, with(getters, { b = answers(2) })), "a value is text")
		h.assert_nil(command(nil, with(getters, { b = function() error("gone", 0) end })))
		local renderer, lines = Fixture.bind({ menu = { with(item, { type = "group", caption_source = "native" }) } }, options)
		h.assert_nil(renderer.template_rows("menu", {}, getters, { go = {} }))
		h.assert_eq(lines, {})
	end)
end

local function cases_withdrawn_key()
	h.it("reads no value for a text key withdrawn while the row was drawn", function()
		local declared, asked = with(item, { type = "group", disabled_when = { "ready" } }), 0
		local readers = { a = function() asked = asked + 1; return "1" end, b = answers("2"),
			ready = function() declared.i18n = ""; return true end }
		local rows, lines = template(declared, readers, { texts = { k = "%s of %s", [""] = "%s of %s" } })
		h.assert_nil(rows)
		h.assert_eq({ declared.i18n, asked }, { "", 0 })
		h.assert_eq(lines, {})
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	Shared.use(helpers)
	h.describe("renderer captions: numbered", cases_numbered)
	h.describe("renderer captions: native", cases_native)
	h.describe("renderer captions: ordered values", cases_ordered_values)
	h.describe("renderer captions: a withdrawn key", cases_withdrawn_key)
	require("tests.lua.menu_renderer.renderer_mut_a_caption_values").register(helpers)
end

return M
