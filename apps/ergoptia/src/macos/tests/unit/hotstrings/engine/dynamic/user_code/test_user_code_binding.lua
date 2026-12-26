--- tests/unit/hotstrings/engine/dynamic/user_code/test_user_code_binding.lua

--- ==============================================================================
--- MODULE: Programmable Hotstrings Binding
--- DESCRIPTION:
--- What the macOS binding gives the shared programmable-hotstring lifecycle:
--- where the source is read and written, how a failure is notified, and how one
--- callback is deferred, cancelled, retired and committed by its input owner.
--- ==============================================================================

local helpers = require("tests.helpers")

local KEY = "time.activation"

local function world()
	local w = { log = {}, owns = true, commit_answer = true, deferred = {} }
	local function note(...) w.log[#w.log + 1] = table.concat({ ... }, ":") end
	package.loaded["hotstrings.engine.dynamic.user_code_driver"] = {
		TIME_ACTIVATION_KEY = KEY,
		new = function(spec) w.spec = spec return "MODULE" end }
	package.loaded["core.logger.engine.logger"] = helpers.make_logger_stub()
	package.loaded["core.fs.adapters.file_system"] = {
		read_with_status = function(path) return "content of " .. path, "ok" end,
		write_if_unchanged = function(path, content, expected) return path .. content .. expected end }
	package.loaded["settings.engine.paths"] = { get_config_dir = function() return "/cfg/" end }
	package.loaded["platform.focus.application_notifier"] = {
		send = function(text, options) w.sent = { text, options.kind } return "sent" end }
	package.loaded["core.i18n.engine.i18n"] = { get = function(key) return "tr:" .. key end }
	package.loaded["menu.engine.manifest_reader"] = { default_for = function(key) return "default of " .. key end }
	package.loaded["platform.input.synthetic_input"] = {
		defer_consumed_input_action = function(label, fn)
			w.deferred_label = label
			w.deferred[#w.deferred + 1] = fn
			return w.defer_answer ~= false
		end,
		is_collecting_callback = function() return w.collecting end,
		defer_after_callback = function(label, report, kind, id)
			w.reported = { label, report, kind, id }
			return w.report_answer ~= false
		end,
	}
	package.loaded["hotstrings.engine.dynamic.user_code"] = nil
	w.module = require("hotstrings.engine.dynamic.user_code")
	w.keymap = {
		capture_user_hotstring = function(rule) return { rule = rule } end,
		is_group_enabled = function(name) w.group = name return w.enabled end,
		owns_user_hotstring = function() return w.owns end,
		owns_user_hotstring_publication = function(capture) return "pub " .. capture end,
		owns_user_hotstring_publication_cached = function(capture) return "cached " .. capture end,
		commit_user_hotstring = function(result, capture, rule, current, publication)
			w.commit = table.pack(result, capture, rule, current, publication)
			note("commit", tostring(result))
			return w.commit_answer
		end,
		set_user_hotstring_time_activation = function(seconds) return "set " .. seconds end,
		has_registered_magic_action = function(buffer) return "claims " .. buffer end,
	}
	w.binding = w.spec.native_binding(w.keymap)
	--- A rule whose callback records its context.
	function w.rule(result, fails)
		return { callback = function(context)
			w.context = context
			if fails then error("boom") end
			return result
		end }
	end
	--- Prepares one invocation.
	function w.invoke(rule, cancelled_by_context)
		local done = {}
		local capture = {}
		local context = { cancelled = function() return cancelled_by_context == true end }
		local action = w.binding.invoke(rule, context, function(...) done[#done + 1] = table.pack(...) end, capture)
		return action, done, capture, context
	end
	return w
end

helpers.describe("programmable hotstrings binding (user-code-binding)", function()
	helpers.it("describes the driver to the shared lifecycle (user-code-binding)", function()
		local w = world()
		local spec = w.spec
		helpers.assert_eq(w.module, "MODULE")
		helpers.assert_eq(spec.platform, "macos")
		helpers.assert_eq(spec.log, "hotstrings.engine.dynamic.user_code_core")
		local content, status = spec.read("/f")
		helpers.assert_eq(content, "content of /f")
		helpers.assert_eq(status, "ok")
		helpers.assert_eq(spec.write("p", "c", "e"), "pce")
		helpers.assert_eq(spec.config_dir(), "/cfg/")
		helpers.assert_eq(spec.translate("k"), "tr:k")
		helpers.assert_eq(spec.notify("oops", "error"), "sent")
		helpers.assert_eq(w.sent[1], "oops")
		helpers.assert_eq(w.sent[2], "error")
		spec.notify("careful", "warning")
		helpers.assert_eq(w.sent[2], "warn")
		spec.notify("x", "info")
		helpers.assert_eq(w.sent[2], nil)
		helpers.assert_eq(spec.default_time_seconds(), "default of " .. KEY)
		helpers.assert_eq(spec.apply_time(w.keymap, 3), "set 3")
		helpers.assert_eq(spec.claims(w.keymap, "ab"), "claims ab")
		helpers.assert_eq(spec.preview_view({ preview = "shown" }), "shown")
		helpers.assert_eq(type(spec.logger), "table")
	end)

	helpers.it("defers a report only while a callback is running (user-code-binding)", function()
		local w = world()
		helpers.assert_eq(w.spec.defer_report("fn", "kind", 7), nil)
		helpers.assert_eq(w.reported, nil)
		w.collecting = true
		helpers.assert_eq(w.spec.defer_report("fn", "kind", 7), true)
		helpers.assert_eq(w.reported[1], "programmable hotstring error")
		helpers.assert_eq(w.reported[2], "fn")
		helpers.assert_eq(w.reported[3], "kind")
		helpers.assert_eq(w.reported[4], 7)
		w.report_answer = false
		helpers.assert_eq(w.spec.defer_report("fn", "kind", 7), false)
	end)

	helpers.it("is current only with the group on and the capture owned (user-code-binding)", function()
		local w = world()
		helpers.assert_eq(w.binding.capture("R").rule, "R")
		w.enabled = true
		helpers.assert_eq(w.binding.current("c"), true)
		helpers.assert_eq(w.group, "dynamichotstrings")
		w.owns = "yes"
		helpers.assert_eq(w.binding.current("c"), false)
		w.owns, w.enabled = true, nil
		helpers.assert_eq(w.binding.current("c"), false)
		helpers.assert_eq(w.binding.publication_current("c"), "pub c")
		helpers.assert_eq(w.binding.publication_cached("c"), "cached c")
	end)

	helpers.it("runs the callback from the deferred action and gives its result (user-code-binding)", function()
		local w = world()
		local action, done, capture, context = w.invoke(w.rule("typed"))
		helpers.assert_eq(capture.execution_context, context)
		helpers.assert_eq(#w.deferred, 0)
		helpers.assert_eq(action.start(), true)
		helpers.assert_eq(w.deferred_label, "programmable hotstring")
		helpers.assert_eq(#done, 0)
		w.deferred[1]()
		helpers.assert_eq(w.context, context)
		helpers.assert_eq(done[1].n, 1)
		helpers.assert_eq(done[1][1], "typed")
		helpers.assert_eq(#w.log, 0, "the lifecycle commits, not the action")
		local failing, failed = w.invoke(w.rule(nil, true))
		failing.start()
		w.deferred[2]()
		helpers.assert_eq(failed[1][1], nil)
		helpers.assert_eq(failed[1][2], "callback-error")
		w.defer_answer = false
		helpers.assert_eq((w.invoke(w.rule("x"))).start(), false)
	end)
end)

helpers.describe("programmable hotstrings binding, part 2 (user-code-binding)", function()
	helpers.it("skips a callback whose context was cancelled (user-code-binding)", function()
		local w = world()
		local action, done = w.invoke(w.rule("x"), true)
		action.start()
		w.deferred[1]()
		helpers.assert_eq(w.context, nil)
		helpers.assert_eq(done[1][1], false)
	end)

	helpers.it("releases the input slot when cancelled (user-code-binding)", function()
		local w = world()
		local idle = w.invoke(w.rule("x"))
		helpers.assert_eq(idle.cancel(), true, "never scheduled")
		helpers.assert_eq(#w.log, 0)
		local action, done = w.invoke(w.rule("x"))
		action.start()
		helpers.assert_eq(action.cancel(), false, "still queued")
		helpers.assert_eq(#w.log, 0)
		w.deferred[1]()
		helpers.assert_eq(w.context, nil, "a cancelled callback never runs")
		helpers.assert_eq(#done, 0)
		helpers.assert_eq(table.concat(w.log, ","), "commit:false")
		helpers.assert_eq(action.cancel(), true)
		helpers.assert_eq(#w.log, 1, "retired once")
		local ran = w.invoke(w.rule("x"))
		ran.start()
		w.deferred[2]()
		w.commit_answer = false
		helpers.assert_eq(ran.cancel(), false, "the owner did not take the slot back")
		w.commit_answer = true
		helpers.assert_eq(ran.cancel(), true)
		local skipped = w.invoke(w.rule("x"), true)
		skipped.start()
		w.deferred[3]()
		w.log = {}
		w.owns = false
		helpers.assert_eq(skipped.cancel(), true, "nothing left to give back")
		helpers.assert_eq(#w.log, 0)
		local raised = w.invoke(w.rule(nil, true))
		w.owns = true
		raised.start()
		w.deferred[4]()
		helpers.assert_eq(raised.cancel(), true)
	end)

	helpers.it("retires and commits only through the owner (user-code-binding)", function()
		local w = world()
		helpers.assert_eq(w.binding.retire("c", "r"), true)
		helpers.assert_eq(w.commit[1], false)
		helpers.assert_eq(w.commit[2], "c")
		helpers.assert_eq(w.commit[3], "r")
		w.commit_answer = "yes"
		helpers.assert_eq(w.binding.retire("c", "r"), false)
		w.owns = false
		w.log = {}
		helpers.assert_eq(w.binding.retire("c", "r"), true)
		helpers.assert_eq(#w.log, 0)
		local cancelled = false
		local capture = { execution_context = { cancelled = function() return cancelled end } }
		w.commit_answer = "answer"
		helpers.assert_eq(w.binding.commit("res", capture, "r", "publication"), "answer")
		helpers.assert_eq(w.commit[1], "res")
		helpers.assert_eq(w.commit[5], "publication")
		helpers.assert_eq(w.commit[4](), true)
		cancelled = true
		helpers.assert_eq(w.commit[4](), false)
	end)
end)
