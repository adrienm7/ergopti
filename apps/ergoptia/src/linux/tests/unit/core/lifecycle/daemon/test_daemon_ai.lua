--- tests/unit/core/lifecycle/daemon/test_daemon_ai.lua

--- ==============================================================================
--- MODULE: The Ports The Daemon Gives The AI
--- DESCRIPTION:
--- What an accepted suggestion, a selection rewrite, a screen capture and the
--- AI's own events do through the running daemon, and the preview it draws
--- beside.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local DRY = { "--device", "/d", "--config", "/c", "--dry-run" }

--- A selection transaction that records what the daemon asks of it.
local function selection(world)
	return {
		stop = function() return true end,
		cancel = function() return "cancelled" end,
		read = function(focus, authorized, callback) world.selection_read = { focus, authorized, callback }; return true end,
		replace_staged = function(receipt, text, authorized, prepare, done, invalidate)
			world.replace = { receipt = receipt, text = text, authorized = authorized, prepare = prepare,
				done = done, invalidate = invalidate }
			return true
		end,
	}
end

--- Boots with the AI, its warmup and key migration recorded.
local function ai(facts, body, names)
	facts.prepare = Optional.with(names or { "prediction", "overlay", "notifier" }, function(world)
		world.selection_owner = selection(world)
		package.loaded["clipboard.adapters.selection_transaction"] = { new = function(options)
			world.selection_options = options
			return world.selection_owner
		end }
		package.loaded["ai.engine.local_servers.warmup"] = {
			init = function(options) world.warmup = options; return world.warmup_armed ~= false end,
			schedule = function(reason) world.warmup_scheduled = reason end,
			shutdown = function() return true end }
		package.loaded["ai.engine.settings.api_key_migration"] = {
			init = function() return world.migration_init ~= false end,
			start = function() if world.migration_raises then error("locked keyring") end; return true end,
			shutdown = function() return true end }
		package.loaded["ai.engine.agent.learning"] = { flush = function() world.flushed = true end }
		package.loaded["platform.system.screen_capture"] = {
			capture = function(mode, edge, done) world.captured = { mode, edge }; return "capturing" end,
			shutdown = function() return true end }
		package.loaded["core.ui.ui.text_prompt"] = { ask_async = function(title, prompt, default, _, _, answer)
			world.asked = { title, prompt, default, answer }
			return true
		end }
		package.loaded["ai.ui.model_browser.bridge"] = { reproject_current = function() world.reprojected = true end }
	end)
	World.ready(facts, body)
end

local function port(world) return world.called("prediction.init")[1][1] end

local CANDIDATE = { deletes = 2, to_type = "lo world" }

local function yes() return true end

