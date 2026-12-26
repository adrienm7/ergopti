--- tests/unit/hotstrings/engine/expander/test_game_chat_capture_flow.lua

--- ==============================================================================
--- MODULE: Capture of a game's chat box (Linux)
--- DESCRIPTION:
--- The user draws a rectangle around the chat box of a game: what is written,
--- what is refused and said, what a cancel leaves, and what each native port
--- asks of the desktop.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Vision = require("layouts.engine.emulation.game_chat_vision")
local Capture = require("hotstrings.engine.expander.game_chat_capture")

local FRAME = { x = 100, y = 600, width = 1600, height = 200 }
local INSIDE = { x = 200, y = 50, width = 800, height = 50 }

--- Ports that record, with one step changed per case.
local function ports(change)
	local seen = { info = {}, errors = {}, stored = {}, removed = {}, written = {}, changed = {} }
	local made = {
		info = function(text) seen.info[#seen.info + 1] = text end,
		show_error = function(text) seen.errors[#seen.errors + 1] = text end,
		select = function(callback) callback("/shots/drawn.png") end,
		window = function() return 42 end,
		frame = function() return FRAME end,
		locate = function() return INSIDE end,
		store = function(path, name) seen.stored[#seen.stored + 1] = path .. ">" .. name; return true end,
		remove = function(path) seen.removed[#seen.removed + 1] = path end,
		write = function(app, ref) seen.written[#seen.written + 1] = { app, ref }; return true end,
	}
	for name, value in pairs(change or {}) do made[name] = value end
	local function changed(committed) seen.changed[#seen.changed + 1] = committed end
	return made, seen, changed
end

local function run(change)
	local made, seen, changed = ports(change)
	return Capture.run("Game.exe", changed, made), seen
end

helpers.describe("drawing a game's chat box (linux-chat-capture)", function()
	helpers.it("keeps the drawing and writes its place in the window", function()
		local result, seen = run()
		helpers.assert_true(result == true)
		helpers.assert_eq(#seen.info, 1, "the user is told what to draw")
		helpers.assert_eq(seen.info[1], require("core.i18n.engine.i18n").get("menu.layout.game_chat_vision_hint"))
		helpers.assert_eq(seen.stored, { "/shots/drawn.png>game.exe.png" })
		helpers.assert_eq(seen.removed, { "/shots/drawn.png" })
		helpers.assert_eq(seen.written[1][1], "Game.exe")
		helpers.assert_eq(seen.written[1][2].x, 0.125, "fractions of the window")
		helpers.assert_eq(seen.changed, { true })
		helpers.assert_eq(#seen.errors, 0)
	end)

	helpers.it("does nothing for a drawing the user cancels", function()
		local result, seen = run({ select = function(callback) callback(nil, "cancelled") end })
		helpers.assert_nil(result)
		helpers.assert_eq(#seen.errors + #seen.stored + #seen.written + #seen.changed, 0)
	end)

	helpers.it("says why a region could not be drawn", function()
		local result, seen = run({ select = function(callback) callback(nil, "capture_empty") end })
		helpers.assert_true(result == false)
		helpers.assert_eq(seen.errors, { require("core.i18n.engine.i18n").get(Vision.reason_key("capture_empty")) })
		helpers.assert_eq(#seen.changed, 0)
	end)

	helpers.it("refuses a drawing that is not in the game window, and removes it", function()
		for why, change in pairs({
			["the game is gone"] = { window = function() return nil end },
			["no frame"] = { frame = function() return nil end },
			["not found"] = { locate = function() return nil end },
			["outside"] = { locate = function() return { x = 1500, y = 50, width = 800, height = 50 } end },
		}) do
			local result, seen = run(change)
			helpers.assert_true(result == false, why)
			helpers.assert_eq(seen.errors,
				{ require("core.i18n.engine.i18n").get("menu.layout.game_chat_vision_outside") }, why)
			helpers.assert_eq(seen.removed, { "/shots/drawn.png" }, why)
			helpers.assert_eq(#seen.stored + #seen.written + #seen.changed, 0, why)
		end
	end)

	helpers.it("reports a reference that could not be kept or written", function()
		local result, seen = run({ store = function() return false end })
		helpers.assert_true(result == false)
		helpers.assert_eq(#seen.written, 0, "nothing names an image that is not there")
		helpers.assert_eq(seen.removed, { "/shots/drawn.png" })
		helpers.assert_eq(seen.changed, { false })
		result, seen = run({ write = function() return "done" end })
		helpers.assert_true(result == false)
		helpers.assert_eq(seen.changed, { false })
	end)

	helpers.it("shows the key of a text the catalogue cannot give", function()
		local i18n = package.loaded["core.i18n.engine.i18n"]
		for _, broken in ipairs({ { get = function() return "" end }, { get = function() return nil end }, {} }) do
			package.loaded["core.i18n.engine.i18n"] = broken
			local _, seen = run()
			package.loaded["core.i18n.engine.i18n"] = i18n
			helpers.assert_eq(seen.info, { "menu.layout.game_chat_vision_hint" })
		end
	end)
end)


--- The native ports over recorded desktop modules.
local function native(desktop, body)
	local saved = {}
	for name, double in pairs(desktop) do
		saved[name] = package.loaded[name]
		package.loaded[name] = double
	end
	local ok, problem = pcall(function()
		body(helpers.fresh_module("hotstrings.engine.expander.game_chat_capture").ports())
	end)
	for name in pairs(desktop) do package.loaded[name] = saved[name] end
	if not ok then error(problem, 0) end
end

--- A desktop where the drawing is found once in the window.
local function desktop(calls, files)
	local service = {
		window_frame = function(window) return { x = 1, y = 2, window = window }, "extra" end,
		capture_window = function(_, callback) callback(files.capture) end,
		match = function(_, templates, options, callback)
			calls.match = { templates = templates, options = options }
			callback(files.hits)
		end,
	}
	return {
		["menu.ui.builder.dialogs"] = {
			show_info = function(text) calls[#calls + 1] = "info:" .. text end,
			show_error = function(text) calls[#calls + 1] = "error:" .. text end,
		},
		["shortcuts.engine.actions.ocr_capture"] = {
			select_region = function(callback) callback("/drawn") end,
			remove_capture = function(path) calls[#calls + 1] = "remove:" .. path end,
		},
		["platform.system.vision.session"] = { service = function() return service end },
		["platform.focus.x11_focus"] = {
			query = function() return files.front end,
			window_class = function() return files.class end,
		},
		["core.fs.adapters.file_system"] = {
			read = function(path)
				if path == "/drawn" then return files.drawn end
				if path:find("workflows/steps.json", 1, true) then
					return Json.encode({ limits = { template_pixels_max = 9 } })
				end
				assert(path:find("shortcuts/data/auto_click_defaults.json", 1, true), "unexpected read of " .. path)
				return Json.encode({ threshold = 0.8 })
			end,
			write = function(path, bytes) calls[#calls + 1] = "write:" .. path .. ":" .. bytes; return files.written end,
		},
		["platform.system.vision.png_codec"] = {
			decode_gray = function(bytes, most) calls.decoded = { bytes, most }; return files.template end,
		},
		["core.process.adapters.shell_runner"] = {
			run = function(command) calls[#calls + 1] = "run:" .. command; return files.made end,
			quote = function(text) return "'" .. text .. "'" end,
		},
		["settings.engine.paths"] = { config = function(name) return "/config/" .. name end },
		["layouts.engine.registry.emulation_preferences"] = {
			set_game_chat_vision = function(app, ref) calls[#calls + 1] = "vision:" .. app .. ":" .. ref; return true end,
		},
	}
end

local function files()
	return { front = 7, class = "Game.EXE", drawn = "png", template = "gray", made = true, written = true,
		capture = { display_scale = 2 }, hits = { { x = 3, y = 4, width = 5, height = 6, score = 1 } } }
end

helpers.describe("the desktop behind a chat capture (linux-chat-capture-ports)", function()
	helpers.it("shows its messages, draws and removes through the desktop owners", function()
		local calls, drawn = {}, nil
		native(desktop(calls, files()), function(made)
			made.info("a")
			made.show_error("b")
			made.select(function(path) drawn = path end)
			made.remove("/drawn")
			helpers.assert_true(made.write("game", "ref"))
			helpers.assert_eq(made.frame(7).window, 7)
		end)
		helpers.assert_eq(drawn, "/drawn")
		helpers.assert_eq(table.concat(calls, " "), "info:a error:b remove:/drawn vision:game:ref")
	end)

	helpers.it("takes the window in front only when it is the game's", function()
		for _, case in ipairs({ { front = 7, class = "Game.EXE", want = 7 }, { front = 7, class = "editor" },
			{ front = nil, class = "Game.EXE" }, { front = 7, class = nil } }) do
			local given = files()
			given.front, given.class = case.front, case.class
			native(desktop({}, given), function(made)
				helpers.assert_eq(made.window("game.exe"), case.want)
			end)
		end
	end)

	helpers.it("finds the drawing in a capture of the window", function()
		local calls = {}
		native(desktop(calls, files()), function(made)
			local found = made.locate(7, "/drawn")
			helpers.assert_eq(found, { x = 3, y = 4, width = 5, height = 6 })
		end)
		helpers.assert_eq(calls.decoded, { "png", 9 })
		helpers.assert_eq(calls.match.templates[1].image, "gray")
		helpers.assert_eq(calls.match.templates[1].id, "chat")
		helpers.assert_eq(calls.match.templates[1].threshold, 0.8)
		helpers.assert_eq(calls.match.templates[1].capture_scale, 2)
		helpers.assert_eq(calls.match.options.threshold, 0.8)
	end)

	helpers.it("finds nothing without the drawing, a readable image, a capture or a hit", function()
		for _, spoil in ipairs({
			function(given) given.drawn = nil end,
			function(given) given.template = nil end,
			function(given) given.capture = nil end,
			function(given) given.hits = {} end,
		}) do
			local given = files()
			spoil(given)
			native(desktop({}, given), function(made) helpers.assert_nil(made.locate(7, "/drawn")) end)
		end
	end)

	helpers.it("keeps the image in a private folder of the configuration", function()
		local calls, kept = {}, nil
		native(desktop(calls, files()), function(made) kept = made.store("/drawn", "game.png") end)
		helpers.assert_true(kept == true)
		helpers.assert_contains(calls[1], "mkdir -p -m 700 '/config/")
		helpers.assert_eq(calls[2], "write:/config/game_chat/game.png:png")
		for _, spoil in ipairs({
			function(given) given.made = false end,
			function(given) given.drawn = nil end,
			function(given) given.written = false end,
		}) do
			local given = files()
			spoil(given)
			native(desktop({}, given), function(made) helpers.assert_true(not made.store("/drawn", "game.png")) end)
		end
	end)
end)

helpers.describe("what a chat capture leaves in the log (linux-chat-capture-log)", function()
	local function logged(change, body)
		local logs = {}
		local logger = helpers.make_logger_stub()
		for _, level in ipairs({ "warn", "error" }) do
			logger[level] = function(source, format, ...)
				logs[#logs + 1] = level .. " " .. source .. " " .. format:format(...)
			end
		end
		local shim = package.loaded["core.logger.engine.shim"]
		package.loaded["core.logger.engine.shim"] = logger
		local own = helpers.fresh_module("hotstrings.engine.expander.game_chat_capture")
		package.loaded["core.logger.engine.shim"] = shim
		local made, _, changed = ports(change)
		own.run("Game.exe", changed, made)
		body(table.concat(logs, "\n"))
	end

	local TAG = " keymap.game_chat_capture "

	helpers.it("names each failure and says nothing of a success", function()
		logged(nil, function(logs) helpers.assert_eq(logs, "") end)
		logged({ select = function(callback) callback(nil, "capture_empty") end }, function(logs)
			helpers.assert_eq(logs, "warn" .. TAG .. "The chat region of Game.exe was not drawn: capture_empty.")
		end)
		logged({ locate = function() return nil end }, function(logs)
			helpers.assert_eq(logs, "warn" .. TAG .. "The chat region drawn for Game.exe is not inside its window.")
		end)
		logged({ store = function() return false end }, function(logs)
			helpers.assert_eq(logs, "error" .. TAG .. "The chat reference of Game.exe could not be stored.")
		end)
		logged({ write = function() return false end }, function(logs)
			helpers.assert_eq(logs, "", "the preferences owner reports its own refusal")
		end)
	end)

	helpers.it("uses the desktop's own ports when none are given", function()
		local calls = {}
		local given = files()
		given.front = nil
		local saved = {}
		for name, double in pairs(desktop(calls, given)) do
			saved[#saved + 1] = { name, package.loaded[name] }
			package.loaded[name] = double
		end
		local ok, result = pcall(function()
			return helpers.fresh_module("hotstrings.engine.expander.game_chat_capture").run("Game.exe", function() end)
		end)
		for _, entry in ipairs(saved) do package.loaded[entry[1]] = entry[2] end
		helpers.assert_true(ok, tostring(result))
		helpers.assert_true(result == false, "no game window in front")
		helpers.assert_contains(calls[1], "info:")
	end)
end)
