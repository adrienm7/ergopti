--- tests/unit/ai/ui/prompt_editor/test_window_contract.lua

--- ==============================================================================
--- MODULE: Prompt Editor Window and Context Contract
--- DESCRIPTION:
--- The exact native window options, the form payload published for a new or an
--- edited profile, rebinding an open window, and the close paths.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.prompt_editor_fixture")

local with_editor, publish, post, messages = Fixture.with_editor, Fixture.publish, Fixture.post, Fixture.messages

helpers.describe("prompt editor window contract", function()
	helpers.it("asks the factory for the manifest geometry, the shared assets and a utility window", function()
		with_editor(nil, function(editor, state)
			helpers.assert_eq(editor.open(nil, function() end), true)
			helpers.assert_eq(state.bridge_names, { "prompt_bridge" })
			helpers.assert_eq(state.geometry_names, { "prompt_editor" })
			helpers.assert_eq(state.frames, { { 640, 480 } })
			helpers.assert_eq(state.shared_path, "ui/prompt_editor")
			local spec = state.views[1].options
			helpers.assert_eq(spec.delete_on_close, true)
			helpers.assert_eq(spec.frame, { marker = "frame" })
			helpers.assert_eq(spec.title, "t:prompt_editor.title_new")
			helpers.assert_eq(spec.style_masks, { "titled", "closable", "resizable", "utility" })
			helpers.assert_true(spec.usercontent == state.bridges[1])
			helpers.assert_eq(spec.assets_dir, "/shared/ui/prompt_editor/")
			helpers.assert_eq(spec.is_current(), true)
			helpers.assert_eq(state.created_answer, true)
			helpers.assert_eq(messages(state, "info"), { "Prompt editor opened successfully." })
			helpers.assert_eq(state.logs[1].module, "prompt_editor")
			helpers.assert_eq(editor.scope_idle(), false)
			helpers.assert_eq(editor.close(), true)
			helpers.assert_eq(spec.is_current(), false)
			helpers.assert_eq(editor.scope_idle(), true)
			helpers.assert_eq(messages(state, "info")[2], "Prompt editor closed.")
			helpers.assert_eq(state.bridges[1].callback, nil)
			helpers.assert_eq(editor.close(), true, "nothing left to close is a success")
			helpers.assert_eq(state.deletes, 1)
		end)
	end)

	helpers.it("publishes an empty new-profile form with the localized placeholder", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open(nil, function() end)
			local payload = publish(state, hs_stub)
			helpers.assert_eq(payload.edit_id, "")
			helpers.assert_eq(payload.title, "t:prompt_editor.title_new")
			helpers.assert_eq(payload.name, "")
			helpers.assert_eq(payload.mode, "parallel")
			helpers.assert_eq(payload.prompt, "t:prompt_editor.placeholder_prompt")
			helpers.assert_eq(payload.epoch, 1)
		end)
	end)

	helpers.it("publishes the edited profile's own fields", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = "p1", label = "Mine", batch = true, raw_prompt = "Say {context}" }, function() end)
			local payload = publish(state, hs_stub)
			helpers.assert_eq(payload.edit_id, "p1")
			helpers.assert_eq(payload.title, "t:prompt_editor.title_edit")
			helpers.assert_eq(payload.name, "Mine")
			helpers.assert_eq(payload.mode, "batch")
			helpers.assert_eq(payload.prompt, "Say {context}")
			helpers.assert_eq(state.views[1].options.title, "t:prompt_editor.title_edit")
		end)
	end)

	helpers.it("replaces unusable stored fields with the form defaults", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = 7, label = 8, batch = "yes", raw_prompt = 9 }, function() end)
			local payload = publish(state, hs_stub)
			helpers.assert_eq(payload.edit_id, "")
			helpers.assert_eq(payload.name, "")
			helpers.assert_eq(payload.mode, "parallel")
			helpers.assert_eq(payload.prompt, "t:prompt_editor.placeholder_prompt")
		end)
	end)

	helpers.it("treats a non-table as a new profile", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open("not a profile", function() end)
			helpers.assert_eq(publish(state, hs_stub).title, "t:prompt_editor.title_new")
		end)
	end)
