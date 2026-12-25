--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_release.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Token Window Release Mutation Guards
--- DESCRIPTION:
--- Pins how the token window, its script callback and its timers are released:
--- natural close, refused deletion, PAUSE and the owned UI timers.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

local CLOSE = "HuggingFace prompt close"

helpers.describe("MLX HuggingFace token window release (1)", function()
	helpers.it("reports the natural close once", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.on_close()
			fx.options.on_close()
			helpers.assert_eq(fx.labels(), { CLOSE })
			helpers.assert_eq(fx.of("setCallback"), { { "setCallback", "function" },
				{ "setCallback", "nil" } })
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(fx.errors, {})
		end)
	end)

	for label, hook in pairs({
		["false"] = function() return false end,
		["nil"] = function() return nil end,
		["raising"] = function() error("release boom") end,
	}) do
		helpers.it("keeps the flow owned while the bridge release is " .. label, function()
			with(nil, function(fx)
				fx.open_prompt()
				fx.set_callback_hook = function(_, fn) if fn == nil then return hook() end end
				fx.options.on_close()
				helpers.assert_eq(fx.settles, 0)
				helpers.assert_eq(fx.terminals, {})
				fixture.assert_logged(fx.messages(), "HuggingFace script callback release refused: ")
				fx.set_callback_hook = nil
				helpers.assert_eq(fx.prompt(), true, "the successor retries the release")
				helpers.assert_eq(fx.labels(), { CLOSE })
				helpers.assert_eq(fx.settles, 1)
			end)
		end)
	end

	helpers.it("does not release the bridge re-entrantly", function()
		with(nil, function(fx)
			fx.open_prompt()
			local during
			fx.set_callback_hook = function(_, fn)
				if fn == nil and during == nil then
					during = "pending"
					during = fx.pause()
				end
			end
			fx.options.on_close()
			helpers.assert_eq(during, false)
			helpers.assert_eq(#fx.of("setCallback"), 2)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	for label, hook in pairs({
		["returns false"] = function() return false end,
		["returns nil"] = function() return nil end,
		["raises"] = function() error("delete boom") end,
	}) do
		helpers.it("retries a delete that " .. label, function()
			with(nil, function(fx)
				fx.open_prompt()
				fx.delete_hook = hook
				helpers.assert_eq(fx.pause(), false)
				fixture.assert_logged(fx.messages(), "HuggingFace token webview deletion refused: ")
				fx.delete_hook = nil
				helpers.assert_eq(fx.pause(), true)
				helpers.assert_eq(fx.webview.deletes, 2)
			end)
		end)
	end
end)

helpers.describe("MLX HuggingFace token window release (2)", function()
	helpers.it("waits for the close callback of an accepted delete", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.delete_hook = function() return true end
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.webview.deletes, 1, "one native delete in flight")
			helpers.assert_eq(fx.errors, {})
			fx.options.on_close()
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("accepts a stripped metatable as a destroyed window", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.delete_hook = function(view) setmetatable(view, nil) return nil end
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(fx.errors, {})
		end)
	end)

	helpers.it("does not read a window without a metatable as destroyed", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				local view = { delete = function() return false end }
				options.on_webview_created(view)
				return view
			end
			fx.open_prompt()
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.settles, 0)
		end)
	end)

	helpers.it("refuses a window that has no delete method", function()
		with(nil, function(fx)
			local view = {}
			fx.show_hook = function(options)
				options.on_webview_created(view)
				return view
			end
			fx.open_prompt()
			helpers.assert_eq(fx.pause(), false)
			fixture.assert_logged(fx.messages(), "HuggingFace token webview deletion refused: ",
				"HuggingFace token webview has no delete method")
		end)
	end)

	helpers.it("drops a validated token when PAUSE takes over the delete", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			fx.open_prompt()
			fx.delete_hook = function() return false end
			fx.validate("hf_pending")
			fx.delete_hook = nil
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(seen, {})
			helpers.assert_eq(fx.terminals, {})
		end)
	end)
