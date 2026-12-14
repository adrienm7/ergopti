--- tests/unit/core/ui/editors/test_context_replacement.lua

--- ==============================================================================
--- MODULE: Regression — singleton editor context replacement
--- DESCRIPTION:
--- Action and prompt editors are singleton windows, but every open request owns a
--- distinct target and callback. A second request must supersede the first, and
--- queued messages from the old context must never save or close the new one.
--- ==============================================================================

local helpers = require("tests.helpers")

local function with_editor(module_name, callback)
	local previous_hs, previous_lfs = rawget(_G, "hs"), rawget(_G, "lfs")
	rawset(_G, "lfs", nil)
	local ok, err = xpcall(function()
		helpers.with_fresh_modules({
			module_name,
			"core.ui.ui.webview_controller_pool",
			"core.ui.ui.builder",
			"core.logger.engine.logger",
			"core.fs.engine.paths",
			"core.i18n.engine.i18n",
			"hs",
			"tests.stubs.hs",
			"core.ui.adapters.webview_result", "core.fs.engine.dir", "core.text.engine.utils", "keyboard.adapters.karabiner.lease_helper",
			"program_providers", "core.process.adapters.task_environment", "core.lifecycle.engine.compat.utf8", "diagnostics.engine.runtime_log",
			"shortcuts.adapters.apple_shortcuts", "core.process.adapters.shell_runner", "shortcuts.adapters.apple_shortcuts_native",
			"core.timing.engine.deferred_work", "core.lifecycle.engine.launcher_environment", "core.events.timer_scheduler", "app_dirs",
			"lfs", "program_provider_picker", "diagnostics.engine.operation_reporter", "settings.engine.paths",
			"core.logger.engine.log_folders", "program_parameter", "user_action_parameter", "text_utils", "core.process.adapters.program_providers",
			"core.fs.adapters.file_system", "json",
			"core.text.engine.toml.codec", "toml_codec", "core.text.engine.toml_codec.codec", "core.text.engine.toml_codec.basic_string",
			"core.text.engine.toml_codec.bom", "core.text.engine.toml_codec.key_path", "core.text.engine.toml_codec.record_scanner",
		}, function()
			local state = {
				bridges = {},
				delete_throws = false,
				views = {},
				focuses = 0,
				deletes = 0,
				evaluations = {},
				errors = {},
			}
			local hs_stub = require("tests.stubs.hs")
			hs_stub.__reset()
			hs_stub.webview.usercontent.new = function(name)
				local bridge = { name = name, callback = nil }
				function bridge:setCallback(fn)
					self.callback = fn
					return self
				end
				state.bridges[#state.bridges + 1] = bridge
				return bridge
			end
			_G.hs = hs_stub
			package.loaded["hs"] = hs_stub
			local logger = helpers.make_logger_stub()
			logger.callback = function(_, label, fn, ...)
				local args = table.pack(...)
				local results = table.pack(xpcall(function()
					return fn(table.unpack(args, 1, args.n))
				end, debug.traceback))
				if not results[1] then
					state.errors[#state.errors + 1] = tostring(label) .. ": " .. tostring(results[2])
					return false, results[2]
				end
				return true, table.unpack(results, 2, results.n)
			end
			package.loaded["core.logger.engine.logger"] = logger
			package.loaded["core.fs.engine.paths"] = {
				shared = function(relative) return "/shared/" .. tostring(relative) end,
			}
			package.loaded["core.i18n.engine.i18n"] = {
				get = function(key) return key end,
			}
			package.loaded["core.ui.ui.builder"] = {
				get_app_geometry = function() return { width = 640, height = 480 } end,
				get_centered_frame = function(width, height)
					return { x = 0, y = 0, w = width, h = height }
				end,
				force_focus = function(view)
					state.focuses = state.focuses + 1
					state.focused_view = view
					return true
				end,
				show_webview = function(options)
					local view = { options = options, deleted = false }
					function view:evaluateJavaScript(script)
						state.evaluations[#state.evaluations + 1] = {
							view = self,
							script = script,
						}
						return self
					end
					function view:delete()
						state.deletes = state.deletes + 1
						if state.delete_throws then error("synthetic editor delete refusal") end
						self.deleted = true
						return true
					end
					state.views[#state.views + 1] = view
					if state.close_during_create == true then options.on_close() end
					return view
				end,
			}

			local editor = require(module_name)
			callback(editor, state, hs_stub)
		end)
	end, debug.traceback)
	_G.hs = previous_hs
	rawset(_G, "lfs", previous_lfs)
	if not ok then error(err, 0) end
end

local function latest_init_payload(state, hs_stub)
	local evaluation = state.evaluations[#state.evaluations]
	helpers.assert_not_nil(evaluation, "the active editor must publish an init payload")
	local encoded = evaluation.script:match("^init%((.*)%)$")
	helpers.assert_not_nil(encoded, "the host must call the shared init(payload) API")
	local payload = hs_stub.json.decode(encoded)
	helpers.assert_type(payload, "table", "the init payload must be valid JSON")
	return payload
end

--- Preserves the native WKScriptMessage envelope, independently of page body.
--- @param view table Exact emitting window.
--- @param body table Page payload.
--- @return table message Native-shaped message.
local function native_message(view, body)
	return { name = view.options.usercontent.name, webView = view, body = body }
end

helpers.describe("action picker: a second open supersedes the first context", function()
	helpers.it("drops a late confirmation from A and invokes only callback B", function()
		with_editor("shortcuts.ui.action_picker", function(picker, state)
			local confirmed_a, confirmed_b = {}, {}
			picker.open({ title = "Target A", items = {} }, function(id)
				confirmed_a[#confirmed_a + 1] = id
			end)
			local bridge_a = state.bridges[1]
			local queued_callback = bridge_a.callback
			helpers.assert_type(queued_callback, "function")

			picker.open({ title = "Target B", items = {} }, function(id)
				confirmed_b[#confirmed_b + 1] = id
			end)
			local bridge_b = state.views[2].options.usercontent
			helpers.assert_true(rawequal(bridge_a, bridge_b),
				"a new exact picker session reuses its role's native controller")
			helpers.assert_eq(#state.bridges, 1)
			helpers.assert_eq(#state.views, 2,
				"the second target must replace the first picker window")
			helpers.assert_true(state.views[1].deleted,
				"the superseded picker must be torn down before B is published")
			state.views[1].options.on_close()

			queued_callback(native_message(state.views[1], { action = "confirm", id = "stale-a" }))
			queued_callback({ body = { action = "confirm", id = "untagged" } })
			helpers.assert_eq(#confirmed_a, 0,
				"a queued message from the superseded bridge must not invoke callback A")
			helpers.assert_eq(#confirmed_b, 0)
			helpers.assert_true(not state.views[2].deleted,
				"a stale A message must not close B's window")

			bridge_b.callback(native_message(state.views[2], { action = "confirm", id = "picked-b" }))
			helpers.assert_eq(#confirmed_a, 0)
			helpers.assert_eq(#confirmed_b, 1)
			helpers.assert_eq(confirmed_b[1], "picked-b")
			helpers.assert_true(state.views[2].deleted,
				"the current confirmation must close its own window")
		end)
	end)

	-- The page's own editor for send_text / send_key / send_shortcut: it needs
	-- the vocabulary and its strings, and the value it collected must reach the
	-- caller with the pick, or the user's value is thrown away.
	helpers.it("sends the page's editor its fields and forwards the value it collected", function()
		with_editor("shortcuts.ui.action_picker", function(picker, state, hs_stub)
			local received = nil
			picker.open({
				title = "Editor",
				items = {},
				send_vocabulary = { keys = { { id = "enter", aliases = { "return" } } } },
				parameter_strings = { save = "Save" },
			}, function(id, parameter)
				received = { id = id, parameter = parameter }
				return true
			end)
			local bridge = state.bridges[1]
			bridge.callback(native_message(state.views[1], { action = "ready" }))
			local payload = latest_init_payload(state, hs_stub)
			helpers.assert_eq(payload.commandIsPrimary, true, "Command is the primary modifier of a captured shortcut")
			helpers.assert_eq(payload.executableSyntax, "posix", "a program parameter names a POSIX executable")
			helpers.assert_eq(payload.platform, nil, "the page receives capabilities, never a platform name")
			helpers.assert_eq(payload.sendVocabulary.keys[1].id, "enter")
			helpers.assert_eq(payload.parameterStrings.save, "Save")

			bridge.callback(native_message(state.views[1], { action = "confirm", id = "send_key", parameter = "enter" }))
			helpers.assert_eq(received and received.id, "send_key")
			helpers.assert_eq(received and received.parameter, "enter",
				"the collected value travels with the pick")
		end)
	end)

	helpers.it("pck-07: refuses a confirmation that names no action and stays open", function()
		with_editor("shortcuts.ui.action_picker", function(picker, state)
			local confirmed = {}
			picker.open({ title = "Target", items = {} }, function(id)
				confirmed[#confirmed + 1] = id
				return true
			end)
			local bridge = state.bridges[1]
			bridge.callback(native_message(state.views[1], { action = "confirm" }))
			bridge.callback(native_message(state.views[1], { action = "confirm", id = "" }))
			bridge.callback(native_message(state.views[1], { action = "confirm", id = 7 }))
			helpers.assert_eq(#confirmed, 0, "a confirmation without an action never means none")
			helpers.assert_true(not state.views[1].deleted, "the picker stays open")
			bridge.callback(native_message(state.views[1], { action = "confirm", id = "none" }))
			helpers.assert_eq(confirmed, { "none" }, "the page's own specials pass unchanged")
		end)
	end)

	helpers.it("keeps a rejected confirmation open so the same choice can be retried", function()
		with_editor("shortcuts.ui.action_picker", function(picker, state)
			local attempts = 0
			picker.open({ title = "Retry target", items = {} }, function()
				attempts = attempts + 1
				return attempts > 1
			end)
			local bridge = state.bridges[1]
			local view = state.views[1]

			bridge.callback(native_message(view, { action = "confirm", id = "retry-me" }))
			helpers.assert_eq(attempts, 1)
			helpers.assert_eq(view.deleted, false,
				"an explicit controller refusal must leave the current picker retryable")

			bridge.callback(native_message(view, { action = "confirm", id = "retry-me" }))
			helpers.assert_eq(attempts, 2)
			helpers.assert_true(view.deleted,
				"the same picker must close after the retry commits")
			helpers.assert_eq(state.deletes, 1)
		end)
	end)

	helpers.it("retains an accepted picker until its exact native close succeeds", function()
		with_editor("shortcuts.ui.action_picker", function(picker, state)
			local confirmations = 0
			picker.open({title = "Native retry", items = {}}, function()
				confirmations = confirmations + 1
				return true
			end)
			local bridge = state.bridges[1]
			local view = state.views[1]
			state.delete_throws = true

			bridge.callback(native_message(view, {action = "confirm", id = "accepted"}))
			helpers.assert_eq(confirmations, 1,
				"the controller must settle exactly once before the native refusal")
			helpers.assert_eq(view.deleted, false,
				"a throwing native close must leave the exact picker reachable")
			helpers.assert_eq(picker.open({title = "Blocked successor", items = {}}, function() end), false,
				"a successor must be refused while the prior native picker remains owned")
			helpers.assert_eq(#state.views, 1,
				"a failed replacement must not allocate a second native picker")

			state.delete_throws = false
			bridge.callback(native_message(view, {action = "confirm", id = "accepted"}))
			helpers.assert_eq(confirmations, 1,
				"retrying native closure must not invoke the accepted controller twice")
			helpers.assert_true(view.deleted,
				"the exact retained picker must remain retryable")
			helpers.assert_true(picker.open({title = "Allowed successor", items = {}}, function() end),
				"a successor may open after exact native deletion")
			helpers.assert_eq(#state.views, 2)
		end)
	end)

	helpers.it("retains a reentrant picker candidate whose rollback raises", function()
		with_editor("shortcuts.ui.action_picker", function(picker, state)
			state.close_during_create = true
			state.delete_throws = true
			helpers.assert_eq(picker.open({title = "Reentrant A", items = {}}, function() end), false)
			helpers.assert_eq(#state.views, 1)
			helpers.assert_eq(state.deletes, 1)

			state.close_during_create = false
			helpers.assert_eq(picker.open({title = "Blocked B", items = {}}, function() end), false,
				"a successor must retry and respect the refused candidate rollback")
			helpers.assert_eq(#state.views, 1,
				"the ambiguous candidate must block a second native picker")
			helpers.assert_eq(state.deletes, 2)

			state.delete_throws = false
			helpers.assert_true(picker.open({title = "Allowed C", items = {}}, function() end))
			helpers.assert_eq(state.deletes, 3)
			helpers.assert_eq(#state.views, 2,
				"a successor may open only after exact candidate deletion")
		end)
	end)
end)

helpers.describe("prompt editor: messages are bound to an immutable context", function()
	helpers.it("retains a reentrant prompt candidate whose rollback raises", function()
		with_editor("ai.ui.prompt_editor", function(editor, state)
			state.close_during_create = true
			state.delete_throws = true
			helpers.assert_eq(editor.open(nil, function() end), false)
			helpers.assert_eq(#state.views, 1)
			helpers.assert_eq(state.deletes, 1)

			state.close_during_create = false
			helpers.assert_eq(editor.open(nil, function() end), false,
				"a successor must retry and respect the refused candidate rollback")
			helpers.assert_eq(#state.views, 1,
				"the ambiguous candidate must not be rebound to a new prompt context")
			helpers.assert_eq(state.deletes, 2)

			state.delete_throws = false
			helpers.assert_true(editor.open(nil, function() end))
			helpers.assert_eq(state.deletes, 3)
			helpers.assert_eq(#state.views, 2,
				"a successor may open only after exact candidate deletion")
		end)
	end)

	helpers.it("retains an accepted prompt until its exact native close succeeds", function()
		with_editor("ai.ui.prompt_editor", function(editor, state, hs_stub)
			local saves = 0
			editor.open(nil, function()
				saves = saves + 1
				return true
			end)
			local bridge = state.bridges[1]
			local view = state.views[1]
			view.options.on_navigation("didFinishNavigation")
			local context = latest_init_payload(state, hs_stub)
			local message = {body = {
				action = "save",
				edit_id = context.edit_id,
				epoch = context.epoch,
				name = "Committed prompt",
				batch = false,
				prompt = "Keep {context}",
			}}
			state.delete_throws = true

			bridge.callback(message)
			helpers.assert_eq(saves, 1,
				"the persistence callback must settle exactly once")
			helpers.assert_eq(view.deleted, false,
				"a throwing native close must leave the exact prompt editor reachable")
			helpers.assert_eq(#state.views, 1)

			state.delete_throws = false
			bridge.callback(message)
			helpers.assert_eq(saves, 1,
				"retrying native closure must not persist the prompt twice")
			helpers.assert_true(view.deleted,
				"the exact retained prompt editor must remain retryable")
			editor.open(nil, function() end)
			helpers.assert_eq(#state.views, 2,
				"a successor may open only after exact native deletion")
		end)
	end)

	helpers.it("keeps a refused save open and logs a throwing retry", function()
		with_editor("ai.ui.prompt_editor", function(editor, state, hs_stub)
			local attempts = 0
			editor.open(nil, function()
				attempts = attempts + 1
				if attempts == 1 then return false end
				error("prompt persistence exploded")
			end)
			local bridge = state.bridges[1]
			local view = state.views[1]
			view.options.on_navigation("didFinishNavigation")
			local context = latest_init_payload(state, hs_stub)
			local message = { body = {
				action = "save",
				edit_id = context.edit_id,
				epoch = context.epoch,
				name = "Retryable profile",
				batch = false,
				prompt = "Keep this text",
			} }

			bridge.callback(message)
			helpers.assert_eq(attempts, 1)
			helpers.assert_eq(view.deleted, false,
				"a false persistence result must not discard the editor contents")

			bridge.callback(message)
			helpers.assert_eq(attempts, 2)
			helpers.assert_eq(view.deleted, false,
				"a throwing persistence callback must keep the editor retryable")
			helpers.assert_eq(#state.errors, 1,
				"the callback exception must cross the central logger boundary exactly once")
			helpers.assert_contains(state.errors[1], "prompt persistence exploded")
		end)
	end)

	helpers.it("settles one create context before a re-entrant save can replay it", function()
		with_editor("ai.ui.prompt_editor", function(editor, state, hs_stub)
			local bridge
			local save_message
			local saved_profiles = {}

			editor.open(nil, function(saved)
				saved_profiles[#saved_profiles + 1] = saved
				if #saved_profiles == 1 then
					bridge.callback({ body = save_message })
				end
			end)
			bridge = state.bridges[1]
			local view = state.views[1]
			view.options.on_navigation("didFinishNavigation")
			local context = latest_init_payload(state, hs_stub)
			save_message = {
				action = "save",
				edit_id = context.edit_id,
				epoch = context.epoch,
				name = "Created once",
				batch = false,
				prompt = "Do this once",
			}

			bridge.callback({ body = save_message })

			helpers.assert_eq(#saved_profiles, 1,
				"one create context must deliver at most one profile")
			helpers.assert_true(type(saved_profiles[1].id) == "string"
				and saved_profiles[1].id:match("^custom_%d+_%d+$") ~= nil,
				"the create context must own one generated profile id")
			helpers.assert_eq(state.deletes, 1,
				"the settled create context must close exactly once")
		end)
	end)

	helpers.it("rejects stale epochs and preserves a context opened by on_save", function()
		with_editor("ai.ui.prompt_editor", function(editor, state, hs_stub)
			local saves_a, saves_b, saves_c = 0, 0, 0
			local profile_a = { id = "profile-a", label = "A", raw_prompt = "Prompt A" }
			local profile_b = { id = "profile-b", label = "B", raw_prompt = "Prompt B" }
			local profile_c = { id = "profile-c", label = "C", raw_prompt = "Prompt C" }

			editor.open(profile_a, function() saves_a = saves_a + 1 end)
			local bridge = state.bridges[1]
			local view = state.views[1]
			view.options.on_navigation("didFinishNavigation")
			local context_a = latest_init_payload(state, hs_stub)
			helpers.assert_eq(context_a.edit_id, "profile-a")
			helpers.assert_true(type(context_a.epoch) == "number" and context_a.epoch > 0,
				"the first display must own a positive epoch")

			editor.open(profile_b, function(saved)
				saves_b = saves_b + 1
				helpers.assert_eq(saved.id, "profile-b")
				editor.open(profile_c, function() saves_c = saves_c + 1 end)
			end)
			helpers.assert_eq(#state.views, 1,
				"prompt contexts should reuse the singleton webview")
			local context_b = latest_init_payload(state, hs_stub)
			helpers.assert_eq(context_b.edit_id, "profile-b")
			helpers.assert_true(context_b.epoch > context_a.epoch,
				"every open request must advance the immutable context epoch")

			bridge.callback({ body = {
				action = "save",
				edit_id = context_a.edit_id,
				epoch = context_a.epoch,
				name = "Stale A",
				batch = false,
				prompt = "stale",
			} })
			helpers.assert_eq(saves_a, 0)
			helpers.assert_eq(saves_b, 0)
			helpers.assert_eq(state.deletes, 0,
				"a stale save must neither persist nor close the current editor")

			bridge.callback({ body = {
				action = "save",
				edit_id = context_b.edit_id,
				epoch = context_b.epoch,
				name = "Saved B",
				batch = true,
				prompt = "saved-b",
			} })
			helpers.assert_eq(saves_a, 0)
			helpers.assert_eq(saves_b, 1)
			helpers.assert_eq(state.deletes, 0,
				"B's completion must not close context C opened re-entrantly by its callback")

			local context_c = latest_init_payload(state, hs_stub)
			helpers.assert_eq(context_c.edit_id, "profile-c")
			helpers.assert_true(context_c.epoch > context_b.epoch)
			bridge.callback({ body = {
				action = "cancel",
				edit_id = context_b.edit_id,
				epoch = context_b.epoch,
			} })
			helpers.assert_eq(state.deletes, 0,
				"a stale cancel must not close the re-entrant context")
			local queued_close = bridge.callback
			bridge.callback({ body = {
				action = "cancel",
				edit_id = context_c.edit_id,
				epoch = context_c.epoch,
			} })
			helpers.assert_eq(state.deletes, 1)
			helpers.assert_eq(saves_c, 0)

			local profile_d = { id = "profile-d", label = "D", raw_prompt = "Prompt D" }
			editor.open(profile_d, function() error("cancel must not save D") end)
			local bridge_d = state.bridges[2]
			local view_d = state.views[2]
			view_d.options.on_navigation("didFinishNavigation")
			local context_d = latest_init_payload(state, hs_stub)
			view.options.on_close()
			queued_close({ body = {
				action = "cancel",
				edit_id = context_c.edit_id,
				epoch = context_c.epoch,
			} })
			helpers.assert_eq(state.deletes, 1,
				"late native and bridge callbacks from the old window must leave D open")
			bridge_d.callback({ body = {
				action = "cancel",
				edit_id = context_d.edit_id,
				epoch = context_d.epoch,
			} })
			helpers.assert_eq(state.deletes, 2,
				"the new window must still accept its own current context")
		end)
	end)
end)
