--- tests/unit/ai/ui/menu/models/mutation_mlx_hf/test_mutation_mlx_hf_outcomes.lua

--- ==============================================================================
--- MODULE: MLX HuggingFace Flow Outcome Mutation Guards
--- DESCRIPTION:
--- Pins whole-flow outcomes: the window-to-task hand-off, retried releases,
--- refused commitments and the module's own globals.
--- ==============================================================================

local helpers = require("tests.helpers")
local fixture = require("tests.support.ai.models_mutation.mlx_hf_fixture")
local with = fixture.with

helpers.describe("MLX HuggingFace window to task", function()
	helpers.it("succeeds when the validated token's task succeeds", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.validate("hf_typed")
			fx.options.on_close()
			helpers.assert_eq(fx.terminals, {}, "the running task owns the flow")
			fx.tasks[1]:complete(0)
			helpers.assert_eq(fx.terminals, { true })
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("leaks no global through a whole login", function()
		local before = {}
		for name in pairs(_G) do before[name] = true end
		with(nil, function(fx)
			fx.open_prompt()
			fx.options.schedule_after(0.5, function() end, "focus")
			fx.validate("hf_typed")
			fx.tasks[1]:complete(0)
		end)
		for name in pairs(_G) do
			helpers.assert_true(before[name] == true, "leaked global " .. tostring(name))
		end
	end)

	helpers.it("refuses a settled flow handed back to token processing", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.send("cancel")
			helpers.assert_eq(fx.obj._process_hf_token("hf_x", fx.on_done, fx.child), false)
			helpers.assert_eq(#fx.of("native"), 0)
		end)
	end)

	helpers.it("deletes once for an empty token, keeping its reason", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.delete_hook = function() return false end
			fx.validate("")
			helpers.assert_eq(fx.webview.deletes, 1)
			fx.options.on_close()
			helpers.assert_eq(fx.labels(), { "HuggingFace empty-token result" })
		end)
	end)

	helpers.it("holds a validated token while the bridge release is refused", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			fx.open_prompt()
			fx.set_callback_hook = function(_, fn) if fn == nil then return false end end
			fx.validate("hf_typed")
			helpers.assert_eq(seen, {})
		end)
	end)
end)

helpers.describe("MLX HuggingFace retried releases", function()
	helpers.it("lets a second PAUSE release a refused bridge", function()
		with(nil, function(fx)
			fx.open_prompt()
			fx.set_callback_hook = function(_, fn) if fn == nil then return false end end
			helpers.assert_eq(fx.pause(), false)
			fx.set_callback_hook = nil
			helpers.assert_eq(fx.pause(), true)
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("keeps an unreleased bridge inert when no window ever opened", function()
		with(nil, function(fx)
			fx.show_hook = function() return nil end
			fx.set_callback_hook = function(_, fn) if fn == nil then return false end end
			fx.open_prompt()
			fx.send("open_link")
			helpers.assert_eq(#fx.of("openURL"), 0)
		end)
	end)

	helpers.it("delivers a failed factory's terminal when its timer ends", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.schedule_after(0.5, function() end, "focus")
				return nil
			end
			fx.open_prompt()
			helpers.assert_eq(fx.terminals, {}, "the armed timer owns the flow")
			fx.timers[2].fire()
			helpers.assert_eq(fx.terminals, { false })
			helpers.assert_eq(fx.settles, 1)
		end)
	end)

	helpers.it("does not wait for a window timer that never armed", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				fx.after_hook = function() error("after") end
				options.schedule_after(0.5, function() end, "focus")
				return nil
			end
			fx.open_prompt()
			helpers.assert_eq(fx.terminals, { false })
		end)
	end)

	helpers.it("reports a failed factory window whose delete is only accepted", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return nil
			end
			fx.delete_hook = function() return true end
			fx.open_prompt()
			fixture.assert_logged(fx.messages(), "HuggingFace failed webview factory remains owned: ")
		end)
	end)

	helpers.it("reports nothing when a failed factory window deletes cleanly", function()
		with(nil, function(fx)
			fx.show_hook = function(options)
				options.on_webview_created(fixture.new_webview(fx, options))
				return nil
			end
			fx.open_prompt()
			helpers.assert_eq(fx.errors, {})
		end)
	end)
end)

helpers.describe("MLX HuggingFace commitment and task edges", function()
	helpers.it("opens nothing for a delivery that preceded a refused commitment", function()
		with(nil, function(fx)
			fx.after_hook = function(timer)
				timer.fire()
				return timer.handle, false
			end
			helpers.assert_eq(fx.prompt(), false)
			helpers.assert_eq(#fx.of("usercontent"), 0)
		end)
		with(nil, function(fx)
			fx.open_prompt()
			fx.after_hook = function(timer)
				timer.fire()
				return timer.handle, false
			end
			local ran = 0
			fx.options.schedule_after(0.5, function() ran = ran + 1 end, "focus")
			helpers.assert_eq(ran, 0)
		end)
	end)

	helpers.it("does not signal again after an accepted refusal signal", function()
		with(nil, function(fx)
			fx.start_hook = function() return false end
			fx.obj._process_hf_token("hf_x", fx.on_done)
			fx.pause()
			helpers.assert_eq(#fx.of("terminate"), 1)
		end)
	end)

	helpers.it("settles on a buffered completion even if the probe still says running", function()
		with(nil, function(fx)
			fx.start_hook = function(task)
				task.done(0)
				return false
			end
			fx.obj._process_hf_token("hf_x", fx.on_done)
			helpers.assert_eq(#fx.of("terminate"), 0)
			helpers.assert_eq(fx.terminals, { false })
		end)
	end)

	helpers.it("treats a token file that cannot be read as absent", function()
		with(nil, function(fx)
			local seen = fx.capture_token()
			fx.token_file = false
			fx.open_prompt()
			fx.validate("")
			helpers.assert_eq(seen, {})
			helpers.assert_eq(fx.labels(), { "HuggingFace empty-token result" })
		end)
	end)

	helpers.it("reads the token file from the root when HOME is unset", function()
		local saved = os.getenv
		os.getenv = function(name)
			if name == "HOME" then return nil end
			return saved(name)
		end
		local ok, err = xpcall(function()
			with(nil, function(fx)
				fx.open_prompt()
				helpers.assert_eq(fx.file_opens[1].path, "/.huggingface/token")
			end)
		end, debug.traceback)
		os.getenv = saved
		assert(ok, err)
	end)
end)
