--- _shared/tests/lua/apps/program_parameter_contract.lua

--- Replays the literal vectors of the « run a program » parameter: which stored
--- values name an executable and its arguments, in each path syntax. A stored
--- action travels between computers, so both Lua drivers judge every syntax.
--- @param helpers table The driver's test helpers.
--- @param vectors_path string Path of action_parameters/program_vectors.json.
return function(helpers, vectors_path)
	local Json = require("core.text.engine.json")
	local Program = require("settings.engine.program_parameter")
	local file = assert(io.open(vectors_path, "rb"))
	local corpus = assert(Json.decode_lossless(file:read("*a")))
	file:close()

	helpers.describe("private program lossless shared parameter corpus", function()
		helpers.it("checks every executable syntax against independently declared literal vectors", function()
			local count = 0
			for _, vector in ipairs(corpus.cases) do
				for _, syntax in ipairs(vector.syntaxes) do
					local label = vector.id .. "/" .. syntax
					local actual = Program.parse(vector.value, syntax)
					if Json.is_null(vector.expected) then
						helpers.assert_eq(actual, nil, label)
					else
						helpers.assert_not_nil(actual, label)
						helpers.assert_eq(actual.executable, vector.expected.executable, label)
						helpers.assert_eq(actual.arguments, vector.expected.arguments, label)
					end
					count = count + 1
				end
			end
			helpers.assert_eq(count, 42, "the whole independent cross-syntax vector census executes")
		end)
	end)
end
