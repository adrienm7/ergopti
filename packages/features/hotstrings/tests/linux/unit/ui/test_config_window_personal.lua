--- tests/unit/hotstrings/ui/test_config_window_personal.lua

--- ==============================================================================
--- MODULE: Hotstring Settings Window Personal Files Test (Linux driver)
--- DESCRIPTION:
--- The user's own files in the settings window: how they are titled and locked,
--- and the rule that an edit reaches one only from the page that rendered it,
--- while its source is still the one that was shown.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_window_world")

local ID = World.personal_id("mine.toml")

--- One personal category with its source, and the binding that guards it.
local function rig(body, source)
	local binding = World.binding("/fixture/mine.toml")
	local categories = { [ID] = { sections_order = { "work", "home" },
		personal_source = source or { label = "My file", components = { "mine.toml" } } } }
	World.run(categories, function(world)
		world.config.personal_file_scope_binding = function() return binding end
		body(world, binding)
	end, { [World.I18N] = { get = function(key) return "L:" .. key end } })
end

--- The single category the page received.
local function entry(world, context)
	world.send("ready", context or world.context())
	return World.payload(world).categories[1]
end

--- Renders the page, then edits one field of the personal file.
local function edit(world, context, value)
	world.send({ action = "set_priority", category = ID, section = "work", priority = value or 5 },
		context == nil and world.context() or context)
end

