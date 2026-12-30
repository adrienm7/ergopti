--- tests/support/ai/ai_parent_world.lua

--- ==============================================================================
--- MODULE: Linux AI Parent World
--- DESCRIPTION:
--- Hand-written renderers, declarations and native owners for the behaviour
--- suite of ai/ui/menu/parent.lua.
--- ==============================================================================

local Parent = require("ai.ui.menu.parent")

local M = {}

local METHODS = { "get_root", "group_row", "build", "render_rows", "template_rows" }

local DECLARED = {
	llm = { frame = "llm_native_parent_linux", id = "llm_parent_linux", child = "llm_menu" },
	agent = { frame = "agent_native_parent", id = "agent_parent_linux", child = "agent_menu" },
}

--- A plain, admissible declaration tree for both kinds.
function M.new_root()
	local root = { top_level = {
		{ id = "about", type = "group" },
		{ id = "llm", type = "group", health_dot = { ready = "G", warming = "Y", empty = "" } },
		{ id = "agent", type = "group", health_dot = { ready = "G" } },
	} }
	for _, declared in pairs(DECLARED) do
		root[declared.frame] = {
			{ id = "unrelated", type = "command" },
			{ id = declared.id, type = "group", i18n = "menu.parent", platforms = { "ahk", "linux" } },
		}
		root[declared.child] = { { id = "first", type = "command", nested = { value = 1 } } }
	end
	return root
end

--- One admissible world. `facade` puts the methods behind a plain __index owner.
function M.world(kind, facade)
	local w = { kind = kind or "llm", root = M.new_root(), calls = {}, enabled = true, mode = "auto", status = "ready" }
	local declared = DECLARED[w.kind]
	w.declared = declared
	w.methods = {
		get_root = function()
			if w.on_get_root then w.on_get_root() end
			return w.root
		end,
		group_row = function(frame, id, children, getters)
			w.calls[#w.calls + 1] = { frame = frame, id = id, children = children, getters = getters }
			if w.on_group_row then return w.on_group_row(children, getters) end
			return { label = "AI", submenu = children }
		end,
		build = function() end, render_rows = function() end, template_rows = function() end,
	}
	if facade then
		w.owner = w.methods
		w.meta = { __index = w.owner }
		w.renderer = setmetatable({ extra = "kept" }, w.meta)
	else
		w.renderer = {}
		for name, method in pairs(w.methods) do w.renderer[name] = method end
		w.renderer.extra = "kept"
	end
	w.llm = { is_enabled = function() return w.enabled end, health_status = function() return w.status end,
		state = { busy = false } }
	w.ctx = { llm = w.llm, paused = false, is_paused = function() return false end,
		on_menu_changed = function() end }
	w.settings = { get_mode = function() return w.mode end }
	w.children = { { label = "one" }, { label = "two", items = { { label = "deep" } } } }
	w.begin = function() return Parent.begin(w.renderer, w.kind, w.ctx, w.settings) end
	w.run = function() return Parent.finish(w.begin(), w.children) end
	--- The enabled and ready getters the parent row was drawn from.
	w.read = function()
		local call = w.calls[#w.calls]
		return call.getters[w.kind .. "_parent_enabled"](), call.getters[w.kind .. "_parent_ready"]()
	end
	return w
end

return M
