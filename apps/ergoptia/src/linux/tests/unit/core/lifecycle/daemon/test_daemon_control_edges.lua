--- tests/unit/core/lifecycle/daemon/test_daemon_control_edges.lua

--- ==============================================================================
--- MODULE: Edges Of The Running Daemon's Control Keys
--- DESCRIPTION:
--- The narrow cases of an editing key, a chord and an undo, and the AI ports'
--- smaller promises.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")

local TRAY = { "--device", "/d", "--config", "/c", "--tray" }
local mapping = World.mapping
local BTW = { mapping("btw", "by the way") }

local function with(names, facts, body)
	facts.prepare = Optional.with(names)
	World.ready(facts, body)
end

local function remember(world)
	local moves = {}
	world.engine:attach_typed_word({ find = function() return nil end, backspace = function() end,
		restored = function() end, leave = function(_, text, _, caret) moves[#moves + 1] = { text, caret } end })
	return moves
end

--- Counts the calls of one engine method from here on.
local function counted(world, method)
	local count = { n = 0 }
	local original = world.engine[method]
	world.engine[method] = function(...) count.n = count.n + 1; return original(...) end
	return count
end

helpers.describe("chords and control keys, at their edges", function()
	helpers.it("forget the AI context only for a chord that edits text", function()
		with({ "prediction" }, {}, function(world)
			local forgotten = counted(world, "forget_ai_context")
			for _, chord in ipairs({ { "c", { ctrl = true } }, { "s", { ctrl = true } }, { "g", { alt = true } } }) do
				world.control("shortcut", { key = chord[1], mods = chord[2] })
			end
			helpers.assert_eq(forgotten.n, 0)
			world.control("shortcut", { key = "v", mods = { ctrl = true } })
			helpers.assert_eq(forgotten.n, 1)
		end)
	end)

	helpers.it("read the field's verdict before a chord runs, paused or not", function()
		World.ready({ restore_paused = true }, function(world)
			world.forget()
			world.control("shortcut", { key = "g", mods = { ctrl = true } })
			helpers.assert_eq(world.count("guard.blocks"), 1)
		end)
	end)

	helpers.it("take a chord only from a shortcut that says which", function()
		World.ready({}, function(world)
			world.control("insert", { key = "insert", mods = { ctrl = true } })
			helpers.assert_eq(world.count("slot.dispatch"), 0)
		end)
	end)

	helpers.it("measure the idle pause from an editing key", function()
		World.ready({}, function(world)
			world.type("xy")
			world.now = world.now + 3600000
			world.backspace()
			world.type("a")
			helpers.assert_eq(world.engine:current_buffer(), "xa")
		end)
	end)

	helpers.it("tell the engine a modified Tab navigated", function()
		World.ready({}, function(world)
			local navigated = counted(world, "navigated")
			world.control("tab", { mods = { alt = true } })
			helpers.assert_eq(navigated.n, 1)
		end)
	end)

	helpers.it("count a correction of an ordinary application as recorded", function()
		World.ready({}, function(world)
			world.forget()
			world.control("backspace")
			helpers.assert_eq({ world.count("keys.suppress"), world.count("keys.unsuppress") }, { 0, 1 })
		end)
	end)

	helpers.it("tell the word metrics which control key, and what a trigger is", function()
		World.ready({ mappings = BTW }, function(world)
			world.control("left")
			local call = world.called("keys.record_roi_key")[1]
			helpers.assert_eq({ call[1], call[4]("btw"), call[4]("no") }, { "left", true, false })
		end)
	end)

	helpers.it("count a clipboard chord of an admitted press as usual", function()
		World.ready({}, function(world)
			world.cb.onPhysical(47, "v", nil, 1)
			world.cb.onKey("shortcut", { key = "v", mods = { ctrl = true } })
			helpers.assert_eq(world.called("keys.record_clipboard_chord")[1][4], false)
			world.admitted = false
			world.cb.onPhysical(47, "v", nil, 1)
			world.cb.onKey("shortcut", { key = "v", mods = { ctrl = true } })
			helpers.assert_eq(world.called("keys.record_clipboard_chord")[2][4], true)
		end)
	end)
end)

helpers.describe("an undo, at its edges", function()
	helpers.it("erases exactly what the expansion left", function()
		World.ready({ mappings = BTW }, function(world)
			world.type("hi btw")
			world.backspace()
			helpers.assert_eq(world.screen, "hi btw")
			helpers.assert_eq(world.logged("error", "Undo:"), false)
		end)
	end)

	helpers.it("restores a trigger replaced by a single character", function()
		World.ready({ mappings = { mapping("ab", "c") } }, function(world)
			world.type("xab")
			world.backspace()
			helpers.assert_eq(world.screen, "xab")
		end)
	end)

	helpers.it("logs the characters restored, not their bytes", function()
		World.ready({ mappings = { mapping("éé", "x") } }, function(world)
			world.type("éé")
			world.backspace()
			helpers.assert_true(world.logged("info", "restoring the trigger (2 char(s))."))
		end)
	end)

	for name, case in pairs({ ["a refusal"] = { injection_result = { ok = false, error = "device gone" } },
		["a raise"] = { injection_error = "device gone" } }) do
		helpers.it("leaves an unknown line and says why after " .. name, function()
			World.ready({ mappings = { mapping("btw", "by the way"), mapping("ab", "word", { is_word = true }) } },
				function(world)
					world.type("btw")
					local moves = remember(world)
					for key, value in pairs(case) do world[key] = value end
					world.backspace()
					helpers.assert_true(world.logged("error", "device gone"))
					helpers.assert_eq(moves[#moves], { "", "unsure" })
					world.injection_result, world.injection_error = nil, nil
					local injected = #world.injected
					world.type("ab")
					helpers.assert_eq(#world.injected, injected, "no word starts on an unknown line")
				end)
		end)
	end
end)

helpers.describe("the AI ports, at their edges", function()
	helpers.it("start the editor's selection, and tell whether a row is on offer", function()
		with({ "prediction", "preview" }, {}, function(world)
			helpers.assert_eq(world.count("editor_selection.start"), 1)
			local options = world.called("prediction.init")[1][1]
			helpers.assert_eq(options.hotstring_preview_showing,
				package.loaded["core.ui.ui.tooltip.preview"].is_offered)
		end)
		with({ "prediction" }, {}, function(world)
			helpers.assert_eq(world.called("prediction.init")[1][1].hotstring_preview_showing, nil)
		end)
	end)

	helpers.it("name an unnamed window with empty text, and an accepted output without application", function()
		with({ "prediction", "window" }, {}, function(world)
			local options = world.called("prediction.init")[1][1]
			package.loaded["platform.focus.window_info"].getFocused = function() return {} end
			helpers.assert_eq(options.focused_window(), { app = "", title = "" })
			options.on_output("done", { acceptance = { all_predictions = {} } })
			helpers.assert_eq(world.called("keys.record_llm_event")[1][1], "Unknown")
		end)
	end)

	helpers.it("ask for a command in a visible field", function()
		with({ "prediction" }, {}, function(world)
			local secret
			package.loaded["core.ui.ui.text_prompt"] = { ask_async = function(_, _, _, hidden) secret = hidden; return true end }
			world.called("prediction.init")[1][1].ask_text("T", "P", function() end)
			helpers.assert_eq(secret, false)
		end)
	end)

	helpers.it("leave no word start after a selection was replaced", function()
		World.ready({ mappings = { mapping("ab", "word", { is_word = true }) }, prepare = function(world)
			Optional.with({ "prediction" })(world)
			package.loaded["clipboard.adapters.selection_transaction"] = { new = function()
				return { stop = function() return true end,
					replace_staged = function(_, _, _, _, _, invalidate) invalidate() end }
			end }
		end }, function(world)
			world.called("prediction.init")[1][1].replace_selection("new", "r", "a", function() end)
			world.type("ab")
			helpers.assert_eq(#world.injected, 0)
		end)
	end)

	helpers.it("redraw the tray for every change the AI and its warmup report", function()
		local facts = { args = TRAY }
		facts.prepare = Optional.with({ "prediction", "tray_icon", "menu_builder" }, function(world)
			package.loaded["ai.ui.model_browser.bridge"] = { reproject_current = function() end }
			package.loaded["ai.engine.local_servers.warmup"] = { schedule = function() end,
				init = function(options) world.warmup = options; return true end, shutdown = function() return true end }
		end)
		World.ready(facts, function(world)
			local options = world.called("prediction.init")[1][1]
			world.idle()
			for _, change in ipairs({ options.on_live_change, options.on_agent_mode_change, options.on_models_changed,
				world.warmup.changed }) do
				local before = world.count("menu.build")
				change()
				world.idle()
				helpers.assert_eq(world.count("menu.build"), before + 1)
			end
		end)
	end)

	helpers.it("say why the key migration could not be loaded", function()
		World.ready({ prepare = function(world)
			Optional.with({ "prediction" })(world)
			package.loaded["ai.engine.settings.api_key_migration"] = nil
			package.preload["ai.engine.settings.api_key_migration"] = function() error("half installed") end
		end }, function(world)
			package.preload["ai.engine.settings.api_key_migration"] = nil
			helpers.assert_true(world.logged("error", "half installed"))
		end)
	end)
end)
