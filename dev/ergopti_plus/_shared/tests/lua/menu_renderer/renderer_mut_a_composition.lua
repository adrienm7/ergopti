--- _shared/tests/lua/menu_renderer/renderer_mut_a_composition.lua

--- ==============================================================================
--- MODULE: Renderer Native Composition Contract
--- DESCRIPTION:
--- Pins native_composition(): the declarations it admits, what its composer
--- accepts in each slot, and that a declaration changed after admission or a
--- malformed slot publishes nothing.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local RowFaults = require("tests.lua.menu_renderer.renderer_mut_row_faults")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local NONE, with = Fixture.NONE, Fixture.with

local function noop() end

--- The declaration every case starts from.
--- @return table rows
local function declaration()
	return {
		{ type = "native_content", id = "badge", kind = "image", platforms = { "linux", "hs" }, unavailable = "hide" },
		{ type = "native_content", id = "bar", kind = "boundary" },
		{ type = "native_content", id = "cmd", kind = "command" },
		{ type = "---", after = "cmd", platforms = { "hs", "linux" }, unavailable = "hide" },
		{ type = "native_content", id = "extra", kind = "rows" },
		{ type = "native_content", id = "body", kind = "rows", target = true },
	}
end

--- The finished rows of every slot.
--- @return table slots
local function finished_slots()
	return {
		badge = { { title = "", image = {}, fn = noop } },
		bar = { { title = "-" } },
		cmd = { { title = "Update", fn = noop } },
		extra = {},
		body = { { title = "One", fn = noop }, { title = "Two" } },
	}
end


local function admits(rows, platform)
	local renderer, lines = Fixture.bind({ menu = rows }, { platform = platform })
	local composer = renderer.native_composition("menu")
	if composer then
		h.assert_eq(lines, {})
	else
		h.assert_eq(lines, { "error|Invalid completed-native composition 'menu' — admission refused." })
	end
	return composer ~= nil
end

local function cases_admission()
	h.it("admits the canonical declaration and its variants", function()
		h.assert_eq(admits(declaration()), true)
		h.assert_eq(admits({ { type = "native_content", id = "only", kind = "rows", target = true } }), true)
		local three = declaration()
		three[1] = with(three[1], { platforms = { "linux", "hs", "ahk" }, unavailable = NONE })
		three[4] = with(three[4], { platforms = { "ahk", "linux", "hs" }, unavailable = NONE })
		h.assert_eq(admits(three), true, "every platform may be listed")
		h.assert_eq(admits(three, "ahk"), true)
		local open = declaration()
		open[1], open[4] = with(open[1], { unavailable = NONE }), with(open[4], { unavailable = NONE })
		h.assert_eq(admits(open), true, "a restriction needs no policy")
		local alone = declaration()
		alone[1], alone[4] = with(alone[1], { platforms = { "linux" } }), with(alone[4], { platforms = { "linux" } })
		h.assert_eq(admits(alone), true, "one platform is a restriction")
	end)

	h.it("refuses a name that is not a declared menu", function()
		local renderer, lines = Fixture.bind({ [5] = declaration(), [""] = declaration(), empty = {}, text = "x" })
		h.assert_nil(renderer.native_composition(5))
		h.assert_nil(renderer.native_composition(""))
		h.assert_nil(renderer.native_composition(nil))
		h.assert_nil(renderer.native_composition("empty"))
		h.assert_nil(renderer.native_composition("text"))
		h.assert_eq(lines, {
			"error|Invalid completed-native composition '5' — admission refused.",
			"error|Invalid completed-native composition '' — admission refused.",
			"error|Invalid completed-native composition 'nil' — admission refused.",
			"error|Invalid completed-native composition 'empty' — admission refused.",
			"warn|menu key 'text' not found in manifest.",
			"error|Invalid completed-native composition 'text' — admission refused.",
		})
	end)

	h.it("refuses a list that is not one dense plain array", function()
		h.assert_eq(admits(setmetatable(declaration(), {})), false)
		local extra = declaration()
		extra.note = true
		h.assert_eq(admits(extra), false)
		local holed = declaration()
		holed[8] = holed[6]
		h.assert_eq(admits(holed), false)
	end)

	h.it("refuses a composition whose rows have no one closing target", function()
		local none = declaration()
		none[6] = with(none[6], { target = NONE })
		h.assert_eq(admits(none), false)
		local early = declaration()
		early[5], early[6] = early[6], early[5]
		h.assert_eq(admits(early), false)
		local double = declaration()
		double[5] = with(double[5], { target = true })
		h.assert_eq(admits(double), false)
	end)
end

