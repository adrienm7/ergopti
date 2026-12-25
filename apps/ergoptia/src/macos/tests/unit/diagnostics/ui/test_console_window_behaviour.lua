--- tests/unit/diagnostics/ui/test_console_window_behaviour.lua

--- ==============================================================================
--- MODULE: Debug Console Window Behaviour (macOS)
--- DESCRIPTION:
--- Exact behaviour of diagnostics/ui/console_window.lua beyond the placement
--- cases of core/ui/ui_builder/test_console_window.lua: the shared ratios are
--- validated at their bounds, sizes are rounded to the nearest point, only one
--- short side is enough to move, and every refusal is logged with its cause.
--- ==============================================================================

local helpers = require("tests.helpers")

local MODULES = { "diagnostics.ui.console_window", "core.timing.engine.deferred_work", "core.logger.engine.logger",
	"core.fs.engine.paths", "core.ui.adapters.own_window", "core.fs.adapters.json_codec" }

--- Opens the console over a manifest of the given text and a recording window.
--- @param setup table { manifest, frame, screen, hide_error, refuse_move }
--- @param body function(owner, world)
local function with_console(setup, body)
	helpers.with_stub_scope(MODULES, function()
		local world = { errors = {}, queue = {}, moves = {}, asked = {} }
		local path = os.tmpname()
		local file = assert(io.open(path, "wb"))
		file:write(setup.manifest or '{"native_windows":{"console":{"width_ratio":0.5,"height_ratio":0.25}}}')
		file:close()
		local window = {
			frame = function() return setup.frame or { x = 0, y = 0, w = 10, h = 10 } end,
			setFrame = function(self, frame, duration)
				world.moves[#world.moves + 1] = { frame = frame, duration = duration }
				if setup.refuse_move then return false end
				return self
			end,
		}
		package.loaded["core.timing.engine.deferred_work"] = { after = function(delay, callback, label)
			world.queue[#world.queue + 1] = { delay = delay, fn = callback, label = label }
			return not setup.refuse_timer
		end }
		local logger = helpers.make_logger_stub()
		logger.error = function(module, message, ...)
			world.errors[#world.errors + 1] = module .. "|" .. string.format(message, ...)
		end
		package.loaded["core.logger.engine.logger"] = logger
		package.loaded["core.ui.adapters.own_window"] = {
			console = function() if setup.no_window then return nil end return window end,
			hide_console_title = function()
				if setup.hide_error then error(setup.hide_error, 0) end
			end,
		}
		local owner = helpers.load_with_stubs("diagnostics.ui.console_window", {
			openConsole = function(front) world.front = front; if setup.open_error then error(setup.open_error, 0) end end,
			screen = { mainScreen = function()
				if setup.no_screen then return nil end
				return { frame = function() return setup.screen or { x = 0, y = 0, w = 1000, h = 800 } end }
			end },
		})
		package.loaded["core.fs.engine.paths"].shared = function(relative)
			world.asked[#world.asked + 1] = relative
			return path
		end
		local ok, err = xpcall(body, debug.traceback, owner, world)
		os.remove(path)
		if not ok then error(err, 0) end
	end)
end

--- Opens and runs the deferred placement.
local function place(owner, world)
	owner.open()
	world.queue[1].fn()
end

helpers.describe("console window behaviour", function()
	helpers.it("schedules the placement on the next turn under its own label, from the shared manifest", function()
		with_console({}, function(owner, world)
			helpers.assert_eq(owner.open(), true)
			helpers.assert_eq(world.front, true)
			helpers.assert_eq(world.queue[1].delay, 0)
			helpers.assert_eq(world.queue[1].label, "console_window.layout")
			world.queue[1].fn()
			helpers.assert_eq(world.asked, { "ui/apps.manifest.json" })
			helpers.assert_eq(#world.errors, 0)
		end)
	end)

	helpers.it("rounds each side to the nearest point and centres on the screen origin", function()
		with_console({ screen = { x = 7, y = 9, w = 1001, h = 802 } }, function(owner, world)
			place(owner, world)
			local move = world.moves[1]
			helpers.assert_eq(move.duration, 0)
			helpers.assert_eq(move.frame.w, 501)
			helpers.assert_eq(move.frame.h, 201)
			helpers.assert_eq(move.frame.x, 257)
			helpers.assert_eq(move.frame.y, 309.5)
		end)
	end)

	for name, frame in pairs({ width = { x = 0, y = 0, w = 10, h = 500 }, height = { x = 0, y = 0, w = 900, h = 10 } }) do
		helpers.it("moves when only the " .. name .. " is short", function()
			with_console({ frame = frame }, function(owner, world)
				place(owner, world)
				helpers.assert_eq(#world.moves, 1)
				helpers.assert_eq(world.moves[1].frame.w, math.max(frame.w, 500))
				helpers.assert_eq(world.moves[1].frame.h, math.max(frame.h, 200))
			end)
		end)
	end

	helpers.it("leaves a window of exactly the shared size alone", function()
		with_console({ frame = { x = 1, y = 1, w = 500, h = 200 } }, function(owner, world)
			place(owner, world)
			helpers.assert_eq(#world.moves, 0)
			helpers.assert_eq(#world.errors, 0)
		end)
	end)

	helpers.it("accepts a ratio of exactly one", function()
		with_console({ manifest = '{"native_windows":{"console":{"width_ratio":1,"height_ratio":1}}}' }, function(owner, world)
			place(owner, world)
			helpers.assert_eq(world.moves[1].frame.w, 1000)
			helpers.assert_eq(world.moves[1].frame.h, 800)
			helpers.assert_eq(#world.errors, 0)
		end)
	end)
end)

helpers.describe("console window behaviour (continued)", function()

	local broken = {
		{ "not JSON", "{nope", "native console geometry JSON is invalid" },
		{ "no native_windows", '{"other":1}', "native console geometry is missing" },
		{ "no console entry", '{"native_windows":{}}', "native console geometry is missing" },
		{ "a zero width", '{"native_windows":{"console":{"width_ratio":0,"height_ratio":0.5}}}', "invalid console width_ratio" },
		{ "a width above one", '{"native_windows":{"console":{"width_ratio":1.01,"height_ratio":0.5}}}', "invalid console width_ratio" },
		{ "a textual height", '{"native_windows":{"console":{"width_ratio":0.5,"height_ratio":"0.5"}}}', "invalid console height_ratio" },
		{ "a negative height", '{"native_windows":{"console":{"width_ratio":0.5,"height_ratio":-0.5}}}', "invalid console height_ratio" },
	}
	for _, case in ipairs(broken) do
		helpers.it("refuses a manifest with " .. case[1], function()
			with_console({ manifest = case[2] }, function(owner, world)
				place(owner, world)
				helpers.assert_eq(#world.moves, 0)
				-- The JSON codec logs its own line before the console's for a broken file.
				local mine = {}
				for _, line in ipairs(world.errors) do
					if line:find("console_window|", 1, true) == 1 then mine[#mine + 1] = line end
				end
				helpers.assert_eq(#mine, 1)
				helpers.assert_contains(mine[1], "console_window|Cannot place console: ")
				helpers.assert_contains(mine[1], case[3])
			end)
		end)
	end

	for key, cause in pairs({ no_window = "console window is unavailable", no_screen = "main screen is unavailable",
		refuse_move = "console placement was refused" }) do
		helpers.it("logs the cause: " .. cause, function()
			with_console({ [key] = true }, function(owner, world)
				place(owner, world)
				helpers.assert_eq(#world.errors, 1)
				helpers.assert_contains(world.errors[1], cause)
			end)
		end)
	end

	helpers.it("logs an opening error and schedules nothing", function()
		with_console({ open_error = "no console" }, function(owner, world)
			helpers.assert_eq(owner.open(), false)
			helpers.assert_eq(world.errors, { "console_window|Cannot open console: no console." })
			helpers.assert_eq(#world.queue, 0)
		end)
	end)

	helpers.it("says when the placement could not be scheduled", function()
		with_console({ refuse_timer = true }, function(owner, world)
			helpers.assert_eq(owner.open(), false)
			helpers.assert_eq(world.errors, { "console_window|Console placement could not be scheduled." })
		end)
	end)

	helpers.it("keeps opening when the title cannot be hidden", function()
		with_console({ hide_error = "no title" }, function(owner, world)
			helpers.assert_eq(owner.open(), true)
			helpers.assert_eq(world.errors, { "console_window|Cannot hide the console title: no title." })
			helpers.assert_eq(#world.queue, 1)
		end)
	end)
end)
