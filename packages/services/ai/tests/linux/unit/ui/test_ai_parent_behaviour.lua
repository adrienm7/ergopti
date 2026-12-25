--- tests/unit/ai/ui/test_ai_parent_behaviour.lua

--- ==============================================================================
--- MODULE: Linux AI Parent Admission Behaviour
--- DESCRIPTION:
--- Drives ai/ui/menu/parent.lua with hand-written renderers and owners: which
--- cohorts it admits, what the parent row reads from them, and which change
--- between the opening and the closing of the parent withdraws it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Parent = require("ai.ui.menu.parent")
local World = require("tests.support.ai.ai_parent_world")
local world = World.world

local METHODS = { "get_root", "group_row", "build", "render_rows", "template_rows" }

helpers.describe("AI parent (linux): admission", function()
	for _, kind in ipairs({ "llm", "agent" }) do
		for _, facade in ipairs({ false, true }) do
			helpers.it("wraps the finished " .. kind .. " child" .. (facade and " behind a facade" or ""), function()
				local w = world(kind, facade)
				local row = w.run()
				helpers.assert_true(row ~= nil, "admitted")
				helpers.assert_true(rawequal(row.submenu, w.children))
				helpers.assert_eq(w.calls[1].frame, w.declared.frame)
				helpers.assert_eq(w.calls[1].id, w.declared.id)
				helpers.assert_true(rawequal(w.calls[1].children, w.children))
				local enabled, ready = w.read()
				helpers.assert_eq(enabled, true)
				helpers.assert_eq(ready, true)
			end)
		end
	end
end)

local REFUSED = {
	["an unknown kind"] = function(w) w.kind = "other" end,
	["a renderer that is no table"] = function(w) w.renderer = "renderer" end,
	["a context that is no table"] = function(w) w.ctx = "ctx" end,
	["a context with a metatable"] = function(w) setmetatable(w.ctx, {}) end,
	["a renderer metatable that is not a table"] = function(w) w.renderer = io.stdout end,
	["a root getter that raises"] = function(w) w.renderer.get_root = function() error("gone") end end,
	["a root that is no table"] = function(w) w.root = "root" end,
	["a root that is a number"] = function(w) w.root = 5 end,
	["a root with a metatable"] = function(w) setmetatable(w.root, {}) end,
	["no top level"] = function(w) w.root.top_level = nil end,
	["an empty frame"] = function(w) w.root[w.declared.frame] = {} end,
	["an empty child declaration"] = function(w) w.root[w.declared.child] = {} end,
	["a sparse child declaration"] = function(w) w.root[w.declared.child][3] = { id = "late" } end,
	["a named key among the children"] = function(w) w.root[w.declared.child].extra = { id = "x" } end,
	["a fractional key among the children"] = function(w)
		w.root[w.declared.child] = { { id = "a" }, [1.5] = { id = "b" } }
	end,
	["a zero key among the children"] = function(w)
		w.root[w.declared.child] = { [0] = { id = "a" }, [2] = { id = "b" } }
	end,
	["a child that is no record"] = function(w) w.root[w.declared.child][1] = "text" end,
	["a child that is a number"] = function(w) w.root[w.declared.child][1] = 5 end,
	["a child with a metatable"] = function(w) setmetatable(w.root[w.declared.child][1], {}) end,
	["a child list with a metatable"] = function(w) setmetatable(w.root[w.declared.child], {}) end,
	["a nested source value with a metatable"] = function(w) setmetatable(w.root[w.declared.child][1].nested, {}) end,
	["no top row for the kind"] = function(w) table.remove(w.root.top_level, 2) end,
	["two top rows for the kind"] = function(w) w.root.top_level[1] = { id = "llm", type = "group" } end,
	["no parent declaration"] = function(w) w.root[w.declared.frame][2].id = "elsewhere" end,
	["two parent declarations"] = function(w)
		w.root[w.declared.frame][1] = { id = w.declared.id, type = "group", i18n = "a", platforms = { "linux" } }
	end,
	["a parent that is no group"] = function(w) w.root[w.declared.frame][2].type = "command" end,
	["a parent without a caption"] = function(w) w.root[w.declared.frame][2].i18n = nil end,
	["a parent with an empty caption"] = function(w) w.root[w.declared.frame][2].i18n = "" end,
	["a parent with no platform list"] = function(w) w.root[w.declared.frame][2].platforms = nil end,
	["a platform list with a metatable"] = function(w) setmetatable(w.root[w.declared.frame][2].platforms, {}) end,
	["a parent hidden on Linux"] = function(w) w.root[w.declared.frame][2].platforms = { "hs" } end,
	["an engine with a metatable"] = function(w) setmetatable(w.llm, {}) end,
	["agent settings with a metatable"] = function(w) setmetatable(w.settings, {}) end,
}

