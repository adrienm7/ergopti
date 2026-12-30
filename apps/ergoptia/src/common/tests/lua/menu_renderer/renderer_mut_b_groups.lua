--- common/tests/lua/menu_renderer/renderer_mut_b_groups.lua

--- ==============================================================================
--- MODULE: Renderer Group Build Contract
--- DESCRIPTION:
--- The second half of the build contract: driver rows, plain groups and the
--- greying of a finished submenu.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local RowFaults = require("tests.lua.menu_renderer.renderer_mut_row_faults")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Shared = require("tests.lua.menu_renderer.renderer_mut_b_build_fixture")
local noop, END, END_ROW, SEPARATOR = Shared.noop, Shared.END, Shared.END_ROW, Shared.SEPARATOR
local callable, build, skipped = Shared.callable, Shared.build, Shared.skipped

-- How deep provider data may nest, as the renderer documents it.
local DEEPEST = 8

--- A provider row nesting `levels` rows, itself included.
--- @param levels integer
--- @return table row
local function nested(levels)
	local row = { label = "L" .. levels }
	for level = levels - 1, 1, -1 do row = { label = "L" .. level, items = { row } } end
	return row
end

--- Counts the rows of a drawn chain.
--- @param row table|nil
--- @return integer
local function depth_of(row)
	local count = 0
	while row do
		count = count + 1
		row = row.menu and row.menu[1]
	end
	return count
end

