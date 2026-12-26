--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_login.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Login Task Mutation Guards
--- DESCRIPTION:
--- Pins the token-validation task: its refusals, its launch order, its terminal
--- and every way of stopping it.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local SUCCESS = "HuggingFace login success"
local FAILURE = "HuggingFace login failure"
local LABEL = "HuggingFace login"
local CONNECTED = { "t:mlx.hf_connected", "t:mlx.hf_connected_body", "success" }
local FAILED = { "t:mlx.hf_login_title", "t:mlx.hf_connection_failed_body", "error" }

--- Runs token processing on its own direct flow.
local function process(fx, token)
	return fx.obj._process_hf_token(token, fx.on_done)
end

local function direct_label(fx)
	return fx.finishes[1] and fx.finishes[1].label
end

local function refused(label, token, prepare)
	with(nil, function(fx)
		if prepare then prepare(fx) end
		helpers.assert_eq(process(fx, token), false)
		helpers.assert_eq(direct_label(fx), label)
		helpers.assert_eq(fx.finishes[1].result, false)
		helpers.assert_eq(#fx.of("native"), 0)
		helpers.assert_eq(fx.settles, 1)
	end)
end

helpers.describe("MLX HuggingFace token processing refusals (1)", function()
	helpers.it("refuses an empty or non-string token", function()
		refused("HuggingFace token-processing input refusal", "")
		refused("HuggingFace token-processing input refusal", 12)
		refused("HuggingFace token-processing input refusal", nil)
	end)

	helpers.it("refuses a sibling login task", function()
		refused("HuggingFace token-processing sibling refusal", "hf_x",
			function(fx) fx.deps.active_tasks.hf_login = {} end)
	end)

	helpers.it("refuses a token holding any line break", function()
		refused("HuggingFace token-processing line-break refusal", "hf_a\rhf_b")
		refused("HuggingFace token-processing line-break refusal", "hf_a\nhf_b")
	end)

	helpers.it("refuses without a resolved interpreter", function()
		refused("HuggingFace token-processing Python refusal", "hf_x",
			function(fx) fx.python = nil end)
		refused("HuggingFace token-processing Python refusal", "hf_x",
			function(fx) fx.python = false end)
	end)

	helpers.it("refuses while another flow is owned, without touching it", function()
		with(nil, function(fx)
			fx.prompt()
			helpers.assert_eq(process(fx, "hf_x"), false)
			helpers.assert_eq(#fx.of("native"), 0)
			helpers.assert_eq(fx.settles, 0)
		end)
	end)

	helpers.it("refuses a stale or revoked owned flow", function()
		with(nil, function(fx)
			fx.prompt()
			local stale = fx.child
			fx.pause()
			fx.authorized = true
			helpers.assert_eq(fx.obj._process_hf_token("hf_x", fx.on_done, stale), false)
			fx.prompt()
			helpers.assert_eq(fx.obj._process_hf_token("hf_x", fx.on_done, stale), false)
			fx.authorized = false
			helpers.assert_eq(fx.obj._process_hf_token("hf_x", fx.on_done, fx.child), false)
			helpers.assert_eq(#fx.of("native"), 0)
			helpers.assert_eq(fx.terminals, {})
		end)
	end)

	helpers.it("works without a task registry", function()
		with(nil, function(fx)
			fx.deps.active_tasks = nil
			helpers.assert_eq(process(fx, "hf_x"), true)
			fx.tasks[1]:complete(0)
			helpers.assert_eq(fx.terminals, { true })
			helpers.assert_eq(fx.errors, {})
		end)
	end)

	helpers.it("refuses a second validation of the same flow while its task runs", function()
		with(nil, function(fx)
			process(fx, "hf_x")
			local flow = fx.child
			fx.deps.active_tasks.hf_login = nil
			helpers.assert_eq(fx.obj._process_hf_token("hf_y", fx.on_done, flow), false)
			helpers.assert_eq(#fx.of("native"), 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace token processing refusals (2)", function()
	helpers.it("refuses a validation re-entered while the task is being built", function()
		with(nil, function(fx)
			local inner
			fx.native_hook = function()
				fx.native_hook = nil
				inner = fx.obj._process_hf_token("hf_y", fx.on_done, fx.child)
			end
			process(fx, "hf_x")
			helpers.assert_eq(inner, false)
			helpers.assert_eq(#fx.of("native"), 1)
		end)
	end)
end)

--- Revokes authority inside the constructor.
local function revoked_at_construction(running, check)
	with(nil, function(fx)
		fx.native_hook = function(task)
			task.running = running
			fx.authorized = false
		end
		-- Returning nothing from the hook keeps the constructed task
		helpers.assert_eq(process(fx, "hf_x"), false)
		helpers.assert_eq(#fx.of("setInput"), 0)
		helpers.assert_eq(#fx.of("start"), 0)
		check(fx)
	end)
end

--- Refuses start() with the task left running or stopped.
local function refused_start(running, result, check)
	with(nil, function(fx)
		fx.start_hook = function(task)
			task.running = running
			return result
		end
		helpers.assert_eq(process(fx, "hf_x"), false)
		check(fx)
	end)
end

helpers.describe("MLX HuggingFace login task (1)", function()
	helpers.it("binds stdin, then starts the pinned interpreter task", function()
		with(nil, function(fx)
			helpers.assert_eq(process(fx, "hf_secret"), true)
			local task = fx.tasks[1]
			helpers.assert_eq(task.label, LABEL)
			helpers.assert_eq(task.executable, "/resolved/python3")
			helpers.assert_eq(#task.args, 3)
			helpers.assert_eq({ task.args[1], task.args[2] }, { "-u", "-c" })
			helpers.assert_true(task.args[3]:find("sys.stdin.readline", 1, true) ~= nil,
				"the script reads the token from stdin")
			helpers.assert_eq(task.inputs, { "hf_secret\n" })
			local order = {}
			for _, kind in ipairs(fx.kinds()) do
				if kind == "native" or kind == "setInput" or kind == "start" then order[#order + 1] = kind end
			end
			helpers.assert_eq(order, { "native", "setInput", "start" })
			helpers.assert_eq(fx.of("start")[1][2], LABEL)
			helpers.assert_true(fx.deps.active_tasks.hf_login == task)
			helpers.assert_eq(fx.terminals, {})
		end)
	end)

	for _, case in ipairs({
		{ code = 0, result = true, label = SUCCESS, note = CONNECTED },
		{ code = 1, result = false, label = FAILURE, note = FAILED },
	}) do
		helpers.it("publishes exit code " .. case.code .. " once", function()
			with(nil, function(fx)
				process(fx, "hf_x")
				fx.tasks[1]:complete(case.code)
				fx.tasks[1]:complete(case.code)
				helpers.assert_eq(fx.notes(), { case.note })
				helpers.assert_eq(direct_label(fx), case.label)
				helpers.assert_eq(#fx.finishes, 1)
				helpers.assert_eq(fx.terminals, { case.result })
				helpers.assert_nil(fx.deps.active_tasks.hf_login)
				helpers.assert_eq(fx.settles, 1)
				helpers.assert_eq(process(fx, "hf_next"), true)
			end)
		end)
	end

	helpers.it("survives a raising terminal notification", function()
		for _, code in ipairs({ 0, 1 }) do
			with(nil, function(fx)
				fx.notify_hook = function() error("notify") end
				process(fx, "hf_x")
				fx.tasks[1]:complete(code)
				helpers.assert_eq(direct_label(fx), code == 0 and SUCCESS or FAILURE)
				helpers.assert_eq(fx.errors, {})
			end)
		end
	end)

	helpers.it("never clears another owner's registry entry", function()
		with(nil, function(fx)
			process(fx, "hf_x")
			local other = {}
			fx.deps.active_tasks.hf_login = other
			fx.tasks[1]:complete(0)
			helpers.assert_true(fx.deps.active_tasks.hf_login == other)
		end)
		with(nil, function(fx)
			process(fx, "hf_x")
			local other = {}
			fx.deps.active_tasks.hf_login = other
			fx.tasks[1].running = false
			fx.pause()
			helpers.assert_true(fx.deps.active_tasks.hf_login == other)
		end)
	end)
end)

helpers.describe("MLX HuggingFace login task (2)", function()
	helpers.it("prints task output only while authorized", function()
		with(nil, function(fx)
			process(fx, "hf_x")
			local stream = fx.tasks[1].stream
			helpers.assert_eq(stream(fx.tasks[1], "out ", "err"), true)
			helpers.assert_eq(stream(fx.tasks[1], nil, "only err"), true)
			helpers.assert_eq(stream(fx.tasks[1], "only out", nil), true)
			helpers.assert_eq(stream(fx.tasks[1], "", ""), true)
			helpers.assert_eq(stream(fx.tasks[1], nil, nil), true)
			fx.authorized = false
			helpers.assert_eq(stream(fx.tasks[1], "late", ""), true)
			helpers.assert_eq(fx.prints,
				{ "[HF Login] out err", "[HF Login] only err", "[HF Login] only out" })
		end)
	end)

	for _, refusal in ipairs({ { label = "nil" }, { label = "false", value = false } }) do
		helpers.it("terminates a " .. refusal.label .. " construction", function()
			with(nil, function(fx)
				fx.native_hook = function() return refusal.value end
				helpers.assert_eq(process(fx, "hf_x"), false)
				helpers.assert_eq(direct_label(fx), "HuggingFace login construction failure")
				helpers.assert_eq(fx.notes(), {})
				helpers.assert_eq(fx.settles, 1)
				helpers.assert_eq(#fx.of("start"), 0)
				helpers.assert_eq(#fx.of("setInput"), 0)
				helpers.assert_eq(#fx.of("terminate"), 0)
				helpers.assert_eq(fx.errors, {})
				helpers.assert_eq(fx.terminals, { false })
			end)
		end)

		helpers.it("uses the first completion of a " .. refusal.label .. " construction", function()
			with(nil, function(fx)
				fx.native_hook = function(task)
					task.done(0)
					task.done(1)
					helpers.assert_eq(#fx.finishes, 0, "buffered until construction returns")
					return refusal.value
				end
				helpers.assert_eq(process(fx, "hf_x"), false)
				helpers.assert_eq(direct_label(fx), FAILURE, "never launched")
				helpers.assert_eq(fx.notes(), { FAILED })
				helpers.assert_eq(fx.settles, 1)
			end)
		end)
	end

	helpers.it("settles a stopped task whose flow was revoked during construction", function()
		revoked_at_construction(false, function(fx)
			helpers.assert_eq(fx.of("terminate"), {})
			helpers.assert_nil(fx.deps.active_tasks.hf_login)
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(fx.notes(), {})
			helpers.assert_eq(direct_label(fx), FAILURE)
			helpers.assert_nil(fx.finishes[1].callback)
		end)
	end)

	helpers.it("signals a live task whose flow was revoked during construction", function()
		revoked_at_construction(true, function(fx)
			helpers.assert_eq(fx.of("terminate"), { { "terminate", "HuggingFace login pre-start pause" } })
			helpers.assert_true(fx.deps.active_tasks.hf_login == fx.tasks[1])
			helpers.assert_eq(fx.settles, 0)
			fx.tasks[1]:complete(0)
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_nil(fx.deps.active_tasks.hf_login)
		end)
	end)
end)

helpers.describe("MLX HuggingFace login task (3)", function()
	for label, case in pairs({
		["a raising setInput"] = { hook = function() error("stdin boom") end, detail = "stdin boom" },
		["a refused setInput"] = { hook = function() return false end, detail = "no task returned" },
		["a foreign setInput receipt"] = { hook = function() return {} end, detail = "no task returned" },
	}) do
		helpers.it("never starts after " .. label, function()
			for _, running in ipairs({ false, true }) do
				with(nil, function(fx)
					fx.input_hook = function(task)
						task.running = running
						return case.hook()
					end
					helpers.assert_eq(process(fx, "hf_x"), false)
					local message = fx.messages()[1]
					fixture.assert_logged({ message }, "HuggingFace login stdin setup refused: ", case.detail)
					if case.detail == "no task returned" then
						helpers.assert_eq(message, "HuggingFace login stdin setup refused: no task returned.")
					end
					helpers.assert_eq(#fx.of("start"), 0)
					if running then
						helpers.assert_eq(fx.of("terminate"),
							{ { "terminate", "HuggingFace login stdin refusal" } })
						helpers.assert_eq(fx.settles, 0)
						fx.tasks[1]:complete(0)
					else
						helpers.assert_eq(fx.of("terminate"), {})
						helpers.assert_eq(fx.notes(), { FAILED })
					end
					helpers.assert_eq(direct_label(fx), FAILURE)
					helpers.assert_eq(fx.settles, 1)
				end)
			end
		end)
	end

	helpers.it("fails at once a stopped task whose start is refused", function()
		for _, result in ipairs({ false, "yes" }) do
			refused_start(false, result, function(fx)
				helpers.assert_eq(fx.of("terminate"), {})
				helpers.assert_eq(direct_label(fx), FAILURE)
				helpers.assert_eq(fx.settles, 1)
			end)
		end
	end)

	helpers.it("signals a live task whose start is refused, and never calls it a success", function()
		refused_start(true, false, function(fx)
			helpers.assert_eq(fx.of("terminate"), { { "terminate", "HuggingFace login start refusal" } })
			helpers.assert_eq(fx.settles, 0)
			fx.tasks[1]:complete(0)
			helpers.assert_eq(direct_label(fx), FAILURE)
		end)
	end)

	helpers.it("treats a completion buffered across a refused start as not launched", function()
		with(nil, function(fx)
			fx.start_hook = function(task)
				task:complete(0)
				return false
			end
			helpers.assert_eq(process(fx, "hf_x"), false)
			helpers.assert_eq(direct_label(fx), FAILURE)
			helpers.assert_eq(fx.of("terminate"), {})
			helpers.assert_eq(fx.settles, 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace login task (4)", function()
	helpers.it("publishes the first completion buffered across an accepted start", function()
		with(nil, function(fx)
			fx.start_hook = function(task)
				task:complete(0)
				task:complete(1)
				helpers.assert_eq(#fx.finishes, 0)
			end
			helpers.assert_eq(process(fx, "hf_x"), true)
			helpers.assert_eq(direct_label(fx), SUCCESS)
			helpers.assert_eq(fx.notes(), { CONNECTED })
		end)
	end)

	helpers.it("signals again after start when authority was lost inside it", function()
		with(nil, function(fx)
			fx.start_hook = function() fx.authorized = false end
			helpers.assert_eq(process(fx, "hf_x"), false)
			helpers.assert_eq(fx.of("terminate"), { { "terminate", "HuggingFace login reentrant pause" } })
			helpers.assert_eq(fx.settles, 0)
			fx.tasks[1]:complete(0)
			helpers.assert_eq(fx.notes(), {})
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(direct_label(fx), FAILURE, "an uncommitted launch cannot succeed")
		end)
	end)

	helpers.it("settles at once when the post-start signal finds it stopped", function()
		with(nil, function(fx)
			fx.start_hook = function() fx.authorized = false end
			fx.terminate_hook = function(task) task.running = false end
			helpers.assert_eq(process(fx, "hf_x"), false)
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_nil(fx.deps.active_tasks.hf_login)
		end)
	end)
end)
