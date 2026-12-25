--- _shared/tests/lua/menu_renderer/renderer_mut_a_gates.lua

--- ==============================================================================
--- MODULE: Renderer Submenu Gate Contract
--- DESCRIPTION:
--- Pins what greys rows of a built submenu as a whole: the row another platform
--- owns, the category its enable row switched off and the capability its
--- feature lacks, with the rows each rule leaves live. A handler that raises
--- loses its own row only.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local function noop() end

local MASTER = { type = "toggle", id = "master", i18n = "Master", checked_when = { "on" }, submenu_off_reason_key = "off" }
local TEXTS = { off = "Category off: enable it", why = "Own: reason", missing = "No runtime: install it" }

--- Builds the `menu` declaration of one manifest.
--- @return table rows, table lines, table renderer
local function build(root, options)
	options = options or {}
	local renderer, lines = Fixture.bind(root, { texts = TEXTS, platform = options.platform })
	local commands = setmetatable({}, { __index = function() return noop end })
	local rows = renderer.build("menu", "Menu", options.actions, options.groups,
		{ commands = commands, state_getters = options.getters or { on = answers(options.on == true) } }, options.lists)
	return rows, lines, renderer
end


local function cases_rows_of_another_platform()
	h.it("draws a greyed stand-in only for a row declared grey, with its own reference", function()
		local rows, lines, renderer = build({ menu = {
			{ type = "command", id = "a", i18n = "A", platforms = { "hs" }, unavailable = "grey", reason_key = "why" },
			{ type = "feature", path = "x.y", id = "b", i18n = "B", platforms = { "hs" }, unavailable = "grey", reason_key = "why" },
			{ type = "feature", id = "f", i18n = "F", platforms = { "hs" }, unavailable = "grey", reason_key = "why" },
			{ type = "command", id = "c", i18n = "C", platforms = { "hs" }, unavailable = "hide", reason_key = "why" },
			{ type = "command", id = "d", i18n = "D", platforms = { "hs" }, label_prefix = "> ", unavailable = "grey",
				reason_key = "why" },
		} })
		h.assert_eq(lines, {})
		h.assert_eq(rows, {
			{ title = "A — Own", disabled = true, tooltip = "Own: reason" },
			{ title = "B — Own", disabled = true, tooltip = "Own: reason" },
			{ title = "F — Own", disabled = true, tooltip = "Own: reason" },
			{ title = "> D — Own", disabled = true, tooltip = "Own: reason" },
		})
		h.assert_eq(renderer.row_ref(rows[1]), "menu/a")
		h.assert_eq(renderer.row_ref(rows[2]), "menu/x.y")
		h.assert_eq(renderer.row_ref(rows[3]), "menu/f")
	end)

	h.it("reports a grey row without its label or reason, by its id or its key", function()
		local rows, lines = build({ menu = {
			{ type = "command", id = "a", i18n = "A", platforms = { "hs" }, unavailable = "grey" },
			{ type = "command", id = "b", platforms = { "hs" }, unavailable = "grey", reason_key = "why" },
			{ type = "command", i18n = "C", platforms = { "hs" }, unavailable = "grey" },
		} })
		h.assert_eq(rows, {})
		h.assert_eq(lines, {
			"error|Greyed row 'a' in 'menu' lacks its label or reason — not drawn.",
			"error|Greyed row 'b' in 'menu' lacks its label or reason — not drawn.",
			"error|Greyed row 'C' in 'menu' lacks its label or reason — not drawn.",
		})
	end)
end


