--- tests/unit/ai/ui/test_prompt_editor_log_outcomes.lua

--- ==============================================================================
--- MODULE: Prompt Editor Bridge, What A Session Says
--- DESCRIPTION:
--- Opening, closing and refusing an editor session each write their own line
--- under the bridge's tag, and data that cannot be encoded never counts as sent.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.ui.prompt_editor_world")

local with_editor = World.with_editor
local ready = World.ready
local message = World.message
local saving = World.saving
local open = World.open

local TAG = " bridge.prompt_editor "

--- Records every line of the logger the bridge was loaded with.
local function record(world)
	local logger = package.loaded["core.logger.engine.shim"]
	local lines = {}
	local recorder = require("tests.support.ai.recording_logger").new(lines)
	for _, level in ipairs({ "info", "warn", "error" }) do logger[level] = recorder[level] end
	world.said = function() return lines end
end

local function session(body)
	with_editor(function(world, bridge)
		record(world)
		body(world, bridge)
	end)
end

helpers.describe("Prompt editor log", function()
	helpers.it("says a session opened and closed", function()
		session(function(world, bridge)
			open(world, { id = "user_a", label = "A" })
			local _, data = ready(world)
			bridge.on_message(message(data, "cancel"), world.state)
			helpers.assert_eq(world.said(), {
				"info" .. TAG .. "Prompt editor session " .. data.epoch .. " opened for 'user_a'.",
				"info" .. TAG .. "Prompt editor session " .. data.epoch .. " closed.",
			})
		end)
	end)

	helpers.it("says a window that refuses to close keeps its session", function()
		session(function(world, bridge)
			open(world)
			local _, data = ready(world)
			world.hide_ok = false
			bridge.on_message(message(data, "cancel"), world.state)
			helpers.assert_eq(world.said()[2],
				"error" .. TAG .. "Prompt editor close refused; session " .. data.epoch .. " retained.")
		end)
	end)

	helpers.it("says why no editor opened", function()
		session(function(world, bridge)
			bridge.open(nil, nil)
			world.show_ok = false
			open(world)
			world.manager.show = nil
			open(world)
			helpers.assert_eq(world.said(), {
				"error" .. TAG .. "Prompt editor requires a save callback.",
				"error" .. TAG .. "Prompt editor native window could not be opened.",
				"error" .. TAG .. "Prompt editor cannot open: webview manager is unavailable.",
			})
		end)
	end)

	helpers.it("says a visible editor that will not hide is not replaced", function()
		session(function(world)
			open(world)
			world.visible, world.hide_ok = true, false
			helpers.assert_eq(open(world), false)
			helpers.assert_eq(world.said()[2],
				"error" .. TAG .. "Prompt editor replacement refused; prior session retained.")
		end)
	end)

	helpers.it("says a save without a name or a prompt is refused", function()
		session(function(world, bridge)
			open(world)
			local _, data = ready(world)
			bridge.on_message(saving(data, { name = " " }), world.state)
			helpers.assert_eq(world.said()[2], "warn" .. TAG .. "Prompt editor save refused invalid scalar fields.")
		end)
	end)

	helpers.it("counts data that cannot be encoded as not sent", function()
		session(function(world)
			open(world)
			local Json = World.Json
			local encode = Json.encode
			Json.encode = function() error("not encodable") end
			local ok, result = pcall(ready, world)
			Json.encode = encode
			helpers.assert_true(ok, tostring(result))
			helpers.assert_eq(result.pushed, false)
			helpers.assert_eq(#world.evals, 0)
		end)
	end)
end)
