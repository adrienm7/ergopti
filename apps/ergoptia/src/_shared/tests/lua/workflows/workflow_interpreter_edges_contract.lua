--- _shared/tests/lua/workflows/workflow_interpreter_edges_contract.lua

--- ==============================================================================
--- MODULE: User Workflow Interpreter Edge Contract
--- DESCRIPTION:
--- Holds the shared interpreter to what the vector corpus does not reach, on
--- the macOS and Linux runtimes: the variables of a condition, the values an
--- effect stores, what a finished or misused run answers, and the programming
--- errors it refuses by name.
---
--- ROOT CAUSE ENCODED:
--- A run that keeps going after an unknown variable, or forgets which step
--- stopped it, acts on a text the user never wrote.
--- ==============================================================================

local Json = require("core.text.engine.json")
local Model = require("shortcuts.engine.workflows.model")
local Interpreter = require("shortcuts.engine.workflows.interpreter")

local M = {}

local TIMEOUTS = { step_timeout_ms = 1000, screen_step_timeout_ms = 2000, shell_timeout_ms = 3000 }

--- A copy of the catalogue with one of its tables changed.
local function with(catalogue, key, value)
	local out = {}
	for name, item in pairs(catalogue) do out[name] = item end
	out[key] = value
	return out
end

local function run_of(catalogue, steps, options)
	local given = { workflow = { id = "wf_a", origin = "local", steps = steps }, catalogue = catalogue,
		timeouts = TIMEOUTS }
	for key, value in pairs(options or {}) do given[key] = value end
	return Interpreter.new(given)
end

local function typed(text) return { kind = "type_text", text = text } end
local function branch(condition) return { kind = "if", condition = condition, ["then"] = { typed("then") },
	["else"] = { typed("else") } } end

local function refusal(helpers, call, says)
	local ok, message = pcall(call)
	helpers.assert_eq(ok, false, says)
	helpers.assert_true(tostring(message):find(says, 1, true) ~= nil, tostring(message))
	return message
end

--- Registers the variable and condition checks.
local function register_conditions(helpers, catalogue)
	helpers.it("workflows: a condition on a variable is answered without the driver", function()
		local ROWS = {
			{ "empty", "", nil, "then" }, { "empty", "x", nil, "else" },
			{ "equals", "ab", "ab", "then" }, { "equals", "abc", "ab", "else" },
			{ "contains", "xa.b", "a.", "then" }, { "contains", "a.b", "a.", "then" }, { "contains", "xab", "a.", "else" },
			{ "starts_with", "abc", "ab", "then" }, { "starts_with", "abc", "bc", "else" },
		}
		for _, row in ipairs(ROWS) do
			local run = run_of(catalogue, { branch({ type = "matches", source = "variable", variable = "v", op = row[1],
				value = row[3] }) }, { variables = { v = row[2] } })
			local effect = run.next()
			helpers.assert_eq(effect.text, row[4], row[1] .. " " .. row[2])
			helpers.assert_eq(effect.path, "1." .. row[4] .. ".1")
		end
		local run = run_of(catalogue, { branch({ type = "matches", source = "variable", variable = "unset", op = "empty" }) })
		helpers.assert_eq(run.next().text, "then", "a variable never set is empty")
	end)

	helpers.it("workflows: an unknown variable in a condition stops the run at the if", function()
		for _, condition in ipairs({
			{ type = "app_front", app = "{{nope}}" },
			{ type = "matches", source = "clipboard", op = "equals", value = "{{nope}}" },
			{ type = "visible", target = { type = "text", text = "{{nope}}" } },
		}) do
			local run = run_of(catalogue, { branch(condition) })
			local outcome = run.next()
			helpers.assert_eq({ outcome.op, outcome.reason, outcome.path, outcome.kind },
				{ "failed", "unknown_variable", "1", "if" }, condition.type)
			helpers.assert_eq(run.status, "failed")
		end
	end)

	helpers.it("workflows: the driver receives a condition with its text filled in, the workflow unchanged", function()
		local condition = { type = "visible", target = { type = "text", text = "go {{v}}" } }
		local run = run_of(catalogue, { branch(condition) }, { variables = { v = 7 } })
		local effect = run.next()
		helpers.assert_eq(effect.op, "probe")
		helpers.assert_eq(effect.kind, "if")
		helpers.assert_eq(effect.path, "1")
		helpers.assert_eq(effect.deadline_ms, 2000)
		helpers.assert_eq(effect.condition.target.text, "go 7")
		helpers.assert_eq(condition.target.text, "go {{v}}")
		helpers.assert_eq(run.variables.v, "7")
	end)

