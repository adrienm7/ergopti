--- tests/unit/shortcuts/manager/catalogue_double.lua

--- ==============================================================================
--- MODULE: Wrap Catalogue Double
--- DESCRIPTION:
--- Serves a chosen wrap-symbol catalogue to a freshly loaded manager, through a
--- copy of the shared path resolver and of the writer's classified read.
--- ==============================================================================

local Writers = require("tests.unit.shortcuts.manager.writer_double")

local M = {}

local PATHS = "core.fs.engine.paths"
local CATALOGUE = "keyboard/data/wrap_symbols/wrap_symbols.json"

M.CATALOGUE_PATH = "/fixture/wrap_symbols.json"

M.PAIRS = [[{"groups":[
{"i18n":"group.one","default_enabled":true,"pairs":[
{"left":"A","right":"B","show_codepoint":true},
{"left":"","right":"x"},{"left":"y","right":""},{"left":2,"right":"z"},{"left":"z","right":3},"text",
{"left":"(","right":")"}]},
{"i18n":5,"pairs":[{"left":"[","right":"]"}]},
{"default_enabled":false}]}]]

--- A prepare hook: world.catalogue (content) and world.catalogue_status answer
--- the catalogue read; world.catalogue_path is where it is said to be.
function M.prepare(world)
	Writers.prepare(world)
	world.catalogue, world.catalogue_status = M.PAIRS, "ok"
	world.catalogue_path = M.CATALOGUE_PATH
	world.on_read = function(path)
		if path == M.CATALOGUE_PATH then return world.catalogue, world.catalogue_status end
	end
	local real = require(PATHS)
	local double = {}
	for name, value in pairs(real) do double[name] = value end
	double.shared = function(relative, ...)
		if relative == CATALOGUE then return world.catalogue_path end
		return real.shared(relative, ...)
	end
	world.paths = double
	package.loaded[PATHS] = double
end

return M
