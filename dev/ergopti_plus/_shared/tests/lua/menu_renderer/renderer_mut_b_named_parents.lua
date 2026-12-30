--- _shared/tests/lua/menu_renderer/renderer_mut_b_named_parents.lua

--- ==============================================================================
--- MODULE: Renderer Named Parent Contract
--- DESCRIPTION:
--- The second half of the parent contract: groups that name themselves and top
--- level separators.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local NONE, with = Fixture.NONE, Fixture.with

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Shared = require("tests.lua.menu_renderer.renderer_mut_b_parent_fixture")
local noop = Shared.noop
local owned = Shared.owned
local reloadable = Shared.reloadable
local capture_changes = Shared.capture_changes
local change_names = Shared.change_names

local GROUP = { type = "group", id = "tools", i18n = "Tools", disabled_when = { "ready" }, disabled_reason_key = "why" }

local OWNERS = { "group_row", "render_rows", "build_builtin_group", "resolve_disabled_when" }

local TEXTS = { why = "Off: turn it on" }

local CHILD = { { title = "Child" } }

--- Builds the menu holding the group.
--- @param options table { ready, builder, ctx, before, reader }
--- @return table rows, table lines, integer asked How often the builder ran.
local function build(options)
	options = options or {}
	local asked = 0
	local renderer, lines, box = reloadable({ menu = options.menu or { with(GROUP) } }, TEXTS)
	local world = { renderer = renderer, box = box }
	world.getters = { ready = function()
		if options.reader then options.reader(world) end
		return options.ready ~= false
	end }
	world.ctx = { state_getters = world.getters, note = 1 }
	world.groups = options.builder ~= false and { tools = function(...)
		asked = asked + 1
		h.assert_eq(select("#", ...), 1)
		h.assert_true(rawequal((...), world.ctx))
		if options.builder then return options.builder(world) end
		return CHILD
	end } or nil
	if options.before then options.before(world) end
	return renderer.build("menu", "Menu", nil, world.groups, world.ctx), lines, asked
end

--- Asserts that a change made at one moment leaves the group out.
local function dropped(moment, change, label)
	local rows, _, asked = build({ [moment] = function(world)
		change(world)
		return CHILD
	end })
	h.assert_eq(rows, {}, moment .. ": " .. label)
	h.assert_eq(asked, moment == "before" and 0 or 1, moment .. ": " .. label)
end

