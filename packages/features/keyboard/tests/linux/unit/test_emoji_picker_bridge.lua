--- tests/unit/keyboard/test_emoji_picker_bridge.lua

--- ==============================================================================
--- MODULE: Emoji Picker Bridge Test (Linux driver)
--- DESCRIPTION:
--- The Linux host of the emoji picker: it gives the page the state file and the
--- names in the user's language, types the emoji at the destination retained
--- when the picker opened once the window closed, and keeps the recent emojis
--- for the next opening. The files are real, in a state folder of the test.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE = "keyboard.ui.emoji_picker"

--- What the host asks of the driver, each recorded in `world`.
--- @param world table
--- @return table<string, table> doubles by module name.
local function doubles(world)
	local manager = { insert_text = function(text, at) table.insert(world.typed, { text = text, publication = at }) return not world.refused end }
	function manager.capture_text_destination() return world.destination end
	local views = { current_epoch = function() return world.epoch end }
	function views.show(app) world.shown, world.epoch = app, world.context.epoch return true end
	function views.eval_js(_, script) table.insert(world.scripts, script) return true end
	return {
		["shortcuts.engine.manager"] = manager,
		["core.ui.ui.webview_manager"] = views,
		["core.events.timer_scheduler"] = { after = function(seconds, fn)
			table.insert(world.timers, { seconds = seconds, fn = fn })
			return {}
		end },
		["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
			return function() table.insert(world.lines, level) end
		end }),
		["settings.engine.paths"] = { state = function(name) world.asked = name return world.state_file end },
	}
end

--- Runs one case on a freshly loaded host, then gives the real modules back.
--- @param case function (Picker, world) -> nil
local function with_fakes(case)
	local world = { lines = {}, scripts = {}, typed = {}, timers = {}, closed = 0, destination = { origin = "editor window" },
		state_file = os.tmpname() }
	os.remove(world.state_file)
	world.context = { epoch = 7, close_owned_window = function()
		world.closed, world.epoch = world.closed + 1, nil
		return true
	end }
	local real = { [MODULE] = package.loaded[MODULE] or false }
	for name, double in pairs(doubles(world)) do real[name], package.loaded[name] = package.loaded[name] or false, double end
	package.loaded[MODULE] = nil
	local ok, detail = xpcall(function() case(require(MODULE), world) end, debug.traceback)
	os.remove(world.state_file)
	for name, module in pairs(real) do package.loaded[name] = module or nil end
	if not ok then error(detail, 0) end
end

--- Opens the picker and returns the state its page receives.
local function opened(Picker, fakes)
	helpers.assert_eq(Picker.open(), true, "the picker opens")
	Picker.on_message("ready", nil, fakes.context)
	return Json.decode(fakes.scripts[#fakes.scripts]:match("receiveEmojiPicker%((.*)%)$"))
end

helpers.describe("emoji picker bridge (Linux)", function()
	helpers.it("types the emoji after the window closed and keeps it for the next opening", function()
		with_fakes(function(Picker, fakes)
			local state = opened(Picker, fakes)
			helpers.assert_eq(fakes.shown, "emoji_picker")
			helpers.assert_eq(fakes.asked, "emoji_picker.json")
			helpers.assert_eq(state.recents, {})
			helpers.assert_true(#state.names > 0, "the names of the emojis come with the state")
			Picker.on_message({ action = "pick", session = state.session, emoji = "🐱", recents = { "🐱" } }, nil, fakes.context)
			helpers.assert_eq(fakes.closed, 1, "the window closes first")
			helpers.assert_eq(#fakes.typed, 0, "nothing is typed into the closing picker")
			helpers.assert_true(fakes.timers[1].seconds > 0, "the insertion waits for the focus to come back")
			fakes.timers[1].fn()
			helpers.assert_eq(fakes.typed, { { text = "🐱", publication = fakes.destination } })
			helpers.assert_eq(opened(Picker, fakes).recents, { "🐱" })
		end)
	end)

	helpers.it("says in the log whether the window took the emoji", function()
		for _, case in ipairs({ { refused = false, said = "success" }, { refused = true, said = "warn" } }) do
			with_fakes(function(Picker, fakes)
				fakes.refused = case.refused
				local state = opened(Picker, fakes)
				Picker.on_message({ action = "pick", session = state.session, emoji = "🐱", recents = {} }, nil, fakes.context)
				fakes.lines = {}
				fakes.timers[1].fn()
				helpers.assert_eq(fakes.lines, { "start", case.said })
			end)
		end
	end)

	helpers.it("keeps the window when no text destination was retained", function()
		with_fakes(function(Picker, fakes)
			fakes.destination = nil
			local state = opened(Picker, fakes)
			Picker.on_message({ action = "pick", session = state.session, emoji = "🐱", recents = { "🐱" } }, nil, fakes.context)
			helpers.assert_eq(fakes.closed, 0)
			helpers.assert_eq(#fakes.timers, 0)
			helpers.assert_contains(fakes.scripts[#fakes.scripts], "emoji_picker.refused")
		end)
	end)

	helpers.it("keeps the skin tone and ignores a message from another page", function()
		with_fakes(function(Picker, fakes)
			local state = opened(Picker, fakes)
			Picker.on_message({ action = "tone", session = state.session, tone = 2 }, nil, { epoch = 3 })
			Picker.on_message({ action = "tone", session = state.session, tone = 4 }, nil, fakes.context)
			Picker.on_message({ action = "close", session = state.session }, nil, fakes.context)
			helpers.assert_eq(fakes.closed, 1)
			helpers.assert_eq(opened(Picker, fakes).tone, 4)
		end)
	end)
end)