helpers.describe("config window: a personal file on the page", function()
	helpers.it("is titled by its label, else by its last component, else by its id", function()
		rig(function(world) helpers.assert_eq(entry(world).title, "My file") end)
		rig(function(world) helpers.assert_eq(entry(world).title, "b.toml") end,
			{ label = "", components = { "dir", "b.toml" } })
		World.run({ [ID] = {} }, function(world)
			world.config.personal_file_scope_binding = function() return World.binding("x") end
			helpers.assert_eq(entry(world).title, ID)
		end)
	end)

	helpers.it("is read-only, and says so, without a live binding", function()
		for _, make in ipairs({ false, "none", "stale" }) do
			rig(function(world, binding)
				if make == false then world.config.personal_file_scope_binding = nil end
				if make == "none" then world.config.personal_file_scope_binding = function() return nil end end
				if make == "stale" then binding.live = false end
				local shown = entry(world)
				helpers.assert_eq(shown.readonly, true)
				helpers.assert_eq(shown.title, "My file — L:menu.hotstrings.personal_source_unavailable")
				edit(world)
				helpers.assert_eq(#world.writes, 0, "a locked file is not written")
			end)
		end
		rig(function(world) helpers.assert_eq(entry(world).readonly, false) end)
	end)

	helpers.it("takes no edit from a page that showed it locked, even once the file is back", function()
		rig(function(world, binding)
			binding.live = false
			world.send("ready", world.context())
			binding.live, world.ack = true, false
			edit(world)
			helpers.assert_eq(#world.writes, 0)
		end)
	end)

	helpers.it("locks only the metadata its file does not allow", function()
		rig(function(world)
			world.config.personal_metadata_controls = function()
				return { file = true, sections = { work = true, home = false } }
			end
			local shown = entry(world)
			helpers.assert_eq(shown.readonly_metadata, true)
			helpers.assert_eq(shown.readonly_metadata_reason, "L:menu.hotstrings.personal_metadata_unavailable")
			helpers.assert_eq({ shown.sections[1].readonly_metadata, shown.sections[2].readonly_metadata }, { true, false })
			helpers.assert_eq(shown.sections[1].readonly_metadata_reason,
				"L:menu.hotstrings.personal_metadata_unavailable")
			helpers.assert_nil(shown.readonly_metadata_sections, "the lookup table stays on this side")
		end)
		rig(function(world)
			world.config.personal_metadata_controls = function() return nil end
			local shown = entry(world)
			helpers.assert_nil(shown.readonly_metadata)
			helpers.assert_nil(shown.sections[1].readonly_metadata_reason)
		end)
	end)

	helpers.it("asks for no metadata of a locked file", function()
		rig(function(world, binding)
			binding.live = false
			world.config.personal_metadata_controls = function() error("must not be asked", 0) end
			helpers.assert_nil(entry(world).readonly_metadata)
		end)
	end)
end)

helpers.describe("config window: who may edit a personal file", function()
	helpers.it("needs an acknowledged page before the first edit", function()
		rig(function(world)
			world.ack = false
			edit(world)
			helpers.assert_eq(#world.writes, 0, "no page was ever rendered")
			world.send("ready", world.context())
			edit(world)
			helpers.assert_eq(#world.writes, 0, "a refused render grants nothing")
			world.ack = true
			world.send("ready", world.context())
			edit(world)
			helpers.assert_eq(#world.writes, 1)
		end)
	end)

	helpers.it("refuses a render or an edit whose owner is not the current page", function()
		local contexts = {
			false, {}, { app_name = "another_window", epoch = 5 }, { app_name = World.APP },
			{ app_name = World.APP, epoch = "5" }, { app_name = World.APP, epoch = 4 },
		}
		for _, context in ipairs(contexts) do
			rig(function(world)
				world.send("ready", context or nil)
				edit(world)
				helpers.assert_eq(#world.writes, 0, "no owner was granted")
				world.send("ready", world.context())
				edit(world, context)
				helpers.assert_eq(#world.writes, 0, "a foreign event borrows nothing")
			end)
		end
	end)

	helpers.it("refuses an epoch that is not a whole number", function()
		rig(function(world)
			world.epoch = 5.5
			world.send("ready", world.context())
			edit(world)
			helpers.assert_eq(#world.writes, 0)
		end)
	end)

	helpers.it("refuses every owner when the manager cannot name the current page", function()
		rig(function(world)
			world.send("ready", world.context())
			world.manager.current_epoch = nil
			edit(world)
			helpers.assert_eq(#world.writes, 0)
		end)
	end)

end)

helpers.describe("config window: who may edit a personal file, refusals", function()
	helpers.it("grants nothing to a page replaced while it was rendering", function()
		rig(function(world)
			local evaluate = world.manager.eval_js
			world.manager.eval_js = function(...)
				local accepted = evaluate(...)
				world.epoch = 6
				return accepted
			end
			world.send("ready", world.context())
			world.manager.eval_js = evaluate
			world.epoch = 5
			edit(world)
			helpers.assert_eq(#world.writes, 0)
		end)
	end)

	helpers.it("refuses a replaced page, state or configuration", function()
		rig(function(world)
			world.send("ready", world.context())
			world.epoch = 6
			edit(world, { app_name = World.APP, epoch = 6 })
			helpers.assert_eq(#world.writes, 0, "the successor page has rendered nothing")
			world.epoch = 5
			world.send("ready", world.context())
			local state = world.state
			world.state = { config = world.config }
			edit(world)
			helpers.assert_eq(#world.writes, 0, "another daemon state borrows nothing")
			world.state = state
			world.send("ready", world.context())
			local config = state.config
			state.config = World.config({}, world)
			edit(world)
			helpers.assert_eq(#world.writes, 0, "a replaced configuration is not written")
			state.config = config
			world.send("ready", world.context())
			edit(world)
			helpers.assert_eq(#world.writes, 1, "the page that rendered still may")
		end)
	end)

	helpers.it("refuses a file that changed, or a category the page never held", function()
		rig(function(world, binding)
			world.send("ready", world.context())
			binding.live = false
			edit(world)
			binding.live = true
			world.send({ action = "set_priority", category = World.personal_id("other.toml"), priority = 5 },
				world.context())
			helpers.assert_eq(#world.writes, 0)
		end)
	end)

	helpers.it("refuses when the page is replaced while the file is checked", function()
		for _, replace in ipairs({ "epoch", "render" }) do
			rig(function(world, binding)
				world.send("ready", world.context())
				local context = world.context()
				binding.on_current = function()
					binding.on_current = nil
					if replace == "epoch" then world.epoch = 6 else world.send("ready", world.context()) end
				end
				edit(world, context)
				helpers.assert_eq(#world.writes, 0)
			end)
		end
	end)
end)

--- A receipt of the file as the last write left it.
local function receipt(binding, change)
	local made = World.binding(binding.path)
	made.source = { id = ID }
	if change then change(made) end
	return made
end

--- Renders the page once; later redraws are refused, so the next edit answers
--- from what that render holds, as a batch of writes does.
local function render_once(world)
	world.ack = true
	world.send("ready", world.context())
	world.ack = false
end

--- A writer counting its calls, answering the first with `answer`.
local function writer(world, committed, answer, during)
	local seen = { calls = 0 }
	world.config.set_override = function()
		seen.calls = seen.calls + 1
		if seen.calls == 1 and during then during() end
		return committed, seen.calls == 1 and answer or nil
	end
	return seen
end

helpers.describe("config window: the file after an edit", function()
	helpers.it("adopts the receipt of the file it just wrote", function()
		rig(function(world, binding)
			local next_binding = receipt(binding)
			local seen = writer(world, true, next_binding)
			render_once(world)
			edit(world)
			binding.live = false
			edit(world)
			helpers.assert_eq(seen.calls, 2, "the next field follows")
			helpers.assert_eq(next_binding.asked, 2, "checked when adopted and before the next write")
		end)
	end)

	helpers.it("drops the binding when the receipt does not prove the same live file", function()
		local broken = {
			function(made) made.source = nil end,
			function(made) made.source = "mine" end,
			function(made) made.source = { id = "another" } end,
			function(made) made.path = "/fixture/elsewhere.toml" end,
			function(made) made.live = false end,
			function(made) made.current = true end,
		}
		for index, change in ipairs(broken) do
			rig(function(world, binding)
				local seen = writer(world, true, receipt(binding, change))
				render_once(world)
				edit(world)
				edit(world)
				helpers.assert_eq(seen.calls, 1, "an unproven file takes no further edit: " .. index)
			end)
		end
		rig(function(world)
			local seen = writer(world, true, "written")
			render_once(world)
			edit(world)
			edit(world)
			helpers.assert_eq(seen.calls, 1)
		end)
	end)

end)

helpers.describe("config window: a personal file after a refused edit", function()
	helpers.it("keeps the old binding when nothing was committed", function()
		rig(function(world, binding)
			local offered = receipt(binding)
			local seen = writer(world, false, offered)
			render_once(world)
			edit(world)
			edit(world)
			helpers.assert_eq({ seen.calls, offered.asked }, { 2, 0 })
		end)
	end)

	helpers.it("does not consult the receipt once another page was rendered or this one left", function()
		for _, moment in ipairs({ "rendered again", "left" }) do
			rig(function(world, binding)
				local offered = receipt(binding)
				writer(world, true, offered, function()
					if moment == "left" then world.epoch = 6 else render_once(world) end
				end)
				render_once(world)
				edit(world)
				helpers.assert_eq(offered.asked, 0, moment)
			end)
		end
	end)

	helpers.it("drops the binding when the page left while the receipt was checked", function()
		rig(function(world, binding)
			local offered = receipt(binding)
			offered.on_current = function() world.epoch = 6 end
			local seen = writer(world, true, offered)
			render_once(world)
			edit(world)
			world.epoch, offered.on_current = 5, nil
			edit(world)
			helpers.assert_eq(seen.calls, 1)
		end)
	end)
end)
