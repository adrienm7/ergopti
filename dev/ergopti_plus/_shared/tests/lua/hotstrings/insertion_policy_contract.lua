--- _shared/tests/lua/hotstrings/insertion_policy_contract.lua

--- ==============================================================================
--- MODULE: Insertion Policy Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/hotstrings/insertion_policy_vectors.json through
--- `hotstrings.engine.matcher.insertion_policy` and the shipped data on macOS and
--- Linux: every vector of the three systems, so a rule that only another driver
--- reads still fails here. The driver's own suites tie its output path to the plan.
--- ==============================================================================

--- Writes one step the way the corpus spells it.
local function spell(step)
	if step.line_break then return "break:" .. step.line_break end
	if step.key then return "key:" .. step.key.id end
	return step.route .. ":" .. step.text
end

local function spell_all(steps)
	local out = {}
	for index, step in ipairs(steps) do out[index] = spell(step) end
	return table.concat(out, " | ")
end

-- The vector count the contract was written for: a lost vector must not pass unseen.
local VECTOR_COUNT = 116

--- Decodes one shared JSON file.
local function shared_json(relative)
	local file = assert(io.open(require("core.fs.engine.paths").shared(relative), "rb"))
	local decoded = assert(require("core.text.engine.json").decode(file:read("*a")))
	file:close()
	return decoded
end

--- @param helpers table Driver test helpers.
return function(helpers)
	local corpus = shared_json("tests/corpus/hotstrings/insertion_policy_vectors.json")
	local vocabulary = shared_json("shortcuts/data/actions/send_keys.json")
	local Policy = require("hotstrings.engine.matcher.insertion_policy")
	local SendInput = require("platform.input.send_input")
	assert(#corpus.vectors == VECTOR_COUNT,
		"insertion_policy_vectors.json holds " .. #corpus.vectors .. " vectors, the contract expects " .. VECTOR_COUNT)

	helpers.describe("shared insertion policy vectors", function()
		for _, vector in ipairs(corpus.vectors) do
			helpers.it(vector.id, function()
				local parts = Policy.parts(SendInput.parse_output(vector.output, vocabulary).tokens)
				local typable = vector.untypable and function() return false end or nil
				local steps = Policy.shipped(vector.platform).plan(vector.app, parts, typable)
				helpers.assert_eq(spell_all(steps), table.concat(vector.steps, " | "), "steps")
				local first_paste
				for _, step in ipairs(steps) do
					if step.route == Policy.PASTE and not first_paste then first_paste = step end
				end
				helpers.assert_eq(first_paste ~= nil, vector.typed ~= nil, "a paste names its typed steps")
				if first_paste then
					helpers.assert_eq(spell_all(first_paste.typed), table.concat(vector.typed, " | "), "typed steps")
				end
			end)
		end
	end)

	helpers.describe("insertion policy safety", function()
		helpers.it("never presses a bare Enter in an application where Enter sends", function()
			for _, platform in ipairs({ "windows", "macos", "linux" }) do
				for _, host in ipairs(require("hotstrings.engine.matcher.insertion_policy_data").hosts) do
					if host.line_breaks == "soft" then
						for _, identity in ipairs(host[platform]) do
							local steps = Policy.shipped(platform).plan(identity,
								{ { line_break = true }, { text = "a" }, { line_break = true }, { key = { id = "tab" } }, { line_break = true } })
							for _, step in ipairs(steps) do
								helpers.assert_true(step.line_break ~= "enter", identity .. " would send")
								for _, typed in ipairs(step.typed or {}) do
									helpers.assert_true(typed.line_break ~= "enter", identity .. " would send without a clipboard")
								end
							end
						end
					end
				end
			end
		end)
		helpers.it("leaves a transformed text to the driver where a line break runs a command", function()
			-- A terminal: only an output the user wrote presses Enter.
			local terminal = { id = "terminal", line_breaks = "enter" }
			helpers.assert_eq(Policy.plan_text(Policy.PLAIN_RULE, "ls\nrm x"), nil, "a line feed")
			helpers.assert_eq(Policy.plan_text(setmetatable(terminal, { __index = Policy.PLAIN_RULE }), "ls\r"), nil, "a return")
			helpers.assert_eq(spell_all(Policy.plan_text(Policy.PLAIN_RULE, "ls")), "type:ls", "a single line")
		end)
		helpers.it("refuses an unknown platform and a malformed document", function()
			local data = require("hotstrings.engine.matcher.insertion_policy_data")
			helpers.assert_true(not pcall(Policy.new, data, "beos"), "platform")
			helpers.assert_true(not pcall(Policy.new, { default = {}, hosts = {} }, "linux"), "document")
			local _, reason = pcall(Policy.new, { hosts = {} }, "linux")
			helpers.assert_true(tostring(reason):find("no default or no hosts", 1, true) ~= nil, tostring(reason))
			helpers.assert_true(not pcall(Policy.plan, Policy.shipped("linux").rule("x"), { {} }), "part")
		end)
	end)
end
