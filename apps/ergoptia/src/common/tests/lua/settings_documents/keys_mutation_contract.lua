--- common/tests/lua/settings_documents/keys_mutation_contract.lua

--- ==============================================================================
--- MODULE: Config-Key Constants Contract
--- DESCRIPTION:
--- Rebuilds the three constant tables from the files that own the names (the
--- configuration schema, the menu manifest and the extra paths) and compares
--- them with the generated Lua module, so a constant that is missing, extra or
--- spelt differently from the key it stands for is named. Also checks that a
--- misspelt constant and a write raise at the line that made them.
--- ==============================================================================

local ConfigKeys = require("settings._generated.keys")
local Json = require("core.text.engine.json")
local NativePath = require("core.fs.engine.native_path")
local source = debug.getinfo(1, "S").source:gsub("^@", "")
local shared = source
for _ = 1, 4 do shared = assert(NativePath.dirname(shared), "the shared tree encloses this contract") end

-- Menu rows a dispatcher routes by id.
local DISPATCHED = { command = true, check = true, toggle = true, choice = true }

local function decoded(relative)
	local handle = assert(io.open(shared .. "/" .. relative, "rb"))
	local text = assert(handle:read("*a"))
	handle:close()
	return assert(Json.decode(text))
end

--- Every property path the schema declares, sections included.
local function collect_schema(schema, add)
	local function walk(node, path)
		while type(node) == "table" and type(node["$ref"]) == "string" do
			node = assert(schema["$defs"][node["$ref"]:match("^#/%$defs/(.+)$")], "unresolved schema reference")
		end
		if path then add(path) end
		for name, child in pairs(type(node) == "table" and node.properties or {}) do
			walk(child, path and (path .. "." .. name) or name)
		end
	end
	walk(schema, nil)
end

--- Every configuration path and dispatched command id the menu names.
local function collect_menu(node, add_path, commands)
	if type(node) ~= "table" then return end
	if type(node.path) == "string" then add_path(node.path) end
	if type(node.id) == "string" and DISPATCHED[node.type] then commands[node.id] = true end
	for name, child in pairs(node) do
		if type(name) ~= "string" or name:sub(1, 1) ~= "_" then collect_menu(child, add_path, commands) end
	end
end

--- Every declared key, path segment and dispatched command id.
local function declared_names()
	local keys, leaves, commands = {}, {}, {}
	local function add(path)
		local ancestor = nil
		for segment in path:gmatch("[^.]+") do
			ancestor = ancestor and (ancestor .. "." .. segment) or segment
			keys[ancestor], leaves[segment] = true, true
		end
	end
	collect_schema(decoded("settings/data/config_schema/config.schema.json"), add)
	collect_menu(decoded("menu/_generated/menu_manifest.json"), add, commands)
	for _, path in ipairs(decoded("settings/data/config_schema/config_key_extras.json").paths) do add(path) end
	return keys, leaves, commands
end

local function constants_of(names)
	local constants = {}
	for name in pairs(names) do constants[(name:gsub("%.", "_")):upper()] = name end
	return constants
end

--- The entries of one table that differ from the owning files.
local function differences(actual, expected)
	local found = {}
	for name, value in pairs(expected) do
		if rawget(actual, name) ~= value then
			found[#found + 1] = name .. " is " .. tostring(rawget(actual, name)) .. ", not " .. value
		end
	end
	for name in pairs(actual) do
		if expected[name] == nil then found[#found + 1] = name .. " stands for no declared name" end
	end
	table.sort(found)
	return found
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
return function(helpers)
	--- The text of an error raised at a line of this contract.
	local function raised_here(action)
		local message = tostring(helpers.assert_throws(action))
		local text = message:match("keys_mutation_contract%.lua:%d+: (.*)$")
		helpers.assert_not_nil(text, "the error names the caller: " .. message)
		return text
	end

	helpers.describe("config keys: generated constants match their owners", function()
		local keys, leaves, commands = declared_names()
		assert(next(keys) and next(commands), "the owning files name keys and commands")

		for label, names in pairs({ KEY = keys, LEAF = leaves, COMMAND = commands }) do
			helpers.it("holds exactly the declared names in " .. label, function()
				helpers.assert_eq(differences(ConfigKeys[label], constants_of(names)), {})
			end)

			helpers.it("refuses a misspelt name and any write in " .. label .. ", at the caller", function()
				helpers.assert_eq(raised_here(function() local value = ConfigKeys[label].NOT_DECLARED; return value end),
					"config_keys." .. label .. " has no constant NOT_DECLARED")
				helpers.assert_eq(raised_here(function() local value = ConfigKeys[label][false]; return value end),
					"config_keys." .. label .. " has no constant false")
				helpers.assert_eq(raised_here(function() ConfigKeys[label].EXTRA = "extra" end),
					"config_keys." .. label .. " is read-only (EXTRA)")
				helpers.assert_eq(raised_here(function() ConfigKeys[label][true] = "extra" end),
					"config_keys." .. label .. " is read-only (true)")
				helpers.assert_nil(rawget(ConfigKeys[label], "EXTRA"))
			end)
		end
	end)
end