local function cases_admission_2()
	h.it("refuses each malformed native content row", function()
		for index, change in ipairs(RowFaults.platform_changes(NONE, {
			{ type = "command" }, { type = NONE }, { note = true }, { id = NONE }, { id = "" }, { id = 5 }, { id = "bar" },
			{ kind = "text" }, { kind = NONE }, { target = true }, { target = false }, { target = "yes" },
			{ platforms = { [0] = "hs", [1] = "linux", [3] = "ahk" } },
			{ platforms = { [1] = "linux", [1.5] = "hs", [3] = "ahk" }, unavailable = NONE },
			{ platforms = { [0] = "hs", [1] = "linux", [3] = "ahk" }, unavailable = NONE },
		})) do
			local rows = declaration()
			rows[1] = with(rows[1], change)
			h.assert_eq(admits(rows), false, "change " .. index)
		end
		local rows = declaration()
		rows[1] = "text"
		h.assert_eq(admits(rows), false)
		rows[1] = 5
		h.assert_eq(admits(rows), false)
		rows[1] = setmetatable(declaration()[1], {})
		h.assert_eq(admits(rows), false)
		local target = declaration()
		target[6] = with(target[6], { target = "yes" })
		h.assert_eq(admits(target), false)
		target[6] = with(target[6], { target = true, kind = "command" })
		h.assert_eq(admits(target), false)
	end)

	h.it("refuses each malformed separator row", function()
		for index, change in ipairs(RowFaults.platform_changes(NONE, {
			{ note = true }, { type = "label" }, { after = NONE }, { after = 5 }, { after = "extra" }, { after = "absent" },
		})) do
			local rows = declaration()
			rows[4] = with(rows[4], change)
			h.assert_eq(admits(rows), false, "change " .. index)
		end
		local rows = declaration()
		rows[4] = with(rows[4], { platforms = NONE, unavailable = NONE })
		h.assert_eq(admits(rows), true, "a separator everywhere needs no policy")
	end)
end


--- Admits the declaration and composes the slots after a change.
--- @param change function|nil Receives slots, declared rows and the root.
--- @return boolean published, table slots, table lines
local function compose(change)
	local root = { menu = declaration() }
	local renderer, lines = Fixture.bind(root)
	local composer = renderer.native_composition("menu")
	local slots = finished_slots()
	local replaced = change and change(slots, root.menu, root)
	if replaced ~= nil then slots = replaced end
	return composer(slots), slots, lines
end

