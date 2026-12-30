--- _shared/tests/lua/hotstrings/template/template_results_contract.lua

--- ==============================================================================
--- MODULE: Hotstring Template Results Contract
--- DESCRIPTION:
--- Replays template_results_vectors.json through the shared Lua engine for the macOS and
--- Linux suites: which entries with several results load, what a draw takes after
--- the last one, and what the list shows of a result before it is chosen.
--- ==============================================================================

local M = {}

--- Registers the contract cases.
--- @param helpers table The driver's test helpers.
--- @param corpus_path string Absolute path of template_results_vectors.json.
--- @param registry_path string Absolute path of template_variables.json.
--- @param driver string The driver's name, for the case titles.
function M.register(helpers, corpus_path, registry_path, driver)
	local Entry = require("hotstrings.engine.template.entry")
	local Results = require("hotstrings.engine.template.results")
	local Template = require("hotstrings.engine.template")
	local engine = Entry.load_engine(registry_path, require("core.fs.engine.file_head").read)
	local handle = assert(io.open(corpus_path, "rb"))
	local corpus = require("core.text.engine.json").decode(handle:read("*a"))
	handle:close()

	helpers.describe("hotstring template results (template-results)", function()
		helpers.it("(template-results) " .. driver .. " admits an entry with several results or says why not", function()
			helpers.assert_true(#corpus.admit >= 15, "the corpus lists its entries")
			for _, vector in ipairs(corpus.admit) do
				local admitted, refusal = Entry.admit(engine, vector.entry, { os = "linux", executor = true })
				if vector.reason then
					helpers.assert_nil(admitted, vector.name .. ": refused")
					for field, expected in pairs({ reason = vector.reason, pos = vector.pos or false,
						name = vector.name_hint or false, result = vector.result or false }) do
						helpers.assert_eq(refusal[field] or false, expected, vector.name .. ": " .. field)
					end
				else
					helpers.assert_true(admitted ~= nil, vector.name .. ": " .. tostring(refusal and refusal.reason))
					helpers.assert_eq(#admitted.template.results, vector.count, vector.name .. ": results")
					helpers.assert_eq(admitted.template.pick, vector.pick, vector.name .. ": pick")
					helpers.assert_eq(engine.is_secret(admitted.template), vector.secret == true, vector.name .. ": secret")
				end
			end
		end)

		helpers.it("(template-results) " .. driver .. " never draws the same result twice in a row", function()
			helpers.assert_true(#corpus.draw >= 10, "the corpus lists its draws")
			for index, vector in ipairs(corpus.draw) do
				local drawn = Results.draw(vector.count, vector.last,
					function(low, high) return low + vector.offset % (high - low + 1) end)
				helpers.assert_eq(drawn, vector.index, "draw " .. index)
			end
		end)

		helpers.it("(template-results) " .. driver .. " previews a result without reading what it must not", function()
			helpers.assert_true(#corpus.preview >= 6, "the corpus lists its previews")
			local function forbidden(what) return function() error("a preview must not ask for " .. what, 0) end end
			for _, vector in ipairs(corpus.preview) do
				local compiled = engine.compile(vector.template, { os = "linux" })
				for _, need in ipairs(engine.preview_requirements(compiled)) do
					helpers.assert_true(need.name == "clipboard" or need.name == "app", vector.name .. ": reads " .. need.name)
				end
				local text, reason = engine.preview(compiled, {
					os = "linux", lang = "en", now = { year = 2026, month = 12, day = 1, hour = 9, min = 5, sec = 7 },
					timestamp = 1796115907,
					provider = Template.values_provider({ ["clipboard:"] = { value = "clip" }, ["app:"] = { value = "" } }),
					random = forbidden("a random number"), secure_random = forbidden("a password"),
					uuid = forbidden("an identifier"), counter = forbidden("a counter"),
				})
				helpers.assert_eq(text, vector.text, vector.name .. ": text")
				helpers.assert_eq(reason, vector.reason, vector.name .. ": reason")
			end
		end)

		helpers.it("(template-results) " .. driver .. " names the draw of a whole output", function()
			local drawn = engine.compile("{random:#Mes signatures}").draw
			helpers.assert_eq(drawn.from, "random")
			helpers.assert_eq(drawn.category, "Mes signatures")
			helpers.assert_nil(engine.compile("{random:1-6}").draw, "a number is no draw")
		end)
	end)
end

return M
