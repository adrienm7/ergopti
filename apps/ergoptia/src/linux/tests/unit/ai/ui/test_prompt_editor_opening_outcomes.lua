--- tests/unit/ai/ui/test_prompt_editor_opening_outcomes.lua

--- ==============================================================================
--- MODULE: Prompt Editor Bridge Outcomes
--- DESCRIPTION:
--- Drives ai/ui/prompt_editor/bridge.lua through a fake webview manager and
--- checks what each page message returns, what reaches the page, what the save
--- owner receives and which editor session survives.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.prompt_editor_world")
local Json = World.Json
local with_editor = World.with_editor
local ready = World.ready
local message = World.message
local saving = World.saving
local open = World.open

helpers.describe("prompt editor bridge: opening (1/3)", function()
	helpers.it("answers the prompt_bridge messages", function()
		with_editor(function(_, bridge) helpers.assert_eq(bridge.bridge_name, "prompt_bridge") end)
	end)

	helpers.it("refuses to open without a save callback", function()
		with_editor(function(world, bridge)
			helpers.assert_eq(bridge.open(nil, "not a function"), false)
			helpers.assert_eq(#world.shown, 0)
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("refuses a window manager that cannot show or cannot hide", function()
		for _, missing in ipairs({ "show", "hide" }) do
			with_editor(function(world, bridge)
				world.manager[missing] = nil
				helpers.assert_eq(open(world), false, missing)
				helpers.assert_eq(bridge.is_open(), false, missing)
				helpers.assert_eq(#world.shown, 0, missing)
			end)
		end
	end)

	helpers.it("shows the prompt_editor window and owns one session", function()
		with_editor(function(world, bridge)
			helpers.assert_eq(open(world), true)
			helpers.assert_eq(world.shown, { "prompt_editor" })
			helpers.assert_eq(world.epoch_asked, "prompt_editor")
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("retires the session when the native window does not open", function()
		with_editor(function(world, bridge)
			world.show_ok = false
			helpers.assert_eq(open(world), false)
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("yields to the editor opened while its window was being shown", function()
		with_editor(function(world, bridge)
			local inner
			world.on_show = function() inner = bridge.open({ id = "user_inner", label = "Inner" }, function() return true end) end
			helpers.assert_eq(open(world), false)
			helpers.assert_eq(inner, true)
			local _, data = ready(world)
			helpers.assert_eq(data.name, "Inner")
		end)
	end)

	helpers.it("yields to the editor opened while the window epoch was read", function()
		with_editor(function(world, bridge)
			local inner
			world.on_epoch = function()
				world.window_epoch = 41
				inner = bridge.open({ id = "user_inner", label = "Inner" }, function() return true end)
				world.window_epoch = 99
			end
			helpers.assert_eq(open(world), false)
			helpers.assert_eq(inner, true)
			-- The successor keeps its own window epoch, not the late read of the first.
			local result = ready(world, { epoch = 41 })
			helpers.assert_eq(result.pushed, true)
		end)
	end)
end)

helpers.describe("prompt editor bridge: opening (2/3)", function()
	helpers.it("replaces a visible editor only after its window hid", function()
		with_editor(function(world, bridge)
			local _, first_saves = open(world, { id = "user_a", label = "A" })
			local _, first = ready(world)
			world.visible, world.hide_ok = true, false
			helpers.assert_eq(bridge.open({ id = "user_b", label = "B" }, function() return true end), false)
			helpers.assert_eq(world.visible_asked, "prompt_editor")
			helpers.assert_eq(world.hidden, { "prompt_editor" })
			helpers.assert_eq(#world.shown, 1, "no second window was requested")
			local result = bridge.on_message(saving(first), world.state)
			helpers.assert_eq(result.saved, true)
			helpers.assert_eq(first_saves[1].id, "user_a", "the retained session still saves to its owner")
		end)
	end)

	helpers.it("replaces a hidden editor without hiding anything", function()
		with_editor(function(world, bridge)
			open(world, { id = "user_a", label = "A" })
			helpers.assert_eq(bridge.open({ id = "user_b", label = "B" }, function() return true end), true)
			helpers.assert_eq(#world.hidden, 0)
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "user_b")
		end)
	end)

	helpers.it("replaces a visible editor after hiding it", function()
		with_editor(function(world, bridge)
			open(world, { id = "user_a", label = "A" })
			world.visible = true
			helpers.assert_eq(bridge.open({ id = "user_b", label = "B" }, function() return true end), true)
			helpers.assert_eq(world.hidden, { "prompt_editor" })
			helpers.assert_eq(#world.shown, 2)
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "user_b")
		end)
	end)

	helpers.it("treats a manager without a visibility query as hidden", function()
		with_editor(function(world, bridge)
			open(world)
			world.manager.is_visible = nil
			helpers.assert_eq(open(world), true)
			helpers.assert_eq(#world.hidden, 0)
		end)
	end)

	for _, hook in ipairs({ "on_visible", "on_hide" }) do
		helpers.it("yields to the editor opened during the replacement's " .. hook, function()
			with_editor(function(world, bridge)
				open(world, { id = "user_a", label = "A" })
				world.visible = true
				local hides_by_successor
				world[hook] = function()
					world.visible = false
					bridge.open({ id = "user_inner", label = "Inner" }, function() return true end)
					world.visible, hides_by_successor = true, #world.hidden
				end
				helpers.assert_eq(bridge.open({ id = "user_outer", label = "Outer" }, function() return true end), false)
				helpers.assert_eq(#world.hidden, hides_by_successor, "the successor's window is left alone")
				local _, data = ready(world)
				helpers.assert_eq(data.edit_id, "user_inner")
			end)
		end)
	end

	helpers.it("hides nothing before its first session, whatever the window says", function()
		with_editor(function(world)
			world.visible, world.hide_ok = true, false
			helpers.assert_eq(open(world), true)
			helpers.assert_eq(#world.hidden, 0)
		end)
	end)
end)

helpers.describe("prompt editor bridge: opening (3/3)", function()
	helpers.it("keeps the successor when its own window then fails to open", function()
		with_editor(function(world, bridge)
			world.on_show = function()
				bridge.open({ id = "user_inner", label = "Inner" }, function() return true end)
				world.show_ok = false
			end
			helpers.assert_eq(open(world), false)
			helpers.assert_eq(bridge.is_open(), true)
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "user_inner")
		end)
	end)

	helpers.it("opens without a window epoch when the manager cannot tell one", function()
		with_editor(function(world)
			world.manager.current_epoch = nil
			helpers.assert_eq(open(world), true)
			helpers.assert_eq(ready(world, { epoch = 7 }).pushed, true, "ready binds the first page epoch")
			helpers.assert_eq(ready(world, { epoch = 8 }).pushed, false, "a second epoch is stale")
		end)
	end)
end)

helpers.describe("prompt editor bridge: the page's first data (1/3)", function()
	helpers.it("seeds a new profile with translated defaults", function()
		with_editor(function(world)
			open(world)
			local result, data = ready(world)
			helpers.assert_eq(result.pushed, true)
			helpers.assert_eq(data.edit_id, "")
			helpers.assert_eq(data.epoch, 1)
			helpers.assert_eq(data.title, "T:prompt_editor.title_new")
			helpers.assert_eq(data.name, "")
			helpers.assert_eq(data.mode, "parallel")
			helpers.assert_eq(data.prompt, "T:prompt_editor.placeholder_prompt")
			helpers.assert_eq(world.evals[1].name, "prompt_editor")
			local prefix, suffix = "if(window.init) window.init(", ")"
			local script = world.evals[1].script
			helpers.assert_eq(script:sub(1, #prefix), prefix)
			helpers.assert_eq(script:sub(-1), suffix)
			local sent = Json.decode(script:sub(#prefix + 1, -2))
			helpers.assert_eq(sent.title, "T:prompt_editor.title_new")
			helpers.assert_eq(sent.epoch, 1)
		end)
	end)

	helpers.it("seeds an edit from the stored profile", function()
		with_editor(function(world)
			open(world, { id = "user_a", label = "Label", batch = true, system_single = "Single" })
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "user_a")
			helpers.assert_eq(data.title, "T:prompt_editor.title_edit")
			helpers.assert_eq(data.name, "Label")
			helpers.assert_eq(data.mode, "batch")
			helpers.assert_eq(data.prompt, "Single")
		end)
	end)

	helpers.it("clones a seed as a new identity", function()
		with_editor(function(world, bridge)
			local _, received = open(world, { id = "user_a", label = "Label", batch = "yes", system_single = "S" },
				{ as_new = true })
			local _, data = ready(world)
			helpers.assert_eq(data.edit_id, "")
			helpers.assert_eq(data.title, "T:prompt_editor.title_new")
			helpers.assert_eq(data.name, "Label")
			helpers.assert_eq(data.mode, "parallel", "only a true batch flag means batch")
			bridge.on_message(saving(data), world.state)
			helpers.assert_true(received[1].id ~= "user_a")
		end)
	end)

	helpers.it("shows the raw prompt when the profile has one, else its single system prompt", function()
		for _, case in ipairs({ { raw = "Raw text", shown = "Raw text" }, { raw = "", shown = "Single" } }) do
			with_editor(function(world)
				open(world, { id = "user_a", label = 12, raw_prompt = case.raw, system_single = "Single" })
				local _, data = ready(world)
				helpers.assert_eq(data.prompt, case.shown)
				helpers.assert_eq(data.name, "", "a label that is not text is not shown")
			end)
		end
	end)
end)

helpers.describe("prompt editor bridge: the page's first data (2/3)", function()
	helpers.it("keeps a requested user_ identity and replaces any other with a generated one", function()
		local cases = { { " user_ab-1_c ", "user_ab-1_c" }, { "other_1", false }, { "user_a b", false },
			{ "xuser_1", false }, { 5, false } }
		for _, case in ipairs(cases) do
			with_editor(function(world, bridge)
				local _, received = open(world, nil, { profile_id = case[1] })
				local _, data = ready(world)
				bridge.on_message(saving(data), world.state)
				if case[2] then
					helpers.assert_eq(received[1].id, case[2])
				else
					helpers.assert_true(received[1].id:match("^user_%d+_1$") ~= nil, received[1].id)
				end
			end)
		end
	end)

	helpers.it("generates an identity for a seed whose stored id is empty or not text", function()
		for _, id in ipairs({ "", 9 }) do
			with_editor(function(world, bridge)
				local _, received = open(world, { id = id, label = "L" })
				local _, data = ready(world)
				helpers.assert_eq(data.edit_id, "")
				bridge.on_message(saving(data), world.state)
				helpers.assert_true(received[1].id:match("^user_%d+_1$") ~= nil, tostring(received[1].id))
			end)
		end
	end)

	helpers.it("numbers each session", function()
		with_editor(function(world, bridge)
			open(world)
			open(world)
			local _, data = ready(world)
			helpers.assert_eq(data.epoch, 2)
			bridge._reset()
			helpers.assert_eq(bridge.is_open(), false)
			open(world)
			local _, fresh = ready(world)
			helpers.assert_eq(fresh.epoch, 1)
		end)
	end)

	helpers.it("falls back to the key when the translator cannot answer", function()
		with_editor(function(world)
			package.loaded["core.i18n.engine.i18n"] = {}
			open(world)
			local _, data = ready(world)
			helpers.assert_eq(data.title, "prompt_editor.title_new")
		end)
	end)

	helpers.it("reports a page that refused or raised on its data", function()
		for _, failure in ipairs({ "refused", "raised" }) do
			with_editor(function(world)
				open(world)
				if failure == "refused" then world.eval_ok = false else world.eval_raises = true end
				local result = ready(world)
				helpers.assert_eq(result.pushed, false, failure)
				helpers.assert_eq(#world.logs, 1, failure)
			end)
		end
	end)

	helpers.it("cannot push through a manager without script evaluation", function()
		with_editor(function(world)
			open(world)
			world.manager.eval_js = nil
			local result = ready(world)
			helpers.assert_eq(result.pushed, false)
			helpers.assert_nil(result.data)
		end)
	end)
end)

helpers.describe("prompt editor bridge: the page's first data (3/3)", function()
	helpers.it("uses the state's window manager when it carries one", function()
		with_editor(function(world)
			open(world)
			local own = {}
			world.state.webview_manager = { eval_js = function(name) own[#own + 1] = name; return true end }
			helpers.assert_eq(ready(world).pushed, true)
			helpers.assert_eq(own, { "prompt_editor" })
			helpers.assert_eq(#world.evals, 0)
		end)
	end)

	helpers.it("sends nothing to a page from another window epoch", function()
		with_editor(function(world)
			open(world)
			local result = ready(world, { epoch = 39 })
			helpers.assert_eq(result.pushed, false)
			helpers.assert_eq(#world.evals, 0)
			helpers.assert_eq(#world.logs, 0, "a stale page is not a push failure")
			helpers.assert_eq(ready(world, { epoch = 40 }).pushed, true)
			helpers.assert_eq(ready(world, {}).pushed, true)
		end)
	end)
end)

helpers.describe("prompt editor bridge: save and cancel (1/5)", function()
	helpers.it("ignores messages without a session or a table", function()
		with_editor(function(world, bridge)
			helpers.assert_nil(bridge.on_message({ action = "ready" }, world.state))
			open(world)
			helpers.assert_nil(bridge.on_message("ready", world.state))
			helpers.assert_nil(bridge.on_message(7, world.state))
			helpers.assert_eq(#world.evals + #world.logs, 0)
		end)
	end)

	helpers.it("logs and ignores an unknown action", function()
		with_editor(function(world, bridge)
			open(world)
			local _, data = ready(world)
			helpers.assert_nil(bridge.on_message(message(data, "delete"), world.state))
			helpers.assert_eq(#world.logs, 1)
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("ignores a stale edit id, session epoch or window epoch", function()
		with_editor(function(world, bridge)
			local _, received = open(world, { id = "user_a", label = "A" })
			local _, data = ready(world)
			local stale = saving(data)
			stale.edit_id = "user_b"
			helpers.assert_nil(bridge.on_message(stale, world.state))
			stale = saving(data)
			stale.epoch = data.epoch + 1
			helpers.assert_nil(bridge.on_message(stale, world.state))
			helpers.assert_nil(bridge.on_message(saving(data), world.state, { epoch = 39 }))
			helpers.assert_eq(#received, 0)
			helpers.assert_eq(#world.logs, 3)
			helpers.assert_eq(bridge.on_message(saving(data), world.state, { epoch = 40 }).saved, true)
		end)
	end)

	helpers.it("cancels without saving and closes its window", function()
		with_editor(function(world, bridge)
			local _, received = open(world)
			local _, data = ready(world)
			local result = bridge.on_message(message(data, "cancel"), world.state)
			helpers.assert_eq(result.cancelled, true)
			helpers.assert_eq(result.closed, true)
			helpers.assert_eq(world.hidden, { "prompt_editor" })
			helpers.assert_eq(#received, 0)
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("keeps a settled session until its window closes", function()
		with_editor(function(world, bridge)
			local _, received = open(world)
			local _, data = ready(world)
			local closes = false
			local context = { close_owned_window = function() return closes end }
			local result = bridge.on_message(message(data, "cancel"), world.state, context)
			helpers.assert_eq(result.cancelled, true)
			helpers.assert_eq(result.closed, false)
			helpers.assert_eq(bridge.is_open(), true)
			closes = true
			local retry = bridge.on_message(saving(data), world.state, context)
			helpers.assert_eq(retry.closed, true)
			helpers.assert_nil(retry.saved)
			helpers.assert_eq(#received, 0, "a cancelled editor never saves")
			helpers.assert_eq(#world.hidden, 0, "the page's own closer is used")
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)
end)