local function cases_a_built_group_that_names()
	h.it("draws the finished child, greyed with its reason when not ready", function()
		local rows, lines = build()
		h.assert_eq(rows, { { title = "Tools", menu = CHILD } })
		h.assert_true(rawequal(rows[1].menu, CHILD))
		h.assert_eq(lines, {})
		h.assert_eq(build({ ready = false }),
			{ { title = "Tools — Off", menu = CHILD, disabled = true, tooltip = "Off: turn it on" } })
	end)

	h.it("accepts each shape of child, and keeps the greying a builder asks for", function()
		local rows = build({ builder = function() return { menu = CHILD, disabled = true, items = "none" } end })
		h.assert_eq(rows, { { title = "Tools", menu = CHILD, disabled = true } })
		h.assert_true(rawequal(rows[1].menu, CHILD))
		h.assert_eq(build({ ready = false, builder = function() return { menu = CHILD, disabled = true } end }),
			{ { title = "Tools — Off", menu = CHILD, disabled = true, tooltip = "Off: turn it on" } })
		h.assert_eq(build({ builder = function() return { items = { { label = "Data", action = noop } } } end }),
			{ { title = "Tools", menu = { { title = "Data", fn = noop } } } })
		local named = { CHILD[1], menu = "none" }
		h.assert_true(rawequal(build({ builder = function() return named end })[1].menu, named))
		local cut, lines = build({ builder = function() return { items = { {} } } end })
		h.assert_eq(cut, { { title = "Tools", menu = {} } })
		h.assert_eq(lines, { "warn|List 'tools' produced a row with no label — skipped." })
	end)

	h.it("draws nothing for a builder that fails or supplies no menu", function()
		for _, value in ipairs({ "text", 5 }) do
			h.assert_eq(build({ builder = function() return value end }), {})
		end
		local rows, lines = build({ builder = function() error("boom", 0) end })
		h.assert_eq(rows, {})
		h.assert_eq(lines, { "error|Handler for 'menu.tools' raised: boom — item skipped." })
	end)

	h.it("asks the renderer's own group without a builder", function()
		local seen
		local rows = build({ builder = false, before = function(world)
			world.renderer.build_builtin_group = function(id, ctx, ...)
				seen = { id, rawequal(ctx, world.ctx), select("#", ...) }
				return CHILD
			end
		end })
		h.assert_eq(rows, { { title = "Tools", menu = CHILD } })
		h.assert_eq(seen, { "tools", true, 0 })
		local none, lines = build({ builder = false })
		h.assert_eq(none, {})
		h.assert_eq(lines, { "warn|Unknown built-in group 'tools' — skipped." })
		local callable = setmetatable({}, { __call = function() return CHILD end })
		h.assert_eq(build({ before = function(world) world.groups.tools = callable end }), {}, "a callable table is no plain builder")
		h.assert_eq(build({ before = function(world) world.groups.tools = 5 end }), {})
	end)

	h.it("draws without a context", function()
		local plain = with(GROUP, { disabled_when = NONE })
		for _, ctx in ipairs({ false, 5 }) do
			local renderer, lines = Fixture.bind({ menu = { plain } })
			h.assert_eq(renderer.build("menu", "Menu", nil, { tools = function() return CHILD end }, ctx or nil),
				{ { title = "Tools", menu = CHILD } })
			h.assert_eq(lines, {})
		end
	end)

	h.it("asks no builder once a source is not plain or an owner is gone", function()
		dropped("before", function(world) setmetatable(world.renderer, {}) end, "renderer")
		dropped("before", function(world) setmetatable(world.ctx, {}) end, "context")
		dropped("before", function(world) world.getters.more = owned() end, "state")
		dropped("before", function(world) world.groups.more = owned() end, "builders")
		dropped("before", function(world) world.box.root.menu[2] = { type = "---", platforms = owned() } end, "menu")
		for _, name in ipairs(OWNERS) do dropped("before", function(world) world.renderer[name] = 5 end, name) end
	end)
end

