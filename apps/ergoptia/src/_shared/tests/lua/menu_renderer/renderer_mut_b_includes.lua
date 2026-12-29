--- _shared/tests/lua/menu_renderer/renderer_mut_b_includes.lua

--- ==============================================================================
--- MODULE: Renderer Include Contract
--- DESCRIPTION:
--- The second half of the template contract: includes, omitted presentation and
--- provider status.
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

--- An empty record with a metatable.
--- @param fields table
--- @return table
local function owned(fields) return setmetatable(fields, {}) end

local function cases_captions_2()
	h.it("reads a value once for a caption drawn by the row's own rule", function()
		local reads = 0
		local function once(item, commands, texts)
			reads = 0
			return template({ menu = { item } }, { commands = commands, children = { x = {} }, texts = texts,
				getters = { v = function() reads = reads + 1; return "read " .. reads end } })[1].label
		end
		for _, kind in ipairs({ "command", "check", "group", "label" }) do
			h.assert_eq(once({ type = kind, id = "x", i18n = "%s", caption_getters = { "v" } }, { x = noop }), "read 1", kind)
			h.assert_eq(reads, 1, kind)
		end
		for _, kind in ipairs({ "command", "group", "label" }) do
			h.assert_eq(once({ type = kind, id = "x", i18n = "k", caption_layout = "prefix", caption_joiner = " ",
				caption_getter = "v" }, { x = noop }, { k = "Key" }), "Key read 1", kind)
			h.assert_eq(reads, 1, kind)
		end
	end)

	h.it("refuses without a report a label under a caption rule of other rows", function()
		local label_row = { type = "label", id = "x", i18n = "k", caption_getter = "v" }
		for _, change in ipairs({ { caption_format = "numbered" }, { caption_source = "native", i18n = NONE } }) do
			refused(with(label_row, change), nil, { texts = { k = "Run {1}" }, getters = { v = answers("v") } })
		end
	end)

	h.it("refuses a group whose value is lost between admission and drawing", function()
		for _, item in ipairs({ { type = "group", id = "x", i18n = "k", caption_format = "numbered", caption_getter = "v" },
			{ type = "group", id = "x", caption_source = "native", caption_getter = "v", unavailable = "hide" } }) do
			local reads = 0
			refused(item, nil, { texts = { k = "Run {1}" }, children = { x = {} }, getters = { v = function()
				reads = reads + 1
				return reads == 1 and "first" or nil
			end } })
		end
		refused({ type = "group", id = "x", i18n = "k", caption_layout = "prefix", caption_joiner = " ", caption_getter = "v" },
			"error|Invalid explicit caption receipt — row refused.",
			{ texts = { k = "Key" }, children = { x = {} }, getters = { v = answers(5) } })
	end)

	h.it("refuses a value that is not text or a reader that is missing", function()
		local GETTER = "error|Invalid caption getter in template 'menu' — provider rows refused."
		for _, kind in ipairs({ "label", "command", "group" }) do
			local item = { type = kind, id = "x", i18n = "X %s", caption_getter = "v" }
			for _, getters in ipairs({ {}, { v = "text" }, { v = answers(5) }, { v = answers(nil) } }) do
				refused(item, GETTER, { getters = getters, commands = { x = noop }, children = { x = {} } })
			end
		end
	end)

	h.it("refuses a malformed affix, even on a row this platform hides", function()
		local LAYOUT = "error|Invalid inert caption layout in 'menu' — rows refused."
		local good = { type = "label", id = "x", i18n = "k", caption_layout = "prefix", caption_joiner = " ",
			caption_getter = "v", platforms = { "hs" } }
		h.assert_eq(template({ menu = { good, END } }), { END_ROW })
		for _, kind in ipairs({ "command", "group" }) do
			h.assert_eq(template({ menu = { with(good, { type = kind }), END } }), { END_ROW })
		end
		h.assert_eq(template({ menu = { with(good, { caption_layout = "suffix" }), END } }), { END_ROW })
		for _, change in ipairs({ { type = "check" }, { type = "section_header" }, { caption_layout = NONE },
			{ caption_layout = "infix" }, { caption_joiner = NONE }, { caption_joiner = 5 }, { caption_joiner = "\n" },
			{ caption_getter = NONE }, { caption_getter = "" }, { caption_getter = 5 } }) do
			refused(with(good, change), LAYOUT)
		end
	end)
end