--- Asserts that a change publishes nothing and leaves the target as it was.
local function refuses(message, change)
	local before
	local published, slots, lines = compose(function(slots, rows, root)
		local replaced = change(slots, rows, root)
		before = type(slots.body) == "table" and { unpack = slots.body[1], count = #slots.body } or nil
		return replaced
	end)
	h.assert_eq(published, false, message)
	h.assert_eq(lines, {}, message)
	if before and type(slots) == "table" and slots.body then
		h.assert_eq(#slots.body, before.count, message)
		h.assert_true(rawequal(slots.body[1], before.unpack), message)
	end
end

local function cases_publication()
	h.it("publishes every slot in the declared order into the target list", function()
		local expected, target
		local published, slots, lines = compose(function(slots)
			target = slots.body
			slots.extra = { { title = "E1" }, { title = "E2" } }
			expected = { slots.badge[1], slots.bar[1], slots.cmd[1], { title = "-" }, slots.extra[1], slots.extra[2],
				slots.body[1], slots.body[2] }
		end)
		h.assert_eq(published, true)
		h.assert_eq(lines, {})
		h.assert_true(rawequal(slots.body, target))
		h.assert_eq(target, expected)
		for _, index in ipairs({ 1, 2, 3, 5, 6, 7, 8 }) do h.assert_true(rawequal(target[index], expected[index])) end
	end)

	h.it("leaves out the separator after an empty command", function()
		local published, slots = compose(function(slots) slots.cmd = {} end)
		h.assert_eq(published, true)
		h.assert_eq(#slots.body, 4)
		h.assert_eq(slots.body[2], { title = "-" })
		h.assert_eq(slots.body[3].title, "One")
		local bare, others = compose(function(slots) slots.body = {} end)
		h.assert_eq(bare, true)
		h.assert_eq(#others.body, 4, "an empty target still receives the other slots")
	end)

	h.it("accepts every admitted field of a finished row", function()
		local published, slots = compose(function(slots)
			slots.body = {
				{ title = "All", fn = noop, checked = true, disabled = false, image = "x", joins_reload = true,
					bypasses_reload = true, tooltip = "why", radio = true },
				{ title = "Tree", menu = { { title = "Inner", image = io.stdout }, { title = "-" } }, image = {} },
				{ title = "", image = "icon" }, { title = "-", tooltip = "bar" },
			}
			slots.cmd[1] = { title = "Update", fn = noop, checked = false, disabled = true }
		end)
		h.assert_eq(published, true)
		h.assert_eq(#slots.body, 8)
	end)

	h.it("refuses a declaration changed after admission", function()
		refuses("replaced list", function(_, _, root) root.menu = declaration() end)
		refuses("equal list of the same rows", function(_, rows, root)
			local copy = {}
			for index, row in ipairs(rows) do copy[index] = row end
			root.menu = copy
		end)
		refuses("longer list", function(_, rows)
			rows[7], rows[6] = rows[6], { type = "native_content", id = "late", kind = "rows" }
		end)
		refuses("row appended before the target of a shorter list", function(slots, rows)
			table.remove(rows, 5)
			slots.extra = nil
		end)
		refuses("invalid list", function(_, rows) rows[1].note = true end)
		refuses("equal row", function(_, rows) rows[5] = with(rows[5]) end)
		refuses("id", function(_, rows) rows[5].id = "renamed" end)
		refuses("target id", function(_, rows) rows[6].id = "renamed" end)
		refuses("kind", function(_, rows) rows[3].kind = "rows" end)
		refuses("after", function(_, rows) rows[4].after = "bar" end)
		refuses("equal platforms", function(_, rows) rows[1].platforms = { "linux", "hs" } end)
		refuses("platform values", function(_, rows) rows[1].platforms[2] = "ahk" end)
		refuses("policy", function(_, rows) rows[1].unavailable = nil end)
		refuses("equal separator", function(_, rows) rows[4] = with(rows[4]) end)
		refuses("equal separator platforms", function(_, rows) rows[4].platforms = { "hs", "linux" } end)
		refuses("separator platform values", function(_, rows) rows[4].platforms[1] = "ahk" end)
		refuses("separator policy", function(_, rows) rows[4].unavailable = nil end)
	end)

	h.it("refuses slots that are not one plain table of declared names", function()
		refuses("text", function() return "text" end)
		refuses("number", function() return 5 end)
		refuses("metatable", function(slots) setmetatable(slots, {}) end)
		refuses("foreign slot", function(slots) slots.late = {} end)
		refuses("missing slot", function(slots) slots.extra = nil end)
		refuses("missing target", function(slots) slots.body = nil end)
	end)
end

local function cases_publication_2()
	h.it("refuses a list that is not dense and plain, or used twice", function()
		refuses("metatable", function(slots) setmetatable(slots.extra, {}) end)
		refuses("named key", function(slots) slots.extra.x = { title = "A" } end)
		refuses("hole", function(slots) slots.extra = { [2] = { title = "A" } } end)
		refuses("same list", function(slots) slots.extra = slots.body end)
		refuses("same list in two other slots", function(slots) slots.extra = slots.cmd end)
		refuses("target nested in another slot", function(slots) slots.extra = { { title = "A", menu = slots.body } } end)
		refuses("cycle", function(slots)
			slots.extra = { { title = "A" } }
			slots.extra[1].menu = slots.extra
		end)
		local shared = { { title = "S" } }
		local published = compose(function(slots)
			slots.extra = { { title = "A", menu = shared }, { title = "B", menu = shared } }
		end)
		h.assert_eq(published, true, "one finished list may hang twice")
	end)

	h.it("accepts eight levels and refuses nine", function()
		local function deep(levels)
			local rows = { { title = "leaf" } }
			for _ = 2, levels do rows = { { title = "up", menu = rows } } end
			return rows
		end
		h.assert_eq((compose(function(slots) slots.extra = deep(8) end)), true)
		refuses("nine levels", function(slots) slots.extra = deep(9) end)
	end)

	h.it("refuses one malformed row in any list", function()
		for index, row in ipairs(RowFaults.rows(noop, { { title = "A", menu = 5 } })) do
			refuses("extra row " .. index, function(slots) slots.extra = { { title = "Good" }, row } end)
			refuses("target row " .. index, function(slots) slots.body = { { title = "Good" }, row } end)
		end
	end)

	h.it("refuses a slot that does not hold what its kind names", function()
		local image = { title = "", image = "x", fn = noop }
		refuses("no image", function(slots) slots.badge = {} end)
		refuses("two images", function(slots) slots.badge = { image, with(image) } end)
		for index, change in ipairs({ { title = "Named" }, { image = NONE, title = "Named" }, { fn = NONE },
			{ fn = NONE, menu = {} }, { checked = true }, { disabled = true } }) do
			refuses("image " .. index, function(slots) slots.badge = { with(image, change) } end)
		end
		refuses("no boundary", function(slots) slots.bar = {} end)
		refuses("two boundaries", function(slots) slots.bar = { { title = "-" }, { title = "-" } } end)
		refuses("named boundary", function(slots) slots.bar = { { title = "Bar" } } end)
		local command = { title = "Update", fn = noop }
		refuses("two commands", function(slots) slots.cmd = { command, with(command) } end)
		for index, change in ipairs({ { title = "", image = "x" }, { title = "-", fn = NONE }, { fn = NONE },
			{ fn = NONE, menu = {} }, { image = "x" } }) do
			refuses("command " .. index, function(slots) slots.cmd = { with(command, change) } end)
		end
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer composition: admission", cases_admission)
	h.describe("renderer composition: admission", cases_admission_2)
	h.describe("renderer composition: publication", cases_publication)
	h.describe("renderer composition: publication", cases_publication_2)
end

return M