local function cases_driver_rows()
	h.it("draws the registered row of a feature and leaves the others to the caller", function()
		local received
		local rows, lines, renderer = build({ { type = "feature", path = "a.b" }, { type = "feature", path = "c.d" } }, {
			features = { ["a.b"] = function(...) received = select("#", ...); return { label = "Feature", action = noop, checked = true } end } })
		h.assert_eq(rows, { { title = "Feature", fn = noop, checked = true } })
		h.assert_eq(lines, {})
		h.assert_eq(received, 0)
		h.assert_eq(renderer.row_ref(rows[1]), "menu/a.b")
		skipped({ type = "feature", path = "a.b" }, {}, { features = { ["a.b"] = callable({ label = "Feature" }) } })
		skipped({ type = "feature", path = 5 }, {}, { features = { [5] = function() return { label = "Feature" } end } })
		h.assert_eq(build({ { type = "feature" } }, { features = { [""] = function() return { label = "Unnamed" } end } }),
			{ { title = "Unnamed" } }, "an absent path is the empty one")
	end)

	h.it("reports a feature row that fails, is no row or has no label", function()
		local entry = { type = "feature", path = "a.b" }
		skipped(entry, { "error|Feature row 'a.b' in 'menu' failed: boom — row skipped." },
			{ features = { ["a.b"] = function() error("boom", 0) end } })
		skipped(entry, { "error|Feature row 'a.b' in 'menu' failed: 5 — row skipped." }, { features = { ["a.b"] = answers(5) } })
		skipped(entry, { "warn|List 'a.b' produced a row with no label — skipped." }, { features = { ["a.b"] = answers({}) } })
		local rows, lines = build({ entry, END }, { features = { ["a.b"] = function() error({ label = "Raised" }, 0) end } })
		h.assert_eq(rows, { END_ROW })
		h.assert_eq(#lines, 1)
	end)

	h.it("hands an action the list so far and the context", function()
		local ctx, seen = { commands = { ["end"] = noop, z = noop } }, nil
		local rows, lines = build({ END, { type = "---" }, { type = "action", id = "act" }, with(END, { id = "z" }) }, { ctx = ctx, actions = {
			act = function(items, context, ...)
				seen = { #items, rawequal(context, ctx), select("#", ...) }
				items[#items + 1] = { title = "Act" }
			end } })
		h.assert_eq(seen, { 2, true, 0 })
		h.assert_eq(rows, { END_ROW, SEPARATOR, { title = "Act" }, END_ROW })
		h.assert_eq(lines, {})
	end)

	h.it("shows an action only the separators between two rows", function()
		local function items_seen(entries, options)
			local count
			options = with(options or {}, { actions = { act = function(items) count = #items end, bad = function() error("boom", 0) end } })
			entries[#entries + 1] = { type = "action", id = "act" }
			build(entries, options)
			return count
		end
		local bar = { type = "---" }
		h.assert_eq(items_seen({}), 0)
		h.assert_eq(items_seen({ bar }), 0, "nothing stands above the separator")
		h.assert_eq(items_seen({ END }), 1)
		h.assert_eq(items_seen({ END, bar }), 2)
		h.assert_eq(items_seen({ { type = "action", id = "bad" }, bar }), 0, "a failed action drew no row")
		h.assert_eq(items_seen({ { type = "command", id = "gone", i18n = "Gone" }, bar }), 0, "nor did a refused command")
		h.assert_eq(items_seen({ { type = "feature", path = "f" }, bar }, { features = { f = answers({}) } }), 0)
		local choice = { type = "choice", id = "x", i18n = "Pick", path = "p", choices = { { value = 1, label = "One" } } }
		h.assert_eq(items_seen({ choice, bar }, { texts = { Pick = "" }, getters = { p = answers(1) } }), 0)
		h.assert_eq(items_seen({ END, bar, { type = "list", id = "none" }, bar }, { lists = { none = answers({}) } }), 2,
			"an empty list keeps one separator pending")
	end)

	h.it("reports an action without a handler, and one that raises", function()
		local handler = function(items) items[#items + 1] = { title = "Act" } end
		for shown, case in pairs({ act = { "act", { act = callable() } }, [""] = { "", { [""] = handler } } }) do
			skipped({ type = "action", id = case[1] },
				{ "warn|No 'action' handler registered for id '" .. shown .. "' in 'menu' — item skipped." }, { actions = case[2] })
		end
		skipped({ type = "action", id = 5 }, { "warn|No 'action' handler registered for id '' in 'menu' — item skipped." },
			{ actions = { [5] = handler } })
		skipped({ type = "action", id = "act" }, { "error|Handler for 'menu.act' raised: boom — item skipped." },
			{ actions = { act = function() error("boom", 0) end } })
	end)
end

local function cases_driver_rows_2()
	h.it("names a header by its key, or by the text the driver gives it", function()
		local entry = { type = "section_header", i18n = "head" }
		local function drawn(section_label)
			local rows, lines = build({ entry }, { texts = { head = "Head" }, section_label = section_label })
			h.assert_eq(lines, {})
			return rows
		end
		local plain = { { title = "[Head]", disabled = true } }
		h.assert_eq(drawn(), plain)
		h.assert_eq(drawn(function(key, ...) return key .. " (3)" .. select("#", ...) end), { { title = "head (3)0", disabled = true } })
		h.assert_eq(drawn(answers("")), plain)
		h.assert_eq(drawn(answers(5)), plain)
		h.assert_eq(drawn(function() error("boom", 0) end), plain)
		h.assert_eq(drawn(callable("called")), plain)
		for _, key in ipairs({ NONE, "", 5 }) do skipped(with(entry, { i18n = key }), {}) end
	end)

	h.it("draws every row a list supplies", function()
		local ctx, seen = { commands = { ["end"] = noop } }, nil
		local rows, lines = build({ { type = "list", id = "files" }, END }, { ctx = ctx, lists = { files = function(context, ...)
			seen = { rawequal(context, ctx), select("#", ...) }
			return { { label = "A", action = noop }, { separator = true }, { label = "B" } }
		end } })
		h.assert_eq(seen, { true, 0 })
		h.assert_eq(rows, { { title = "A", fn = noop }, SEPARATOR, { title = "B" }, END_ROW })
		h.assert_eq(lines, {})
	end)

	h.it("reports a list without its provider, and one that raises", function()
		local provider = answers({ { label = "A" } })
		skipped({ type = "list", id = "files" }, { "warn|No 'list' provider registered for id 'files' in 'menu' — item skipped." },
			{ lists = { files = callable({ { label = "A" } }) } })
		for _, id in ipairs({ "", 5, NONE }) do
			skipped(with({ type = "list", id = "x" }, { id = id }),
				{ "warn|No 'list' provider registered for id '' in 'menu' — item skipped." }, { lists = { [""] = provider, [5] = provider } })
		end
		local entry = { type = "list", id = "files" }
		skipped(entry, { "error|Handler for 'menu.files' raised: boom — item skipped." },
			{ lists = { files = function() error("boom", 0) end } })
		for _, value in ipairs({ "text", {} }) do skipped(entry, {}, { lists = { files = answers(value) } }) end
		skipped(entry, {}, { lists = { files = noop } })
		skipped(entry, { "warn|List 'files' produced a row with no label — skipped." }, { lists = { files = answers({ {} }) } })
	end)

	h.it("draws nested data down to the documented depth, naming what it cuts", function()
		local cases = {
			{ { type = "feature", path = "x" }, function(row) return { features = { x = answers(row) } } end, 0 },
			{ { type = "list", id = "x" }, function(row) return { lists = { x = answers({ row }) } } end, 0 },
			{ { type = "group", id = "x", i18n = "X" }, function(row) return { groups = { x = answers({ items = { row } }) } } end, 1 },
			{ { type = "group", id = "x", i18n = "X", disabled_reason_key = "why" },
				function(row) return { groups = { x = answers({ items = { row } }) } } end, 1 },
		}
		for index, case in ipairs(cases) do
			local rows, lines = build({ case[1] }, case[2](nested(DEEPEST)))
			h.assert_eq(depth_of(rows[1]), DEEPEST + case[3], "case " .. index)
			h.assert_eq(lines, {}, "case " .. index)
			local cut, reported = build({ case[1] }, case[2](nested(DEEPEST + 1)))
			h.assert_eq(depth_of(cut[1]), DEEPEST + case[3], "case " .. index)
			h.assert_eq(reported, { "error|List 'x' nests deeper than 8 level(s) — truncated." }, "case " .. index)
		end
	end)
end

local group = { type = "group", id = "tools", i18n = "Tools" }

local child = { { title = "Child", fn = noop } }

local function cases_plain_groups()
	h.it("accepts provider data, a finished menu or a bare list", function()
		local ctx, seen = { commands = {} }, nil
		local function drawn(built)
			local rows, lines = build({ group }, { ctx = ctx, groups = { tools = function(context, ...)
				seen = { rawequal(context, ctx), select("#", ...) }
				return built
			end } })
			h.assert_eq(lines, {})
			return rows
		end
		h.assert_eq(drawn({ items = { { label = "Child", action = noop } } }), { { title = "Tools", menu = child } })
		h.assert_eq(seen, { true, 0 })
		h.assert_true(rawequal(drawn({ menu = child, items = "none" })[1].menu, child))
		h.assert_true(rawequal(drawn(child)[1].menu, child))
		local named = { child[1], menu = "none" }
		h.assert_true(rawequal(drawn(named)[1].menu, named), "a bare list whose `menu` is no table is the menu itself")
		h.assert_eq(drawn({ menu = child, disabled = true }), { { title = "Tools", menu = child, disabled = true } })
		h.assert_eq(drawn({ menu = child, disabled = false }), { { title = "Tools", menu = child } })
	end)

	h.it("ticks a group that declares a state", function()
		local ticked = with(group, { checked_when = { "on" } })
		for _, value in ipairs({ true, false }) do
			h.assert_eq(build({ ticked }, { getters = { on = answers(value) }, groups = { tools = answers(child) } }),
				{ { title = "Tools", menu = child, checked = value } })
		end
		h.assert_eq(build({ with(group, { checked_when = "on" }) }, { groups = { tools = answers(child) } }),
			{ { title = "Tools", menu = child } })
	end)

	h.it("refuses a group without a name, a builder or a menu", function()
		local MISSING = { "warn|group item missing id or i18n in 'menu' — skipped." }
		local groups = { tools = answers(child), [""] = answers(child), [5] = answers(child) }
		for _, change in ipairs({ { id = NONE }, { id = "" }, { id = 5 }, { i18n = NONE }, { i18n = "" }, { i18n = 5 },
			{ i18n = NONE, caption_source = "other" } }) do
			skipped(with(group, change), MISSING, { groups = groups })
		end
		skipped(group, { "warn|Unknown built-in group 'tools' — skipped." }, { groups = { tools = callable(child) } })
		skipped(group, { "error|Handler for 'menu.tools' raised: boom — item skipped." },
			{ groups = { tools = function() error("boom", 0) end } })
		for _, value in ipairs({ "text", 5 }) do skipped(group, {}, { groups = { tools = answers(value) } }) end
	end)

	h.it("draws the group the renderer builds itself when the driver has no builder", function()
		local ctx = { commands = {} }
		local renderer = Fixture.bind({ menu = { group } })
		local seen
		renderer.build_builtin_group = function(id, context, ...)
			seen = { id, rawequal(context, ctx), select("#", ...) }
			return child
		end
		h.assert_eq(renderer.build("menu", "Menu", nil, nil, ctx), { { title = "Tools", menu = child } })
		h.assert_eq(seen, { "tools", true, 0 })
	end)

	h.it("names a group by each declared caption, and draws none it cannot read", function()
		local policy = RowFaults.COUNT_POLICY
		local cases = {
			{ { caption_count_policy = policy }, "Key (4)", {} },
			{ { i18n = "run", caption_format = "numbered", caption_getter = "v" }, "Run val", {} },
			{ { i18n = NONE, caption_source = "native", caption_getter = "v", unavailable = "hide" }, "val", {} },
			{ { i18n = "%s!", caption_getters = { "v" } }, "val!", {} },
			{ { caption_layout = "suffix", caption_joiner = " ", caption_getter = "v" }, "val Key",
				{ "error|Invalid explicit caption receipt — row refused." } },
		}
		for index, case in ipairs(cases) do
			local entry = with(with(group, { i18n = "key" }), case[1])
			local options = { texts = { key = "Key", run = "Run {1}" }, groups = { tools = answers(child) },
				commands = { ["end"] = noop }, getters = { n = answers(4), p = answers(false), v = answers("val") } }
			local rows, lines = build({ entry }, options)
			h.assert_eq(rows, { { title = case[2], menu = child } }, "case " .. index)
			h.assert_eq(lines, {}, "case " .. index)
			options.getters = { n = answers("4"), p = answers(true), v = answers(5) }
			skipped(entry, case[3], options, "case " .. index)
		end
	end)
end

local TEXTS = { off = "Category off: enable it", why = "Own: reason", missing = "No runtime: install it" }

local MASTER = { type = "toggle", id = "master", i18n = "Master", checked_when = { "on" }, submenu_off_reason_key = "off" }

--- Builds a menu headed by the category switch.
local function category(entries, on, options)
	options = options or {}
	local all = { options.master or MASTER }
	for _, entry in ipairs(entries) do all[#all + 1] = entry end
	local commands = setmetatable(options.commands or {}, { __index = function() return options.commands == nil and noop or nil end })
	return build(all, { texts = TEXTS, commands = commands, getters = { on = answers(on), never = answers(false) },
		lists = { files = answers({ { label = "F1", action = noop }, { label = "F2", action = noop } }),
			own = answers(options.own) }, root = options.root })
end

local ENTRIES = {
	{ type = "command", id = "plain", i18n = "Plain" },
	{ type = "command", id = "read", i18n = "Read", readable_when_off = true },
	{ type = "---" },
	{ type = "list", id = "files" },
	{ type = "command", id = "grey", i18n = "Grey", disabled_when = { "never" } },
	{ type = "section_header", i18n = "Head" },
	{ type = "command", id = "free", i18n = "Free", independent_of_category = true },
}

local function cases_a_finished_submenu_as_a()
	h.it("leaves the rows of a category that is on as built", function()
		h.assert_eq(category(ENTRIES, true), {
			{ title = "Master", fn = noop, checked = true }, { title = "Plain", fn = noop }, { title = "Read", fn = noop }, SEPARATOR,
			{ title = "F1", fn = noop }, { title = "F2", fn = noop }, { title = "Grey", fn = noop, disabled = true },
			{ title = "[Head]", disabled = true }, { title = "Free", fn = noop },
		})
	end)

	h.it("greys each row by the entry that drew it once the category is off", function()
		local function greyed(title)
			return { title = title .. " — Category off", disabled = true, tooltip = "Category off: enable it" }
		end
		h.assert_eq(category(ENTRIES, false), {
			{ title = "Master", fn = noop, checked = false }, greyed("Plain"), { title = "Read", fn = noop }, SEPARATOR,
			greyed("F1"), greyed("F2"), greyed("Grey"), { title = "[Head]", disabled = true }, { title = "Free", fn = noop },
		})
	end)

	h.it("gives the reason to a row its driver already grayed for it", function()
		local entry = { type = "list", id = "own", disabled_when_off = true }
		local function drawn(first)
			return category({ entry }, false, { own = { first, { label = "Caption", disabled = true } } })
		end
		h.assert_eq(drawn({ label = "Own", disabled = true })[2],
			{ title = "Own — Category off", disabled = true, tooltip = "Category off: enable it" })
		h.assert_eq(drawn({ label = "Own", disabled = true, disabled_reason_key = "why" })[2],
			{ title = "Own — Own", disabled = true, tooltip = "Own: reason" }, "a row that names its own cause keeps it")
		h.assert_eq(drawn({ label = "Own", disabled = true })[3], { title = "Caption", disabled = true },
			"a caption below the setting owes nothing")
	end)

	h.it("follows only a switch that was drawn and declares the rule", function()
		local rows, lines = category({ ENTRIES[1] }, false, { commands = { plain = noop } })
		h.assert_eq(rows, { { title = "Plain", fn = noop } })
		h.assert_eq(#lines, 1)
		h.assert_eq(category({ ENTRIES[1] }, false, { master = with(MASTER, { submenu_off_reason_key = NONE }) }),
			{ { title = "Master", fn = noop, checked = false }, { title = "Plain", fn = noop } })
		local second = with(MASTER, { id = "second", i18n = "Second", submenu_off_reason_key = NONE })
		h.assert_eq(category({ second }, false)[2], { title = "Second — Category off", checked = false, disabled = true,
			tooltip = "Category off: enable it" }, "a second switch without the rule does not lift it")
	end)

	h.it("reports a capability the manifest does not declare, and stays live", function()
		local rows, lines = category({ ENTRIES[1] }, true, { master = with(MASTER, { requires = { "ghost" } }) })
		h.assert_eq(rows, { { title = "Master", fn = noop, checked = true }, { title = "Plain", fn = noop } })
		h.assert_eq(lines, { "error|'menu' requires the undeclared capability 'ghost' — its rows stay live." })
	end)

	h.it("greys the whole submenu but its fixes while a capability is missing", function()
		local Capabilities = require("menu.engine.capabilities")
		local read, answer, asked = Capabilities.read, false, {}
		Capabilities.read = function(name)
			asked[#asked + 1] = name
			return answer
		end
		local options = { master = with(MASTER, { requires = { "runtime" } }), root = {
			capabilities = { runtime = { reason_key = "missing" } },
		} }
		local entries = { with(ENTRIES[1], { fixes = { "other" } }), ENTRIES[5], { type = "command", id = "fix", i18n = "Fix", fixes = { "runtime" } } }
		local ok, failure = pcall(function()
			local grey = { disabled = true, tooltip = "No runtime: install it" }
			h.assert_eq(category(entries, false, options), { with(grey, { title = "Master — No runtime" }),
				with(grey, { title = "Plain — No runtime" }), with(grey, { title = "Grey — No runtime" }), { title = "Fix", fn = noop } })
			h.assert_eq(asked, { "runtime" })
			answer = true
			h.assert_eq(category(entries, true, options), { { title = "Master", fn = noop, checked = true },
				{ title = "Plain", fn = noop }, { title = "Grey", fn = noop, disabled = true }, { title = "Fix", fn = noop } })
		end)
		Capabilities.read = read
		if not ok then error(failure, 0) end
	end)
end

--- Builds one group whose value list its own state getters empty while they are looked up.
local function cases_emptied_values()
	h.it("draws no group whose ordered values were emptied while they were read", function()
		local names = { "v" }
		local renderer = Fixture.bind({ menu = { { type = "group", id = "x", i18n = "Plain", caption_getters = names } } })
		local getters = setmetatable({}, { __index = function()
			names[1] = nil
			return Fixture.answers("val")
		end })
		local rows = renderer.build("menu", "Category", nil,
			{ x = function() return { menu = { { title = "Child" } } } end }, { state_getters = getters })
		h.assert_eq(rows, {})
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	Shared.use(helpers)
	h.describe("renderer build: driver rows", cases_driver_rows)
	h.describe("renderer build: driver rows", cases_driver_rows_2)
	h.describe("renderer build: plain groups", cases_plain_groups)
	h.describe("renderer build: a finished submenu as a whole", cases_a_finished_submenu_as_a)
	h.describe("renderer build: emptied values", cases_emptied_values)
end

return M
