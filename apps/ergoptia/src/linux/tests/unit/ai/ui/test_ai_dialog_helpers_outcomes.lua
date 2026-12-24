--- tests/unit/ai/ui/test_ai_dialog_helpers_outcomes.lua

--- ==============================================================================
--- MODULE: AI Menu Dialog Helpers Outcomes
--- DESCRIPTION:
--- The small AI UI owners: the config.toml guard of the menu rows, the refusal
--- notice of a local AI enable, the screen action's vision parameter prompt and
--- the dialogs the agent submenu hands to its rows.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs a body with the named modules replaced, restoring them afterwards.
local function with_modules(fakes, fresh, body)
	local previous = {}
	for name, fake in pairs(fakes) do
		previous[name] = { package.loaded[name] }
		package.loaded[name] = fake
	end
	previous[fresh] = previous[fresh] or { package.loaded[fresh] }
	package.loaded[fresh] = nil
	local ok, err = xpcall(function() body(require(fresh)) end, debug.traceback)
	for name, held in pairs(previous) do package.loaded[name] = held[1] end
	if not ok then error(err, 0) end
end

helpers.describe("AI configuration guard binding", function()
	local function guard_world(body)
		local world = { asked = {}, warnings = {} }
		local logger = helpers.make_logger_stub()
		logger.warn = function(_, template, value) world.warnings[#world.warnings + 1] = { template, value } end
		with_modules({
			["core.logger.engine.shim"] = logger,
			["settings.engine.paths"] = { config = function(name) world.named = name; return "/cfg/" .. name end },
			["settings.engine.migration.migrate"] = {
				read_only_reason = function(path) world.asked[#world.asked + 1] = path; return world.status end,
				read_only_status = function() return world.status end,
			},
		}, "ai.ui.menu.config_guard", function(Guard) body(Guard, world) end)
	end

	helpers.it("reads config.toml's write state", function()
		guard_world(function(Guard, world)
			helpers.assert_nil(Guard.reason())
			helpers.assert_eq(world.named, "config.toml")
			helpers.assert_eq(world.asked, { "/cfg/config.toml" })
			world.status = "newer"
			helpers.assert_eq(Guard.reason(), "menu.read_only.newer_schema")
		end)
	end)

	helpers.it("refuses a protected nested click with the cause, and runs it when writable", function()
		guard_world(function(Guard, world)
			local clicks = {}
			local rows = { { action = function(value) clicks[#clicks + 1] = value; return "ran" end },
				{ items = { { action = function() clicks[#clicks + 1] = "nested"; return true end } } } }
			Guard.protect(rows)
			helpers.assert_eq(rows[1].action("first"), "ran")
			helpers.assert_eq(rows[2].items[1].action(), true)
			world.status = "newer"
			helpers.assert_eq(rows[1].action("second"), false)
			helpers.assert_eq(rows[2].items[1].action(), false)
			helpers.assert_eq(clicks, { "first", "nested" })
			helpers.assert_eq(world.warnings[1], { "AI settings click refused: %s.", "menu.read_only.newer_schema" })
			helpers.assert_eq(#world.warnings, 2)
		end)
	end)

	helpers.it("greys clickable rows and leaves separators, inert rows and non-rows alone", function()
		guard_world(function(Guard)
			local rows = { "text", { separator = true, action = function() end }, { label = "inert" },
				{ label = "sub", items = {} } }
			Guard.grey_list(rows, nil, "Cause")
			helpers.assert_eq(#rows, 4, "a writable file leaves the list untouched")
			helpers.assert_nil(rows[4].disabled)
			Guard.grey_list(rows, "cause.key", "Cause")
			helpers.assert_eq(rows[1], { label = "Cause", disabled = true })
			helpers.assert_eq(rows[2], "text")
			helpers.assert_nil(rows[3].disabled)
			helpers.assert_nil(rows[4].disabled)
			helpers.assert_eq(rows[5].disabled, true)
			helpers.assert_eq(#rows, 5)
		end)
	end)
end)

helpers.describe("local AI enable refusal notice", function()
	local Shell = require("core.process.adapters.shell_runner")

	local function notice_world(body)
		local world = { commands = {}, warnings = 0, stages = {}, command_ok = true, answer = "",
			after = { ok = true } }
		local logger = helpers.make_logger_stub()
		logger.warn = function() world.warnings = world.warnings + 1 end
		with_modules({
			["core.logger.engine.shim"] = logger,
			["core.i18n.engine.i18n"] = { get = function(key)
				if key == "llm.unreachable.title" then return "{1} silent" end
				if key == "llm.unreachable.body_unconfirmed" then return "{1} at {2}" end
				return key
			end },
			["core.ui.engine.window_titles"] = { compose = function(caption) return "[" .. caption .. "]" end },
			["core.ui.ui.native_dialog"] = { command = function() return "dialog-tool" end },
			["core.process.adapters.shell_runner"] = { quote = Shell.quote, exec_checked = function(command)
				world.commands[#world.commands + 1] = command
				return world.command_ok, world.answer
			end },
			["core.ui.ui.modal"] = { run = function(fn, opts)
				if world.first_stage then world.observed = opts.observer(world.first_stage, { ok = false }) end
				local confirmed, answer = fn()
				world.observed = opts.observer("after", world.after)
				return confirmed, answer
			end },
		}, "ai.ui.enable_refusal", function(Notice) body(Notice, world) end)
	end

	local quote = Shell.quote

	helpers.it("asks a plain question naming the origin", function()
		for _, replacements in ipairs({ false, {}, "no" }) do
			notice_world(function(Notice, world)
				local shown, retry, chosen = Notice.show("http://o", replacements or nil)
				helpers.assert_eq({ shown, retry, chosen }, { true, true })
				helpers.assert_eq(world.commands[1], "dialog-tool --question --no-markup --title=" .. quote("[Ollama silent]")
					.. " --text=" .. quote("Ollama at http://o") .. " --ok-label=" .. quote("button.retry")
					.. " --cancel-label=" .. quote("llm.unreachable.keep_off"))
				helpers.assert_eq(world.warnings, 0)
				helpers.assert_eq(world.observed, true)
			end)
		end
	end)

	helpers.it("adds a runtime note only when there is one", function()
		for _, case in ipairs({ { "port busy", "Ollama at http://o\n\nport busy" }, { "", "Ollama at http://o" },
			{ 7, "Ollama at http://o" } }) do
			notice_world(function(Notice, world)
				Notice.show("http://o", nil, nil, case[1])
				helpers.assert_true(world.commands[1]:find(" --text=" .. quote(case[2]) .. " --ok", 1, true) ~= nil,
					world.commands[1])
			end)
		end
	end)

	helpers.it("lists retry and every replacement, and returns the chosen one", function()
		notice_world(function(Notice, world)
			local rows = { { label = "First", value = "v1" }, { label = "Second one", value = "v2" } }
			world.answer = "replacement_2\r\n"
			local shown, retry, chosen = Notice.show("http://o", rows)
			helpers.assert_eq({ shown, retry, chosen }, { true, false, "v2" })
			helpers.assert_eq(world.commands[1], "dialog-tool --list --no-markup --title=" .. quote("[Ollama silent]")
				.. " --text=" .. quote("Ollama at http://o")
				.. " --column='' --column='' --hide-column=1 --print-column=1"
				.. " --ok-label=" .. quote("llm.unreachable.apply")
				.. " --cancel-label=" .. quote("llm.unreachable.keep_off") .. " -- retry " .. quote("button.retry")
				.. " replacement_1 " .. quote("First") .. " replacement_2 " .. quote("Second one"))
			world.answer = "retry"
			shown, retry, chosen = Notice.show("http://o", rows)
			helpers.assert_eq({ shown, retry, chosen }, { true, true })
			for _, answer in ipairs({ "xreplacement_1", "replacement_1x", "replacement_", 3 }) do
				world.answer = answer
				shown, retry, chosen = Notice.show("http://o", rows)
				helpers.assert_eq({ shown, retry, chosen }, { true, false }, tostring(answer))
			end
		end)
	end)

	helpers.it("lists a single replacement", function()
		notice_world(function(Notice, world)
			world.answer = "replacement_1\n"
			local shown, retry, chosen = Notice.show("http://o", { { label = "Only", value = "v" } })
			helpers.assert_eq({ shown, retry, chosen }, { true, false, "v" })
			helpers.assert_true(world.commands[1]:find(" --list ", 1, true) ~= nil)
		end)
	end)

	helpers.it("shows nothing as confirmed when the dialog was dismissed", function()
		notice_world(function(Notice, world)
			world.command_ok = false
			local shown, retry = Notice.show("http://o")
			helpers.assert_eq({ shown, retry }, { false, false })
			helpers.assert_eq(world.warnings, 1)
		end)
	end)

	helpers.it("treats a failed restoration stage as unconfirmed", function()
		notice_world(function(Notice, world)
			world.after = { ok = "yes" }
			helpers.assert_eq(Notice.show("http://o"), false)
			helpers.assert_eq(world.observed, false)
			helpers.assert_eq(#world.commands, 1)
		end)
	end)

	helpers.it("opens no dialog once a stage was refused", function()
		notice_world(function(Notice, world)
			world.first_stage = "refused"
			helpers.assert_eq(Notice.show("http://o"), false)
			helpers.assert_eq(#world.commands, 0)
		end)
	end)

	helpers.it("lets the originating owner observe each stage and veto it", function()
		notice_world(function(Notice, world)
			local seen = {}
			helpers.assert_eq(Notice.show("http://o", nil, function(stage, receipt)
				seen[#seen + 1] = { stage, receipt.ok }
				return true
			end), true)
			helpers.assert_eq(seen, { { "after", true } })
			helpers.assert_eq(Notice.show("http://o", nil, function() return "ok" end), false)
			world.first_stage = "before"
			helpers.assert_eq(Notice.show("http://o", nil, function() return false end), false)
			helpers.assert_eq(#world.commands, 2)
		end)
	end)
end)

helpers.describe("screen action vision parameter dialogs", function()
	local function prompt_world(body)
		local world = {}
		local ChoicePrompt = require("core.ui.ui.choice_prompt")
		local TextPrompt = require("core.ui.ui.text_prompt")
		local held_pick, held_await = ChoicePrompt.pick, TextPrompt.await
		ChoicePrompt.pick = function(...) world.pick = { ... }; return world.backend end
		TextPrompt.await = function(title, text, initial)
			world.ask = { title = title, text = text, initial = initial }
			return world.model
		end
		local ok, err = xpcall(function()
			with_modules({
				["ai.engine.prediction.vision_request"] = { backend_choices = function()
					return { { value = "local", label = "Local", defaultModel = "llava<1>" },
						{ value = "custom", label = "Custom" } }
				end },
				["core.i18n.engine.i18n"] = { get = function(key)
					if key == "dialog.action_picker.vision_model_default" then return "default {1}" end
					return key
				end },
			}, "ai.ui.vision_parameter_prompt", function(Prompt) body(Prompt, world) end)
		end, debug.traceback)
		ChoicePrompt.pick, TextPrompt.await = held_pick, held_await
		if not ok then error(err, 0) end
	end

	local plain = require("core.ui.ui.native_dialog").plain_markup

	helpers.it("asks through the native list and prompt by default", function()
		prompt_world(function(Prompt, world)
			world.backend, world.model = "local", "m2"
			helpers.assert_eq(Prompt.ask("Title", nil), "local|m2")
			helpers.assert_eq(world.pick[1], "Title")
			helpers.assert_eq(world.pick[2], "dialog.action_picker.vision_provider_label")
			helpers.assert_eq(#world.pick[3], 2)
			helpers.assert_nil(world.pick[4])
			helpers.assert_eq(world.ask, { title = "Title",
				text = plain("dialog.action_picker.vision_model_label\ndefault llava<1>"), initial = "" })
		end)
	end)

	helpers.it("says a model is required for a backend without a default", function()
		prompt_world(function(Prompt, world)
			world.backend, world.model = "custom", " x "
			helpers.assert_eq(Prompt.ask("Title", "local|m1"), "custom|x")
			helpers.assert_eq(world.pick[4], "local")
			helpers.assert_eq(world.ask.text,
				plain("dialog.action_picker.vision_model_label\ndialog.action_picker.vision_model_required"))
			helpers.assert_eq(world.ask.initial, "", "another backend's model is not offered")
		end)
	end)

	helpers.it("returns nothing from a cancelled list or model", function()
		prompt_world(function(Prompt, world)
			world.model = "unused"
			helpers.assert_nil(Prompt.ask("Title", "local|m"))
			helpers.assert_nil(world.ask, "a cancelled list asks no model")
			world.backend, world.model = "local", nil
			helpers.assert_nil(Prompt.ask("Title", "local|m"))
			helpers.assert_eq(world.ask.initial, "m")
		end)
	end)

	helpers.it("offers nothing from an unreadable stored value", function()
		prompt_world(function(Prompt, world)
			world.backend, world.model = "local", ""
			helpers.assert_eq(Prompt.ask("Title", "Not Valid"), "local")
			helpers.assert_nil(world.pick[4])
			helpers.assert_eq(world.ask.initial, "")
			helpers.assert_eq(Prompt.ask("Title", "local"), "local")
			helpers.assert_eq(world.ask.initial, "")
		end)
	end)
end)

helpers.describe("AI agent submenu dialogs", function()
	local function agent_world(manifest, body)
		local world = { errors = {}, asked = {}, logged = 0 }
		local logger = helpers.make_logger_stub()
		logger.error = function() world.logged = world.logged + 1 end
		with_modules({
			["core.logger.engine.shim"] = logger,
			["menu.engine.manifest_menu"] = manifest,
			["core.ui.ui.text_prompt"] = { ask_async = function(...)
				world.asked = { n = select("#", ...), ... }
				return "opened"
			end },
			["menu.ui.builder.dialogs"] = {
				show_error = function(text) world.errors[#world.errors + 1] = text end,
				plain_markup = function(text) return "plain:" .. text end,
			},
			["ai.ui.menu.agent_rows"] = { build = function(ctx, dialogs)
				world.ctx, world.dialogs = ctx, dialogs
				return { label = "Agent" }
			end },
		}, "ai.ui.menu.agent", function(Agent) body(Agent, world) end)
	end

	helpers.it("builds the rows with escaped asynchronous prompts and errors", function()
		agent_world({}, function(Agent, world)
			local ctx = {}
			helpers.assert_eq(Agent.build(ctx), { label = "Agent" })
			helpers.assert_true(world.ctx == ctx)
			local choices, answer = { "a" }, function() end
			helpers.assert_eq(world.dialogs.prompt("Title", "body", "initial", true, choices, answer), "opened")
			helpers.assert_eq(world.asked.n, 6)
			helpers.assert_eq(world.asked[1], "Title")
			helpers.assert_eq(world.asked[2], "plain:body")
			helpers.assert_eq(world.asked[3], "initial")
			helpers.assert_eq(world.asked[4], true)
			helpers.assert_true(world.asked[5] == choices)
			helpers.assert_true(world.asked[6] == answer)
			world.dialogs.error("broken")
			helpers.assert_eq(world.errors, { "plain:broken" })
		end)
	end)

	helpers.it("builds nothing without the manifest renderer", function()
		for _, manifest in ipairs({ true, "text" }) do
			agent_world(manifest, function(Agent, world)
				helpers.assert_nil(Agent.build({}))
				helpers.assert_eq(world.logged, 1)
				helpers.assert_nil(world.dialogs)
			end)
		end
	end)
end)
