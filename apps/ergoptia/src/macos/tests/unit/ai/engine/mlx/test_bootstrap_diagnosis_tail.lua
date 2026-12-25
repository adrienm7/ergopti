--- tests/unit/ai/engine/mlx/test_bootstrap_diagnosis_tail.lua

--- ==============================================================================
--- MODULE: MLX Bootstrap Diagnosis Output Tail
--- DESCRIPTION:
--- The tail is the only evidence left of a failed installation. It must join the
--- lines a read cut, drop terminal decoration and progress, stay bounded, and
--- never splice one stream into the other.
--- ==============================================================================

local helpers = require("tests.helpers")
local Diagnosis = require("ai.engine.local_servers.mlx_bootstrap_diagnosis")

--- Pushes one finished chunk and returns the kept lines.
local function lines_of(chunk, options)
	local tail = Diagnosis.new_tail(options)
	tail.push(chunk)
	return tail.lines()
end

helpers.describe("MLX diagnosis tail: lines", function()
	helpers.it("joins a line cut across chunks and shows the unfinished one", function()
		local tail = Diagnosis.new_tail()
		tail.push("Resol")
		helpers.assert_eq(tail.lines(), { "Resol" })
		tail.push("ved 4 wheels\nerror: no")
		helpers.assert_eq(tail.lines(), { "Resolved 4 wheels", "error: no" })
		tail.push(" space\n")
		helpers.assert_eq(tail.lines(), { "Resolved 4 wheels", "error: no space" })
	end)

	helpers.it("keeps every line of one chunk and drops the blank ones", function()
		helpers.assert_eq(lines_of("one\n\n  \t\ntwo\nthree\n"), { "one", "two", "three" })
	end)

	helpers.it("ignores chunks that hold no text", function()
		local tail = Diagnosis.new_tail()
		for _, chunk in ipairs({ false, 7, {}, "" }) do tail.push(chunk) end
		tail.push(nil)
		helpers.assert_eq(tail.lines(), {})
	end)

	helpers.it("keeps the partial lines of the streams apart, in a fixed order", function()
		local tail = Diagnosis.new_tail()
		tail.push("err", "stderr")
		tail.push("out", "stdout")
		tail.push("plain")
		helpers.assert_eq(tail.lines(), { "plain", "out", "err" })
		tail.push("or\n", "stderr")
		helpers.assert_eq(tail.lines(), { "error", "plain", "out" })
	end)

	helpers.it("treats a chunk without a stream name as the default stream", function()
		local tail = Diagnosis.new_tail()
		tail.push("a")
		tail.push("b\n", "out")
		helpers.assert_eq(tail.lines(), { "ab" })
	end)

	helpers.it("returns a copy that the caller may change", function()
		local tail = Diagnosis.new_tail()
		tail.push("one\n")
		tail.lines()[1] = "changed"
		helpers.assert_eq(tail.lines(), { "one" })
	end)
end)

helpers.describe("MLX diagnosis tail: terminal output", function()
	helpers.it("removes colors, cursor moves and window titles", function()
		helpers.assert_eq(lines_of("\27[1;31merror\27[0m: \27[?25lno\27[2K wheel\n"), { "error: no wheel" })
		helpers.assert_eq(lines_of("\27]0;uv pip\7done \27]2;x\7twice\n"), { "done twice" })
	end)

	helpers.it("keeps only the last state of a progress line", function()
		helpers.assert_eq(lines_of("10 %\r50 %\r100 %\r\n"), { "100 %" })
		helpers.assert_eq(lines_of("10 %\r50 %"), { "50 %" })
	end)

	helpers.it("trims the ends of a line and not its middle", function()
		helpers.assert_eq(lines_of("  a  b\t\n"), { "a  b" })
	end)

	helpers.it("cuts a line only past 400 characters", function()
		helpers.assert_eq(lines_of(("x"):rep(400) .. "\n"), { ("x"):rep(400) })
		helpers.assert_eq(lines_of(("x"):rep(400) .. "yz\n"), { ("x"):rep(400) .. "…" })
	end)
end)

helpers.describe("MLX diagnosis tail: options", function()
	--- Numbers the lines of one output.
	local function numbered(count)
		local lines = {}
		for index = 1, count do lines[index] = "line " .. index end
		return lines
	end

	helpers.it("keeps the last 80 lines by default", function()
		helpers.assert_eq(#lines_of(table.concat(numbered(80), "\n") .. "\n"), 80)
		local kept = lines_of(table.concat(numbered(83), "\n") .. "\n")
		helpers.assert_eq(#kept, 80)
		helpers.assert_eq(kept[1], "line 4")
		helpers.assert_eq(kept[80], "line 83")
	end)

	helpers.it("keeps the asked number of lines", function()
		helpers.assert_eq(lines_of("a\nb\nc\n", { max_lines = 2 }), { "b", "c" })
		helpers.assert_eq(#lines_of(table.concat(numbered(83), "\n") .. "\n", { max_lines = "many" }), 80)
	end)

	helpers.it("drops the installer's own markers, finished or not", function()
		local options = { markers = { ["[STAGE] venv"] = true } }
		helpers.assert_eq(lines_of("[STAGE] venv\nerror\n[STAGE] venv", options), { "error" })
		helpers.assert_eq(lines_of("[STAGE] venv 2\n", options), { "[STAGE] venv 2" })
	end)

	helpers.it("works without usable options", function()
		for _, options in ipairs({ false, "options", { markers = "none" } }) do
			helpers.assert_eq(lines_of("a\n", options), { "a" })
		end
	end)
end)
