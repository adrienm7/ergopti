--- tests/unit/hotstrings/ui/test_submenu_magic_key.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Magic Key Test (Linux driver)
--- DESCRIPTION:
--- The magic-key rows: the key shown, the prompt, what an answer and the reset
--- write or refuse, and that no row is published from a declaration that changed
--- while it was being drawn.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")

local find, at = World.find, World.at

local CHANGE, RESET = "magic [★]", "    menu.hotstrings.magic_key_reset"
local FRAME, RESET_FRAME = "hotstrings_magic_trigger_frame", "hotstrings_magic_trigger_reset"

--- The parameters submenu.
local function params(world) return at(world.rows(), "menu.hotstrings.params").menu end

--- Clicks the change row and answers its prompt.
local function typed(world, text)
	at(params(world), CHANGE).fn()
	return world.prompts[#world.prompts].answer(text)
end

--- Runs `before` each time the renderer draws the given frame.
local function on_frame(world, frame, before)
	local template = world.renderer.template_rows
	world.renderer.template_rows = function(key, ...)
		local rows = template(key, ...)
		if key == frame then return before(rows) end
		return rows
	end
end

--- A customised magic key.
local function customised(world) world.magic.customised = true end

helpers.describe("magic key rows (linux)", function()
	helpers.it("shows the key, and a reset only when the user changed it", function()
		World.run(nil, function(world)
			helpers.assert_true(find(params(world), CHANGE) ~= nil, World.text(params(world)))
			helpers.assert_nil(find(params(world), RESET))
		end)
		World.run(customised, function(world)
			local _, change = find(params(world), CHANGE)
			local _, reset = find(params(world), RESET)
			helpers.assert_eq(reset, change + 1)
		end)
	end)

	helpers.it("asks for a new key, naming the default", function()
		World.run(nil, function(world)
			at(params(world), CHANGE).fn()
			local prompt = world.prompts[1]
			helpers.assert_eq({ prompt.title, prompt.text, prompt.initial },
				{ "dialog.magic_key.title", "dialog.magic_key.prompt [★]", "★" })
			prompt.answer(nil)
			helpers.assert_eq(Owners.calls(world, "magic_set"), {})
			helpers.assert_eq(world.changes, 0)
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("stores an answered key and repaints", function()
		World.run(nil, function(world)
			typed(world, "ù")
			helpers.assert_eq(Owners.calls(world, "magic_set"), { { "ù" } })
			helpers.assert_eq(world.changes, 1)
			helpers.assert_eq(world.errors, {})
		end)
		World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
			typed(world, "ù")
			helpers.assert_eq(#Owners.calls(world, "magic_set"), 1)
		end)
	end)

	helpers.it("says why a key is refused", function()
		for reason, shown in pairs({ ["dialog.magic_key.error_length"] = "dialog.magic_key.error_length",
			[false] = "dialog.magic_key.error_empty" }) do
			World.run(function(world)
				world.magic.accepts = false
				world.magic.reason = reason or nil
			end, function(world)
				typed(world, "")
				helpers.assert_eq(world.errors, { { shown } })
				helpers.assert_eq(world.changes, 0)
			end)
		end
	end)

	helpers.it("resets the key, or says it could not be saved", function()
		World.run(customised, function(world)
			at(params(world), RESET).fn()
			helpers.assert_eq(#Owners.calls(world, "magic_reset"), 1)
			helpers.assert_eq(world.changes, 1)
			helpers.assert_eq(world.errors, {})
		end)
		World.run(function(world) customised(world); world.answers.magic_reset = false end, function(world)
			at(params(world), RESET).fn()
			helpers.assert_eq(world.errors, { { "dialog.magic_key.error_persist" } })
			helpers.assert_eq(world.changes, 0)
		end)
		World.run(function(world) customised(world); world.ctx.on_menu_changed = nil end, function(world)
			at(params(world), RESET).fn()
			helpers.assert_eq(#Owners.calls(world, "magic_reset"), 1)
		end)
	end)
end)

helpers.describe("magic key declarations (linux)", function()
	helpers.it("publishes no row from a frame that is not the declared one", function()
		for _, frame in ipairs({ FRAME, RESET_FRAME }) do
			World.run(function(world)
				customised(world)
				world.manifest = function(root) root[frame] = { { type = "---" }, { type = "---" }, { type = "---" }, { type = "---" } } end
			end, function(world)
				helpers.assert_nil(find(params(world), CHANGE), frame)
				helpers.assert_nil(find(params(world), RESET), frame)
				helpers.assert_true(find(params(world), "menu.hotstrings.repeat_key_toggle") ~= nil)
			end)
		end
	end)

	helpers.it("reads no key and draws nothing from an empty declaration", function()
		for frame, refusals in pairs({ [FRAME] = 0, [RESET_FRAME] = 1 }) do
			World.run(function(world)
				customised(world)
				world.manifest = function(root) root[frame] = {} end
				local owner = world.modules["hotstrings.engine.magic_key"]
				local read = owner.get
				owner.get = function()
					world.reads = (world.reads or 0) + 1
					return read()
				end
			end, function(world)
				helpers.assert_nil((find(params(world), CHANGE)), frame)
				helpers.assert_eq(world.reads, frame == RESET_FRAME and 1 or nil, frame)
				local errors = World.logged(world, "error")
				helpers.assert_eq(#errors, refusals, table.concat(errors, "\n"))
			end)
		end
	end)

	helpers.it("withholds the rows when a declaration changes while they are drawn", function()
		for _, case in ipairs({ { FRAME, FRAME }, { RESET_FRAME, RESET_FRAME }, { RESET_FRAME, FRAME } }) do
			World.run(function(world)
				customised(world)
				on_frame(world, case[1], function(rows)
					world.renderer.get_root()[case[2]][1].changed = true
					return rows
				end)
			end, function(world)
				local rows = params(world)
				helpers.assert_nil((find(rows, CHANGE)), case[1] .. "/" .. case[2])
				helpers.assert_nil((find(rows, RESET)), case[1] .. "/" .. case[2])
			end)
		end
	end)

	helpers.it("withholds the rows when the reset row cannot be drawn", function()
		World.run(function(world)
			customised(world)
			on_frame(world, RESET_FRAME, function() return nil end)
		end, function(world)
			helpers.assert_nil(find(params(world), CHANGE))
			helpers.assert_true(find(params(world), "menu.hotstrings.repeat_key_toggle") ~= nil)
		end)
	end)
end)