local function cases_captions_3()
	h.it("refuses malformed ordered values, even on a row this platform hides", function()
		local good = { type = "label", id = "x", i18n = "%s %s", caption_getters = { "v", "w" }, platforms = { "hs" } }
		for _, kind in ipairs({ "label", "command", "check", "group" }) do
			h.assert_eq(template({ menu = { with(good, { type = kind }), END } }), { END_ROW },
				"a hidden row needs no reader")
		end
		for _, change in ipairs({ { caption_getter = "v" }, { caption_source = "native" }, { type = "section_header" },
			{ i18n = NONE }, { i18n = "" }, { i18n = 5 }, { caption_getters = "v" }, { caption_getters = 5 }, { caption_getters = {} },
			{ caption_getters = owned({ "v" }) }, { caption_getters = { "v", 5 } }, { caption_getters = { "v", "" } },
			{ caption_getters = { "v", x = "w" } }, { caption_getters = { [1] = "v", [3] = "w" } },
			{ caption_getters = { [0] = "v", [1] = "v", [3] = "w" } }, { caption_getters = { [1] = "v", [1.5] = "v", [3] = "w" } } }) do
			refused(with(good, change))
		end
		refused(with(good, { caption_layout = "prefix", caption_joiner = " ", caption_getter = NONE }),
			"error|Invalid inert caption layout in 'menu' — rows refused.")
		refused(with(good, { type = "command", platforms = NONE }), nil, { getters = { v = answers("a") } })
		refused(with(good, { platforms = NONE, i18n = "%s" }), nil, { getters = { v = answers("a"), w = answers("b") } })
	end)

	h.it("asks no reader of a caption on a row this platform hides", function()
		local function hidden(item)
			h.assert_eq(template({ menu = { with(item, { platforms = { "hs" } }), END } }), { END_ROW })
		end
		hidden({ type = "group", id = "x", i18n = "k", caption_format = "numbered", caption_getter = "v" })
		hidden({ type = "group", id = "x", caption_source = "native", caption_getter = "v", unavailable = "hide" })
	end)
end

local part = { { type = "label", id = "a", i18n = "A" }, { type = "label", id = "b", i18n = "B" }, { type = "---" } }

local A, B = { label = "A", disabled = true }, { label = "B", disabled = true }