end

--- Registers the branch and repeat checks.
local function register_branches(helpers, catalogue)
	helpers.it("workflows: an unknown variable in a value stops the run there", function()
		local run = run_of(catalogue, { { kind = "set_variable", name = "v", value = "{{nope}}" }, typed("never") })
		local outcome = run.next()
		helpers.assert_eq(outcome, { op = "failed", reason = "unknown_variable", path = "1", kind = "set_variable" })
		helpers.assert_eq(run.status, "failed")
		helpers.assert_nil(run.variables.v)
	end)

	helpers.it("workflows: only a true answer of a probe takes the first branch", function()
		for _, row in ipairs({ { value = true, text = "then" }, { value = "yes", text = "else" },
			{ value = false, text = "else" } }) do
			local run = run_of(catalogue, { branch({ type = "app_front", app = "A" }) })
			run.next()
			run.complete({ ok = true, value = row.value })
			helpers.assert_eq(run.next().text, row.text, tostring(row.value))
		end
	end)

	helpers.it("workflows: an empty branch or repeat is passed over", function()
		for _, step in ipairs({
			{ kind = "if", condition = { type = "matches", source = "variable", variable = "v", op = "empty" },
				["then"] = {} },
			{ kind = "if", condition = { type = "matches", source = "variable", variable = "v", op = "equals", value = "x" },
				["then"] = { typed("no") } },
			{ kind = "repeat", count = 3, steps = {} },
		}) do
			local run = run_of(catalogue, { step, typed("after") })
			helpers.assert_eq(run.next().text, "after", step.kind)
		end
	end)

	helpers.it("workflows: a repeat runs its steps the asked number of times, then goes on", function()
		local run = run_of(catalogue, { { kind = "repeat", count = 2, steps = { typed("r") } }, typed("after") })
		local seen = {}
		while true do
			local effect = run.next()
			if effect.op == "done" then break end
			seen[#seen + 1] = effect.text .. "@" .. effect.path
			run.complete({ ok = true })
		end
		helpers.assert_eq(seen, { "r@1.1", "r@1.1", "after@2" })
	end)
end

--- Registers the effect and result checks.
local function register_effects(helpers, catalogue)
	helpers.it("workflows: an effect carries the step's own fields, copied", function()
		local step = { kind = "click_target", note = "n", target = { type = "text", text = "x{{v}}" }, button = "right" }
		local run = run_of(catalogue, { step }, { variables = { v = "1" } })
		local effect = run.next()
		helpers.assert_eq(effect, { op = "click_target", kind = "click_target", path = "1", deadline_ms = 2000,
			button = "right", target = { type = "text", text = "x1" } })
		helpers.assert_eq(step.target.text, "x{{v}}")
	end)

	helpers.it("workflows: an unknown variable stops a screen target at its step", function()
		local run = run_of(catalogue, { { kind = "wait_for", timeout_ms = 500,
			target = { type = "text", text = "{{nope}}" } } })
		local outcome = run.next()
		helpers.assert_eq({ outcome.reason, outcome.path, outcome.kind }, { "unknown_variable", "1", "wait_for" })
	end)

	helpers.it("workflows: an image target is handed over untouched", function()
		local run = run_of(catalogue, { { kind = "click_target", target = { type = "image", image = "i" } } })
		helpers.assert_eq(run.next().target, { type = "image", image = "i" })
	end)

	helpers.it("workflows: a wait adds its own duration to the step deadline", function()
		local run = run_of(catalogue, { { kind = "wait", duration_ms = 7 },
			{ kind = "wait_for", timeout_ms = 500, target = { type = "image", image = "i" } } })
		helpers.assert_eq(run.next().deadline_ms, 1007)
		run.complete({ ok = true })
		helpers.assert_eq(run.next().deadline_ms, 2500)
	end)

	helpers.it("workflows: a shell step takes the variables as they were then", function()
		local run = run_of(catalogue, { { kind = "shell", command = "{{v}}" } }, { variables = { v = "a" } })
		local effect = run.next()
		helpers.assert_eq(effect.command, "{{v}}", "a command is never rewritten")
		helpers.assert_eq(effect.environment, { v = "a" })
		run.variables.v = "b"
		helpers.assert_eq(effect.environment.v, "a")
	end)

	helpers.it("workflows: only a step running a workflow has no deadline of its own", function()
		local run = run_of(catalogue, { { kind = "run_action", action = catalogue.workflow_action, parameter = "w" },
			{ kind = "run_action", action = "select_all" } })
		helpers.assert_nil(run.next().deadline_ms)
		run.complete({ ok = true })
		helpers.assert_eq(run.next().deadline_ms, 1000)
	end)

	helpers.it("workflows: a step stores its value as text, and nothing as the empty text", function()
		for _, row in ipairs({ { value = 12, text = "12" }, { value = false, text = "false" }, { value = nil, text = "" } }) do
			local run = run_of(catalogue, { { kind = "clipboard_get", into = "c" }, typed("[{{c}}]") })
			run.next()
			run.complete({ ok = true, value = row.value })
			helpers.assert_eq(run.next().text, "[" .. row.text .. "]")
		end
		local run = run_of(catalogue, { typed("a") })
		run.next()
		run.complete({ ok = true, value = "v" })
		helpers.assert_eq(next(run.variables), nil, "a step without a variable stores nothing")
	end)

	helpers.it("workflows: a refused step ends the run with its reason, or step_failed", function()
		for _, row in ipairs({ { given = "timeout", reason = "timeout" }, { given = nil, reason = "step_failed" } }) do
			local run = run_of(catalogue, { typed("a"), typed("b") })
			run.next()
			run.complete({ ok = false, reason = row.given })
			helpers.assert_eq(run.next(), { op = "failed", reason = row.reason, path = "1", kind = "type_text" })
		end
	end)
end

--- Registers the lifecycle and programming-error checks.
local function register_guards(helpers, catalogue)
	helpers.it("workflows: a run stops after the most steps the catalogue allows", function()
		local limits = with(catalogue.limits, "run_steps_max", 2)
		local small = with(catalogue, "limits", limits)
		local run = run_of(small, { { kind = "set_variable", name = "a", value = "" },
			{ kind = "set_variable", name = "b", value = "" } })
		helpers.assert_eq(run.next(), { op = "done" })
		run = run_of(small, { { kind = "set_variable", name = "a", value = "" },
			{ kind = "set_variable", name = "b", value = "" }, typed("x") })
		helpers.assert_eq(run.next(), { op = "failed", reason = "too_many_steps", path = "3", kind = "type_text" })
	end)

	helpers.it("workflows: an abort names the pending step, or none", function()
		local run = run_of(catalogue, { typed("a"), typed("b") })
		run.next()
		run.abort()
		helpers.assert_eq(run.next(), { op = "aborted", reason = "aborted", path = "1", kind = "type_text" })
		helpers.assert_eq(run.status, "aborted")
		run = run_of(catalogue, { typed("a") })
		run.abort()
		helpers.assert_eq(run.next(), { op = "aborted", reason = "aborted" })
	end)

	helpers.it("workflows: a finished run takes no further result and no abort", function()
		local run = run_of(catalogue, { typed("a") })
		run.next()
		run.abort()
		run.complete({ ok = true })
		helpers.assert_eq(run.status, "aborted")
		run = run_of(catalogue, {})
		helpers.assert_eq(run.status, "running")
		run.next()
		run.abort()
		helpers.assert_eq(run.status, "done")
	end)

end

--- Registers the programming-error checks.
local function register_misuse(helpers, catalogue)
	helpers.it("workflows: a run misused by its driver says how", function()
		local run = run_of(catalogue, { typed("a") })
		refusal(helpers, function() run.complete({ ok = true }) end, "no workflow effect is pending")
		run.next()
		refusal(helpers, run.next, "a workflow effect is still pending")
		refusal(helpers, function() run.complete(nil) end, "a workflow result needs ok")
		refusal(helpers, function() run.complete({ ok = 1 }) end, "a workflow result needs ok")
		refusal(helpers, function() run.complete("ok") end, "a workflow result needs ok")
	end)

	helpers.it("workflows: a run refuses to start without its parts", function()
		local complete = { workflow = { id = "a", steps = {} }, catalogue = catalogue, timeouts = TIMEOUTS }
		local says = "a workflow run needs its workflow, catalogue and timeouts"
		refusal(helpers, function() Interpreter.new(nil) end, says)
		refusal(helpers, function() Interpreter.new("run") end, says)
		for _, name in ipairs({ "workflow", "catalogue", "timeouts" }) do
			for _, value in ipairs({ false, "x" }) do
				local options = with(complete, name, value or nil)
				refusal(helpers, function() Interpreter.new(options) end, says)
			end
		end
	end)

	helpers.it("workflows: a missing deadline is named at the caller", function()
		local only = with(catalogue, "kinds", { shell = catalogue.kinds.shell })
		local call = assert((loadstring or load)("local new, options = ...\nnew(options)", "=caller_chunk"))
		for _, timeouts in ipairs({ {}, { shell_timeout_ms = "3000" } }) do
			local ok, message = pcall(call, Interpreter.new,
				{ workflow = { id = "a", steps = {} }, catalogue = only, timeouts = timeouts })
			helpers.assert_eq(ok, false)
			helpers.assert_eq(message, "caller_chunk:2: a workflow run needs the timeout shell_timeout_ms of shell")
		end
	end)

	helpers.it("workflows: a driver answering an undeclared reason is told inside the run", function()
		local run = run_of(catalogue, { typed("a") })
		run.next()
		local message = refusal(helpers, function() run.complete({ ok = false, reason = "bogus" }) end,
			"undeclared workflow run reason bogus")
		helpers.assert_true(message:find("interpreter%.lua:%d+: ") ~= nil, message)
	end)

	helpers.it("workflows: an optional text with placeholders that a step leaves out stays absent", function()
		local notify = with(catalogue.kinds.notify, "fields",
			{ text = { type = "text", required = false, placeholders = true } })
		local optional = with(catalogue, "kinds", with(catalogue.kinds, "notify", notify))
		local timed = run_of(optional, { { kind = "notify" } })
		local effect = timed.next()
		helpers.assert_eq(effect.op, "notify")
		helpers.assert_nil(effect.text)
	end)

	helpers.it("workflows: a reason the catalogue does not declare is refused", function()
		local silent = with(catalogue, "run_reasons", { "step_failed" })
		local run = run_of(silent, { typed("{{nope}}") })
		refusal(helpers, run.next, "undeclared workflow run reason unknown_variable")
	end)
end

--- Registers the interpreter edge checks.
--- @param helpers table Driver test API.
--- @param shared_path function Driver resolver for a path under _shared/.
function M.register(helpers, shared_path)
	local file = assert(io.open(shared_path(Model.CATALOGUE_PATH), "rb"))
	local catalogue = assert(Json.decode(assert(file:read("*a")))); assert(file:close())
	helpers.describe("workflows: interpreter edges", function()
		register_conditions(helpers, catalogue)
		register_branches(helpers, catalogue)
		register_effects(helpers, catalogue)
		register_guards(helpers, catalogue)
		register_misuse(helpers, catalogue)
	end)
end

return M
