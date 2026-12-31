--- tests/unit/platform/focus/test_application_notices.lua

--- ==============================================================================
--- MODULE: Application Notice Adapter Tests
--- DESCRIPTION:
--- An application notice carries the composed window title, whether it is sent
--- through the notifier port or built as a native notification, and leaves the
--- caller's options as they were.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")

local MODULE = "platform.focus.application_notifier"
local PORT = "platform.system.notifier"
local TITLES = "core.ui._generated.window_titles"

--- Runs body with a composer that marks the titles it made.
local function with_notifier(world, body)
	world.modules = world.modules or {}
	world.modules[TITLES] = { compose = function(label) return "<" .. label .. ">" end }
	World.with_adapter(MODULE, world, body)
end

helpers.describe("application notices", function()
	helpers.it("send the composed title and the untouched options, and answer the port's verdict", function()
		for _, accepted in ipairs({ true, false }) do
			local sent
			with_notifier({ modules = { [PORT] = { send = function(...) sent = table.pack(...); return accepted end } } },
				function(notifier)
					local options = { body = "Done", kind = "warn" }
					helpers.assert_eq(notifier.send("Updates", options), accepted, "the port's own verdict")
					helpers.assert_eq(sent[1], "<Updates>", "the composed title")
					helpers.assert_true(rawequal(sent[2], options), "the caller's options")
				end)
		end
	end)

	helpers.it("build a native notification that keeps every property but the title", function()
		local built, note = nil, World.object({})
		with_notifier({ native = { notify = { new = function(...) built = table.pack(...); return note end } } },
			function(notifier)
				local function on_click() end
				local properties = { title = "Updates", informativeText = "Done", withdrawAfter = 0 }
				helpers.assert_true(rawequal(notifier.new(on_click, properties), note), "the native notification itself")
				helpers.assert_true(rawequal(built[1], on_click), "its click callback")
				helpers.assert_eq(built[2], { title = "<Updates>", informativeText = "Done", withdrawAfter = 0 }, "its properties")
				helpers.assert_eq(properties.title, "Updates", "the caller's table keeps its bare title")
			end)
	end)
end)