local function cases_a_built_group_that_names_2()
	h.it("draws nothing when the builder or a reader changes what was captured", function()
		for _, moment in ipairs({ "builder", "reader" }) do
			for _, name in ipairs(change_names(OWNERS)) do
				dropped(moment, function(world) capture_changes(world.renderer, world.box, "menu", OWNERS)[name]() end, name)
			end
			local changes = {
				state = function(world) world.getters.late = noop end,
				builders = function(world) world.groups.late = noop end,
				["context metatable"] = function(world) setmetatable(world.ctx, {}) end,
				["context state"] = function(world) world.ctx.state_getters = with(world.getters) end,
				["added context"] = function(world) world.ctx.late = 1 end,
				["replaced context"] = function(world) world.ctx.note = 2 end,
				["removed context"] = function(world) world.ctx.note = nil end,
			}
			for name, change in pairs(changes) do dropped(moment, change, name) end
		end
	end)

	h.it("draws nothing when the child or what the builder gave changes or is not plain", function()
		local built
		local function supplied(value, reader)
			built = value
			return build({ builder = function() return built end, reader = reader })
		end
		h.assert_eq(supplied({ menu = { { title = "Child" } } }, function() built.menu[1].title = "Late" end), {})
		h.assert_eq(supplied({ menu = CHILD }, function() built.note = 1 end), {})
		h.assert_eq(supplied({ items = { { label = "Data" } } }, function() built.items[1].label = "Late" end), {})
		h.assert_eq(supplied({ menu = { owned({ title = "Child" }) } }), {})
		h.assert_eq(supplied({ menu = CHILD, more = owned() }), {})
		h.assert_eq(supplied({ items = { { label = "Data", submenu = { owned() } } } }), {})
		h.assert_eq(supplied({ items = { { label = "Data", submenu = CHILD, note = owned() } } }), {})
	end)

	h.it("draws only the one row made for its child", function()
		local function replaced(name, replacement)
			return build({ before = function(world) world.renderer[name] = replacement end })
		end
		h.assert_eq(replaced("group_row", function() return nil end), {})
		h.assert_eq(replaced("group_row", function() return { label = "Other", submenu = with(CHILD) } end), {})
		h.assert_eq(replaced("group_row", function(_, _, child) return { label = "Kept", submenu = child } end),
			{ { title = "Kept", menu = CHILD } })
		h.assert_eq(build({ builder = function() return { menu = CHILD, disabled = true } end, before = function(world)
			world.renderer.group_row = function() return nil end
		end }), {}, "a refused parent takes no greying")
		h.assert_eq(build({ before = function(world)
			world.renderer.group_row = function() return { label = "Other", submenu = with(CHILD) } end
			world.renderer.render_rows = function() return { { title = "Drawn", menu = CHILD } } end
		end }), {}, "a foreign subtree is refused before it is drawn")
		h.assert_eq(build({ builder = function() return { items = { { label = "Data" } } } end, before = function(world)
			local original = world.renderer.group_row
			world.renderer.group_row = function(key, id, child, getters)
				child[1].title = "Late"
				return original(key, id, child, getters)
			end
		end }), {}, "a drawn child changed by its parent is refused")
		local seen
		local function rendered(...)
			local rows = { ... }
			return replaced("render_rows", function(data, id, ...)
				seen = { data, id, select("#", ...) }
				return rows
			end)
		end
		local row = { title = "Drawn", menu = CHILD }
		h.assert_eq(rendered(row), { row })
		h.assert_eq(seen, { { { label = "Tools", submenu = CHILD } }, "tools", 0 })
		h.assert_eq(rendered(), {})
		h.assert_eq(rendered(row, { title = "Second" }), {})
		h.assert_eq(rendered({ title = "Drawn", menu = with(CHILD) }), {})
	end)
end

local function declaration()
	return { { type = "group", id = "a", i18n = "A" }, { id = "---", type = "---" }, { id = "---", platforms = { "hs" } },
		{ id = "---", platforms = { "linux", "hs", "ahk" }, unavailable = "hide", reason_key = "why" } }
end

