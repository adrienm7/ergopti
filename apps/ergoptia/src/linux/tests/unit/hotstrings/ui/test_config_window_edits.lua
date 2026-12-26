--- tests/unit/hotstrings/ui/test_config_window_edits.lua

--- ==============================================================================
--- MODULE: Hotstring Settings Window Edits Test (Linux driver)
--- DESCRIPTION:
--- Each message the page sends about one category or section: what reaches the
--- configuration, what is refused and named in the log, and the redraw.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.config_window_world")

local ACTIONS = {
	set_delay = { ms = 300 }, clear_delay = {}, set_color = { hex = "#123456" }, clear_color = {},
	set_tooltip = { show_tooltip = true }, clear_tooltip = {}, set_priority = { priority = 7 }, clear_priority = {},
}
local FIELD = { delay = "delay", color = "color", tooltip = "show_tooltip", priority = "priority" }

local function message(action, extra)
	local payload = { action = action, category = "rolls", section = "hc" }
	for key, value in pairs(ACTIONS[action]) do payload[key] = value end
	for key, value in pairs(extra or {}) do payload[key] = value end
	return payload
end

local function run(body) World.run({ rolls = {} }, body) end

helpers.describe("config window edits: routing", function()
	helpers.it("writes the field of its action on the named section, then redraws", function()
		for action in pairs(ACTIONS) do
			run(function(world)
				helpers.assert_eq(world.send(message(action), world.context()), true, action)
				helpers.assert_eq(#world.writes, 1, action)
				local write = world.writes[1]
				helpers.assert_eq({ write.category, write.section, write.field },
					{ "rolls", "hc", FIELD[action:match("_(%a+)$")] }, action)
				if action:find("clear", 1, true) then helpers.assert_nil(write.value, action) end
				helpers.assert_eq(#world.pushes, 1, action)
			end)
		end
	end)

	helpers.it("writes on the category itself for an empty or absent section", function()
		for action in pairs(ACTIONS) do
			for _, section in ipairs({ "", false }) do
				run(function(world)
					local payload = message(action)
					payload.section = section or nil
					world.send(payload, world.context())
					helpers.assert_eq(#world.writes, 1, action)
					helpers.assert_nil(world.writes[1].section, action)
				end)
			end
		end
	end)

	helpers.it("ignores an edit that names no category", function()
		for action in pairs(ACTIONS) do
			run(function(world)
				local payload = message(action)
				payload.category = nil
				local lines = Seams.logs(function()
					helpers.assert_nil(world.send(payload, world.context()), action)
				end)
				helpers.assert_eq({ #world.writes, #world.pushes }, { 0, 0 }, action)
				helpers.assert_eq(Seams.level(lines, "debug"), { "Unknown action: " .. action })
			end)
		end
	end)

	helpers.it("names and redraws an invalid section, but only for the actions that take one", function()
		for action in pairs(ACTIONS) do
			run(function(world)
				local lines = Seams.logs(function()
					helpers.assert_eq(world.send(message(action, { section = 3 }), world.context()), true)
				end)
				helpers.assert_eq(#Seams.level(lines, "warn"), 1, action)
				helpers.assert_eq({ #world.writes, #world.pushes }, { 0, 1 }, action)
			end)
		end
		run(function(world)
			helpers.assert_nil(world.send({ action = "something", section = 3 }, world.context()))
			helpers.assert_eq(#world.pushes, 0)
		end)
	end)

	helpers.it("stores the longest delay the setting allows", function()
		run(function(world)
			world.send(message("set_delay", { ms = 3600000 }), world.context())
			helpers.assert_eq(world.writes[1].value, 3600)
		end)
	end)

	helpers.it("warns when this driver cannot write an override", function()
		run(function(world)
			world.config.set_override = nil
			local lines = Seams.logs(function() world.send(message("set_delay"), world.context()) end)
			helpers.assert_eq(Seams.level(lines, "warn"),
				{ "set_override unavailable — 'delay' for 'rolls' was not applied." })
			helpers.assert_eq(#world.pushes, 1)
		end)
	end)
end)

helpers.describe("config window edits: refused values", function()
	--- Sends one refused message and returns the single warning.
	local function refusal(payload)
		local warning
		run(function(world)
			local lines = Seams.logs(function()
				helpers.assert_eq(world.send(payload, world.context()), true)
			end)
			helpers.assert_eq({ #world.writes, #world.pushes }, { 0, 1 })
			local warnings = Seams.level(lines, "warn")
			helpers.assert_eq(#warnings, 1)
			warning = warnings[1]
		end)
		return warning
	end

	helpers.it("names a delay it cannot store", function()
		helpers.assert_true(refusal(message("set_delay", { ms = -4 })):find("delay -4 for 'rolls'", 1, true) ~= nil)
	end)

	helpers.it("names a colour it cannot store", function()
		helpers.assert_true(refusal(message("set_color", { hex = "blue" })):find("colour blue for 'rolls'", 1, true) ~= nil)
		helpers.assert_true(refusal(message("set_color", { hex = 12 })):find("colour 12 for", 1, true) ~= nil)
	end)

	helpers.it("names a priority it cannot store, with its bounds", function()
		local warning = refusal(message("set_priority", { priority = 500 }))
		helpers.assert_true(warning:find("priority 500 for 'rolls'", 1, true) ~= nil, warning)
		helpers.assert_true(warning:find(", 0-100)", 1, true) ~= nil, warning)
	end)

	helpers.it("refuses a tooltip switch that is not a boolean", function()
		helpers.assert_true(refusal(message("set_tooltip", { show_tooltip = "yes" })) ~= "")
	end)

	helpers.it("reads the two boolean words the page may send", function()
		for _, word in ipairs({ "true", "false" }) do
			run(function(world)
				world.send(message("set_tooltip", { show_tooltip = word }), world.context())
				helpers.assert_eq(world.writes[1].value, word == "true")
			end)
		end
	end)
end)

helpers.describe("config window edits: words never corrected", function()
	local KEY = "french_autocorrection/accents/diner"

	--- Turns the listed entry back on and returns the log lines.
	local function enable(world)
		world.language.list, world.language.set = { KEY }, { [KEY] = true }
		return Seams.logs(function()
			helpers.assert_eq(world.send({ action = "enable_entry", key = KEY }, world.context()), true)
		end)
	end

	helpers.it("saves the entry, reloads the catalogue and redraws", function()
		run(function(world)
			local reloads = 0
			world.config.reload = function() reloads = reloads + 1 end
			local lines = enable(world)
			helpers.assert_eq(world.language.saved, { { KEY, false } })
			helpers.assert_eq(reloads, 1)
			helpers.assert_eq(#Seams.level(lines, "error"), 0)
			helpers.assert_eq(#world.pushes, 1)
		end)
	end)

	helpers.it("redraws without reloading when there is nothing to reload", function()
		for _, state in ipairs({ {}, { config = "none" }, { config = {} } }) do
			run(function(world)
				world.state = state
				enable(world)
				helpers.assert_eq(#world.language.saved, 1)
				helpers.assert_eq(#world.pushes, 1)
			end)
		end
		run(function(world)
			world.language.list, world.language.set = { KEY }, { [KEY] = true }
			world.bridge.on_message({ action = "enable_entry", key = KEY }, nil, world.context())
			helpers.assert_eq(#world.language.saved, 1)
		end)
	end)

	helpers.it("says which entry was not saved and does not reload", function()
		run(function(world)
			local reloads = 0
			world.config.reload = function() reloads = reloads + 1 end
			world.language.accept = false
			local lines = enable(world)
			helpers.assert_eq(Seams.level(lines, "error"), { "Entry " .. KEY .. " was not turned back on." })
			helpers.assert_eq(reloads, 0)
		end)
	end)

	helpers.it("saves nothing for a key that is not in the list", function()
		for _, key in ipairs({ "other", 42 }) do
			run(function(world)
				world.language.set = { [42] = true }
				local lines = Seams.logs(function()
					world.send({ action = "enable_entry", key = key }, world.context())
				end)
				helpers.assert_eq(#world.language.saved, 0)
				helpers.assert_eq(Seams.level(lines, "warn"), { "Entry to turn back on not in the list: " .. key .. "." })
				helpers.assert_eq(#world.pushes, 1)
			end)
		end
	end)
end)

helpers.describe("config window edits: closing", function()
	--- Sends close with the capability given and returns the answer and its log.
	local function close(capability)
		local result, lines
		run(function(world)
			local context = world.context()
			context.close_owned_window = capability
			lines = Seams.logs(function() result = world.send({ action = "close" }, context) end)
		end)
		return result, lines
	end

	helpers.it("closes through the page's own capability and says so", function()
		local result, lines = close(function() return true end)
		helpers.assert_eq(result, { closed = true })
		helpers.assert_eq(#Seams.level(lines, "info"), 1)
		helpers.assert_eq(#Seams.level(lines, "error"), 0)
	end)

	helpers.it("reports a close that did not happen", function()
		for _, capability in ipairs({ function() return false end, function() return "yes" end,
			function() error("gone", 0) end }) do
			local result, lines = close(capability)
			helpers.assert_eq(result, { closed = false })
			helpers.assert_eq(#Seams.level(lines, "error"), 1)
			helpers.assert_eq(#Seams.level(lines, "info"), 0)
		end
	end)

	helpers.it("refuses a close without a capability", function()
		local result, lines = close(nil)
		helpers.assert_eq(result, { closed = false })
		helpers.assert_eq(#Seams.level(lines, "error"), 1)
		helpers.assert_true(Seams.level(lines, "error")[1]:find("capability", 1, true) ~= nil, "it names what is missing")
		run(function(world)
			helpers.assert_eq(world.send({ action = "close" }), { closed = false })
		end)
	end)
end)