helpers.describe("AI parent (linux): admission, part 2", function()
	for name, spoil in pairs(REFUSED) do
		helpers.it("refuses " .. name, function()
			local w = world("llm")
			spoil(w)
			helpers.assert_nil(w.begin())
		end)
	end

	for _, method in ipairs(METHODS) do
		helpers.it("refuses a renderer without " .. method, function()
			local w = world("llm")
			w.renderer[method] = nil
			helpers.assert_nil(w.begin())
			local f = world("llm", true)
			f.owner[method] = "not a function"
			helpers.assert_nil(f.begin())
		end)
	end
end)

local FACADES = {
	["a metatable beyond __index"] = function(w) w.meta.__call = function() end end,
	["a metatable with its own metatable"] = function(w) setmetatable(w.meta, {}) end,
	["an inherited owner with a metatable"] = function(w) setmetatable(w.owner, {}) end,
	["an inheriting function"] = function(w) w.meta.__index = function(_, key) return w.owner[key] end end,
	["a protected metatable"] = function(w) w.meta.__metatable = "locked" end,
}

helpers.describe("AI parent (linux): admission, part 3", function()
	for name, spoil in pairs(FACADES) do
		helpers.it("refuses a facade with " .. name, function()
			local w = world("llm", true)
			spoil(w)
			helpers.assert_nil(w.begin())
		end)
		helpers.it("refuses a direct renderer under " .. name, function()
			local w = world("llm", true)
			for method, owner in pairs(w.methods) do rawset(w.renderer, method, owner) end
			spoil(w)
			helpers.assert_nil(w.begin())
		end)
	end

	helpers.it("admits a context without an engine, neither ticked nor ready", function()
		local w = world("llm")
		w.ctx.llm = nil
		helpers.assert_true(w.run() ~= nil)
		local enabled, ready = w.read()
		helpers.assert_nil(enabled)
		helpers.assert_eq(ready, false)
	end)

	helpers.it("admits a cyclic source without looping", function()
		local w = world("llm")
		local child = w.root[w.declared.child][1]
		child.nested.back = child
		helpers.assert_true(w.run() ~= nil)
	end)
end)

helpers.describe("AI parent (linux): the state the row reads", function()
	helpers.it("ticks only a readable boolean engine switch", function()
		for _, case in ipairs({
			{ enabled = false, ticked = false, ready = true },
			{ getter = function() return "yes" end },
			{ getter = function() error("unreadable") end },
			{ getter = false },
		}) do
			local w = world("llm")
			if case.enabled ~= nil then w.enabled = case.enabled end
			if case.getter ~= nil then w.llm.is_enabled = case.getter or nil end
			helpers.assert_true(w.run() ~= nil)
			local enabled, ready = w.read()
			helpers.assert_eq(enabled, case.ticked)
			helpers.assert_eq(ready, case.ready or false)
		end
	end)

	helpers.it("ticks the agent for both of its running modes and not for off", function()
		for mode, ticked in pairs({ off = false, action = true, auto = true }) do
			local w = world("agent")
			w.mode = mode
			w.run()
			local enabled, ready = w.read()
			helpers.assert_eq(enabled, ticked, mode)
			helpers.assert_eq(ready, true, mode)
		end
		for _, getter in ipairs({ function() return "other" end, function() error("unreadable") end, false }) do
			local w = world("agent")
			w.settings.get_mode = getter or nil
			w.run()
			local enabled, ready = w.read()
			helpers.assert_nil(enabled)
			helpers.assert_eq(ready, false)
		end
		local w = world("agent")
		w.settings = nil
		helpers.assert_true(w.run() ~= nil)
		helpers.assert_nil((w.read()))
	end)

	helpers.it("is not ready while paused or while the pause cannot be read", function()
		for name, pause in pairs({
			["a paused context"] = function(w) w.ctx.paused = true end,
			["a pause reader saying yes"] = function(w) w.ctx.is_paused = function() return true end end,
			["a pause reader saying nothing"] = function(w) w.ctx.is_paused = function() end end,
			["a pause reader that raises"] = function(w) w.ctx.is_paused = function() error("gone") end end,
			["a pause reader that is no function"] = function(w) w.ctx.is_paused = "no" end,
		}) do
			local w = world("llm")
			pause(w)
			w.run()
			local enabled, ready = w.read()
			helpers.assert_eq(enabled, true, name)
			helpers.assert_eq(ready, false, name)
		end
		local w = world("llm")
		w.ctx.is_paused = nil
		w.run()
		helpers.assert_eq(select(2, w.read()), true, "a context without a pause reader is not paused")
	end)

	helpers.it("appends the engine's health glyph to the AI title only", function()
		helpers.assert_eq(world("llm").run().label, "AI G")
		local warming = world("llm")
		warming.status = "warming"
		helpers.assert_eq(warming.run().label, "AI Y")
		helpers.assert_eq(world("agent").run().label, "AI")
	end)
end)