local function cases_top_level_separators()
	h.it("projects a declared separator of this platform, and nothing else", function()
		local rows = declaration()
		local renderer, lines = Fixture.bind({ top_level = rows })
		local receive, declared = renderer.top_level_separator_receiver()
		h.assert_true(rawequal(declared, rows))
		h.assert_eq(receive("current"), true)
		h.assert_eq(receive(rows[2]), { separator = true })
		h.assert_eq(receive(rows[4]), { separator = true })
		h.assert_nil(receive(rows[1]), "a group")
		h.assert_nil(receive(rows[3]), "a separator of another platform")
		h.assert_nil(receive(with(rows[2])), "a copy")
		h.assert_nil(receive(owned({ id = "---" })))
		for _, other in ipairs({ "text", 5, false }) do h.assert_nil(receive(other)) end
		h.assert_nil(receive(nil))
		h.assert_eq(lines, {})
	end)

	h.it("refuses a declaration that is not a plain dense list of identified rows", function()
		local good, bar = { id = "a", type = "group" }, { id = "---" }
		local bad = {
			{ 5 }, { "text" }, { {} }, { owned({ good }) }, { { good, x = good } }, { { good, [1.5] = good } }, { { good, { id = "b" }, [1.5] = good } }, { { [0] = good, good } },
			{ { good, [5] = good } }, { { good, nil, bar } }, { { good, 5 } }, { { good, owned({ id = "b" }) } },
			{ { good, { type = "group" } } }, { { good, { id = 5 } } }, { { good, good } }, { { good, { id = "b", note = owned() } } },
		}
		for index, case in ipairs(bad) do
			local renderer, lines = Fixture.bind({ top_level = case[1] })
			local receive, declared = renderer.top_level_separator_receiver()
			h.assert_nil(receive, "case " .. index)
			h.assert_nil(declared, "case " .. index)
			h.assert_eq(lines, {}, "case " .. index)
		end
		h.assert_nil(Fixture.bind({}).top_level_separator_receiver())
		h.assert_nil(Fixture.bind(nil).top_level_separator_receiver())
		h.assert_nil(Fixture.bind(owned({ top_level = declaration() })).top_level_separator_receiver())
	end)

	h.it("refuses a malformed separator", function()
		local function admits(changes)
			local renderer = Fixture.bind({ top_level = { { id = "a" }, with({ id = "---" }, changes) } })
			return renderer.top_level_separator_receiver() ~= nil
		end
		for index, changes in ipairs({ {}, { type = "---" }, { unavailable = "hide" }, { reason_key = "why" }, { platforms = { "ahk" } },
			{ platforms = { "hs", "linux" } } }) do
			h.assert_eq(admits(changes), true, "good " .. index)
		end
		for index, changes in ipairs({ { note = 1 }, { i18n = "x" }, { type = "group" }, { unavailable = "grey" }, { reason_key = "" },
			{ reason_key = 5 }, { platforms = "linux" }, { platforms = 5 }, { platforms = {} }, { platforms = owned({ "linux" }) },
			{ platforms = { "beos" } }, { platforms = { "linux", "linux" } }, { platforms = { "linux", x = "hs" } },
			{ platforms = { "linux", [1.5] = "hs" } }, { platforms = { [0] = "hs", "linux" } }, { platforms = { "linux", [5] = "hs" } },
			{ platforms = { "linux", nil, "hs" } }, { platforms = { "linux", nil, "hs", [1.5] = "ahk" } },
			{ platforms = { "linux", nil, "hs", [0] = "ahk" } }, { platforms = { "linux", nil, "hs", [7] = "ahk" } },
			{ platforms = { nil, "linux", "hs" } }, { platforms = { nil, "linux", "hs", [1.5] = "ahk" } },
			{ platforms = { nil, "linux", "hs", [0] = "ahk" } }, { platforms = { nil, "linux", "hs", [7] = "ahk" } } }) do
			h.assert_eq(admits(changes), false, "bad " .. index)
		end
	end)

	h.it("needs its own renderer methods at admission", function()
		for name, change in pairs({
			renderer = function(renderer) setmetatable(renderer, {}) end,
			receiver = function(renderer) renderer.top_level_separator_receiver = 5 end,
			render_rows = function(renderer) renderer.render_rows = 5 end,
		}) do
			local renderer = Fixture.bind({ top_level = declaration() })
			local admit = renderer.top_level_separator_receiver
			change(renderer)
			h.assert_nil(admit(), name)
		end
	end)
end

local function cases_top_level_separators_2()
	h.it("answers nothing once its source or owner changed", function()
		local owners = { "top_level_separator_receiver", "render_rows" }
		for _, name in ipairs(change_names(owners)) do
			local rows = declaration()
			local renderer, _, box = reloadable({ top_level = rows })
			local receive = renderer.top_level_separator_receiver()
			h.assert_eq(receive("current"), true, name)
			capture_changes(renderer, box, "top_level", owners)[name]()
			h.assert_nil(receive("current"), name)
			h.assert_nil(receive(rows[2]), name)
		end
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer parents: a built group that names its reason", cases_a_built_group_that_names)
	h.describe("renderer parents: a built group that names its reason", cases_a_built_group_that_names_2)
	h.describe("renderer parents: top-level separators", cases_top_level_separators)
	h.describe("renderer parents: top-level separators", cases_top_level_separators_2)
end

return M
