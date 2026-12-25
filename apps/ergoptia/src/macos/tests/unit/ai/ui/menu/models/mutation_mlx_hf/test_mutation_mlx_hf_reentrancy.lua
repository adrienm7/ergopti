--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_reentrancy.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Reentrancy Mutation Guards
--- DESCRIPTION:
--- Pins a flow against PAUSE, lost authority and nested native callbacks landing
--- inside its own construction, delivery and release boundaries.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

--- Side effects a revoked flow may no longer start.
local EFFECTS = { app_lookup = true, activate = true, usercontent = true,
	title = true, show_webview = true }

helpers.describe("MLX HuggingFace lost authority", function()
	helpers.it("starts no further effect from whichever authority read fails", function()
		for failing = 2, 14 do
			with(nil, function(fx)
				local revoked_after
				fx.authorized_hook = function(read)
					if read >= failing then revoked_after = revoked_after or #fx.events end
					return read < failing
				end
				if fx.prompt() then fx.timers[1].fire() end
				for index = (revoked_after or #fx.events) + 1, #fx.events do
					local entry = fx.events[index]
					helpers.assert_true(not EFFECTS[entry[1]] and entry[2] ~= "function",
						"read " .. failing .. " still ran " .. entry[1])
				end
				if revoked_after then helpers.assert_eq(fx.settles, 1, "read " .. failing) end
			end)
		end
	end)

	helpers.it("never delivers an admission refusal to a recovered authority", function()
		with(nil, function(fx)
			fx.authorized_hook = function(read) return read > 1 end
			helpers.assert_eq(fx.prompt(), false)
			helpers.assert_eq(fx.terminals, {})
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("revokes the flow itself on PAUSE, whatever the provenance says", function()
		with(nil, function(fx)
			fx.open_prompt()
			local seen = fx.capture_token()
			fx.delete_hook = function() return false end
			fx.pause_join(fx.child)
			helpers.assert_eq(fx.options.is_current(), false)
			fx.send("open_link")
			fx.validate("hf_x")
			helpers.assert_eq(#fx.of("openURL"), 0)
			helpers.assert_eq(seen, {})
		end)
	end)

	helpers.it("cancels a window timer armed as authority vanished", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.after_hook = function() fx.authorized = false end
			helpers.assert_eq(fx.options.schedule_after(0.5, function() end, "focus"), false)
			helpers.assert_eq(fx.timers[2].cancels, 1)
		end)
	end)
end)

helpers.describe("MLX HuggingFace PAUSE inside a boundary", function()
	--- Runs PAUSE from inside one boundary and asserts it stays pending there.
	local function pending_inside(arrange, drive)
		with(nil, function(fx)
			local during, settles
			arrange(fx, function()
				if during == nil then
					during = "running"
					during = fx.pause()
					settles = fx.settles
				end
			end)
			drive(fx)
			helpers.assert_eq(during, false)
			helpers.assert_eq(settles, 0, "not settled under its own boundary")
		end)
	end

	local function open(fx) fx.open_prompt() end

	helpers.it("waits for the application lookup", function()
		pending_inside(function(fx, pause) fx.app_hook = pause end, open)
	end)

	helpers.it("waits for the prompt timer being armed", function()
		pending_inside(function(fx, pause) fx.after_hook = function() pause() end end,
			function(fx) fx.prompt() end)
	end)

	helpers.it("waits for the task constructor", function()
		pending_inside(function(fx, pause) fx.native_hook = function() pause() end end,
			function(fx) fx.obj._process_hf_token("hf_x", fx.on_done) end)
	end)

	helpers.it("waits for a terminal delivered outside any native callback", function()
		pending_inside(function(fx, pause)
			fx.done_hook = pause
			fx.deps.active_tasks.hf_login = {}
		end, function(fx) fx.obj._process_hf_token("hf_x", fx.on_done) end)
	end)
end)

helpers.describe("MLX HuggingFace nested callbacks", function()
	helpers.it("delivers only after the outermost window callback returns", function()
		for _, fired in ipairs({ false, true }) do
			with(nil, function(fx)
				fx.open_prompt()
				if fired then
					fx.options.schedule_after(0.5, function() end, "focus")
					fx.timers[2].fire()
				end
				local during
				fx.delete_hook = function(_, options)
					options.on_close()
					during = #fx.terminals
					return true
				end
				fx.send("cancel")
				helpers.assert_eq(during, 0, "timer fired first: " .. tostring(fired))
				helpers.assert_eq(fx.terminals, { false })
			end)
		end
	end)

	helpers.it("accepts a delete that closed the window yet answered false", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.delete_hook = function(_, options)
				options.on_close()
				return false
			end
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.errors, {})
		end)
	end)

	helpers.it("still cancels window timers on a close that follows a failed PAUSE", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.schedule_after(0.5, function() end, "focus")
			fx.cancel_hook = function() return false end
			local nested
			fx.delete_hook = function()
				if not nested then
					nested = true
					fx.pause()
				end
				return false
			end
			helpers.assert_eq(fx.pause(), false)
			local cancels = fx.timers[2].cancels
			fx.options.on_close()
			helpers.assert_eq(fx.timers[2].cancels, cancels + 1)
		end)
	end)

	helpers.it("does not continue a close from inside its own bridge release", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			fx.open_prompt()
			local successor
			fx.set_callback_hook = function(_, fn)
				if fn == nil and successor == nil then
					successor = "running"
					successor = fx.prompt()
					fx.processed_inside = #seen
				end
			end
			fx.validate("hf_once")
			helpers.assert_eq(successor, false)
			helpers.assert_eq(fx.processed_inside, 0)
			helpers.assert_eq(#seen, 1)
			helpers.assert_eq(fx.labels(), {})
		end)
	end)
end)
