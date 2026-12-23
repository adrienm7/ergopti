--- tests/support/nav_layer_fixture.lua

--- ==============================================================================
--- MODULE: Explicit Recommended Navigation Fixture
--- DESCRIPTION:
--- Tests of recommended navigation import the shared preset explicitly. The
--- production engine never substitutes that preset for an absent user file.
--- ==============================================================================

local M = {}
local Layers = require("layouts.engine.layers.layers")
local Toml = require("core.text.engine.toml_codec")
local Files = require("layouts.engine.layers.editor")
local shared = require("tests.helpers").driver_root() .. "/../_shared"

--- Resolves and compiles the recommended keyboard layer for an engine fixture.
--- @return table layer Native evdev chord bindings.
function M.recommended()
	local ctx = Layers.load_context({ shared_root = shared, json_decode = require("core.text.engine.json").decode,
		toml_decode = Toml.decode, read_file = Files.read_shipped })
	local preset = Layers.load(Files.read_shipped(shared .. "/layouts/data/layers.recommended.toml"), "linux", ctx, Toml.decode)
	assert(preset.ok, "the recommended navigation fixture must load without errors")
	return require("keyboard.engine.layers.nav_layer").compile(preset.layers.nav, ctx.registry)
end

--- Imports the shared preset into an isolated manager configuration folder.
--- @param dir string The folder owned by the calling test.
--- @param bindings string|nil Lines the user's own file adds to the layer.
function M.write(dir, bindings)
	local text, added = Files.read_shipped(shared .. "/layouts/data/layers.recommended.toml")
	if bindings then
		text, added = text:gsub("%[layers%.nav%.all%]\n", "%0" .. bindings:gsub("%%", "%%%%") .. "\n")
		assert(added == 1, "the preset has one section for every system")
	end
	local file = assert(io.open(dir .. "/layers.toml", "wb"))
	file:write(text)
	file:close()
end

return M
