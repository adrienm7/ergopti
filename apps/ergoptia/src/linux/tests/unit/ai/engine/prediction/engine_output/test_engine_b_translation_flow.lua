--- tests/unit/ai/engine/prediction/engine_output/test_engine_b_translation_flow.lua

--- ==============================================================================
--- MODULE: Engine Offers, Translating The Selection
--- DESCRIPTION:
--- Who may ask for a translation, what is sent, and what its answer offers.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.engine.output.offers_world")
local Core = require("tests.support.ai.engine.output.engine_core")
local with_engine = World.with_engine
local CLOSINGS, settled_owner = Core.CLOSINGS, Core.settled_owner

helpers.describe("engine offers: asking for a translation", function()
	helpers.it("sends the selection to the text backend and offers its replacement", function()
		with_engine(nil, function(world)
			helpers.assert_eq(world.engine.translate_selection("de"), true)
			helpers.assert_eq(#world.reads, 1)
			helpers.assert_eq(world.reads[1].focus, "win-1")
			local chat = world.chats[1]
			helpers.assert_eq(chat.target, "http://ollama")
			helpers.assert_eq(chat.model, "text-model")
			helpers.assert_eq(#chat.messages, 2)
			helpers.assert_eq(chat.messages[1].role, "system")
			helpers.assert_eq(chat.messages[1].content, "Into Deutsch")
			helpers.assert_eq(chat.messages[2].role, "user")
			helpers.assert_eq(chat.messages[2].content, "IN: Hallo Welt")
			helpers.assert_eq(chat.opts.max_tokens, 321)
			helpers.assert_eq(chat.opts.verify_local_model, false)
			helpers.assert_eq(type(chat.opts.runtime_response), "table")
			helpers.assert_eq(world.shown.meta.profile, "<sg_actions.llm_translate_selection>")
			helpers.assert_eq(world.shown.meta.model, "text-model")
			helpers.assert_eq(world.shown.meta.loading, true)
			helpers.assert_eq(world.engine.is_predicting(), true)
			helpers.assert_true(world.logged("Sending translation", "target=de"))
			chat.on_done("OUT: Übersetzt")
			local candidate = world.engine.get_suggestions()[1]
			helpers.assert_eq(candidate.to_type, "Übersetzt")
			helpers.assert_eq(candidate.deletes, 0)
			helpers.assert_eq(candidate.replaces_selection, true)
			helpers.assert_eq(world.shown.meta.loading, false)
			helpers.assert_eq(world.engine.is_predicting(), false)
			world.engine.dismiss()
			helpers.assert_eq(world.cancels, 0, "a finished request is not cancelled")
		end)
	end)

	helpers.it("the interface language names its own locale", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("ui")
			helpers.assert_eq(world.chats[1].messages[1].content, "Into Français")
			helpers.assert_true(world.logged("Sending translation", "target=fr"))
			world.locale = "xx"
			helpers.assert_eq(world.engine.translate_selection("ui"), false)
			helpers.assert_true(world.logged("error: Translation refused: the locale 'xx' has no native name."))
			helpers.assert_eq(#world.chats, 1)
		end)
	end)
end)

helpers.describe("engine offers: asking for a translation, part 2", function()
	helpers.it("each refusal reads no selection and shows its own notice, or none", function()
		local cases = {
			{ change = function(world) world.paused = true end, notice = "llm.manual_prediction.paused", reason = "paused" },
			{ opts = { enabled = false }, notice = "llm.manual_prediction.disabled", reason = "disabled" },
			{ change = function(world) world.model = nil end, notice = "llm.manual_prediction.backend_not_ready",
				reason = "backend_not_ready" },
			{ change = function(world) world.data = nil end },
			{ change = function(world) world.secure = true end, notice = "llm.text_target_unavailable",
				reason = "text_target_unavailable" },
			{ change = function(world) world.focus = "" end, notice = "llm.text_target_unavailable",
				reason = "text_target_unavailable" },
			{ value = "a|b" }, { value = "" },
			{ opts = { init = { read_selection = false } } }, { opts = { init = { replace_selection = false } } },
		}
		for index, case in ipairs(cases) do
			with_engine(case.opts, function(world)
				world.notify_result = false
				if case.change then case.change(world) end
				helpers.assert_eq(world.engine.translate_selection(case.value or "de"), false, "case " .. index)
				helpers.assert_eq(#world.reads + #world.chats, 0, "case " .. index)
				helpers.assert_eq(world.notices[1], case.notice and "<" .. case.notice .. ">" or nil, "case " .. index)
				helpers.assert_eq(#world.notices, case.notice and 1 or 0, "case " .. index)
				if case.reason then helpers.assert_true(world.logged("The '" .. case.reason .. "' refusal notice")) end
			end)
		end
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				close(world)
				helpers.assert_eq(world.engine.translate_selection("de"), false, "closing " .. index)
				helpers.assert_eq(#world.reads + #world.notices, 0)
				helpers.assert_eq(world.logged("Translation refused"), false)
			end)
		end
	end)

	helpers.it("an empty selection is told, a failed read is only logged", function()
		local cases = {
			{ selection = " \t", told = true }, { told = true }, { selection = 5, told = true },
			{ read_ok = false, read_err = "no_selection", told = true },
			{ read_ok = false, read_err = "timeout", selection = "text" },
		}
		for index, case in ipairs(cases) do
			with_engine(nil, function(world)
				world.notify_result = false
				world.selection, world.read_ok, world.read_err = case.selection, case.read_ok, case.read_err
				helpers.assert_eq(world.engine.translate_selection("de"), false, "case " .. index)
				helpers.assert_eq(#world.chats, 0)
				helpers.assert_eq(world.notices[1], case.told and "<llm.translate.no_selection>" or nil, "case " .. index)
				helpers.assert_eq(world.logged("The 'no_selection' refusal notice"), case.told == true)
				helpers.assert_eq(world.logged("warn: Translation ignored", "(timeout)"), not case.told)
			end)
		end
	end)

	helpers.it("a selection still being read is accepted, a reader that refuses is not", function()
		with_engine(nil, function(world)
			world.defer_read = true
			helpers.assert_eq(world.engine.translate_selection("de"), true)
			helpers.assert_eq(world.reads[1].authorized(), true)
			world.reads[1].callback(true, "Hallo", nil, "receipt")
			helpers.assert_eq(#world.chats, 1)
			world.read_result = false
			helpers.assert_eq(world.engine.translate_selection("de"), false)
		end)
	end)

	helpers.it("typing or another field while the selection is read refuses the action", function()
		for index, change in ipairs({ function(world) world.engine.withdraw() end, function(world) world.focus = "win-2" end }) do
			with_engine(nil, function(world)
				world.on_read = function() change(world) end
				helpers.assert_eq(world.engine.translate_selection("de"), false, "case " .. index)
				helpers.assert_eq(#world.chats, 0)
			end)
		end
	end)
end)

helpers.describe("engine offers: asking for a translation, part 3", function()
	helpers.it("an excluded application is refused silently, before its selection is read", function()
		for app, refused in pairs({ banned = true, editor = false }) do
			with_engine({ prefs = { ["llm.trigger.disabled_apps"] = { "banned" } }, init = {
				privacy_context = function() return { app_id = app, title = "t", native_identity = "n" } end,
			} }, function(world)
				helpers.assert_eq(world.engine.translate_selection("de"), not refused, app)
				helpers.assert_eq(#world.reads, refused and 0 or 1)
				helpers.assert_eq(#world.notices, 0)
			end)
		end
	end)

	helpers.it("a repeated shortcut supersedes its own request, and only a repeated one", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			helpers.assert_eq(world.logged("pressed again"), false)
			world.engine.translate_selection("fr")
			helpers.assert_true(world.logged("Shortcut 'llm_translate_selection' pressed again"))
			helpers.assert_eq(world.cancels, 1)
		end)
	end)

	helpers.it("a request that lost its authority while its field was read is never sent", function()
		for index, close in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.dismiss() end }) do
			with_engine(nil, function(world)
				world.on_guard = function()
					if #world.reads == 0 then return end
					-- The next read of the focus is the request's own
					world.on_focus = function() world.on_focus = nil; close(world) end
				end
				world.engine.translate_selection("de")
				helpers.assert_eq(#world.chats, 0, "case " .. index)
			end)
		end
	end)

	helpers.it("a selection read in another field or for a superseded action goes nowhere", function()
		with_engine(nil, function(world)
			world.notify_result, world.defer_read = false, true
			world.engine.translate_selection("de")
			world.focus = "win-2"
			world.reads[1].callback(true, "Hallo")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_eq(world.notices[1], "<llm.text_target_unavailable>")
			helpers.assert_true(world.logged("The 'text_target_unavailable' refusal notice"))
			world.focus = "win-1"
			world.engine.translate_selection("de")
			world.engine.withdraw()
			helpers.assert_eq(world.reads[2].authorized(), false)
			world.reads[2].callback(true, "Hallo")
			world.reads[2].callback(true, "")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_eq(#world.notices, 1, "a superseded read tells nothing")
		end)
	end)

	helpers.it("a backend lost while the selection was read is told", function()
		with_engine(nil, function(world)
			world.notify_result, world.defer_read = false, true
			world.engine.translate_selection("de")
			world.model = nil
			world.reads[1].callback(true, "Hallo")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_eq(world.notices[1], "<llm.manual_prediction.backend_not_ready>")
			helpers.assert_true(world.logged("The 'backend_not_ready' refusal notice"))
			world.defer_read = false
			world.on_focus = function() if #world.reads > 1 then world.model = nil end end
			world.model = "text-model"
			helpers.assert_eq(world.engine.translate_selection("de"), false)
			helpers.assert_eq(#world.notices, 2)
		end)
	end)
end)

helpers.describe("engine offers: asking for a translation, part 4", function()
	helpers.it("a request withdraws the screen reading and the tone step in flight", function()
		with_engine(nil, function(world)
			local reasons = {}
			world.engine.drop_vision = function(reason) reasons[#reasons + 1] = "vision:" .. reason end
			world.engine.drop_tone = function(reason) reasons[#reasons + 1] = "tone:" .. reason end
			world.engine.translate_selection("de")
			helpers.assert_eq(table.concat(reasons, "|"), "vision:superseded|tone:superseded")
		end)
	end)

	helpers.it("a field that changed before the request leaves drops it", function()
		with_engine(nil, function(world)
			local reads = 0
			world.on_guard = function() reads = reads + 1; if #world.reads == 1 then world.focus = "win-2" end end
			world.engine.translate_selection("de")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_nil(world.shown, "the loading tooltip goes")
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_true(world.logged("Translation request dropped"))
		end)
		with_engine(nil, function(world)
			world.on_guard = function() world.private = #world.reads == 1 end
			world.engine.translate_selection("de")
			helpers.assert_eq(#world.chats, 0)
			helpers.assert_true(world.logged("info: Translation dropped: global text privacy"))
		end)
	end)

	helpers.it("a refused dispatch closes the loading offer, unless it was already answered", function()
		with_engine(nil, function(world)
			world.on_chat = function() return false end
			world.engine.translate_selection("de")
			helpers.assert_nil(world.shown)
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_true(world.logged("Translation could not be dispatched"))
			helpers.assert_eq(world.meta.loading, false)
			local owner = settled_owner()
			world.engine.acquire_configuration(owner)
			helpers.assert_not_nil(world.engine.configuration_snapshot(owner), "no request is left in flight")
			world.engine.release_configuration(owner)
			world.engine.dismiss()
			helpers.assert_eq(world.cancels, 0, "nothing was sent, nothing is cancelled")
		end)
		with_engine(nil, function(world)
			world.on_chat = function(on_done) on_done("OUT: Schon da"); return false end
			world.engine.translate_selection("de")
			helpers.assert_eq(world.offered(), "Schon da")
			helpers.assert_eq(world.logged("could not be dispatched"), false)
		end)
		with_engine(nil, function(world)
			world.on_chat = function() return nil end
			world.engine.translate_selection("de")
			helpers.assert_eq(world.engine.is_predicting(), true, "only a refusal closes it")
		end)
		for index, close in ipairs(CLOSINGS) do
			with_engine(nil, function(world)
				world.on_chat = function() close(world); return false end
				world.engine.translate_selection("de")
				helpers.assert_eq(world.logged("could not be dispatched"), false, "closing " .. index)
			end)
		end
		with_engine(nil, function(world)
			world.on_chat = function()
				world.on_chat = nil
				world.engine.translate_selection("fr")
				return false
			end
			world.engine.translate_selection("de")
			helpers.assert_eq(world.engine.is_predicting(), true, "the newer request keeps its offer")
			helpers.assert_eq(world.shown.meta.loading, true)
		end)
	end)
end)

helpers.describe("engine offers: the answer of a translation", function()
	helpers.it("a failure or an answer without its block is told", function()
		for index, answer in ipairs({ { nil, "HTTP 503: secret" }, { "no tag" }, { nil }, { "OUT: " } }) do
			with_engine(nil, function(world)
				world.notify_result = false
				world.engine.translate_selection("de")
				world.chats[1].on_done(answer[1], answer[2])
				helpers.assert_eq(#world.notices, 1, "case " .. index)
				helpers.assert_eq(world.notices[1], "<llm.translate.failed>")
				helpers.assert_true(world.logged("The 'failed' refusal notice"))
				helpers.assert_nil(world.shown)
				helpers.assert_eq(#world.engine.get_suggestions(), 0)
				helpers.assert_eq(world.logged("Translation on offer"), false)
				helpers.assert_eq(world.logged("no OUT: block"), answer[2] == nil)
			end)
		end
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.chats[1].on_done("no tag")
			helpers.assert_true(world.logged("no OUT: block (6 chars)"))
			world.engine.translate_selection("de")
			world.chats[2].on_done(nil)
			helpers.assert_true(world.logged("no OUT: block (0 chars)"))
		end)
	end)

	helpers.it("a model's thinking is not part of the translation", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.chats[1].on_done("<think>OUT: Entwurf</think>OUT: Fertig")
			helpers.assert_eq(world.offered(), "Fertig")
		end)
	end)

	helpers.it("a pause or the AI switched off while it ran drops the answer silently", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.paused = true
			world.chats[1].on_done("OUT: Übersetzt")
			helpers.assert_nil(world.shown)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_eq(world.engine.is_predicting(), false)
			helpers.assert_true(world.logged("Translation dropped: the AI was paused"))
			helpers.assert_eq(world.logged("Translation on offer"), false)
		end)
	end)

	helpers.it("a field that changed, or a private one, drops it and withdraws the offer", function()
		for index, change in ipairs({
			function(world) world.focus = "win-2" end, function(world) world.focus = "" end,
			function(world) world.private = true end,
		}) do
			with_engine(nil, function(world)
				world.engine.translate_selection("de")
				change(world)
				world.chats[1].on_done("OUT: Übersetzt")
				helpers.assert_nil(world.shown, "case " .. index)
				helpers.assert_eq(world.engine.has_suggestions(), false)
				helpers.assert_eq(world.engine.is_predicting(), false)
				helpers.assert_eq(#world.notices, 0)
				helpers.assert_eq(world.cancels, 0, "its own answered request is not cancelled")
				helpers.assert_eq(world.logged("Translation on offer"), false)
			end)
		end
	end)
end)

helpers.describe("engine offers: the answer of a translation, part 2", function()
	helpers.it("a superseded or closed request changes nothing", function()
		for index, close in ipairs({ CLOSINGS[1], CLOSINGS[2], function(world) world.engine.dismiss() end }) do
			with_engine(nil, function(world)
				world.engine.translate_selection("de")
				close(world)
				local shown, hides = world.shown, world.hides
				world.chats[1].on_done("OUT: Übersetzt")
				world.chats[1].on_done(nil, "late")
				helpers.assert_eq(#world.engine.get_suggestions() + #world.notices, 0, "case " .. index)
				helpers.assert_eq(world.shown, shown)
				helpers.assert_eq(world.hides, hides)
				helpers.assert_eq(world.logged("Translation ignored"), index == 3)
			end)
		end
	end)

	helpers.it("a request that replaced it while privacy was checked keeps its tooltip", function()
		with_engine(nil, function(world)
			world.engine.translate_selection("de")
			world.on_guard = function()
				world.on_guard = nil
				world.engine.translate_selection("fr")
				world.private = true
			end
			world.chats[1].on_done("OUT: Übersetzt")
			helpers.assert_eq(world.engine.is_predicting(), true)
			helpers.assert_eq(world.shown.meta.loading, true)
		end)
	end)

	helpers.it("authority lost while the field is checked again changes nothing more", function()
		for _, port in ipairs({ "on_guard", "on_focus" }) do
			for index, close in ipairs(CLOSINGS) do
				with_engine(nil, function(world)
					world.engine.translate_selection("de")
					world[port] = function()
						world[port] = nil
						close(world)
						world.focus, world.private = "win-2", port == "on_guard"
					end
					local hides = world.hides
					world.chats[1].on_done("OUT: Übersetzt")
					helpers.assert_eq(#world.engine.get_suggestions(), 0, port .. index)
					helpers.assert_eq(world.hides, hides, port .. index)
					helpers.assert_eq(world.logged("the active text field changed"), false)
				end)
			end
		end
	end)
end)