local function cases_includes()
	h.it("supplies a whole section or its one named row", function()
		local function included(changes, options)
			local rows, lines = template({ part = part, menu = { with({ type = "include", section = "part" }, changes), END } }, options)
			h.assert_eq(lines, {})
			return rows
		end
		h.assert_eq(included(), { A, B, { separator = true }, END_ROW })
		h.assert_eq(included({ row_id = "b" }), { B, END_ROW })
		h.assert_eq(included({ present_when = "on" }, { getters = { on = answers(true) } }), { A, B, { separator = true }, END_ROW })
		h.assert_eq(included({ present_when = "on" }, { getters = { on = answers(false) } }), { END_ROW })
		h.assert_eq(template({ part = part, menu = { { type = "include", section = "part", row_id = "a" },
			{ type = "include", section = "part", row_id = "a" } } }), { A, A }, "one section may be included twice")
		h.assert_eq(template({ part = { part[1], twin = part[1] }, menu = { { type = "include", section = "part", row_id = "a" } } }),
			{ A }, "only the listed rows are candidates")
	end)

	h.it("runs the included command under its own section", function()
		local rows, _, renderer = template({ part = { { type = "command", id = "go", i18n = "Go" } },
			menu = { { type = "include", section = "part" } } }, { commands = { go = noop } })
		h.assert_eq(renderer.row_ref(rows[1]), "part/go")
	end)

	h.it("refuses a malformed include", function()
		local INCLUDE = "error|Invalid child-template include in 'menu' — rows refused."
		local root = { part = part, [""] = part, [5] = part, twins = { part[1], part[1] }, numbered = { { id = 5 }, { id = "" } } }
		for index, change in ipairs({ { section = NONE }, { section = "" }, { section = 5 }, { section = NONE, row_id = "a" }, { note = true }, { row_id = "a", note = true }, { on_refusal = "omit" },
			{ row_id = 5 }, { row_id = "" }, { row_id = "absent" }, { section = "twins", row_id = "a" },
			{ section = "numbered", row_id = 5 }, { section = "numbered", row_id = "" }, { id = "x" } }) do
			root.menu = { with({ type = "include", section = "part" }, change), END }
			local rows, lines = template(root)
			h.assert_nil(rows, "change " .. index)
			h.assert_eq(lines, { INCLUDE }, "change " .. index)
		end
		root.menu = { { type = "include", section = "absent" } }
		local rows, lines = template(root)
		h.assert_nil(rows)
		h.assert_eq(lines, { "warn|menu key 'absent' not found in manifest.", INCLUDE })
		root.empty, root.menu = {}, { { type = "include", section = "empty" } }
		local none, reported = template(root)
		h.assert_nil(none)
		h.assert_eq(reported, { INCLUDE })
	end)

	h.it("refuses a presence it cannot read", function()
		local PRESENCE = "error|Invalid child-template presence getter in 'menu' — rows refused."
		local function asked(key, getters)
			local rows, lines = template({ part = part, menu = { { type = "include", section = "part", present_when = key }, END } },
				{ getters = getters })
			h.assert_nil(rows)
			h.assert_eq(lines, { PRESENCE })
		end
		asked("on", {})
		asked("on", { on = true })
		asked("on", { on = answers("yes") })
		asked("on", { on = answers(nil) })
		asked("on", { on = function() error(true, 0) end })
		asked("on", { on = callable(true) })
		asked("", { [""] = answers(true) })
		asked(5, { [5] = answers(true) })
	end)

	h.it("refuses a cycle and a section whose own rows are refused", function()
		local rows, lines = template({ part = { { type = "include", section = "menu" } }, menu = { { type = "include", section = "part" } } })
		h.assert_nil(rows)
		h.assert_eq(lines, { "error|Missing or cyclic child template 'menu' — provider rows refused." })
		local bad, reported = template({ part = { { type = "label", id = "x" } }, menu = { { type = "include", section = "part" }, END } })
		h.assert_nil(bad)
		h.assert_eq(reported, { "error|Invalid inert label in template 'part' — provider rows refused." })
	end)

	h.it("refuses a row its own presence reader made ambiguous or removed", function()
		for _, change in ipairs({ function(rows) rows[2] = rows[1] end, function(rows) rows[1] = { type = "---" } end }) do
			local root = { part = { part[1] }, menu = { { type = "include", section = "part", row_id = "a", present_when = "on" }, END } }
			local rows, lines = template(root, { getters = { on = function() change(root.part); return true end } })
			h.assert_nil(rows)
			h.assert_eq(lines, { "error|Missing or ambiguous child-template row 'part.a' — rows refused." })
		end
	end)
end

--- A row id its own presence reader made invalid selects nothing.
local function cases_included_row_id()
	h.it("refuses a row id its own presence reader made invalid", function()
		for _, id in ipairs({ 5, "" }) do
			local root = { part = { { type = "---", id = "a" }, { type = "---", id = id } },
				menu = { { type = "include", section = "part", row_id = "a", present_when = "on" }, END } }
			local rows, lines = template(root, { getters = { on = function() root.menu[1].row_id = id; return true end } })
			h.assert_nil(rows)
			h.assert_eq(lines, { "error|Missing or ambiguous child-template row 'part." .. id .. "' — rows refused." })
		end
	end)
end

local OMITTED = "error|Invalid inert presentation include 'part' in 'menu' — presentation omitted."

local HEADER_ROW = { label = "[H]", disabled = true }

--- Includes one section under the omission policy.
local function presented(part, options)
	options = options or {}
	local root = with({ part = part, menu = { with({ type = "include", section = "part", on_refusal = "omit_presentation" },
		options.include), END } }, options.root)
	return template(root, options)
end

