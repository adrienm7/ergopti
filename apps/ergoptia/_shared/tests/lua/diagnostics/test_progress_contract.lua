--- _shared/tests/lua/diagnostics/test_progress_contract.lua

--- ==============================================================================
--- MODULE: Test Progress Contract
--- DESCRIPTION:
--- Replays _shared/tests/corpus/diagnostics/test_progress_vectors.json against
--- the shared progress line on both Lua drivers: the plan split, the time left
--- and the seconds shown, and the line built from the shared locale keys. The
--- Windows twin (windows/diagnostics/engine/test_progress.ahk) replays the same file.
--- ==============================================================================

return function(helpers, json, shared_root)
	local Progress = require("diagnostics.engine.test_progress")

	local file = assert(io.open(shared_root .. "/tests/corpus/diagnostics/test_progress_vectors.json", "rb"))
	local corpus = assert(json.decode(file:read("*a")))
	file:close()

	helpers.describe("test progress line (test-progress-left)", function()
		for _, vector in ipairs(corpus.even_plans) do
			helpers.it("splits " .. vector.id .. " into its planned steps (test-progress-left)", function()
				local plan = Progress.even_plan(vector.total_ms, vector.count)
				helpers.assert_eq(#plan, #vector.plan_ms)
				for index, step in ipairs(vector.plan_ms) do helpers.assert_eq(plan[index], step) end
			end)
		end
		for _, vector in ipairs(corpus.cases) do
			helpers.it("counts down " .. vector.id .. " (test-progress-left)", function()
				helpers.assert_eq(Progress.remaining_ms(vector.plan_ms, vector.done, vector.elapsed_ms), vector.remaining_ms)
				helpers.assert_eq(Progress.seconds_left(vector.plan_ms, vector.done, vector.elapsed_ms), vector.seconds)
			end)
		end
		for _, vector in ipairs(corpus.texts) do
			helpers.it("words " .. vector.id .. " with its locale key (test-progress-left)", function()
				local seen = nil
				local line = Progress.text(function(key)
					seen = key
					return "<{1}|{2}|{3}>"
				end, vector.plan_ms, vector.done, vector.elapsed_ms)
				helpers.assert_eq(seen, vector.key)
				local shown = {}
				for slot = 1, 3 do
					local value = vector.values[slot]
					shown[slot] = value ~= nil and string.format("%d", value) or ("{" .. slot .. "}")
				end
				local expected = "<" .. table.concat(shown, "|") .. ">"
				helpers.assert_eq(line, expected)
			end)
		end
		helpers.it("refuses an empty plan and a negative elapsed time (test-progress-left)", function()
			helpers.assert_eq(pcall(Progress.remaining_ms, {}, 0, 0), false)
			helpers.assert_eq(pcall(Progress.remaining_ms, { 1000 }, 0, -1), false)
			helpers.assert_eq(pcall(Progress.even_plan, 1000, 0), false)
		end)
	end)
end