end)

helpers.describe("MLX HuggingFace token window release (3)", function()
	helpers.it("drops a validated token when authority is lost before close", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			fx.open_prompt()
			fx.delete_hook = function() return true end
			fx.validate("hf_pending")
			fx.authorized = false
			fx.options.on_close()
			helpers.assert_eq(seen, {})
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(fx.terminals, {})
		end)
	end)

	for label, answer in pairs({
		["refused"] = function() return false end,
		["truthy"] = function() return "yes" end,
		["raising"] = function() error("dispatch") end,
	}) do
		helpers.it("terminates when token processing is " .. label, function()
			with(nil, function(fx)
				fx.obj._process_hf_token = answer
				fx.open_prompt()
				fx.validate("hf_typed")
				helpers.assert_eq(fx.labels(),
					{ "HuggingFace token-processing dispatch refusal" })
				helpers.assert_eq(fx.terminals, { false })
				helpers.assert_eq(fx.settles, 1)
			end)
		end)
	end
end)

--- Opens the window and schedules one owned UI timer through its factory option.
local function scheduled(fx, callback)
	fx.open_prompt()
	return fx.options.schedule_after(0.5, callback or function() fx.event("business") end,
		"focus")
end

local refusals = {
	["a raising scheduler"] = { after = function() error("after") end, cancels = 0 },
	["a missing handle"] = { after = function() return nil, true end, cancels = 0 },
	["an uncommitted timer"] = {
		after = function(timer) return timer.handle, false end, cancels = 1 },
	["a refused observer"] = { observe = function() return false end, cancels = 1 },
	["a truthy observer receipt"] = { observe = function() return "yes" end, cancels = 1 },
	["a raising observer"] = { observe = function() error("observer") end, cancels = 1 },
}