helpers.describe("accepting a suggestion", function()
	helpers.it("types it privately into the field it was offered for", function()
		ai({}, function(world)
			world.type("hel")
			helpers.assert_eq(port(world).apply_prediction(CANDIDATE, { focus = "field-7" }, yes), true)
			helpers.assert_eq(world.screen, "hlo world")
			local sent = world.injected[1]
			helpers.assert_eq({ sent.erase, sent.private, sent.destination.current(), sent.destination.cached() },
				{ 2, true, true, true })
		end)
	end)

	for name, case in pairs({ ["no context"] = { nil, yes }, ["no field"] = { {}, yes },
		["an empty field"] = { { focus = "" }, yes }, ["a field that is not a name"] = { { focus = 7 }, yes },
		["no authorisation"] = { { focus = "f" }, nil }, ["a withdrawn offer"] = { { focus = "f" }, function() return false end } }) do
		helpers.it("types nothing with " .. name, function()
			ai({}, function(world)
				helpers.assert_eq(port(world).apply_prediction(CANDIDATE, case[1], case[2]), false)
				helpers.assert_eq(#world.injected, 0)
			end)
		end)
	end

	helpers.it("types nothing when the offer is withdrawn while the field is taken", function()
		ai({}, function(world)
			local calls = 0
			helpers.assert_eq(port(world).apply_prediction(CANDIDATE, { focus = "f" }, function()
				calls = calls + 1
				return calls == 1
			end), false)
			helpers.assert_eq(#world.injected, 0)
			world.owner_available = false
			helpers.assert_eq(port(world).apply_prediction(CANDIDATE, { focus = "f" }, yes), false)
		end)
	end)

	helpers.it("reports a refused or stale output as not applied", function()
		ai({ injection_result = { ok = false } }, function(world)
			helpers.assert_eq(port(world).apply_prediction(CANDIDATE, { focus = "f" }, yes), false)
		end)
		ai({}, function(world)
			local live = true
			world.during_injection = nil
			local output = package.loaded["hotstrings.engine.injector"]
			local inject = output.inject
			output.inject = function(...) local result = inject(...); live = false; return result end
			helpers.assert_eq(port(world).apply_prediction(CANDIDATE, { focus = "f" }, function() return live end), false)
			output.inject = inject
		end)
	end)

	helpers.it("only says so in a dry run", function()
		ai({ args = DRY }, function(world)
			helpers.assert_eq({ port(world).apply_prediction(CANDIDATE, { focus = "f" }, yes) }, { false, "dry_run" })
			helpers.assert_eq(#world.injected, 0)
		end)
	end)
end)

helpers.describe("rewriting a selection", function()
	helpers.it("reads and cancels through the field's own owner", function()
		ai({}, function(world)
			helpers.assert_eq(port(world).read_selection("f", "auth", "done"), true)
			helpers.assert_eq(world.selection_read, { "f", "auth", "done" })
			helpers.assert_eq(port(world).cancel_selection(), "cancelled")
			helpers.assert_eq(world.selection_options.capture_text_owner().focus, "field")
			helpers.assert_eq(world.selection_options.focus_id(), "field")
			helpers.assert_eq(world.selection_options.privacy_guard(), false)
		end)
	end)

	for _, case in ipairs({ { "a committed replacement", true, nil, true },
		{ "a partly written one", false, { payload_written = true }, true },
		{ "nothing written", false, { payload_written = false }, false }, { "no receipt", false, nil, false } }) do
		helpers.it("forgets the typed word after " .. case[1], function()
			ai({}, function(world)
				world.type("abc")
				local answered
				port(world).replace_selection("new", "receipt", "auth", function(value) answered = value end)
				helpers.assert_eq({ world.replace.receipt, world.replace.text, world.replace.authorized },
					{ "receipt", "new", "auth" })
				world.replace.done(case[2], case[3])
				helpers.assert_eq(answered, case[2])
				helpers.assert_eq(world.engine:current_buffer(), case[4] and "" or "abc")
			end)
		end)
	end

	helpers.it("forgets the word once, and the undo with it", function()
		ai({ mappings = { { trigger = "btw", replacement = "by the way", auto_expand = true } } }, function(world)
			world.type("btw")
			local resets = 0
			local reset = world.engine.reset
			world.engine.reset = function(...) resets = resets + 1; return reset(...) end
			port(world).replace_selection("new", "r", "a", function() end)
			world.replace.invalidate()
			world.replace.invalidate()
			helpers.assert_eq(resets, 1)
			world.backspace()
			helpers.assert_eq(#world.injected, 1)
		end)
	end)

	helpers.it("prepares the replacement through the injector", function()
		ai({}, function(world)
			package.loaded["hotstrings.engine.injector"].prepare_selected = function(value, publication)
				return value .. "/" .. publication
			end
			port(world).replace_selection("new", "r", "a", function() end)
			helpers.assert_eq(world.replace.prepare("v", "p"), "v/p")
		end)
	end)

	helpers.it("touches no selection in a dry run", function()
		ai({ args = DRY }, function(world)
			local got, replaced
			helpers.assert_eq(port(world).read_selection("f", "a", function(...) got = { ... } end), false)
			helpers.assert_eq(got, { false, "", "dry run" })
			helpers.assert_eq(port(world).replace_selection("n", "r", "a", function(value) replaced = value end), false)
			helpers.assert_eq(replaced, false)
			helpers.assert_eq({ world.selection_read, world.replace }, {})
		end)
	end)
end)

helpers.describe("the desktop the AI reaches", function()
	helpers.it("is initialized over the daemon's engine and privacy verdicts", function()
		ai({}, function(world)
			local options = port(world)
			helpers.assert_true(options.engine == world.engine)
			helpers.assert_true(options.context == world.engine:ai_context())
			helpers.assert_eq(options.is_paused(), false)
			helpers.assert_eq({ options.privacy_guard(), options.privacy_context(), options.focus_id() },
				{ false, world.context, "field" })
			helpers.assert_eq(options.triggers, { "//", ";;", "--" })
			helpers.assert_eq(options.focused_window, nil)
		end)
		ai({}, function(world)
			helpers.assert_eq(port(world).focused_window(), { app = "editor", title = "notes" })
		end, { "prediction", "window" })
	end)

	helpers.it("says why a request was refused, only with a notifier", function()
		ai({}, function(world)
			helpers.assert_eq(port(world).notify("no model"), true)
			helpers.assert_eq(world.called("notifier.send")[1], { "no model", { level = "info" } })
		end)
		ai({}, function(world)
			helpers.assert_eq(port(world).notify("no model"), false)
		end, { "prediction" })
	end)

	helpers.it("asks for a command and captures the screen, never in a dry run", function()
		ai({}, function(world)
			local answer = function() end
			helpers.assert_eq(port(world).ask_text("T", "P", answer), true)
			helpers.assert_eq({ world.asked[1], world.asked[2], world.asked[3] }, { "T", "P", "" })
			helpers.assert_eq(world.asked[4], answer)
			helpers.assert_eq(port(world).capture_screen("area", 900, answer), "capturing")
			helpers.assert_eq(world.captured, { "area", 900 })
		end)
		ai({ args = DRY }, function(world)
			helpers.assert_eq(port(world).ask_text("T", "P", function() end), false)
			helpers.assert_eq({ port(world).capture_screen("area", 900, function() end) }, { nil, "dry run" })
			helpers.assert_eq({ world.asked, world.captured }, {})
		end)
	end)

	helpers.it("records what was offered, dismissed, generated and accepted", function()
		ai({}, function(world)
			local options = port(world)
			options.on_offer({ app_id = "mail" }, 3)
			helpers.assert_eq(world.called("keys.record_suggestion")[1], { "mail", "llm", world.now })
			options.on_dismiss({ app_id = "mail" }, { "a" })
			options.on_generation({ app_id = "mail" }, { count = 1 })
			options.on_output("done", { app_id = "mail", input_chars = 4,
				acceptance = { all_predictions = { "done" }, chosen_index = 1, deletes = 2 } })
			local events = world.called("keys.record_llm_event")
			helpers.assert_eq(events[1], { "mail", "suggested", { count = 3 } })
			helpers.assert_eq(events[2], { "mail", "dismissed", { all_predictions = { "a" } } })
			helpers.assert_eq(events[3], { "mail", "generation", { count = 1 } })
			helpers.assert_eq(events[4], { "mail", "accepted", { prediction = "done", all_predictions = { "done" },
				chosen_index = 1, deletes = 2 } })
			helpers.assert_eq(world.called("keys.record_synthetic_output")[1],
				{ "mail", "done", "llm", world.now, 0, 4 })
		end)
	end)
end)

helpers.describe("the desktop the AI reaches (2)", function()
	helpers.it("names the application in front, or none, for an event without context", function()
		ai({}, function(world)
			local options = port(world)
			options.on_offer(nil, 1)
			options.on_dismiss(nil, {})
			options.on_generation(nil, {})
			options.on_output("typed", nil)
			helpers.assert_eq(world.called("keys.record_suggestion")[1][1], "Unknown")
			local events = world.called("keys.record_llm_event")
			helpers.assert_eq({ events[1][1], events[2][1], events[3][1], #events }, { "Unknown", "Unknown", "Unknown", 3 })
			local output = world.called("keys.record_synthetic_output")[1]
			helpers.assert_eq({ output[1], output[5], output[6] }, { nil, 0, 0 })
		end)
	end)

	helpers.it("redraws the tray and arms the warmup", function()
		ai({}, function(world)
			local options = port(world)
			for _, change in ipairs({ options.on_live_change, options.on_agent_mode_change, options.on_models_changed,
				world.warmup.changed }) do change() end
			helpers.assert_eq(world.reprojected, true)
			helpers.assert_eq(world.warmup_scheduled, "startup")
		end)
		ai({ warmup_armed = false }, function(world)
			helpers.assert_eq(world.warmup_scheduled, nil)
		end)
	end)

	for name, facts in pairs({ ["refuses to start"] = { migration_init = false }, raises = { migration_raises = true } }) do
		helpers.it("keeps running when the key migration " .. name, function()
			ai(facts, function(world)
				helpers.assert_true(world.logged("error", "background move of plaintext API keys was not armed"))
			end)
		end)
	end

	helpers.it("arms the key migration quietly, and flushes what it learned at exit", function()
		local booted
		ai({}, function(world)
			booted = world
			helpers.assert_eq(world.logged("error", "background move"), false)
		end)
		helpers.assert_eq(booted.flushed, true)
		helpers.assert_eq(booted.count("prediction.cancel"), 1)
	end)
end)

local function drawn(facts, body)
	facts.prepare = Optional.with({ "preview", "overlay", "prediction" }, function(world)
		package.loaded["core.ui.ui.tooltip.config"] = {
			load = function() if world.style_broken then error("missing key") end; return "style" end,
			llm_delay_category = function() return "ai" end }
	end)
	World.ready(facts, body)
end

helpers.describe("the preview and the suggestion overlay", function()
	helpers.it("share the style, the anchor and the catalogue", function()
		drawn({}, function(world)
			local preview = package.loaded["core.ui.ui.tooltip.preview"]
			local options = world.called("preview.init")[1][1]
			helpers.assert_eq(options.style, "style")
			helpers.assert_eq(world.overlay_options.style, "style")
			helpers.assert_eq(world.overlay_options.anchor_provider, preview.resolve_anchor)
			helpers.assert_eq(world.overlay_options.screen_provider, preview.screen_frame)
			world.run_deferred()
			helpers.assert_eq(world.count("preview.prewarm"), 1)
		end)
	end)

	helpers.it("go without a preview when the style is unreadable", function()
		drawn({ style_broken = true }, function(world)
			helpers.assert_true(world.logged("error", "Tooltip style unreadable"))
			helpers.assert_eq(world.count("preview.init"), 0)
			world.type("ab")
			helpers.assert_eq(world.count("preview.hide"), 0)
		end)
	end)

	helpers.it("tell the AI when the bubble expires, and redraw a covered suggestion", function()
		drawn({}, function(world)
			local options = world.called("preview.init")[1][1]
			local prediction = package.loaded["ai.engine.prediction.engine"]
			local expired, dismissed, redrawn, revoked
			prediction.on_hotstring_expired = function(text, meta) expired = { text, meta } end
			prediction.dismiss = function() dismissed = true end
			local overlay = package.loaded["core.ui.ui.tooltip.llm"]
			overlay.redraw_if_preview_hidden = function() redrawn = true end
			overlay.revoke_presentation = function() revoked = true end
			world.type("ab")
			options.on_expire()
			helpers.assert_eq(expired, { "ab", {} })
			options.on_render_failed()
			helpers.assert_eq(revoked, true)
			options.on_hidden()
			helpers.assert_eq(redrawn, nil, "deferred past the keystroke")
			world.timers.test.advance(0)
			helpers.assert_eq(redrawn, true)
			world.overlay_options.on_expire()
			helpers.assert_eq(dismissed, true)
		end)
	end)

	helpers.it("stack with the bubble only when the AI asks, and follow the delay override", function()
		drawn({ delays = { ai = { delay = 9, has_override = true } } }, function(world)
			local preview = package.loaded["core.ui.ui.tooltip.preview"]
			preview.showing_rows = function() return "rows" end
			local companion = world.overlay_options.companion
			helpers.assert_eq(companion.rows(), nil)
			package.loaded["ai.engine.prediction.engine"].shows_with_hotstring_rows = function() return true end
			helpers.assert_eq(companion.rows(), "rows")
			helpers.assert_eq(world.overlay_options.lifetime_override(), 9)
			world.delays.ai = { delay = 9 }
			helpers.assert_eq(world.overlay_options.lifetime_override(), nil)
		end)
	end)
end)

helpers.describe("the preview and the suggestion overlay (2)", function()
	helpers.it("drop an overlay that refuses to start", function()
		drawn({ overlay_refuses = true }, function(world)
			world.forget()
			world.cb.onDesync()
			world.guard_options.reset_text()
			helpers.assert_eq(world.count("overlay.hide"), 0)
		end)
	end)
end)
