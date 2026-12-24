--- tests/unit/ai/ui/prompt_editor/test_construction_reentry.lua

--- ==============================================================================
--- MODULE: Prompt Editor Construction and Re-entrancy
--- DESCRIPTION:
--- Refusals and re-entrant calls while the window is being built or a context is
--- being published: nothing stays owned, and a stale call never reports success.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.ui.prompt_editor_fixture")

local with_editor, publish, post, messages = Fixture.with_editor, Fixture.publish, Fixture.post, Fixture.messages

--- Opens once, expects a refusal with one error line, then a clean retry.
--- @param options table Failing port behaviour.
--- @param expected string Error line.
local function refuses_then_recovers(options, expected)
	with_editor(options, function(editor, state)
		helpers.assert_eq(editor.open({ id = "A" }, function() end), false)
		helpers.assert_eq(messages(state, "error"), { expected })
		helpers.assert_eq(editor.scope_idle(), true)
		helpers.assert_eq(#messages(state, "info"), 1, "the retired candidate is closed")
		for key in pairs(options) do options[key] = nil end
		helpers.assert_eq(editor.open({ id = "B" }, function() end), true)
	end)
end

helpers.describe("prompt editor construction", function()
	helpers.it("refuses without a bridge, and owns nothing", function()
		local broken = {
			function() error("no bridge") end,
			function() return nil end,
		}
		for _, factory in ipairs(broken) do
			with_editor({ usercontent = factory }, function(editor, state)
				helpers.assert_eq(editor.open({ id = "A" }, function() end), false)
				helpers.assert_eq(messages(state, "error"), { "Error creating usercontent bridge." })
				helpers.assert_eq(editor.scope_idle(), true)
				helpers.assert_eq(#state.views, 0)
			end)
		end
	end)

	helpers.it("retires an open superseded while its bridge was being created", function()
		local editor_ref
		local nested
		local made = 0
		local options = {}
		options.usercontent = function()
			made = made + 1
			local bridge = {}
			function bridge:setCallback(fn) self.callback = fn; return self end
			if made == 1 then nested = editor_ref.open({ id = "B" }, function() end) end
			return bridge
		end
		with_editor(options, function(editor, state)
			editor_ref = editor
			helpers.assert_eq(editor.open({ id = "A" }, function() end), false)
			helpers.assert_eq(nested, true)
			helpers.assert_eq(#state.views, 1)
		end)
	end)

	helpers.it("refuses missing geometry and frame with their own error", function()
		refuses_then_recovers({ geometry_nil = true }, "Prompt editor geometry resolution failed.")
		refuses_then_recovers({ frame_nil = true }, "Prompt editor screen geometry resolution failed.")
	end)

	helpers.it("refuses a factory that raises", function()
		refuses_then_recovers({ before_created = function() error("factory") end },
			"Prompt editor native construction failed.")
	end)

	helpers.it("fails when the factory returns no window", function()
		with_editor({ no_view = true }, function(editor, state)
			helpers.assert_eq(editor.open({ id = "A" }, function() end), false)
			helpers.assert_eq(editor.scope_idle(), true)
			helpers.assert_eq(state.deletes, 1)
			helpers.assert_eq(#messages(state, "error"), 0)
		end)
	end)

	helpers.it("deletes a window the user closed while it was being built", function()
		with_editor({ during_show = function(_, spec) spec.on_close() end }, function(editor, state)
			helpers.assert_eq(editor.open({ id = "A" }, function() end), false)
			helpers.assert_eq(state.deletes, 1)
			helpers.assert_eq(editor.scope_idle(), true)
		end)
	end)

	helpers.it("answers the factory no when a close already retired the candidate", function()
		with_editor({ before_created = function(_, spec) spec.on_close() end }, function(editor, state)
			helpers.assert_eq(editor.open({ id = "A" }, function() end), false)
			helpers.assert_eq(state.created_answer, false)
			helpers.assert_eq(editor.scope_idle(), true)
		end)
	end)
end)

helpers.describe("prompt editor construction (2)", function()
	helpers.it("ignores page messages sent while the window is still being built", function()
		local holder = {}
		with_editor({ during_show = function()
			local state = holder.state
			state.bridges[1].callback({ body = { action = "cancel", edit_id = "A", epoch = 1 } })
		end }, function(editor, state)
			holder.state = state
			helpers.assert_eq(editor.open({ id = "A" }, function() end), true)
			helpers.assert_eq(state.deletes, 0)
		end)
	end)

	helpers.it("warns and refuses a re-entrant open during construction", function()
		local holder, nested = {}, nil
		with_editor({ during_show = function()
			nested = holder.editor.open({ id = "B" }, function() end)
		end }, function(editor, state)
			holder.editor = editor
			helpers.assert_eq(editor.open({ id = "A" }, function() end), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(messages(state, "warn"),
				{ "Prompt editor replacement refused; native construction is in progress." })
		end)
	end)

	helpers.it("gives up a rebind superseded while it was being logged", function()
		local holder, done = {}, false
		with_editor({ on_log = function(level)
			if level == "debug" and not done then
				done = true
				holder.nested = holder.editor.open({ id = "C" }, function() end)
			end
		end }, function(editor, state, hs_stub)
			holder.editor = editor
			editor.open({ id = "A" }, function() end)
			helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
			helpers.assert_eq(holder.nested, true)
			helpers.assert_eq(publish(state, hs_stub).edit_id, "C")
			helpers.assert_eq(#state.focuses, 1)
		end)
	end)

	helpers.it("gives up a rebind whose window was closed while it was being logged", function()
		local holder = {}
		with_editor({ on_log = function(level)
			if level == "debug" then holder.editor.close() end
		end }, function(editor, state)
			holder.editor = editor
			editor.open({ id = "A" }, function() end)
			helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
			helpers.assert_eq(#state.focuses, 0)
		end)
	end)

	helpers.it("does not submit a payload retired while it was being encoded", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() end)
			local encode = hs_stub.json.encode
			hs_stub.json.encode = function(value)
				editor.close()
				return encode(value)
			end
			helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
			helpers.assert_eq(#state.views[1].scripts, 0)
			helpers.assert_eq(#state.focuses, 0)
		end)
	end)
end)

helpers.describe("prompt editor construction (3)", function()
	helpers.it("names each JavaScript failure once per context", function()
		local cases = {
			{ eval = function() error("boom") end, line = "Prompt editor JavaScript submission raised (window=1, context=1); repeats suppressed for this context." },
			{ eval = function() return nil end, line = "Prompt editor JavaScript submission refused (window=1, context=1); repeats suppressed for this context." },
		}
		for _, case in ipairs(cases) do
			with_editor({ eval = case.eval }, function(editor, state)
				editor.open({ id = "A" }, function() end)
				state.views[1].options.on_navigation("didFinishNavigation")
				state.views[1].options.on_navigation("didFinishNavigation")
				helpers.assert_eq(messages(state, "error"), { case.line })
			end)
		end
	end)

	helpers.it("reports an encoder that returns no text as an encoding failure", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() end)
			hs_stub.json.encode = function() return 42 end
			state.views[1].options.on_navigation("didFinishNavigation")
			helpers.assert_eq(messages(state, "error"), {
				"Prompt editor JavaScript encoding failed (window=1, context=1); repeats suppressed for this context." })
			helpers.assert_eq(#state.views[1].scripts, 0)
		end)
	end)

	helpers.it("reports a script error answered before submission returns", function()
		with_editor(nil, function(editor, state)
			editor.open({ id = "A" }, function() end)
			local view = state.views[1]
			function view:evaluateJavaScript(script, completion)
				self.scripts[#self.scripts + 1] = script
				completion(nil, { message = "bad" })
				return self
			end
			helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
			helpers.assert_eq(messages(state, "error"), {
				"Prompt editor JavaScript execution failed (window=1, context=2); repeats suppressed for this context." })
		end)
	end)

	helpers.it("does not report the native no-error answer", function()
		with_editor(nil, function(editor, state)
			editor.open({ id = "A" }, function() end)
			state.views[1].options.on_navigation("didFinishNavigation")
			state.completion(nil, nil)
			state.completion(nil, { code = 0 })
			helpers.assert_eq(#messages(state, "error"), 0)
		end)
	end)

	helpers.it("keeps a window whose delete raised, and refuses to close it twice in one call", function()
		with_editor(nil, function(editor, state)
			editor.open({ id = "A" }, function() end)
			local view = state.views[1]
			local delete = view.delete
			function view:delete() error("stuck") end
			helpers.assert_eq(editor.close(), false)
			helpers.assert_contains(messages(state, "error")[1], "Prompt editor native delete raised:")
			helpers.assert_contains(messages(state, "error")[1], "stuck")
			view.delete = delete
			helpers.assert_eq(editor.close(), true)
		end)
	end)
end)

helpers.describe("prompt editor construction (4)", function()
	helpers.it("names the window of a refused bridge release", function()
		with_editor({ unbind_refuses = true }, function(editor, state)
			editor.open({ id = "A" }, function() end)
			helpers.assert_eq(editor.close(), false)
			helpers.assert_eq(messages(state, "error"),
				{ "Prompt editor bridge release did not commit (window=1): false." })
			state.options.unbind_refuses = false
			helpers.assert_eq(editor.close(), true)
			helpers.assert_eq(state.deletes, 1, "an accepted delete is never repeated")
		end)
	end)

	helpers.it("retries the retained bridge on a later cancel of the same page", function()
		with_editor({ unbind_refuses = true }, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() end)
			local context = publish(state, hs_stub)
			local view = state.views[1]
			local delete = view.delete
			function view:delete() error("stuck") end
			post(state, context, { action = "cancel" })
			helpers.assert_eq(editor.scope_idle(), false)
			view.delete = delete
			state.options.unbind_refuses = false
			post(state, context, { action = "bogus" })
			helpers.assert_eq(state.deletes, 0, "only save or cancel retry the close")
			post(state, context, { action = "cancel" })
			helpers.assert_eq(editor.scope_idle(), true)
		end)
	end)

	helpers.it("refuses a nested close while the native delete is running", function()
		with_editor(nil, function(editor, state)
			editor.open({ id = "A" }, function() end)
			local view = state.views[1]
			local delete, nested = view.delete, nil
			function view:delete()
				if nested == nil then nested = editor.close() end
				delete(self)
			end
			helpers.assert_eq(editor.close(), true)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(state.deletes, 1)
			helpers.assert_eq(#messages(state, "info"), 2)
		end)
	end)

	helpers.it("answers false to a close requested during construction", function()
		local holder, nested = {}, nil
		with_editor({ during_show = function() nested = holder.editor.close() end }, function(editor, state)
			holder.editor = editor
			helpers.assert_eq(editor.open({ id = "A" }, function() end), false)
			helpers.assert_eq(nested, false)
			helpers.assert_eq(state.deletes, 1, "the deferred close releases the finished window")
			helpers.assert_eq(editor.scope_idle(), true)
		end)
	end)

	helpers.it("publishes nothing to a page that loads before its window is known", function()
		with_editor({ before_created = function(_, spec) spec.on_navigation("didFinishNavigation") end },
			function(editor, state)
				helpers.assert_eq(editor.open({ id = "A" }, function() end), true)
				helpers.assert_eq(#messages(state, "error"), 0)
				helpers.assert_eq(#state.views[1].scripts, 0)
			end)
	end)

	helpers.it("keeps the returned window when the factory skips the creation notice", function()
		with_editor({ skip_created = true }, function(editor, state)
			helpers.assert_eq(editor.open({ id = "A" }, function() end), true)
			helpers.assert_eq(editor.close(), true)
			helpers.assert_eq(state.deletes, 1)
		end)
	end)
end)

helpers.describe("prompt editor construction (5)", function()
	helpers.it("submits only the newest context when a rebind happens during encoding", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() end)
			local encode, nested = hs_stub.json.encode, false
			hs_stub.json.encode = function(value)
				if not nested then
					nested = true
					editor.open({ id = "C" }, function() end)
				end
				return encode(value)
			end
			helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
			helpers.assert_eq(#state.views[1].scripts, 1)
			helpers.assert_eq(hs_stub.json.decode(state.views[1].scripts[1]:match("^init%((.*)%)$")).edit_id, "C")
			helpers.assert_eq(#state.focuses, 1)
		end)
	end)

	helpers.it("refuses a rebind whose context cannot be encoded", function()
		with_editor(nil, function(editor, state, hs_stub)
			editor.open({ id = "A" }, function() end)
			hs_stub.json.encode = function() return nil end
			helpers.assert_eq(editor.open({ id = "B" }, function() end), false)
			helpers.assert_eq(#state.focuses, 0)
		end)
	end)

	helpers.it("withdraws the factory's currency while a refused close is retained", function()
		with_editor(nil, function(editor, state)
			editor.open({ id = "A" }, function() end)
			local view = state.views[1]
			function view:delete() error("stuck") end
			helpers.assert_eq(editor.close(), false)
			helpers.assert_eq(view.options.is_current(), false)
		end)
	end)
end)