end)

helpers.describe("prompt editor window contract (2)", function()
	helpers.it("saves under the edited identity, or a fresh custom one, with the trimmed name", function()
		with_editor(nil, function(editor, state, hs_stub)
			local saved
			editor.open({ id = "p1" }, function(profile) saved = profile end)
			post(state, publish(state, hs_stub), { action = "save", name = " N ", prompt = " p ", batch = false })
			helpers.assert_eq(saved, { id = "p1", label = "N", batch = false, raw_prompt = " p " })
			helpers.assert_eq(state.labels, { { "prompt_editor", "Prompt editor save" } })
			editor.open(nil, function(profile) saved = profile end)
			post(state, publish(state, hs_stub), { action = "save", name = "N", prompt = "p", batch = true })
			helpers.assert_true(saved.id:match("^custom_%d+_%d%d%d%d$") ~= nil, saved.id)
			helpers.assert_eq(saved.batch, true)
		end)
	end)

	helpers.it("builds the new identity from the clock and a four-digit draw", function()
		with_editor(nil, function(editor, state, hs_stub)
			local time, random = os.time, math.random
			local bounds, saved
			os.time = function() return 1234 end
			math.random = function(low, high) bounds = { low, high }; return 4321 end
			local ok, err = pcall(function()
				editor.open(nil, function(profile) saved = profile end)
				post(state, publish(state, hs_stub), { action = "save", name = "N", prompt = "p", batch = false })
			end)
			os.time, math.random = time, random
			if not ok then error(err, 0) end
			helpers.assert_eq(saved.id, "custom_1234_4321")
			helpers.assert_eq(bounds, { 1000, 9999 })
		end)
	end)

	helpers.it("publishes only when the page finished loading, and always lets navigation proceed", function()
		with_editor(nil, function(editor, state)
			editor.open({ id = "A" }, function() end)
			local spec = state.views[1].options
			helpers.assert_eq(spec.on_navigation("didStartNavigation"), true)
			helpers.assert_eq(#state.views[1].scripts, 0)
			helpers.assert_eq(spec.on_navigation("didFinishNavigation"), true)
			helpers.assert_eq(#state.views[1].scripts, 1)
			editor.close()
			helpers.assert_eq(spec.on_navigation("didFinishNavigation"), true)
			helpers.assert_eq(#state.views[1].scripts, 1, "a closed window receives no context")
		end)
	end)

	helpers.it("rebinds the open window to the next profile and focuses it", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() end)
			local first = publish(state, hs_stub)
			helpers.assert_eq(editor.open({ id = "B", label = "Second" }, function() end), true)
			helpers.assert_eq(#state.views, 1)
			helpers.assert_eq(#state.bridges, 1)
			helpers.assert_eq(messages(state, "debug"), { "Rebinding the open prompt editor to 'B' (epoch=2)." })
			local script = state.views[1].scripts[2]
			local payload = hs_stub.json.decode(script:match("^init%((.*)%)$"))
			helpers.assert_eq(payload.name, "Second")
			helpers.assert_eq(payload.epoch, first.epoch + 1)
			helpers.assert_eq(#state.focuses, 1)
			helpers.assert_true(state.focuses[1].view == state.views[1])
			helpers.assert_eq(state.focuses[1].exact, false)
			helpers.assert_eq(state.focuses[1].opts.is_current(), true)
			editor.open({ id = "C" }, function() end)
			helpers.assert_eq(state.focuses[1].opts.is_current(), false, "a superseded context loses focus rights")
			helpers.assert_eq(state.focuses[2].opts.is_current(), true)
			editor.close()
			helpers.assert_eq(state.focuses[2].opts.is_current(), false)
		end)
	end)
end)

helpers.describe("prompt editor window contract (3)", function()
	helpers.it("accepts a rebind of a window whose view the user already closed without a push", function()
		with_editor({ unbind_refuses = true }, function(editor, state)
			editor.open({ id = "A" }, function() end)
			state.views[1].options.on_close()
			helpers.assert_eq(editor.scope_idle(), false)
			helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
			helpers.assert_eq(messages(state, "warn"),
				{ "Prompt editor replacement refused; candidate cleanup remains pending." })
			state.options.unbind_refuses = false
			helpers.assert_eq(editor.open({ id = "C" }, function() end), true)
			helpers.assert_eq(#state.views, 2)
		end)
	end)

	helpers.it("closes the window when the page cancels, and ignores what follows", function()
		with_editor(nil, function(editor, state, hs_stub)
			local saves = 0
			editor.open({ id = "A" }, function() saves = saves + 1 end)
			local context = publish(state, hs_stub)
			local callback = state.bridges[1].callback
			post(state, context, { action = "cancel" })
			helpers.assert_eq(state.deletes, 1)
			helpers.assert_eq(editor.scope_idle(), true)
			callback({ body = { action = "save", edit_id = context.edit_id, epoch = context.epoch,
				name = "N", prompt = "p", batch = false } })
			helpers.assert_eq(saves, 0)
		end)
	end)

	helpers.it("ignores malformed messages and messages for another target", function()
		with_editor(nil, function(editor, state, hs_stub)
			local saves = 0
			editor.open({ id = "A" }, function() saves = saves + 1 end)
			local context = publish(state, hs_stub)
			local callback = state.bridges[1].callback
			callback(nil)
			callback(7)
			callback("save")
			callback({ body = "save" })
			callback({})
			post(state, context, { action = "cancel", edit_id = "other" })
			post(state, context, { action = "cancel", epoch = context.epoch + 1 })
			post(state, context, { action = "save", edit_id = "other", name = "N", prompt = "p", batch = false })
			helpers.assert_eq(saves, 0)
			helpers.assert_eq(state.deletes, 0)
			helpers.assert_eq(#messages(state, "warn"), 0)
			post(state, context, { action = "bogus" })
			helpers.assert_eq(messages(state, "warn"), { "Ignoring unknown prompt editor action 'bogus'." })
		end)
	end)

	helpers.it("stays open after a throwing or refusing save and accepts the retry", function()
		for _, outcome in ipairs({ "false", "throw" }) do
			with_editor(nil, function(editor, state, hs_stub)
				local calls = 0
				editor.open({ id = "A" }, function()
					calls = calls + 1
					if calls == 1 then
						if outcome == "throw" then error("write refused") end
						return false
					end
					return nil
				end)
				local context = publish(state, hs_stub)
				local fields = { action = "save", name = "N", prompt = "p", batch = false }
				post(state, context, fields)
				helpers.assert_eq(state.deletes, 0, outcome)
				helpers.assert_eq(messages(state, "warn"), { "Prompt editor save was refused; keeping the editor open." })
				post(state, context, fields)
				helpers.assert_eq(calls, 2, outcome)
				helpers.assert_eq(state.deletes, 1, outcome)
			end)
		end
	end)
end)

helpers.describe("prompt editor window contract (4)", function()
	helpers.it("drops a second Save while the first is still being written", function()
		with_editor(nil, function(editor, state, hs_stub)
			local calls, context = 0, nil
			editor.open({ id = "A" }, function()
				calls = calls + 1
				if calls == 1 then
					post(state, context, { action = "save", name = "N", prompt = "p", batch = false })
				end
				return false
			end)
			context = publish(state, hs_stub)
			post(state, context, { action = "save", name = "N", prompt = "p", batch = false })
			helpers.assert_eq(calls, 1)
		end)
	end)

	helpers.it("warns about an invalid save with the exact reason", function()
		with_editor(nil, function(editor, state, hs_stub)
			local saves = 0
			editor.open({ id = "A" }, function() saves = saves + 1 end)
			local context = publish(state, hs_stub)
			post(state, context, { action = "save", name = 3, prompt = "p", batch = false })
			post(state, context, { action = "save", name = "N", prompt = 3, batch = false })
			helpers.assert_eq(saves, 0)
			helpers.assert_eq(messages(state, "warn"), {
				"Prompt editor save refused invalid scalar fields.",
				"Prompt editor save refused invalid scalar fields.",
			})
		end)
	end)

	helpers.it("tells the user about a refused save from deferred work", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() return false end)
			post(state, publish(state, hs_stub), { action = "save", name = "N", prompt = "p", batch = false })
			helpers.assert_eq(#state.deferred, 1)
			helpers.assert_eq(state.deferred[1].delay, 0)
			helpers.assert_eq(state.deferred[1].label, "prompt_editor.save_failed")
			state.deferred[1].callback()
			local alert = state.alerts[1]
			helpers.assert_eq({ alert[1], alert[2], alert[3], alert[4], alert[5] },
				{ "t:common.error_title", "t:prompt_editor.save_failed", "t:button.ok", nil, "critical" })
			helpers.assert_eq(alert.n, 5)
			helpers.assert_eq(#messages(state, "error"), 0)
		end)
	end)

	helpers.it("logs a failure to show or to schedule the refused-save notice", function()
		with_editor({ alert_throws = true }, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() return false end)
			post(state, publish(state, hs_stub), { action = "save", name = "N", prompt = "p", batch = false })
			state.deferred[1].callback()
			helpers.assert_eq(#messages(state, "error"), 1)
			helpers.assert_contains(messages(state, "error")[1], "The save failure could not be shown:")
			helpers.assert_contains(messages(state, "error")[1], "alert refused")
		end)
		with_editor({ schedule_refuses = true }, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() return false end)
			post(state, publish(state, hs_stub), { action = "save", name = "N", prompt = "p", batch = false })
			helpers.assert_eq(messages(state, "error"), { "The save failure notice could not be scheduled." })
		end)
	end)

	helpers.it("releases the window when the user closes it", function()
		with_editor(nil, function(editor, state)
			editor.open({ id = "A" }, function() end)
			state.views[1].options.on_close()
			helpers.assert_eq(editor.scope_idle(), true)
			helpers.assert_eq(state.deletes, 0, "the native window already consumed itself")
			helpers.assert_eq(state.bridges[1].callback, nil)
			state.views[1].options.on_close()
			helpers.assert_eq(#messages(state, "info"), 2)
		end)
	end)
end)

helpers.describe("prompt editor window contract (5)", function()
	helpers.it("ignores a late close notice of an earlier window", function()
		with_editor(nil, function(editor, state)
			editor.open({ id = "A" }, function() end)
			editor.close()
			editor.open({ id = "B" }, function() end)
			state.views[1].options.on_close()
			helpers.assert_eq(editor.scope_idle(), false)
			helpers.assert_eq(state.deletes, 1)
			helpers.assert_eq(state.views[2].options.is_current(), true)
		end)
	end)

	helpers.it("ignores page messages of an earlier window", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() end)
			local first = state.bridges[1].callback
			local context = publish(state, hs_stub)
			editor.close()
			editor.open({ id = "A" }, function() end)
			context = publish(state, hs_stub)
			local saves = 0
			editor.open({ id = "A" }, function() saves = saves + 1 end)
			context = publish(state, hs_stub)
			first({ body = { action = "save", edit_id = context.edit_id, epoch = context.epoch,
				name = "N", prompt = "p", batch = false } })
			helpers.assert_eq(saves, 0, "the old page must not write the new target")
			first({ body = { action = "cancel", edit_id = context.edit_id, epoch = context.epoch } })
			helpers.assert_eq(editor.scope_idle(), false)
			helpers.assert_eq(state.deletes, 1)
		end)
	end)
end)
