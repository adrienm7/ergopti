--- _shared/tests/lua/layouts/layers/layer_context_contract.lua

--- ==============================================================================
--- MODULE: Layer Loader Context Contract
--- DESCRIPTION:
--- The refusals of broken shipped data, the paths the loader reads, and what a
--- whole layer file answers around its bindings: version, unknown fields,
--- layers and sections, in a stable order.
--- ==============================================================================

local M = {}

local Fixture = require("tests.lua.layouts.layers.layer_fixture")

local PREFIX = "layouts.engine.layers.layers: "
local THIS_FILE = "layer_context_contract"
local DELETE = {}

--- @return table vocabulary The fixture's, with the value at a dotted path replaced.
local function vocabulary_with(path, value)
	local vocabulary = Fixture.vocabulary()
	local owner, name = vocabulary, path
	while name:find(".", 1, true) do
		local head, rest = name:match("^([^.]+)%.(.+)$")
		owner, name = owner[head], rest
	end
	if value == DELETE then value = nil end
	owner[name] = value
	return vocabulary
end

local function register_context(helpers, Layers)
	helpers.describe("layer context: broken shipped data raises", function()
		local rows = {
			{ "_meta", "x", "the layer vocabulary has no [_meta] table" },
			{ "_meta.platforms", DELETE, "the layer vocabulary has no [_meta].platforms" },
			{ "_meta.platforms", {}, "the layer vocabulary has no [_meta].platforms" },
			{ "_meta.modifier_order", "ctrl", "the layer vocabulary has no [_meta].modifier_order" },
			{ "_meta.modifier_order", {}, "the layer vocabulary has no [_meta].modifier_order" },
			{ "_meta.layers_schema_version", "7", "the layer vocabulary lacks layers_schema_version or user_file" },
			{ "_meta.user_file", DELETE, "the layer vocabulary lacks layers_schema_version or user_file" },
			{ "primary_modifier", DELETE, "the layer vocabulary has no [primary_modifier] table" },
			{ "call_handlers", "x", "the layer vocabulary has no [call_handlers] table" },
			{ "actions", DELETE, "the layer vocabulary has no [actions] table" },
			{ "source_kinds", "x", "the layer vocabulary's [source_kinds] is not a table" },
			{ "source_kinds.wheel", true, "the layer vocabulary's [source_kinds.wheel] has no platforms list" },
			{ "source_kinds.wheel.platforms", DELETE, "the layer vocabulary's [source_kinds.wheel] has no platforms list" },
		}
		for _, path in ipairs({ "parameters", "parameters.repeat_count", "parameters.repeat_count.min",
			"parameters.repeat_count.max", "parameters.repeat_count.platforms" }) do
			rows[#rows + 1] = { path, DELETE, "the layer vocabulary has no usable [parameters.repeat_count]" }
		end
		for i, row in ipairs(rows) do
			helpers.it(i .. ": " .. row[1] .. " → " .. row[3], function()
				Fixture.assert_blames(helpers, function()
					local ctx = Layers.new_context(Fixture.registry(), vocabulary_with(row[1], row[2]))
					return ctx
				end, THIS_FILE, PREFIX .. row[3])
			end)
		end
		for name, pair in pairs({
			["a registry that is no table"] = { false, Fixture.vocabulary(), "the physical-key registry has no keys table" },
			["a registry without keys"] = { {}, Fixture.vocabulary(), "the physical-key registry has no keys table" },
			["a vocabulary that is no table"] = { Fixture.registry(), false, "the layer vocabulary has no [_meta] table" },
		}) do
			helpers.it(name, function()
				Fixture.assert_blames(helpers, function()
					local ctx = Layers.new_context(pair[1], pair[2])
					return ctx
				end, THIS_FILE, PREFIX .. pair[3])
			end)
		end

		helpers.it("keeps the data it was given, and needs no source_kinds", function()
			local registry, vocabulary = Fixture.registry(), vocabulary_with("source_kinds", DELETE)
			local ctx = Layers.new_context(registry, vocabulary)
			helpers.assert_true(rawequal(ctx.registry, registry) and rawequal(ctx.vocabulary, vocabulary))
			helpers.assert_eq(ctx.platforms, { "windows", "macos", "linux" })
			local result = Fixture.load_nav(Layers, "linux", { all = { WheelUp = "once" } }, ctx)
			helpers.assert_eq({ result.ok, result.written }, { true, { nav = { WheelUp = "once" } } })
		end)
	end)
end

local function register_paths(helpers, Layers)
	helpers.describe("layer context: files read", function()
		--- @return table opts Ports of load_context() recording what they were asked.
		local function ports(toml_answer)
			local asked = {}
			return {
				shared_root = "/opt/shared//", asked = asked,
				read_file = function(path) asked[#asked + 1] = path; return "text of " .. path end,
				json_decode = function(text) asked.json = text; return Fixture.registry() end,
				toml_decode = function(text) asked.toml = text; return toml_answer end,
			}
		end
		helpers.it("decodes the registry as JSON and the vocabulary as TOML", function()
			local opts = ports(Fixture.vocabulary())
			local ctx, asked = Layers.load_context(opts), opts.asked
			local registry_path = "/opt/shared/layouts/data/keycodes/physical_keys.json"
			local vocabulary_path = "/opt/shared/layouts/data/layer_actions.toml"
			helpers.assert_eq(asked, { registry_path, vocabulary_path,
				json = "text of " .. registry_path, toml = "text of " .. vocabulary_path })
			helpers.assert_eq(ctx, { registry = Fixture.registry(), vocabulary = Fixture.vocabulary(),
				platforms = { "windows", "macos", "linux" } })
		end)
		helpers.it("refuses a vocabulary that is not TOML", function()
			Fixture.assert_blames(helpers, function() local ctx = Layers.load_context(ports(nil)); return ctx end, THIS_FILE,
				PREFIX .. "layer_actions.toml does not decode as TOML")
		end)

		helpers.it("loads the user's file from the configuration folder and names its path", function()
			local asked
			local result = Layers.load_user_file({
				config_dir = "/home/me/config/", os = "macos", ctx = Fixture.context(Layers),
				read_file = function(path) asked = path; return "a = 1" end,
				toml_decode = Fixture.decoder({ _meta = { schema_version = 7 }, layers = { nav = { all = { KeyA = "once" } } } }),
			})
			helpers.assert_eq(asked, "/home/me/config/mine.toml")
			helpers.assert_eq({ result.ok, result.path, result.written },
				{ true, "/home/me/config/mine.toml", { nav = { KeyA = "once" } } })
		end)
		helpers.it("answers an unreadable user file with one error and its cause", function()
			local result = Layers.load_user_file({
				config_dir = "/home/me/config", os = "macos", ctx = Fixture.context(Layers),
				read_file = function() error("permission denied", 0) end, toml_decode = Fixture.decoder({}),
			})
			helpers.assert_eq(result, { ok = false, layers = {}, written = {}, path = "/home/me/config/mine.toml",
				errors = { { code = "file_unreadable", detail = "permission denied" } } })
		end)
	end)
end

--- Loads the decoded document `doc` on Linux.
local function load_document(Layers, doc)
	return Layers.load("a = 1", "linux", Fixture.context(Layers), Fixture.decoder(doc))
end

local function register_rejections(helpers, Layers)
	helpers.describe("layer file: what rejects the whole file", function()
		local valid = { nav = { all = { KeyA = "once" } } }
		local rows = {
			{ "no decoded table", nil, { code = "toml_invalid", detail = "the file is not valid TOML" } },
			{ "no _meta", { layers = valid }, { code = "schema_version_missing", detail = "[_meta].schema_version is required" } },
			{ "a _meta value", { _meta = 7, layers = valid }, { code = "schema_version_missing", detail = "[_meta].schema_version is required" } },
			{ "no version", { _meta = {}, layers = valid }, { code = "schema_version_missing", detail = "[_meta].schema_version is required" } },
			{ "another version", { _meta = { schema_version = 8 }, layers = valid },
				{ code = "schema_version_unsupported", detail = "schema_version 8 is not 7" } },
			{ "layers as a value", { _meta = { schema_version = 7 }, layers = false },
				{ code = "invalid_value_type", key = "layers", detail = '"layers" must be a table' } },
		}
		for _, row in ipairs(rows) do
			helpers.it(row[1], function()
				helpers.assert_eq(load_document(Layers, row[2]), { ok = false, layers = {}, written = {}, errors = { row[3] } })
			end)
		end
		helpers.it("a decoder that raises, with its message", function()
			-- A structured error is a table too: it must not be read as the document.
			local structured = setmetatable({ layers = {} }, { __tostring = function() return "line 9" end })
			for _, raised in ipairs({ "line 9", structured }) do
				local result = Layers.load("a = 1", "linux", Fixture.context(Layers), function() error(raised, 0) end)
				helpers.assert_eq(result, { ok = false, layers = {}, written = {},
					errors = { { code = "toml_invalid", detail = "line 9" } } })
			end
		end)
		helpers.it("a caller's mistake raises instead", function()
			local ctx = Fixture.context(Layers)
			Fixture.assert_blames(helpers, function()
				local result = Layers.load("a = 1", "beos", ctx, Fixture.decoder({}))
				return result
			end, THIS_FILE, PREFIX .. "unknown OS beos")
			Fixture.assert_blames(helpers, function()
				local result = Layers.load(false, "linux", ctx, Fixture.decoder({}))
				return result
			end, THIS_FILE, PREFIX .. "the layer file text must be a string, or nil when the file is absent, not a boolean")
		end)
	end)
end

local function register_reports(helpers, Layers)
	local function load(doc) return load_document(Layers, doc) end
	helpers.describe("layer file: what it reports and loads around", function()
		helpers.it("an absent file, an empty one and a version alone are no layer", function()
			local empty = { ok = true, errors = {}, layers = {}, written = {} }
			helpers.assert_eq(Layers.load(nil, "linux", Fixture.context(Layers), Fixture.decoder(nil)), empty)
			helpers.assert_eq(load({}), empty)
			helpers.assert_eq(load({ _meta = { schema_version = 7 } }), empty)
		end)
		helpers.it("each unknown field, layer id, layer and section, sorted, beside the valid layer", function()
			local result = load({
				_meta = { schema_version = 7, note = 1, author = "me" }, zeta = 1, alpha = 2,
				layers = { nav = { all = { KeyA = "once", KeyZ = "once", KeyY = "once" }, beos = {}, linux = "x", amiga = {} },
					flat = "x", ["Not snake"] = {}, spare = {} },
			})
			local sections = " is not one of all, windows, macos, linux"
			helpers.assert_eq(result.errors, {
				{ code = "unknown_field", section = "_meta", key = "author", detail = "[_meta].author is not a field" },
				{ code = "unknown_field", section = "_meta", key = "note", detail = "[_meta].note is not a field" },
				{ code = "unknown_field", key = "alpha", detail = 'top-level "alpha" is not a field' },
				{ code = "unknown_field", key = "zeta", detail = 'top-level "zeta" is not a field' },
				{ code = "invalid_layer_id", layer = "Not snake", detail = 'layer id "Not snake" must be snake_case' },
				{ code = "invalid_value_type", layer = "flat", detail = "a layer must be a table" },
				{ code = "unknown_key", layer = "nav", section = "all", key = "KeyY", detail = '"KeyY" is not in the physical-key registry' },
				{ code = "unknown_key", layer = "nav", section = "all", key = "KeyZ", detail = '"KeyZ" is not in the physical-key registry' },
				{ code = "unknown_layer_section", layer = "nav", section = "amiga", detail = '"amiga"' .. sections },
				{ code = "unknown_layer_section", layer = "nav", section = "beos", detail = '"beos"' .. sections },
				{ code = "invalid_value_type", layer = "nav", section = "linux", detail = "a layer section must be a table" },
			})
			helpers.assert_eq({ result.ok, result.written }, { false, { nav = { KeyA = "once" }, spare = {} } })
			helpers.assert_eq(result.layers.spare, {})
		end)
		helpers.it("a layer id that is a number", function()
			helpers.assert_eq(load({ _meta = { schema_version = 7 }, layers = { { all = {} } } }).errors,
				{ { code = "invalid_layer_id", layer = "1", detail = 'layer id "1" must be snake_case' } })
		end)
		helpers.it("an all section that is a value leaves the system's own section", function()
			local result = Fixture.load_nav(Layers, "linux", { all = "once", linux = { KeyA = "once" } })
			helpers.assert_eq(result.errors, { { code = "invalid_value_type", layer = "nav", section = "all",
				detail = "a layer section must be a table" } })
			helpers.assert_eq(result.written, { nav = { KeyA = "once" } })
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	local Layers = require("layouts.engine.layers.layers")
	register_context(helpers, Layers)
	register_paths(helpers, Layers)
	register_rejections(helpers, Layers)
	register_reports(helpers, Layers)
end

return M