helpers.describe("AI parent (linux): the state the row reads, part 2", function()
	helpers.it("shows no glyph without a ticked, ready engine and a declared health", function()
		for name, spoil in pairs({
			["a disabled engine"] = function(w) w.enabled = false end,
			["a paused script"] = function(w) w.ctx.paused = true end,
			["no health reader"] = function(w) w.llm.health_status = nil end,
			["a health reader that raises"] = function(w) w.llm.health_status = function() error("down") end end,
			["an undeclared health"] = function(w) w.status = "asleep" end,
			["an empty glyph"] = function(w) w.status = "empty" end,
			["a health that is no name"] = function(w)
				w.status = 1
				w.root.top_level[2].health_dot[1] = "N"
			end,
			["no glyph table"] = function(w) w.root.top_level[2].health_dot = nil end,
			["a glyph that is no text"] = function(w) w.root.top_level[2].health_dot.ready = 7 end,
		}) do
			local w = world("llm")
			spoil(w)
			helpers.assert_eq(w.run().label, "AI", name)
		end
	end)

	helpers.it("keeps a row without a title as it is", function()
		local w = world("llm")
		w.on_group_row = function(children) return { submenu = children } end
		local row = w.run()
		helpers.assert_true(row ~= nil)
		helpers.assert_nil(row.label)
	end)
end)