local function cases_omitted_presentation()
	h.it("supplies inert rows of every admitted shape", function()
		local rows, lines = presented({
			{ type = "label", id = "a", i18n = "A", platforms = { "linux", "hs", "ahk" }, unavailable = "hide" },
			{ type = "---", platforms = { "linux" }, unavailable = "hide" },
			{ type = "section_header", i18n = "H", id = "h", reason_key = "why" },
			{ type = "section_header", i18n = "H", platforms = { "linux" }, unavailable = "grey", reason_key = "why" },
			{ type = "section_header", i18n = "H", unavailable = "hide" },
			{ type = "include", section = "inner" }, { type = "include", section = "inner", row_id = "b" },
		}, { root = { inner = { { type = "label", id = "b", i18n = "B" }, { type = "---" } } } })
		h.assert_eq(lines, {})
		local B = { label = "B", disabled = true }
		h.assert_eq(rows, { { label = "A", disabled = true }, { separator = true }, HEADER_ROW, HEADER_ROW, HEADER_ROW,
			B, { separator = true }, B, END_ROW })
	end)

	h.it("hides a valid presentation that is not present", function()
		local rows, lines = presented({ { type = "---" } }, { include = { present_when = "on" }, getters = { on = answers(false) } })
		h.assert_eq(rows, { END_ROW })
		h.assert_eq(lines, {})
	end)

	h.it("leaves out a malformed presentation and draws the rest", function()
		local good = { type = "label", id = "a", i18n = "A" }
		local header = { type = "section_header", id = "h", i18n = "H" }
		local bad = {
			owned({ good }), { good, x = good }, { [1] = good, [3] = good }, { [0] = good, [2] = good },
			{ [0] = good, [1] = good, [3] = good }, { [1] = good, [1.5] = good, [3] = good }, {}, { "text" }, { 5 }, { owned(with(good)) },
			{ { type = "command", id = "go", i18n = "Go" } }, { {} },
			{ { type = "---", id = "x" } }, { { type = "---", unavailable = "grey" } },
			{ with(good, { i18n = NONE }) }, { with(good, { i18n = "" }) }, { with(good, { i18n = 5 }) },
			{ with(good, { id = NONE }) }, { with(good, { id = "" }) }, { with(good, { id = 5 }) },
			{ with(good, { unavailable = "grey" }) }, { with(good, { reason_key = "why" }) }, { with(good, { caption_getter = "v" }) },
			{ with(header, { id = "" }) }, { with(header, { id = 5 }) }, { with(header, { i18n = NONE }) }, { with(header, { i18n = "" }) },
			{ with(header, { unavailable = "show" }) }, { with(header, { unavailable = "grey" }) },
			{ with(header, { reason_key = 5 }) }, { with(header, { reason_key = "" }) },
			{ with(header, { reason_key = "why", unavailable = "hide" }) }, { with(header, { note = true }) },
			{ with(good, { platforms = "linux" }) }, { with(good, { platforms = 5 }) }, { with(good, { platforms = {} }) }, { with(good, { platforms = owned({ "linux" }) }) },
			{ with(good, { platforms = { "linux", "beos" } }) }, { with(good, { platforms = { "linux", "linux" } }) },
			{ with(good, { platforms = { "linux", x = "hs" } }) }, { with(good, { platforms = { [1] = "linux", [3] = "hs" } }) },
			{ with(good, { platforms = { [0] = "ahk", [1] = "linux", [3] = "hs" } }) },
			{ with(good, { platforms = { [1] = "linux", [1.5] = "ahk", [3] = "hs" } }) },
			{ { type = "include" } }, { { type = "include", section = "" } }, { { type = "include", section = 5 } },
			{ { type = "include", section = "inner", note = true } }, { { type = "include", section = "inner", on_refusal = "x" } },
			{ { type = "include", section = "inner", row_id = 5 } }, { { type = "include", section = "inner", row_id = "" } },
			{ { type = "include", section = "inner", row_id = "absent" } }, { { type = "include", section = "twins", row_id = "a" } },
			{ { type = "include", section = "part" } }, { { type = "include", section = "live" } },
		}
		for index, part in ipairs(bad) do
			local rows, lines = presented(part, { getters = { v = answers("v") }, commands = { go = noop }, root = {
				inner = { good, { type = "label", id = 5, i18n = "N" }, { type = "label", id = "", i18n = "N" } },
				twins = { good, good }, live = { { type = "command", id = "go", i18n = "Go" } },
				[""] = { good }, [5] = { good },
			} })
			h.assert_eq(rows, { END_ROW }, "part " .. index)
			h.assert_eq(lines, { OMITTED }, "part " .. index)
		end
	end)

	h.it("looks for no section behind an include with an invalid row id", function()
		for _, id in ipairs({ 5, "" }) do
			local rows, lines = presented({ { type = "include", section = "absent", row_id = id } })
			h.assert_eq(rows, { END_ROW })
			h.assert_eq(lines, { OMITTED })
		end
	end)

	h.it("leaves out a section that is not declared", function()
		local rows, lines = presented(NONE, { root = { part = NONE } })
		h.assert_eq(rows, { END_ROW })
		h.assert_eq(lines, { "warn|menu key 'part' not found in manifest.", "warn|menu key 'part' not found in manifest.", OMITTED })
	end)
