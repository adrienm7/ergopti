--- _shared/tests/lua/hotstrings/template_vectors_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Template Vectors Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/hotstrings/template_vectors.json through the
--- shared Lua template engine (_shared/hotstrings/engine/template/): every parse
--- vector must give its load-time verdict (valid, or the closed refusal reason
--- with its position and offending name) and every render vector its operation
--- list and counter commits, or its render refusal. The JavaScript port of the
--- personal hotstrings editor (tools/test/test-hotstring-template-vectors.cjs)
--- and the AutoHotkey port replay the same file, so the engines cannot drift.
--- The same cases run on macOS and Linux.
--- ==============================================================================

local M = {}

--- Reads and decodes a JSON file.
local function load_json(path)
	local Json = require("core.text.engine.json")
	local handle = assert(io.open(path, "rb"))
	local decoded = Json.decode(handle:read("*a"))
	handle:close()
	return decoded
end

--- The text of a provider value (a `repeat` spec expands).
local function value_of(raw)
	if type(raw) == "table" then return string.rep(raw["repeat"][1], raw["repeat"][2]) end
	return raw
end

--- The env of one render vector: the base merged with its overrides.
local function env_of(Template, base, overrides, os)
	local spec = {}
	for key, value in pairs(base) do spec[key] = value end
	for key, value in pairs(overrides or {}) do spec[key] = value end
	local values = {}
	for key, entry in pairs(base.values) do values[key] = entry end
	for key, entry in pairs((overrides or {}).values or {}) do values[key] = entry end
	local resolved = {}
	for key, entry in pairs(values) do
		resolved[key] = entry.value ~= nil and { value = value_of(entry.value) } or { reason = entry.reason }
	end
	local calls = 0
	return {
		os = os or spec.os, now = spec.now, timestamp = spec.timestamp, lang = spec.lang,
		provider = Template.values_provider(resolved),
		uuid = function() return spec.uuid end,
		random = function(low, high) return low + spec.random_offset % (high - low + 1) end,
		secure_random = function(low, high)
			-- `false` is a generator the system refuses.
			if type(spec.secure_step) ~= "number" then return nil end
			calls = calls + 1
			return low + spec.secure_step * calls % (high - low + 1)
		end,
		counter = function(name) return (spec.counters or {})[name] end,
	}
end

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
--- @param corpus_path string Absolute path of template_vectors.json.
--- @param registry_path string Absolute path of template_variables.json.
--- @param driver string The driver's name, for the case titles.
function M.register(helpers, corpus_path, registry_path, driver)
	local Template = require("hotstrings.engine.template")
	local corpus = load_json(corpus_path)
	local registry = load_json(registry_path)
	local engine = Template.new(registry)

	helpers.describe("hotstring template vectors (template-vectors)", function()
		helpers.it("(template-vectors) " .. driver .. " gives every parse vector its verdict", function()
			helpers.assert_true(#corpus.parse >= 60, "the corpus lists its parse vectors")
			for _, vector in ipairs(corpus.parse) do
				local result = engine.compile(vector.template, vector.os and { os = vector.os } or nil)
				if vector.ok then
					helpers.assert_true(result.ok, vector.name .. ": valid, got " .. tostring(result.reason))
				else
					helpers.assert_eq(result.ok, false, vector.name)
					helpers.assert_eq(result.reason, vector.reason, vector.name .. ": reason")
					helpers.assert_eq(result.pos, vector.pos, vector.name .. ": position")
					helpers.assert_eq(result.name, vector.name_hint, vector.name .. ": offending name")
				end
			end
		end)

		helpers.it("(template-vectors) " .. driver .. " renders every render vector to its operations", function()
			helpers.assert_true(#corpus.render >= 120, "the corpus lists its render vectors")
			for _, vector in ipairs(corpus.render) do
				local compiled = engine.compile(vector.template, vector.os and { os = vector.os } or nil)
				helpers.assert_true(compiled.ok, vector.name .. ": compiles, got " .. tostring(compiled.reason))
				local result = engine.render(compiled, env_of(Template, corpus.env, vector.env, vector.os))
				if vector.refusal then
					helpers.assert_eq(result.ok, false, vector.name .. ": refused")
					helpers.assert_eq(result.reason, vector.refusal, vector.name .. ": reason")
					helpers.assert_eq(result.name, vector.name_hint, vector.name .. ": offending name")
				else
					helpers.assert_true(result.ok, vector.name .. ": rendered, got " .. tostring(result.reason))
					helpers.assert_eq(#result.ops, #vector.ops, vector.name .. ": operation count")
					for index, expected in ipairs(vector.ops) do
						for field, value in pairs(expected) do
							helpers.assert_eq(result.ops[index][field], value, vector.name .. ": op " .. index .. " " .. field)
						end
						for field in pairs(result.ops[index]) do
							helpers.assert_true(expected[field] ~= nil, vector.name .. ": op " .. index .. " has extra " .. field)
						end
					end
					helpers.assert_eq(#result.commits, #vector.commits, vector.name .. ": commit count")
					for index, expected in ipairs(vector.commits) do
						helpers.assert_eq(result.commits[index].counter, expected.counter, vector.name .. ": commit counter")
						helpers.assert_eq(result.commits[index].value, expected.value, vector.name .. ": commit value")
					end
				end
			end
		end)

		helpers.it("(template-vectors) " .. driver .. " lists the provider calls a template needs", function()
			local compiled = engine.compile("{clipboard}{if:selection}{domain}{/if}{clipboard_history:2}{pi:iban}{key:a}")
			helpers.assert_true(compiled.ok, "compiles")
			local needs, acts = engine.requirements(compiled)
			local names = {}
			for _, need in ipairs(needs) do names[#names + 1] = need.name .. ":" .. tostring(need.argument) end
			helpers.assert_eq(table.concat(names, ","), "clipboard:nil,selection:nil,url:nil,clipboard_history:2,pi:iban", "first-use order")
			helpers.assert_true(acts, "a key press is an action")
			helpers.assert_eq(engine.is_secret(engine.compile("a{if:clipboard}{password|upper}{/if}")), true,
				"a password anywhere makes the template secret")
			helpers.assert_eq(engine.is_secret(compiled), false, "a template without a password is not secret")
			local _, plain_acts = engine.requirements(engine.compile("{clipboard} and {date}"))
			helpers.assert_eq(plain_acts, false, "text only does not act")
		end)

		helpers.it("(template-vectors) " .. driver .. " refuses an unprefetched provider and a malformed env", function()
			local compiled = engine.compile("{clipboard}")
			local result = engine.render(compiled, { os = "linux", provider = Template.values_provider({}) })
			helpers.assert_eq(result.reason, "provider_unavailable", "an unfetched value cancels")
			local ok = pcall(engine.render, compiled, { os = "linux" })
			helpers.assert_eq(ok, false, "an env without a provider is a bug, not a refusal")
		end)
	end)
end

return M