helpers.describe("MLX HuggingFace window timers (1)", function()
	helpers.it("runs the callback once, after settlement", function()
		with(nil, function(fx)
			helpers.assert_eq(scheduled(fx), true)
			local timer = fx.timers[2]
			helpers.assert_eq(timer.delay, 0.5)
			timer.fn()
			helpers.assert_eq(#fx.of("business"), 0)
			timer.settle()
			helpers.assert_eq(#fx.of("business"), 1)
			timer.fn()
			helpers.assert_eq(#fx.of("business"), 1)
		end)
		with(nil, function(fx)
			scheduled(fx)
			fx.timers[2].settle()
			helpers.assert_eq(#fx.of("business"), 0)
			fx.timers[2].fn()
			helpers.assert_eq(#fx.of("business"), 1)
		end)
	end)

	helpers.it("releases a delivered timer so the flow can settle", function()
		with(nil, function(fx)
			scheduled(fx)
			fx.timers[2].fire()
			fx.send("cancel")
			helpers.assert_eq(fx.settles, 1)
			helpers.assert_eq(fx.timers[2].cancels, 0)
		end)
	end)

	helpers.it("runs a callback delivered while being armed, after commitment", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.after_hook = function(timer)
				timer.fire()
				helpers.assert_eq(#fx.of("business"), 0)
			end
			helpers.assert_eq(fx.options.schedule_after(0.5,
				function() fx.event("business") end, "focus"), true)
			helpers.assert_eq(#fx.of("business"), 1)
		end)
	end)

	helpers.it("refuses a non-function callback and a revoked flow", function()
		with(nil, function(fx)
			fx.open_prompt()
			helpers.assert_eq(fx.options.schedule_after(0.5, "nope", "focus"), false)
			fx.authorized = false
			helpers.assert_eq(fx.options.schedule_after(0.5, function() end, "focus"), false)
			helpers.assert_eq(#fx.timers, 1)
		end)
	end)

	helpers.it("logs a raising callback and still releases the timer", function()
		with(nil, function(fx)
			scheduled(fx, function() error("timer boom") end)
			fx.timers[2].fire()
			fixture.assert_logged(fx.messages(), "HuggingFace focus callback raised: ", "timer boom")
			fx.send("cancel")
			helpers.assert_eq(fx.settles, 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace window timers (2)", function()
	helpers.it("does not run business after authority is lost", function()
		with(nil, function(fx)
			scheduled(fx)
			fx.authorized = false
			fx.timers[2].fire()
			helpers.assert_eq(#fx.of("business"), 0)
			helpers.assert_eq(fx.errors, {})
		end)
	end)

	helpers.it("cancels window timers on a natural close", function()
		with(nil, function(fx)
			scheduled(fx)
			fx.options.on_close()
			helpers.assert_eq(fx.timers[2].cancels, 1)
			helpers.assert_eq(fx.labels(), { CLOSE })
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("cancels each window timer once on PAUSE", function()
		with(nil, function(fx)
			scheduled(fx)
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.timers[2].cancels, 1)
		end)
		with(nil, function(fx)
			scheduled(fx)
			fx.cancel_hook = function() return false end
			helpers.assert_eq(fx.pause(), false)
			helpers.assert_eq(fx.timers[2].cancels, 1)
		end)
	end)

	for label, hook in pairs({
		["false"] = function() return false end,
		["truthy"] = function() return "yes" end,
		["raising"] = function() error("cancel") end,
	}) do
		helpers.it("holds the close terminal while a cancel is " .. label, function()
			with(nil, function(fx)
				scheduled(fx)
				fx.cancel_hook = hook
				fx.options.on_close()
				helpers.assert_eq(fx.terminals, {})
				helpers.assert_eq(fx.settles, 0)
				fx.timers[2].settle()
				helpers.assert_eq(fx.labels(), { CLOSE })
				helpers.assert_eq(fx.settles, 1)
				helpers.assert_eq(#fx.of("business"), 0)
			end)
		end)
	end

	helpers.it("waits for every window timer before continuing", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			scheduled(fx)
			fx.options.schedule_after(0.5, function() end, "second")
			fx.cancel_hook = function() return false end
			fx.validate("hf_typed")
			fx.timers[2].settle()
			helpers.assert_eq(seen, {}, "one timer is still owned")
			fx.timers[3].settle()
			helpers.assert_eq(seen[1] and seen[1].token, "hf_typed")
			helpers.assert_eq(#seen, 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace window timers (3)", function()
	helpers.it("reports a PAUSE from inside the callback as unsettled", function()
		with(nil, function(fx)
			local during
			scheduled(fx, function() during = fx.pause() end)
			fx.timers[2].fire()
			helpers.assert_eq(during, false)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("reports a PAUSE during arming as unsettled", function()
		with(nil, function(fx)
			fx.open_prompt()
			local during
			fx.after_hook = function() during = fx.pause() end
			helpers.assert_eq(fx.options.schedule_after(0.5, function() end, "focus"), false)
			helpers.assert_eq(during, false)
			helpers.assert_eq(fx.timers[2].cancels, 1)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	for label, case in pairs(refusals) do
		helpers.it("refuses " .. label .. " and releases it", function()
			with(nil, function(fx)
				fx.open_prompt()
				fx.after_hook, fx.observe_hook = case.after, case.observe
				helpers.assert_eq(fx.options.schedule_after(0.5,
					function() fx.event("business") end, "focus"), false)
				helpers.assert_eq(fx.timers[2].cancels, case.cancels)
				fx.timers[2].fn()
				helpers.assert_eq(#fx.of("business"), 0)
				fx.send("cancel")
				helpers.assert_eq(fx.settles, 1)
			end)
		end)
	end

	helpers.it("retains a refused timer until it stops", function()
		for _, answer in ipairs({ false, "yes" }) do
			with(nil, function(fx)
				fx.open_prompt()
				fx.after_hook = function(timer) return timer.handle, false end
				fx.cancel_hook = function() return answer end
				fx.options.schedule_after(0.5, function() end, "focus")
				fx.send("cancel")
				helpers.assert_eq(fx.settles, 0)
			end)
		end
	end)
end)
