--- tests/unit/hotstrings/engine/expander/owners/test_live_extension_reports.lua

--- ==============================================================================
--- MODULE: Live Extensions, What They Report
--- DESCRIPTION:
--- Every refusal of a live extension change is logged with what was refused, and
--- a wrong initialization blames the line that made it.
--- ==============================================================================

local helpers = require("tests.helpers")

local NAME = "hotstrings.engine.catalogue.extension_live"
local LOG = "extension_live"

local function group(id)
	return { id = id, toml_files = { { stem = "w", path = "/" .. id .. "/w" } } }
end

local function with_live(callback)
	local lines, w = {}, { refuse = {}, groups = {}, commit = true }
	helpers.with_fresh_modules({ NAME, "core.logger.engine.logger" }, function()
		package.loaded["core.logger.engine.logger"] = setmetatable({}, { __index = function(_, level)
			return function(tag, format, ...) lines[#lines + 1] = { level, tag, format:format(...) } end
		end })
		local Live = require(NAME)
		local function ok(name) return not w.refuse[name] end
		w.deps = {
			keymap = {
				load_toml = function(name, path)
					if w.refuse[name] == "throw" then error("broken", 0) end
					return ok(path)
				end,
				reroute_toml = ok, unregister_group = ok,
				registry_transaction = function(_, fn) return fn() and w.commit end,
				list_groups = function() return w.groups end,
				get_sections = function() end, is_section_enabled = function() end,
				apply_hotstring_preferences = function() return true end,
			},
			hotfiles = {}, hotfile_paths = {},
			bundled_source = function() end, is_personal_group = function() return false end,
			config = { forget_categories = function() end },
			packs = {
				committed = function() return w.old end, rescan = function() return w.new end,
				same = function() return w.same end, commit = function() return w.old end,
				route_in = function(gen, category)
					local route = gen.routes[category] or {}
					return route.path, route.section_sources
				end,
			},
		}
		w.old, w.new = { packs = {}, routes = {} }, { packs = {}, routes = {} }
		callback(Live, w, lines)
	end)
end

local function applied(Live, w, lines, expected, result)
	Live.init(w.deps)
	helpers.assert_eq(Live.apply(), result)
	local said = {}
	for _, line in ipairs(lines) do
		helpers.assert_eq(line[2], LOG)
		said[#said + 1] = line[1] .. " " .. line[3]
	end
	helpers.assert_eq(said, expected)
end

local START = "start Applying the new extension generation…"
local REFUSED = "error The new extension generation was refused; the previous packs stay registered."
local function done(removed, moved, loaded)
	return string.format("success Extension generation applied: %d group(s) unloaded, %d moved, %d loaded.",
		removed, moved, loaded)
end

helpers.describe("live extensions: the log of a change", function()
	helpers.it("says it was not initialized", function()
		with_live(function(Live, _, lines)
			helpers.assert_eq(Live.apply(), false)
			helpers.assert_eq(lines, { { "error", LOG, "The live extension applier ran before its initialization." } })
		end)
	end)

	helpers.it("says nothing changed", function()
		with_live(function(Live, w, lines)
			w.same = true
			applied(Live, w, lines,
				{ "info The extension packs on disk are the committed ones; nothing to apply." }, true)
		end)
	end)

	helpers.it("names the group that could not be unloaded", function()
		with_live(function(Live, w, lines)
			w.old.packs, w.groups = { group("a") }, { ["ext:a:w"] = true }
			w.refuse["ext:a:w"] = true
			applied(Live, w, lines,
				{ START, "error The removed extension group 'ext:a:w' could not be unloaded.", REFUSED }, false)
		end)
	end)

	helpers.it("names the group that could not move", function()
		with_live(function(Live, w, lines)
			w.new.packs, w.groups = { group("a") }, { ["ext:a:w"] = true }
			w.refuse["ext:a:w"] = true
			applied(Live, w, lines,
				{ START, "error Hotstring group 'ext:a:w' could not move to '/a/w'.", REFUSED }, false)
		end)
	end)

	for _, case in ipairs({ { "/a/w", true, "/a/w" }, { "ext:a:w", "throw", "broken" } }) do
		helpers.it("names a file left out: " .. case[3], function()
			with_live(function(Live, w, lines)
				w.new.packs = { group("a") }
				w.refuse[case[1]] = case[2]
				applied(Live, w, lines, { START,
					"error Hotstring file 'ext:a:w' could not be registered and is left out: " .. case[3] .. ".",
					done(0, 0, 0) }, true)
			end)
		end)
	end

	helpers.it("names a category it does not carry only when sections are bound into it", function()
		with_live(function(Live, w, lines)
			w.new.routes = { z = { section_sources = { { path = "/z", sections = { "s" } } } }, y = {} }
			applied(Live, w, lines, { START,
				"error An extension binds sections of 'z', a category this driver does not carry.",
				done(0, 0, 0) }, true)
		end)
	end)
end)

helpers.describe("live extensions: a refused initialization", function()
	local breaks = {
		function(d) d.keymap.load_toml = nil end, function(d) d.hotfiles = nil end,
		function(d) d.bundled_source = nil end, function(d) d.config = nil end,
		function(d) d.packs = nil end,
	}
	helpers.it("blames the caller, and refuses a second one", function()
		with_live(function(Live, w)
			local function blames(deps, fragment)
				local ok, message = pcall(function() Live.init(deps) end)
				helpers.assert_eq(ok, false)
				helpers.assert_contains(tostring(message), "test_live_extension_reports.lua:")
				helpers.assert_contains(tostring(message), fragment)
			end
			local whole = w.deps
			for _, break_one in ipairs(breaks) do
				local deps = { keymap = {} }
				for key, value in pairs(whole) do if key ~= "keymap" then deps[key] = value end end
				for key, value in pairs(whole.keymap) do deps.keymap[key] = value end
				break_one(deps)
				blames(deps, "extension_live")
			end
			Live.init(whole)
			blames(whole, "extension_live was already initialized")
		end)
	end)
end)