end

local function cases_omitted_presentation_2()
	h.it("selects one row under the policy, and refuses a selection that is not one", function()
		local good = { type = "label", id = "a", i18n = "A" }
		local rows, lines = presented({ good, { type = "---" }, { type = "---" } }, { include = { row_id = "a" } })
		h.assert_eq(rows, { { label = "A", disabled = true }, END_ROW })
		h.assert_eq(lines, {})
		for _, case in ipairs({ { { good }, "absent" }, { { good, good }, "a" }, { { good, x = with(good) }, "a" }, { { good }, "" },
			{ { good }, 5 } }) do
			local none, reported = presented(case[1], { include = { row_id = case[2] } })
			h.assert_nil(none)
			h.assert_eq(reported, { "error|Invalid child-template include in 'menu' — rows refused." })
		end
		local foreign, refusal = presented({ good }, { include = { section = 5 }, root = { [5] = { good } } })
		h.assert_nil(foreign)
		h.assert_eq(refusal, { "error|Invalid child-template include in 'menu' — rows refused." })
		local mixed, omitted = presented({ good, 5 }, { include = { row_id = "a" } })
		h.assert_eq(mixed, { END_ROW })
		h.assert_eq(omitted, { OMITTED })
	end)
end

local note = { { type = "label", i18n = "Empty" }, { type = "---" }, { type = "section_header", i18n = "Head" } }

local ROWS = { { label = "Empty", disabled = true }, { separator = true }, { label = "[Head]", disabled = true } }

local function status(rows, platform)
	local renderer, lines = Fixture.bind({ menu = rows }, { platform = platform })
	return renderer.status_rows("menu", "files", "empty"), lines
end

local function cases_provider_status()
	h.it("supplies the declared status of a row, drawn here or not", function()
		local owner = { type = "list", id = "files", status_rows = { empty = note } }
		h.assert_eq(status({ owner }), ROWS)
		h.assert_eq(status({ 5, with(owner, { platforms = { "hs" } }) }), ROWS, "one hidden owner still answers")
		local other = with(owner, { platforms = { "hs" }, status_rows = { empty = { { type = "---" } } } })
		h.assert_eq(status({ other, with(owner, { platforms = { "linux" } }) }), ROWS, "the visible owner decides")
		local none, lines = status({ other, with(other) })
		h.assert_nil(none, "two hidden owners are ambiguous")
		h.assert_eq(lines, {})
	end)

	h.it("refuses a status that is not declared", function()
		for index, rows in ipairs({ {}, { { type = "list", id = "files" } }, { { type = "list", id = "files", status_rows = 5 } },
			{ { type = "list", id = "files", status_rows = { full = note } } }, { { type = "list", id = "files", status_rows = { empty = {} } } },
			{ { type = "list", id = "files", status_rows = { empty = "text" } } }, { { id = "other", status_rows = { empty = note } } } }) do
			local none, lines = status(rows)
			h.assert_nil(none, "rows " .. index)
			h.assert_eq(lines, { "error|Missing provider status 'menu.files.empty' — rows refused." }, "rows " .. index)
		end
	end)

	h.it("refuses a status that is more than inert text", function()
		for index, item in ipairs({ "text", 5, { type = "command", i18n = "Go" }, { type = "label" }, { type = "label", i18n = "" },
			{ type = "label", i18n = 5 }, { type = "section_header" }, { type = "label", id = "x", i18n = "X" },
			{ type = "---", i18n = "X" }, { type = "label", i18n = "X", caption_getter = "v" }, { i18n = "X" } }) do
			local none, lines = status({ { type = "list", id = "files", status_rows = { empty = { note[1], item } } } })
			h.assert_nil(none, "item " .. index)
			h.assert_eq(lines, {}, "item " .. index)
		end
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	Shared.use(helpers)
	h.describe("renderer templates: captions", cases_captions_2)
	h.describe("renderer templates: captions", cases_captions_3)
	h.describe("renderer templates: includes", cases_includes)
	h.describe("renderer templates: includes", cases_included_row_id)
	h.describe("renderer templates: omitted presentation", cases_omitted_presentation)
	h.describe("renderer templates: omitted presentation", cases_omitted_presentation_2)
	h.describe("renderer templates: provider status", cases_provider_status)
end

return M
