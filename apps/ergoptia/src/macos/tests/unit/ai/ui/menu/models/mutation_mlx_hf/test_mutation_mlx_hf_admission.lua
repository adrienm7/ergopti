--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_admission.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Admission and Timer Mutation Guards
--- DESCRIPTION:
--- Pins flow admission, provenance settlement, the terminal contract and the
--- deferred prompt timer of one HuggingFace authentication flow.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local TIMER_REFUSAL = "HuggingFace prompt timer start refusal"

local function breakage(path)
	return function(provenance)
		if path == "owner" then provenance.owner = "me"
		elseif path == "lifecycle" then provenance.lifecycle = "none"
		elseif path == "is_authorized" then provenance.is_authorized = true
		else provenance.lifecycle[path] = nil end
	end
end

helpers.describe("MLX HuggingFace prompt admission (1)", function()
	helpers.it("adopts the flow, then arms the shared UI handoff delay", function()
		with(nil, function(fx)
			helpers.assert_eq(fx.prompt(), true)
			helpers.assert_eq(fx.events, {
				{ "adopt", "HuggingFace prompt/webview/task" },
				{ "timing", "ui", "ui_handoff_ms" },
				{ "after", 0.125 },
				{ "onSettled" },
			})
			helpers.assert_eq(fx.errors, {})
		end)
	end)

	helpers.it("refuses a successor while the first flow is owned", function()
		with(nil, function(fx)
			fx.prompt()
			helpers.assert_eq(fx.prompt(), false)
			helpers.assert_eq(fx.messages(),
				{ "HuggingFace login refused while a prior exact flow remains owned." })
			helpers.assert_eq(#fx.timers, 1)
			helpers.assert_eq(#fx.of("adopt"), 1)
		end)
	end)

	helpers.it("admits a successor after PAUSE settled the first flow", function()
		with(nil, function(fx)
			fx.prompt()
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.settles, 1)
			fx.authorized = true
			helpers.assert_eq(fx.prompt(), true)
		end)
	end)

	helpers.it("uses the direct capability and passes it the terminal", function()
		with(nil, function(fx)
			helpers.assert_eq(fx.obj.prompt_hf_login(fx.on_done), true)
			helpers.assert_eq(fx.of("begin_direct"), { { "begin_direct", "HuggingFace token prompt" } })
			fx.timers[1].fire()
			fx.send("cancel")
			helpers.assert_eq(fx.of("finish"),
				{ { "finish", "HuggingFace prompt cancellation", false, true } })
			helpers.assert_eq(fx.terminals, { false })
			helpers.assert_eq(fx.of("callback"), {}, "the direct terminal is delivered by finish")
		end)
	end)

	helpers.it("logs a raising direct terminal and still settles", function()
		with(nil, function(fx)
			fx.finish_hook = function() error("finish boom") end
			fx.obj.prompt_hf_login(fx.on_done)
			fx.timers[1].fire()
			fx.send("cancel")
			helpers.assert_true(fx.messages()[1]:find(
				"HuggingFace direct terminal raised: ", 1, true) == 1)
			helpers.assert_true(fx.messages()[1]:find("finish boom", 1, true) ~= nil)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("delivers a passed-provenance terminal through the central callback", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.send("cancel")
			helpers.assert_eq(fx.of("callback"), { { "callback", fixture.LOG,
				"HuggingFace prompt cancellation", false } })
			helpers.assert_eq(fx.terminals, { false })
		end)
	end)
end)

helpers.describe("MLX HuggingFace prompt admission (2)", function()
	helpers.it("settles without a business callback when none was given", function()
		with(nil, function(fx)
			fx.obj.prompt_hf_login(nil, fx.provenance)
			fx.timers[1].fire()
			fx.send("cancel")
			helpers.assert_eq(fx.of("callback"), {})
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("refuses a direct prompt without a factory", function()
		with({ direct = false }, function(fx)
			helpers.assert_eq(fx.obj.prompt_hf_login(fx.on_done), false)
			helpers.assert_eq(fx.messages(),
				{ "Direct HuggingFace prompt has no registered pause provenance." })
			helpers.assert_eq(#fx.timers, 0)
		end)
	end)

	for label, hook in pairs({
		["raising"] = function() error("capability") end,
		["non-table"] = function() return true end,
	}) do
		helpers.it("refuses a " .. label .. " direct capability", function()
			with(nil, function(fx)
				fx.direct_hook = hook
				helpers.assert_eq(fx.obj.prompt_hf_login(fx.on_done), false)
				helpers.assert_eq(fx.messages(),
					{ "Direct HuggingFace prompt capability acquisition was refused." })
				helpers.assert_eq(#fx.timers, 0)
			end)
		end)
	end

	for _, path in ipairs({ "owner", "lifecycle", "adopt", "settle", "is_authorized" }) do
		helpers.it("refuses provenance with a broken " .. path, function()
			with(nil, function(fx)
				breakage(path)(fx.provenance)
				helpers.assert_eq(fx.prompt(), false)
				helpers.assert_eq(fx.messages(), { "HuggingFace prompt provenance is incomplete." })
				helpers.assert_eq(#fx.of("adopt"), 0)
				helpers.assert_eq(#fx.finishes, 0)
				helpers.assert_eq(#fx.timers, 0)
			end)
		end)
	end

	helpers.it("finishes an incomplete direct capability as refused", function()
		with(nil, function(fx)
			fx.lifecycle.adopt = nil
			helpers.assert_eq(fx.obj.prompt_hf_login(fx.on_done), false)
			helpers.assert_eq(fx.of("finish"),
				{ { "finish", "HuggingFace provenance refusal", false, false } })
		end)
	end)
end)

helpers.describe("MLX HuggingFace prompt admission (3)", function()
	for label, hook in pairs({
		["false"] = function() return false end,
		["truthy"] = function() return "yes" end,
		["raising"] = function() error("adopt") end,
	}) do
		helpers.it("refuses a " .. label .. " adoption and stays free", function()
			with(nil, function(fx)
				fx.adopt_hook = hook
				helpers.assert_eq(fx.prompt(), false)
				helpers.assert_eq(fx.messages(), { "HuggingFace auth-flow adoption was refused." })
				helpers.assert_eq(#fx.timers, 0)
				helpers.assert_eq(#fx.of("settle"), 0)
				helpers.assert_eq(#fx.finishes, 0)
				fx.adopt_hook = nil
				helpers.assert_eq(fx.prompt(), true)
			end)
		end)

		helpers.it("finishes a " .. label .. " direct adoption as refused", function()
			with(nil, function(fx)
				fx.adopt_hook = hook
				helpers.assert_eq(fx.obj.prompt_hf_login(fx.on_done), false)
				helpers.assert_eq(fx.of("finish"),
					{ { "finish", "HuggingFace adoption refusal", false, false } })
			end)
		end)
	end

	for label, answer in pairs({
		["false"] = function() return false end,
		["truthy"] = function() return "yes" end,
		["raising"] = function() error("authority") end,
	}) do
		helpers.it("settles an admission whose authority is " .. label, function()
			with(nil, function(fx)
				fx.authorized_hook = answer
				helpers.assert_eq(fx.obj.prompt_hf_login(fx.on_done), false)
				helpers.assert_eq(fx.of("finish"),
					{ { "finish", "HuggingFace admission refusal", false, false } })
				helpers.assert_eq(fx.settles, 1)
				helpers.assert_eq(#fx.timers, 0)
				helpers.assert_eq(fx.terminals, {})
			end)
		end)
	end
end)

helpers.describe("MLX HuggingFace prompt admission (4)", function()
	for label, hook in pairs({
		["refused"] = function() return false end,
		["truthy"] = function() return "yes" end,
		["raising"] = function() error("settle boom") end,
	}) do
		helpers.it("keeps the flow owned after a " .. label .. " settlement", function()
			with(nil, function(fx)
				fx.settle_hook = hook
				fx.open_prompt()
				fx.send("cancel")
				helpers.assert_eq(fx.terminals, { false })
				helpers.assert_true(fx.messages()[1]:find(
					"HuggingFace auth-flow settlement refused: ", 1, true) == 1)
				fx.settle_hook = nil
				helpers.assert_eq(fx.prompt(), true, "the retry settles the old flow first")
				helpers.assert_eq(fx.settles, 1)
				helpers.assert_eq(fx.terminals, { false }, "one business terminal only")
			end)
		end)

		helpers.it("reports PAUSE unsettled state after a " .. label .. " settlement", function()
			with(nil, function(fx)
				fx.settle_hook = hook
				fx.prompt()
				fx.pause()
				fx.authorized = true
				helpers.assert_eq(fx.prompt(), false)
			end)
		end)
	end
end)

local refusals = {
	["a raising scheduler"] = {
		after = function() error("after boom") end, detail = "after boom" },
	["an uncommitted timer"] = {
		after = function(timer) return timer.handle, false end, cancels = 1 },
	["a truthy commitment"] = {
		after = function(timer) return timer.handle, "yes" end, detail = "yes", cancels = 1 },
	["a missing handle"] = {
		after = function() return "handle", true end, detail = "true" },
	["a refused observer"] = {
		observe = function() return false end, detail = "true", cancels = 1 },
	["a truthy observer receipt"] = {
		observe = function() return "yes" end, detail = "true", cancels = 1 },
	["a raising observer"] = {
		observe = function() error("observer") end, detail = "true", cancels = 1 },
}

helpers.describe("MLX HuggingFace prompt timer (1)", function()
	helpers.it("delivers once, only after native settlement", function()
		with(nil, function(fx)
			fx.prompt()
			local timer = fx.timers[1]
			timer.fn()
			helpers.assert_eq(#fx.of("usercontent"), 0, "not settled yet")
			timer.settle()
			helpers.assert_eq(#fx.of("usercontent"), 1)
			timer.fn()
			timer.settle()
			helpers.assert_eq(#fx.of("usercontent"), 1)
		end)
	end)

	helpers.it("does not open from settlement alone", function()
		with(nil, function(fx)
			fx.prompt()
			fx.timers[1].settle()
			helpers.assert_eq(#fx.of("usercontent"), 0)
			helpers.assert_eq(fx.settles, 0, "the callback is still expected")
			fx.timers[1].fn()
			helpers.assert_eq(#fx.of("usercontent"), 1)
		end)
	end)

	helpers.it("delivers a callback that ran before commitment", function()
		with(nil, function(fx)
			fx.after_hook = function(timer) timer.fire() end
			helpers.assert_eq(fx.prompt(), true)
			helpers.assert_eq(#fx.of("usercontent"), 1)
		end)
	end)

	helpers.it("settles silently when authority is lost before delivery", function()
		with(nil, function(fx)
			fx.prompt()
			fx.authorized = false
			fx.timers[1].fire()
			helpers.assert_eq(#fx.of("usercontent"), 0)
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(fx.terminals, {})
		end)
	end)

	helpers.it("joins a PAUSE that lands while the timer is being armed", function()
		with(nil, function(fx)
			local during
			fx.after_hook = function() during = fx.pause() end
			fx.prompt()
			helpers.assert_eq(during, false)
			helpers.assert_eq(fx.pause(), true)
			fx.authorized = true
			fx.timers[1].fire()
			helpers.assert_eq(#fx.of("usercontent"), 0)
		end)
	end)
end)

helpers.describe("MLX HuggingFace prompt timer (2)", function()
	helpers.it("reports the settled PAUSE only when the handle cancels", function()
		for label, hook in pairs({
			["false"] = function() return false end,
			["truthy"] = function() return "yes" end,
			["raising"] = function() error("cancel") end,
		}) do
			with(nil, function(fx)
				fx.prompt()
				fx.cancel_hook = hook
				helpers.assert_eq(fx.pause(), false, label)
				helpers.assert_eq(fx.settles, 0, label)
				fx.cancel_hook = nil
				helpers.assert_eq(fx.pause(), true, label)
				helpers.assert_eq(fx.settles, 1, label)
			end)
		end
	end)

	for label, case in pairs(refusals) do
		helpers.it("refuses " .. label .. " with one terminal", function()
			with(nil, function(fx)
				fx.after_hook, fx.observe_hook = case.after, case.observe
				helpers.assert_eq(fx.prompt(), false)
				local message = fx.messages()[1]
				helpers.assert_true(message:find(
					"HuggingFace prompt timer start refused: ", 1, true) == 1)
				if case.detail then
					helpers.assert_true(message:find(case.detail, 1, true) ~= nil, message)
				end
				helpers.assert_eq(#fx.of("cancel"), case.cancels or 0)
				helpers.assert_eq(fx.terminals, { false })
				helpers.assert_eq(fx.of("callback")[1][3], TIMER_REFUSAL)
				helpers.assert_eq(fx.settles, 1)
				fx.timers[1].fn()
				helpers.assert_eq(#fx.of("usercontent"), 0)
			end)
		end)
	end

	helpers.it("retains a refused timer until it really stops", function()
		for label, hook in pairs({
			["false"] = function() return false end,
			["truthy"] = function() return "yes" end,
			["raising"] = function() error("cancel") end,
		}) do
			with(nil, function(fx)
				fx.after_hook = function(timer) return timer.handle, false end
				fx.cancel_hook = hook
				helpers.assert_eq(fx.prompt(), false, label)
				helpers.assert_eq(fx.settles, 0, label)
				helpers.assert_eq(fx.terminals, {}, label)
				fx.timers[1].settle()
				helpers.assert_eq(fx.terminals, { false }, label)
				helpers.assert_eq(fx.settles, 1, label)
			end)
		end
	end)
end)