helpers.describe("AI parent (linux): the finished child", function()
	helpers.it("refuses a missing ticket or a child that is no dense row list", function()
		local w = world("llm")
		helpers.assert_nil(Parent.finish(nil, w.children))
		for _, children in ipairs({ "rows", {}, { "text" }, { [2] = {} } }) do
			local ticket = w.begin()
			helpers.assert_nil(Parent.finish(ticket, children))
		end
		local nested = { { label = "x", items = setmetatable({}, {}) } }
		helpers.assert_nil(Parent.finish(w.begin(), nested), "a child that cannot be captured")
		helpers.assert_eq(#w.calls, 0)
	end)
end)

local DURING = {
	["a row that is no table"] = function() return "row" end,
	["a row holding another child"] = function() return { submenu = {} } end,
	["a child relabelled while drawn"] = function(children) children[2].items[1].label = "changed"; return { submenu = children } end,
	["a child added while drawn"] = function(children) children[3] = { label = "late" }; return { submenu = children } end,
	["a getter replaced while drawn"] = function(children, getters)
		getters.llm_parent_ready = function() return true end
		return { submenu = children }
	end,
}

helpers.describe("AI parent (linux): the finished child, part 2", function()
	for name, draw in pairs(DURING) do
		helpers.it("withdraws the parent for " .. name, function()
			local w = world("llm")
			w.on_group_row = draw
			helpers.assert_nil(w.run())
		end)
	end
end)

--- Each change happens between the opening and the closing of the parent.
local CHANGES = {
	["another pause flag"] = function(w) w.ctx.paused = true end,
	["another pause reader"] = function(w) w.ctx.is_paused = function() return false end end,
	["another refresh"] = function(w) w.ctx.on_menu_changed = function() end end,
	["another engine"] = function(w) w.ctx.llm = { is_enabled = function() return true end } end,
	["a switched engine"] = function(w) w.enabled = false end,
	["a replaced engine port"] = function(w) w.llm.health_status = function() return "ready" end end,
	["a removed engine port"] = function(w) w.llm.health_status = nil end,
	["an added engine port"] = function(w) w.llm.toggle = function() end end,
	["an engine gaining a metatable"] = function(w) setmetatable(w.llm, {}) end,
	["a replaced settings port"] = function(w) w.settings.get_mode = function() return "auto" end end,
	["another root"] = function(w) w.root = World.new_root() end,
	["another root sharing every list"] = function(w)
		local copy = {}
		for key, value in pairs(w.root) do copy[key] = value end
		w.root = copy
	end,
	["a root getter that raises"] = function(w) w.on_get_root = function() error("gone") end end,
	["a replaced top level"] = function(w)
		local copy = {}
		for index, row in ipairs(w.root.top_level) do copy[index] = row end
		w.root.top_level = copy
	end,
	["a replaced frame"] = function(w)
		local frame = w.root[w.declared.frame]
		w.root[w.declared.frame] = { frame[1], frame[2] }
	end,
	["a replaced child declaration"] = function(w)
		w.root[w.declared.child] = { w.root[w.declared.child][1] }
	end,
	["a replaced top row"] = function(w) w.root.top_level[2] = { id = "llm", type = "group" } end,
	["an edited declaration"] = function(w) w.root[w.declared.frame][2].i18n = "menu.other" end,
	["an edited nested source value"] = function(w) w.root[w.declared.child][1].nested.value = 2 end,
	["an added source field"] = function(w) w.root[w.declared.child][1].extra = true end,
	["a removed source field"] = function(w) w.root[w.declared.child][1].type = nil end,
	["another top row edited"] = function(w) w.root.top_level[1].id = "renamed" end,
	["a source value gaining a metatable"] = function(w) setmetatable(w.root[w.declared.child][1].nested, {}) end,
	["a replaced renderer method"] = function(w) w.renderer.build = function() end end,
	["an added renderer field"] = function(w) w.renderer.added = true end,
	["a removed renderer field"] = function(w) w.renderer.extra = nil end,
	["an edited renderer field"] = function(w) w.renderer.extra = "other" end,
	["a renderer gaining a metatable"] = function(w) setmetatable(w.renderer, {}) end,
}

helpers.describe("AI parent (linux): the finished child, part 3", function()
	for name, change in pairs(CHANGES) do
		helpers.it("withdraws the parent after " .. name, function()
			local w = world("llm")
			local ticket = w.begin()
			helpers.assert_true(ticket ~= nil)
			change(w)
			helpers.assert_nil(Parent.finish(ticket, w.children))
			helpers.assert_eq(#w.calls, 0, "nothing is drawn from a withdrawn cohort")
		end)
		helpers.it("withdraws the drawn row after " .. name, function()
			local w = world("llm")
			w.on_group_row = function(children)
				change(w)
				return { label = "AI", submenu = children }
			end
			helpers.assert_nil(w.run())
		end)
	end
end)

local FACADE_CHANGES = {
	["a swapped metatable"] = function(w) setmetatable(w.renderer, { __index = w.owner }) end,
	["an edited metatable"] = function(w) w.meta.__call = function() end end,
	["an edited inherited owner"] = function(w) w.owner.added = true end,
	["an owner that became a number"] = function(w) w.meta.__index = 5 end,
	["a method shadowed on the facade"] = function(w) rawset(w.renderer, "build", function() end) end,
	["a replaced inherited method"] = function(w) w.owner.template_rows = function() end end,
}

helpers.describe("AI parent (linux): the finished child, part 4", function()
	for name, change in pairs(FACADE_CHANGES) do
		helpers.it("withdraws a facade's parent after " .. name, function()
			local w = world("llm", true)
			local ticket = w.begin()
			change(w)
			helpers.assert_nil(Parent.finish(ticket, w.children))
		end)
	end

	helpers.it("lets the state held by each native owner move under it", function()
		for _, facade in ipairs({ false, true }) do
			local w = world("llm", facade)
			w.settings.state = { busy = false }
			if facade then w.owner.state = { busy = false } end
			local ticket = w.begin()
			w.llm.state.busy = true
			w.settings.state.busy = true
			if facade then w.owner.state.busy = true end
			helpers.assert_true(Parent.finish(ticket, w.children) ~= nil, facade and "facade" or "direct")
		end
	end)

	helpers.it("logs a health that cannot be read, and only that", function()
		local Logger = require("core.logger.engine.shim")
		local original, errors = Logger.error, {}
		Logger.error = function(_, format, ...) errors[#errors + 1] = string.format(format, ...) end
		local ok, failure = pcall(function()
			local silent = world("llm")
			silent.llm.health_status = nil
			helpers.assert_eq(silent.run().label, "AI")
			helpers.assert_eq(errors, {})
			local broken = world("llm")
			broken.llm.health_status = function() error("probe down") end
			helpers.assert_eq(broken.run().label, "AI")
			helpers.assert_eq(#errors, 1)
			helpers.assert_contains(errors[1], "probe down")
		end)
		Logger.error = original
		if not ok then error(failure, 0) end
	end)
end)
