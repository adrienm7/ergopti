--- tests/unit/dictionary/test_word_interpreted.lua

--- ==============================================================================
--- MODULE: The Word Engine, Interpreted
--- DESCRIPTION:
--- dictionary/engine/word_interpreted.lua over searchers of its own: a module
--- of the word engine reaches LuaJIT's interpreter with every function written
--- in it, any other module is left to the searchers, and it is applied once,
--- before the engine loads.
--- ==============================================================================

local helpers = require("tests.helpers")
-- LuaJIT alone has a compiler to turn off; plain Lua only has to load this file.
if type(jit) ~= "table" then return helpers end

local MODULE = "dictionary.engine.word_interpreted"

--- A fresh copy of the module, the jit.off calls it makes, and the searchers it is given.
--- @param found table The chunk each searcher finds, by module name.
--- @return table world { apply(), offs, searchers, restore() }
local function world(found)
	-- The engine the other files loaded is set aside: apply() refuses to come after it.
	local aside = {}
	for name, value in pairs(package.loaded) do
		if name:sub(1, #"dictionary.engine.words.") == "dictionary.engine.words." then aside[name] = value end
	end
	for name in pairs(aside) do package.loaded[name] = nil end
	package.loaded[MODULE] = nil
	local Interpreted = require(MODULE)
	package.loaded[MODULE] = nil
	local offs = {}
	local original = jit.off
	jit.off = function(...) offs[#offs + 1] = { ... } end
	local searchers = {
		function() return nil end,
		function(name) return found[name] or ("\n\tno module " .. name), "where " .. name end,
	}
	return {
		offs = offs,
		searchers = searchers,
		apply = function() Interpreted.apply(searchers) end,
		restore = function()
			jit.off = original
			for name, value in pairs(aside) do package.loaded[name] = value end
		end,
	}
end

helpers.describe("The word engine, interpreted", function()
	helpers.it("(word-interpreted) turns the compiler off for a module of the engine and what it holds", function()
		local chunk = function() end
		local w = world({ ["dictionary.engine.words.place"] = chunk })
		local ok, failure = pcall(function()
			w.apply()
			local loader, where = w.searchers[1]("dictionary.engine.words.place")
			helpers.assert_eq(loader, chunk)
			helpers.assert_eq(where, "where dictionary.engine.words.place")
			helpers.assert_eq(w.offs, { { chunk, true } })
		end)
		w.restore()
		assert(ok, failure)
	end)

	helpers.it("(word-interpreted) leaves any other module, and one no searcher finds, to the searchers", function()
		local w = world({ ["dictionary.engine.dictionary_layer"] = function() end })
		local ok, failure = pcall(function()
			w.apply()
			helpers.assert_eq(w.searchers[1]("dictionary.engine.dictionary_layer"), nil)
			helpers.assert_eq(w.searchers[1]("dictionary.engine.words.absent"), nil)
			helpers.assert_eq(#w.offs, 0)
		end)
		w.restore()
		assert(ok, failure)
	end)

	helpers.it("(word-interpreted) two copies applied to the same searchers ask each other once, not without end", function()
		local chunk = function() end
		local w = world({ ["dictionary.engine.words.place"] = chunk })
		local ok, failure = pcall(function()
			w.apply()
			-- A test that loads Main again loads a fresh copy too, which puts its searcher before the first one.
			package.loaded[MODULE] = nil
			require(MODULE).apply(w.searchers)
			package.loaded[MODULE] = nil
			helpers.assert_eq(#w.searchers, 4)
			helpers.assert_eq(w.searchers[1]("dictionary.engine.words.place"), chunk)
			helpers.assert_eq(w.searchers[2]("dictionary.engine.words.place"), chunk)
		end)
		w.restore()
		assert(ok, failure)
	end)

	helpers.it("(word-interpreted) refuses to be applied twice, or once a module of the engine is loaded", function()
		local w = world({})
		local ok, failure = pcall(function()
			w.apply()
			local twice = select(2, pcall(w.apply))
			assert(tostring(twice):find("applied twice", 1, true), tostring(twice))
			local late = world({})
			package.loaded["dictionary.engine.words.engine"] = {}
			local refused = select(2, pcall(late.apply))
			package.loaded["dictionary.engine.words.engine"] = nil
			late.restore()
			assert(tostring(refused):find("dictionary.engine.words.engine was loaded before", 1, true), tostring(refused))
		end)
		w.restore()
		assert(ok, failure)
	end)
end)

return helpers
