--- tests/unit/ai/ui/test_prompt_editor_saving_outcomes.lua

--- ==============================================================================
--- MODULE: Prompt Editor Bridge Outcomes
--- DESCRIPTION:
--- Drives ai/ui/prompt_editor/bridge.lua through a fake webview manager and
--- checks what each page message returns, what reaches the page, what the save
--- owner receives and which editor session survives.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.prompt_editor_world")
local with_editor = World.with_editor
local ready = World.ready
local message = World.message
local saving = World.saving
local open = World.open

local silent = {
	["the page is gone"] = function(world) world.live = false end,
	["the page probe raises"] = function(world) world.live_raises = true end,
	["the probe replaces the session"] = function(world)
		world.on_live = function() world.bridge.open(nil, function() return true end) end
	end,
	["the probe is replaced under the check"] = function(world)
		world.on_live = function() world.manager.page_current = function() return true end end
	end,
	["the reporter is replaced under the check"] = function(world)
		world.on_live = function() world.state.notify_error = function() world.notices[#world.notices + 1] = "other" end end
	end,
	["the manager has no page probe"] = function(world) world.manager.page_current = nil end,
}

helpers.describe("prompt editor bridge: save and cancel (2/5)", function()
	helpers.it("retains the session when the manager refuses or cannot hide", function()
		for _, case in ipairs({ "refused", "absent" }) do
			with_editor(function(world, bridge)
				open(world)
				local _, data = ready(world)
				if case == "refused" then world.hide_ok = false else world.manager.hide = nil end
				local result = bridge.on_message(message(data, "cancel"), world.state)
				helpers.assert_eq(result.closed, false, case)
				helpers.assert_eq(bridge.is_open(), true, case)
			end)
		end
	end)

	helpers.it("keeps the editor opened by the closing window", function()
		with_editor(function(world, bridge)
			open(world)
			local _, data = ready(world)
			local context = { close_owned_window = function()
				bridge.open({ id = "user_next", label = "Next" }, function() return true end)
				return true
			end }
			local result = bridge.on_message(message(data, "cancel"), world.state, context)
			helpers.assert_eq(result.closed, true)
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("leaves alone the window of an editor the save itself opened", function()
		with_editor(function(world, bridge)
			local _, _, owner = open(world, { id = "user_a", label = "A" })
			local _, data = ready(world)
			owner.hook = function() bridge.open({ id = "user_next", label = "Next" }, function() return true end) end
			local result = bridge.on_message(saving(data), world.state)
			helpers.assert_eq(result.saved, true)
			helpers.assert_eq(result.closed, false)
			helpers.assert_eq(#world.hidden, 0)
			helpers.assert_eq(bridge.is_open(), true)
		end)
	end)

	helpers.it("never saves twice when the window stayed open after the save", function()
		with_editor(function(world, bridge)
			local _, received = open(world)
			local _, data = ready(world)
			world.hide_ok = false
			local first = bridge.on_message(saving(data), world.state)
			helpers.assert_eq({ first.saved, first.closed }, { true, false })
			world.hide_ok = true
			local again = bridge.on_message(saving(data), world.state)
			helpers.assert_eq(again.closed, true)
			helpers.assert_eq(#received, 1)
		end)
	end)

	helpers.it("closes and probes through the state's window manager", function()
		with_editor(function(world, bridge)
			local _, _, owner = open(world)
			local _, data = ready(world)
			local asked = {}
			world.state.webview_manager = {
				page_current = function(name, epoch) asked[#asked + 1] = { "live", name, epoch }; return true end,
				hide = function(name) asked[#asked + 1] = { "hide", name }; return true end,
			}
			owner.accept = false
			bridge.on_message(saving(data), world.state)
			owner.accept = true
			helpers.assert_eq(bridge.on_message(saving(data), world.state).closed, true)
			helpers.assert_eq(asked, { { "live", "prompt_editor", 40 }, { "hide", "prompt_editor" } })
			helpers.assert_eq(#world.hidden, 0)
		end)
	end)
end)

helpers.describe("prompt editor bridge: save and cancel (3/5)", function()
	helpers.it("drops a hidden option that is not text", function()
		with_editor(function(world, bridge)
			local _, received = open(world, { id = "user_a", label = "A", system_multi = 5, raw_prompt = false,
				stop_sequences = "x" })
			local _, data = ready(world)
			bridge.on_message(saving(data), world.state)
			helpers.assert_nil(received[1].system_multi)
			helpers.assert_nil(received[1].raw_prompt)
			helpers.assert_nil(received[1].stop_sequences)
		end)
	end)

	helpers.it("saves the trimmed name, the prompt byte for byte and the profile's hidden options", function()
		with_editor(function(world, bridge)
			local stops = { "a", "b" }
			local _, received = open(world, { id = "user_a", label = "Old", batch = false, system_single = "Old",
				system_multi = "Multi", system_multi_template = "Tpl", stop_sequences = stops, extra = "dropped" })
			local _, data = ready(world)
			local result = bridge.on_message(saving(data, { name = "  New  ", prompt = " Body \n", batch = true }),
				world.state)
			helpers.assert_eq(result.saved, true)
			helpers.assert_eq(result.closed, true)
			local saved = received[1]
			helpers.assert_eq(saved.id, "user_a")
			helpers.assert_eq(saved.label, "New")
			helpers.assert_eq(saved.batch, true)
			helpers.assert_eq(saved.system_single, " Body \n")
			helpers.assert_eq(saved.system_multi, "Multi")
			helpers.assert_eq(saved.system_multi_template, "Tpl")
			helpers.assert_nil(saved.raw_prompt)
			helpers.assert_nil(saved.extra)
			helpers.assert_eq(saved.stop_sequences, { "a", "b" })
			helpers.assert_true(saved.stop_sequences ~= stops, "the seed's list stays detached")
			helpers.assert_eq(bridge.is_open(), false)
		end)
	end)

	helpers.it("saves a raw profile's text as its raw prompt and keeps the hidden template", function()
		with_editor(function(world, bridge)
			local _, received = open(world, { id = "user_a", label = "Raw", raw_prompt = "old", system_single = "T" })
			local _, data = ready(world)
			bridge.on_message(saving(data, { prompt = "new raw " }), world.state)
			helpers.assert_eq(received[1].raw_prompt, "new raw ")
			helpers.assert_eq(received[1].system_single, "T")
		end)
	end)

	helpers.it("refuses a blank name, a blank prompt or a missing mode", function()
		local cases = { { name = "  " }, { name = "" }, { name = 4 }, { prompt = " \n " }, { prompt = "" },
			{ prompt = false }, { batch = "true" } }
		for index, fields in ipairs(cases) do
			with_editor(function(world, bridge)
				local _, received = open(world)
				local _, data = ready(world)
				local result = bridge.on_message(saving(data, fields), world.state)
				helpers.assert_eq(result.saved, false, "case " .. index)
				helpers.assert_eq(result.closed, false, "case " .. index)
				helpers.assert_eq(#received, 0, "case " .. index)
				helpers.assert_eq(bridge.is_open(), true, "case " .. index)
			end)
		end
	end)
end)

helpers.describe("prompt editor bridge: save and cancel (4/5)", function()
	helpers.it("answers busy to messages sent while the owner is saving", function()
		with_editor(function(world, bridge)
			local _, received, owner = open(world)
			local _, data = ready(world)
			local again, cancel
			owner.hook = function()
				owner.hook = nil
				again = bridge.on_message(saving(data), world.state)
				cancel = bridge.on_message(message(data, "cancel"), world.state)
			end
			helpers.assert_eq(bridge.on_message(saving(data), world.state).saved, true)
			helpers.assert_eq(again.saved, false)
			helpers.assert_eq(again.closed, false)
			helpers.assert_nil(again.busy)
			helpers.assert_eq(cancel.cancelled, false)
			helpers.assert_eq(cancel.closed, false)
			helpers.assert_eq(cancel.busy, true)
			helpers.assert_eq(#received, 1)
		end)
	end)

	for _, failure in ipairs({ "refused", "raised", "truthy" }) do
		helpers.it("stays retryable and says so when the save is " .. failure, function()
			with_editor(function(world, bridge)
				local _, received, owner = open(world)
				local _, data = ready(world)
				if failure == "raised" then owner.raises = true
				elseif failure == "truthy" then owner.accept = "yes"
				else owner.accept = false end
				local result = bridge.on_message(saving(data), world.state)
				helpers.assert_eq(result.saved, false)
				helpers.assert_eq(result.closed, false)
				helpers.assert_eq(world.notices, { "prompt_editor.save_failed" })
				helpers.assert_eq(world.live_asked, { "prompt_editor", 40 })
				helpers.assert_eq(bridge.is_open(), true)
				owner.raises, owner.accept = false, true
				helpers.assert_eq(bridge.on_message(saving(data), world.state).saved, true)
				helpers.assert_eq(#received, 2)
			end)
		end)
	end

	for name, arrange in pairs(silent) do
		helpers.it("says nothing about a refused save when " .. name, function()
			with_editor(function(world, bridge)
				local _, _, owner = open(world)
				local _, data = ready(world)
				owner.accept = false
				arrange(world)
				helpers.assert_eq(bridge.on_message(saving(data), world.state).saved, false)
				helpers.assert_eq(#world.notices, 0)
			end)
		end)
	end

	helpers.it("stays quiet when the state carries no reporter", function()
		with_editor(function(world, bridge)
			local _, _, owner = open(world)
			local _, data = ready(world)
			owner.accept = false
			helpers.assert_eq(bridge.on_message(saving(data), {}).saved, false)
			helpers.assert_nil(world.live_asked)
		end)
	end)
end)

helpers.describe("prompt editor bridge: save and cancel (5/5)", function()
	helpers.it("asks nothing about a page that never had an epoch", function()
		with_editor(function(world, bridge)
			world.manager.current_epoch = nil
			local _, _, owner = open(world)
			local _, data = ready(world)
			owner.accept = false
			bridge.on_message(saving(data), world.state)
			helpers.assert_eq(#world.notices, 0)
			helpers.assert_nil(world.live_asked)
		end)
	end)
end)