local function cases_references_and_isolation()
	h.it("names a drawn row by its declared id only", function()
		local rows, _, renderer = build({ menu = {
			{ type = "command", id = "go", i18n = "Go" }, { type = "check", id = "tick", i18n = "Tick", checked_when = { "on" } },
			{ type = "toggle", i18n = "Unnamed" }, { type = "toggle", id = "", i18n = "Blank" }, { type = "toggle", id = 5, i18n = "Number" },
		} }, { on = true })
		h.assert_eq(rows[1], { title = "Go", fn = noop }, "a command carries no tick")
		h.assert_eq(rows[2], { title = "Tick", fn = noop, checked = true })
		h.assert_eq(renderer.row_ref(rows[1]), "menu/go")
		h.assert_eq(renderer.row_ref(rows[2]), "menu/tick")
		h.assert_eq(#rows, 5)
		for index = 3, 5 do h.assert_nil(renderer.row_ref(rows[index])) end
	end)

	h.it("loses only the row whose handler raised", function()
		local given
		local rows, lines = build({ menu = {
			{ type = "action", id = "bad" }, { type = "action", id = "good" }, { type = "list", id = "files" },
			{ type = "list", id = "more" },
		} }, {
			actions = { bad = function() error("broken", 0) end,
				good = function(items, ctx) given = ctx; items[#items + 1] = { title = "Good" } end },
			lists = { files = function() error({ { label = "Ghost" } }, 0) end, more = function(ctx)
				h.assert_true(rawequal(ctx, given), "every handler receives the same context")
				return { { label = "More" } }
			end },
		})
		h.assert_type(given.commands, "table")
		h.assert_eq(rows, { { title = "Good" }, { title = "More" } })
		h.assert_eq(#lines, 2)
		h.assert_eq(lines[1], "error|Handler for 'menu.bad' raised: broken — item skipped.")
		h.assert_eq(lines[2]:match("^(.-): table"), "error|Handler for 'menu.files' raised")
	end)
end


local function category()
	return {
		MASTER,
		{ type = "command", id = "plain", i18n = "Plain" },
		{ type = "command", id = "read", i18n = "Read", readable_when_off = true },
		{ type = "command", id = "free", i18n = "Free", independent_of_category = true },
		{ type = "---" },
		{ type = "command", id = "wait", i18n = "Wait", disabled_when = { "ready" } },
		{ type = "command", id = "told", i18n = "Told", disabled_when = { "ready" }, disabled_reason_key = "why" },
		{ type = "section_header", i18n = "Head" },
		{ type = "group", id = "tools", i18n = "Tools" },
		{ type = "action", id = "raw" },
		{ type = "list", id = "files", disabled_when = { "ready" } },
	}
end

local function drawn(on)
	return build({ menu = category() }, { getters = { on = answers(on), ready = answers(false) },
		groups = { tools = function() return { menu = { { title = "Inner" } } } end },
		actions = { raw = function(items)
			items[#items + 1] = { title = 5, fn = noop }
			items[#items + 1] = { title = "Raw", fn = noop, tooltip = "kept" }
		end },
		lists = { files = function() return { { label = "File", disabled = true, tooltip = "kept" } } end } })
end

local function cases_a_category_switched_off()
	h.it("greys every row but the switch and the rows declared live", function()
		local rows, lines = drawn(false)
		local reason = "Category off: enable it"
		h.assert_eq(lines, {})
		h.assert_eq(rows, {
			{ title = "Master", fn = noop, checked = false },
			{ title = "Plain — Category off", disabled = true, tooltip = reason },
			{ title = "Read", fn = noop }, { title = "Free", fn = noop }, { title = "-" },
			{ title = "Wait — Category off", disabled = true, tooltip = reason },
			{ title = "Told — Own", disabled = true, tooltip = "Own: reason" },
			{ title = "[Head]", disabled = true },
			{ title = "Tools — Category off", disabled = true, tooltip = reason },
			{ title = 5, disabled = true },
			{ title = "Raw — Category off", disabled = true, tooltip = "kept" },
			{ title = "File — Category off", disabled = true, tooltip = "kept" },
		})
	end)

	h.it("leaves the menu as built while the switch reads on", function()
		local rows = drawn(true)
		h.assert_eq(rows[1], { title = "Master", fn = noop, checked = true })
		h.assert_eq(rows[2], { title = "Plain", fn = noop })
		h.assert_eq(rows[6], { title = "Wait", fn = noop, disabled = true })
		h.assert_eq(rows[9], { title = "Tools", menu = { { title = "Inner" } } })
	end)

	h.it("greys nothing when the switch has no answer", function()
		local rows, lines = build({ menu = { with(MASTER, { checked_when = { "on", "absent" } }), category()[2] } },
			{ getters = { on = answers(false) } })
		h.assert_eq(rows, { { title = "Master", fn = noop, checked = false }, { title = "Plain", fn = noop } })
		h.assert_eq(lines, {})
		local bare = build({ menu = { with(MASTER, { checked_when = NONE }), category()[2] } }, { getters = {} })
		h.assert_eq(bare[2], { title = "Plain — Category off", disabled = true, tooltip = "Category off: enable it" })
	end)

	h.it("reads a switch that is a choice by its off value", function()
		local choice = { type = "choice", id = "mode", i18n = "Mode", path = "ui.mode", submenu_off_value = "off",
			submenu_off_reason_key = "off", choices = { { value = "off", i18n = "Off" }, { value = "auto", i18n = "Auto" } } }
		local function second(getters, declared)
			return build({ menu = { with(choice, declared), category()[2] } }, { getters = getters })[2]
		end
		h.assert_eq(second({ ["ui.mode"] = answers("off") }).title, "Plain — Category off")
		h.assert_eq(second({ ["ui.mode"] = answers("auto") }), { title = "Plain", fn = noop })
		h.assert_eq(second({ ["ui.mode"] = answers(nil) }), { title = "Plain", fn = noop })
		h.assert_eq(second({}), { title = "Plain", fn = noop }, "a missing reader is no off value")
		h.assert_eq(second({}, { submenu_off_value = NONE }), { title = "Plain", fn = noop })
	end)

	h.it("owes no reason to a hidden row's twin already grey", function()
		local item = { type = "command", id = "far", i18n = "Far", platforms = { "hs" }, unavailable = "grey",
			reason_key = "why", disabled_when = { "ready" } }
		local rows = build({ menu = { MASTER, item } }, { on = false })
		h.assert_eq(rows[2], { title = "Far — Own", disabled = true, tooltip = "Own: reason" })
	end)
end


local SWITCH = with(MASTER, { requires = { "first_runtime", "second_runtime" }, submenu_off_reason_key = NONE })

local DECLARED = { first_runtime = { reason_key = "first" }, second_runtime = { reason_key = "missing" } }

local PLAIN = { type = "command", id = "plain", i18n = "Plain" }

local OPEN = { { title = "Master", fn = noop, checked = true }, { title = "Plain", fn = noop } }

--- Builds a menu while each named capability answers its probe.
local function gated(probes, root, options)
	local Capabilities = require("menu.engine.capabilities")
	Capabilities._reset_for_test()
	for name, probe in pairs(probes) do Capabilities.register(name, "renderer.contract", probe) end
	local ok, rows, lines = pcall(build, with({ menu = { SWITCH, PLAIN }, capabilities = DECLARED }, root),
		with({ on = true }, options))
	Capabilities._reset_for_test()
	if not ok then error(rows, 0) end
	return rows, lines
end

local function cases_a_missing_capability()
	h.it("greys the whole submenu, its switch unticked, but the rows that fix it", function()
		local reason = "No runtime: install it"
		local rows, lines = gated({ first_runtime = answers(true), second_runtime = answers(false) }, {
			menu = { with(SWITCH, { submenu_off_reason_key = "off" }), PLAIN,
				{ type = "command", id = "install", i18n = "Install", fixes = { "other", "second_runtime" } },
				{ type = "command", id = "repair", i18n = "Repair", fixes = { "first_runtime" } },
				{ type = "---" },
				{ type = "command", id = "wait", i18n = "Wait", disabled_when = { "ready" } },
				{ type = "command", id = "told", i18n = "Told", disabled_when = { "ready" }, disabled_reason_key = "why" },
				{ type = "command", id = "read", i18n = "Read", readable_when_off = true },
				{ type = "group", id = "tools", i18n = "Tools" }, { type = "action", id = "raw" },
				{ type = "list", id = "files", disabled_when = { "ready" } } },
			text = "x", version = 5, odd = { 5, { fixes = { "second_runtime" } }, { fixes = { "second_runtime" }, id = 5 }, { fixes = "second_runtime", id = "plain" } },
			keyed = { x = { id = "plain", fixes = { "second_runtime" } } },
			other = { { id = "plain", fixes = { "second_runtime" } } },
		}, { getters = { on = answers(false), ready = answers(false) },
			groups = { tools = function() return { menu = { { title = "Inner" } } } end },
			actions = { raw = function(items) items[#items + 1] = { title = 5, fn = noop, checked = true } end },
			lists = { files = function() return { { label = "File", disabled = true, tooltip = "kept" } } end } })
		h.assert_eq(lines, {})
		h.assert_eq(rows, {
			{ title = "Master — No runtime", disabled = true, tooltip = reason },
			{ title = "Plain — No runtime", disabled = true, tooltip = reason },
			{ title = "Install", fn = noop },
			{ title = "Repair — No runtime", disabled = true, tooltip = reason }, { title = "-" },
			{ title = "Wait — No runtime", disabled = true, tooltip = reason },
			{ title = "Told — Own", disabled = true, tooltip = "Own: reason" },
			{ title = "Read — No runtime", disabled = true, tooltip = reason },
			{ title = "Tools — No runtime", disabled = true, tooltip = reason },
			{ title = 5, disabled = true },
			{ title = "File — No runtime", disabled = true, tooltip = "kept" },
		})
	end)

	h.it("leaves live a switch that fixes its own capability", function()
		local rows = gated({ first_runtime = answers(false) }, { menu = { with(SWITCH, { fixes = { "first_runtime" } }) } })
		h.assert_eq(rows, { OPEN[1] })
	end)

	h.it("names the first missing capability", function()
		local rows = gated({ first_runtime = answers(false), second_runtime = answers(false) })
		h.assert_eq(rows[2].title, "Plain — first")
	end)

	h.it("leaves the menu as built while no probe answers false", function()
		for _, probes in ipairs({ {}, { first_runtime = answers(true), second_runtime = answers(nil) } }) do
			local rows, lines = gated(probes)
			h.assert_eq(rows, OPEN)
			h.assert_eq(lines, {})
		end
	end)

	h.it("reports a probe that gives no answer and stays live", function()
		local rows, lines = gated({ first_runtime = answers("no"), second_runtime = function() error("gone", 0) end })
		h.assert_eq(rows, OPEN)
		h.assert_eq(lines, {
			"error|The 'first_runtime' capability probe gave no answer (probe returned string, expected a boolean or nil)"
				.. " — 'menu' stays live.",
			"error|The 'second_runtime' capability probe gave no answer (gone) — 'menu' stays live.",
		})
	end)

	h.it("reports an undeclared capability and stays live", function()
		local probes = { first_runtime = answers(false) }
		local switch = with(SWITCH, { requires = { "first_runtime" } })
		for _, declared in ipairs({ NONE, "text", 5, {}, { first_runtime = "x" }, { first_runtime = {} },
			{ first_runtime = { reason_key = 5 } } }) do
			local rows, lines = gated(probes, { menu = { switch, PLAIN }, capabilities = declared })
			h.assert_eq(rows, OPEN)
			h.assert_eq(lines, { "error|'menu' requires the undeclared capability 'first_runtime' — its rows stay live." })
		end
		local _, lines = gated({}, { menu = { with(SWITCH, { requires = { 5 } }), PLAIN } })
		h.assert_eq(lines, { "error|'menu' requires the undeclared capability '5' — its rows stay live." })
	end)
end

local function cases_a_missing_capability_2()
	h.it("asks only the capabilities and the switches of this platform", function()
		local probes = { first_runtime = function() error("asked", 0) end }
		local rows, lines = gated(probes, { capabilities = { first_runtime = { reason_key = "first", platforms = { "hs" } },
			second_runtime = { reason_key = "missing" } } })
		h.assert_eq(rows, OPEN)
		h.assert_eq(lines, {})
		local missing = { first_runtime = answers(false) }
		local others = { with(SWITCH, { platforms = { "hs" } }), with(PLAIN, { requires = { "first_runtime" } }) }
		h.assert_eq(gated(missing, { menu = others }), { { title = "Plain", fn = noop } },
			"only a switch of this platform requires a capability")
		h.assert_eq(gated(missing, { menu = { with(SWITCH, { requires = NONE }), PLAIN } }), OPEN)
	end)

	h.it("skips a declaration that is no record", function()
		local rows, lines = gated({ first_runtime = answers(false) }, { menu = { "text", SWITCH, PLAIN } })
		h.assert_eq(rows[1].title, "Master — first")
		h.assert_eq(rows[2].title, "Plain — first")
		h.assert_eq(lines, { "error|Invalid literal command prefix in 'menu' — row refused." })
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer gates: rows of another platform", cases_rows_of_another_platform)
	h.describe("renderer gates: references and isolation", cases_references_and_isolation)
	h.describe("renderer gates: a category switched off", cases_a_category_switched_off)
	h.describe("renderer gates: a missing capability", cases_a_missing_capability)
	h.describe("renderer gates: a missing capability", cases_a_missing_capability_2)
end

return M
