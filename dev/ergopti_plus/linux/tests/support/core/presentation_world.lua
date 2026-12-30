--- tests/support/core/presentation_world.lua

--- ==============================================================================
--- MODULE: Webview Presentation World (Linux)
--- DESCRIPTION:
--- Controlled policy, translator and locale owners for the three prepare
--- functions, with a hook on every native call and on the current predicate.
--- ==============================================================================

local helpers = require("tests.helpers")
local Presentation = require("core.ui.engine.webview.presentation")

local M = {}

function M.copy(value)
	if type(value) ~= "table" then return value end
	local out = {}
	for key, item in pairs(value) do out[key] = M.copy(item) end
	return out
end

M.KINDS = {
	{ name = "prepare", declaration = { title_key = "app.title", label_key = "app.label", platforms = { "hs", "linux" } },
		keys = { "title_key", "label_key", "platforms" } },
	{ name = "prepare_window_title", declaration = { title_key = "app.title", kind = "window_title", platforms = { "hs", "linux" } },
		keys = { "title_key", "kind", "platforms" } },
	{ name = "prepare_contextual_title", suffix = " Suffix",
		declaration = { title_key = "app.title", kind = "contextual_title", platforms = { "hs", "linux" } },
		keys = { "title_key", "kind", "platforms" } },
}

--- Controlled policy, translator and locale owners.
--- @param kind table Entry of KINDS.
--- @return table world
function M.world(kind)
	local w = { code = "fr", log = {}, live = true, currents = 0, app = "my_app1", id = "view_1", platform = "hs",
		suffix = kind.suffix, declaration = M.copy(kind.declaration) }
	local function record(name, ...)
		w.log[#w.log + 1] = { name, ... }
		if w.hook then
			local hooked, value = w.hook(name, #w.log, ...)
			if hooked then return true, value end
		end
		return false
	end
	w.lookup = function(...)
		local hooked, value = record("lookup", ...)
		if hooked then return value end
		local out = M.copy(w.declaration)
		w.first = w.first or out
		return out
	end
	w.compose = function(text)
		local hooked, value = record("compose", text)
		if hooked then return value end
		return "Brand " .. text
	end
	w.translate = function(key)
		local hooked, value = record("translate", key)
		if hooked then return value end
		return "tr:" .. key
	end
	w.locale_get = function() end
	w.current_locale = function()
		local hooked, value = record("locale")
		if hooked then return value end
		return w.code
	end
	w.current = function()
		w.currents = w.currents + 1
		if w.on_current then
			local hooked, value = w.on_current(w.currents)
			if hooked then return value end
		end
		return w.live
	end
	w.policy = { presentation_for_app = w.lookup, compose = w.compose }
	w.translator = { get = w.translate }
	w.locale = { get = w.locale_get, current_locale = w.current_locale }
	return w
end

function M.run(kind, w)
	local args = { w.policy, w.translator, w.locale, w.app, w.id, w.platform }
	if kind.suffix then args[7] = w.suffix; args[8] = w.current
	else args[7] = w.current end
	return Presentation[kind.name](unpack(args, 1, kind.suffix and 8 or 7))
end

local function expected(kind)
	if kind.name == "prepare" then
		return { title = "tr:app.title", label = "tr:app.label", caption = "Brand tr:app.title" }
	elseif kind.name == "prepare_window_title" then
		return { title = "tr:app.title", caption = "Brand tr:app.title" }
	end
	return { title = "tr:app.title Suffix", caption = "Brand tr:app.title Suffix" }
end

local function assert_prepared(kind, out, what)
	helpers.assert_eq(type(out), "table", what)
	local live = out.current
	helpers.assert_eq(type(live), "function", what)
	local plain = {}
	for key, value in pairs(out) do if key ~= "current" then plain[key] = value end end
	helpers.assert_eq(plain, expected(kind), what)
end

function M.prepared(kind, mutate)
	local w = M.world(kind)
	if mutate then mutate(w) end
	local out = M.run(kind, w)
	assert_prepared(kind, out, kind.name)
	helpers.assert_eq(out.current(), true, kind.name .. " is current")
	return w, out
end

function M.refused(kind, mutate, what)
	local w = M.world(kind)
	mutate(w)
	helpers.assert_nil(M.run(kind, w), kind.name .. " refuses " .. what)
	return w
end

return M
