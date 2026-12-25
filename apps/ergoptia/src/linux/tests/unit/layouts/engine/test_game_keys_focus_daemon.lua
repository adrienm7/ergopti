--- tests/unit/layouts/engine/test_game_keys_focus_daemon.lua

--- ==============================================================================
--- MODULE: Game Keys Focus, the daemon's collaborators
--- DESCRIPTION:
--- The wiring the daemon starts the focus owner with, each platform module
--- replaced by a double with its own surface: where each answer is read, what a
--- missing window or an unreadable reference is called, and what is read once.
--- The physical-key registry, the matcher defaults and the workflow limits are
--- the shipped files.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.layouts.game_focus_world")
local Files = require("core.fs.adapters.file_system")

local MODULE = "layouts.engine.game_keys_focus"

--- Runs a body over a fresh, unstarted module and doubles of the daemon's modules.
local function with_daemon(doubles, body)
	World.with_modules(doubles, function()
		package.loaded[MODULE] = nil
		local Focus = require(MODULE)
		body(Focus)
		Focus._reset_for_test()
	end)
end

--- Runs a body with the process environment answered from a table.
local function with_env(values, body)
	local saved = os.getenv
	os.getenv = function(name)
		if values[name] ~= nil then return values[name] or nil end
		return saved(name)
	end
	local ok, err = pcall(body)
	os.getenv = saved
	if not ok then error(err, 0) end
end

local function collaborator_cases()
	helpers.it("reads the settings, the emulation and the held keys from their owners", function()
		local answers = { keys = {}, chat = {}, status = {}, held = {} }
		with_daemon({
			["layouts.engine.registry.emulation_preferences"] = { game_keys = function() return answers.keys end,
				game_chat = function() return answers.chat end },
			["layouts.engine.registry.emulation"] = { status = function() return answers.status end },
			["platform.input.keyboard_hook"] = { held_modifiers = function() return answers.held end },
		}, function(Focus)
			local deps = Focus.production_deps()
			helpers.assert_true(rawequal(deps.settings(), answers.keys))
			helpers.assert_true(rawequal(deps.chat_settings(), answers.chat))
			helpers.assert_true(rawequal(deps.emulation(), answers.status))
			helpers.assert_true(rawequal(deps.held_modifiers(), answers.held))
			helpers.assert_eq(deps.look.running(), false, "a look loop waits for a game")
		end)
	end)

	helpers.it("offers the pause switch's switcher only once it is started", function()
		local started, switcher = false, {}
		with_daemon({ ["layouts.engine.emulation.pause_layout_switch"] = {
			is_initialised = function() return started end, switcher = function() return switcher end } }, function(Focus)
			local deps = Focus.production_deps()
			helpers.assert_eq(deps.switcher(), nil)
			started = true
			helpers.assert_true(rawequal(deps.switcher(), switcher))
		end)
	end)

	helpers.it("tells the tap-holds of a game once they are started, and reports a refusal", function()
		local started, accepted, told, errors = false, true, {}, 0
		local logger = helpers.make_logger_stub()
		logger.error = function() errors = errors + 1 end
		with_daemon({ ["core.logger.engine.shim"] = logger, ["tap_hold.engine.manager"] = {
			is_initialized = function() return started end,
			set_game = function(game) told[#told + 1] = game; return accepted end } }, function(Focus)
			local deps = Focus.production_deps()
			deps.set_game(true)
			helpers.assert_eq(told, {}, "nothing to tell yet")
			started = true
			deps.set_game(true)
			deps.set_game(false)
			helpers.assert_eq(told, { true, false })
			helpers.assert_eq(errors, 0)
			accepted = false
			deps.set_game(true)
			helpers.assert_eq(errors, 1)
		end)
	end)
end

local function start_cases()
	helpers.it("decodes the shipped key registry and refuses to start without it", function()
		with_daemon({}, function(Focus)
			local keys = Focus.production_deps().registry().keys
			helpers.assert_eq(keys.KeyT.evdev, 20)
			helpers.assert_eq(keys.AltRight.evdev, 100)
		end)
		with_daemon({ ["core.fs.adapters.file_system"] = { read = function() return nil, "gone" end } }, function(Focus)
			local ok, err = pcall(Focus.start)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("physical_keys.json is unreadable", 1, true) ~= nil, tostring(err))
			helpers.assert_eq(Focus.is_initialised(), false)
		end)
	end)

	helpers.it("shows the chat mode as one translated notification, and nothing without a text", function()
		local texts, shown = { ["menu.layout.game_chat_indicator"] = "Chat: Ergopti" }, {}
		local ports = { notify = function(text) shown[#shown + 1] = text end }
		with_daemon({ ["core.i18n.engine.i18n"] = { get = function(key) return texts[key] end } }, function(Focus)
			local indicator = Focus.production_deps(ports).indicator
			indicator.show()
			indicator.hide()
			helpers.assert_eq(shown, { "Chat: Ergopti" })
			for _, text in ipairs({ "", false }) do
				texts["menu.layout.game_chat_indicator"] = text
				indicator.show()
			end
			helpers.assert_eq(#shown, 1, "an empty notification is not shown")
			texts["menu.layout.game_chat_indicator"] = "Chat: Ergopti"
			for _, absent in ipairs({ "none", {} }) do Focus.production_deps(absent).indicator.show() end
			helpers.assert_eq(#shown, 1)
		end)
	end)

	helpers.it("starts the owner over these collaborators", function()
		with_daemon({ ["layouts.engine.emulation.pause_layout_switch"] = { is_initialised = function() return false end } },
			function(Focus)
			Focus.start()
			helpers.assert_eq(Focus.is_initialised(), true)
			helpers.assert_eq(Focus.no_qwerty_reason(), nil)
		end)
	end)
end

--- A window of the X server, as the focus reader answers it.
local function x_focus(window, class)
	return { query = function() return window end, window_class = function(asked) return asked == window and class or nil end }
end

local function window_cases()
	local cases = {
		{ "finds the game's window, whatever the case of its class", x_focus(42, "Game.exe"), "game.EXE", "wayland-0", 42 },
		{ "names the Wayland session a window cannot be read in", x_focus(nil, nil), "game", "wayland-0", nil, "capture_wayland_region" },
		{ "names it too when another X window has the focus", x_focus(42, "other"), "game", "wayland-0", nil, "capture_wayland_region" },
		{ "names it too for a window without a class", x_focus(42, nil), "game", "wayland-0", nil, "capture_wayland_region" },
		{ "waits for a window that is not there yet under X11", x_focus(nil, nil), "game", false, nil },
		{ "waits under X11 when the Wayland variable is empty", x_focus(42, "other"), "game", "", nil },
	}
	for _, case in ipairs(cases) do
		helpers.it(case[1], function()
			with_daemon({ ["platform.focus.x11_focus"] = case[2] }, function(Focus)
				local window, reason
				with_env({ WAYLAND_DISPLAY = case[4] }, function() window, reason = Focus.look_ports().window(case[3]) end)
				helpers.assert_eq(window, case[5])
				helpers.assert_eq(reason, case[6])
			end)
		end)
	end
end

--- A file system double: the named contents first, the real files after.
local function files(contents, reads)
	return { read = function(path)
		reads[#reads + 1] = path
		local own = contents[path:match("[^/]+$")]
		if own ~= nil then return own or nil end
		return Files.read(path)
	end }
end

--- How many reads were of a file.
local function count(reads, name)
	local found = 0
	for _, path in ipairs(reads) do if path:match("[^/]+$") == name then found = found + 1 end end
	return found
end

local function reference_cases()
	helpers.it("decodes a reference once for each content, under the shared pixel limit", function()
		local contents, reads, decoded = { ["game.png"] = "first" }, {}, {}
		with_daemon({ ["core.fs.adapters.file_system"] = files(contents, reads),
			["platform.system.vision.png_codec"] = { decode_gray = function(bytes, limit)
				decoded[#decoded + 1] = bytes .. ":" .. limit
				return { bytes = bytes }
			end } }, function(Focus)
			local template = Focus.look_ports().template
			local first = template({ image = "game.png" })
			helpers.assert_eq(first, { bytes = "first" })
			helpers.assert_eq(reads[1], require("settings.engine.paths").config("game_chat/game.png"))
			helpers.assert_true(rawequal(template({ image = "game.png" }), first), "the same image, not decoded again")
			helpers.assert_eq(decoded, { "first:4194304" })
			contents["game.png"] = "second"
			helpers.assert_eq(template({ image = "game.png" }), { bytes = "second" }, "a new drawing is read afresh")
			helpers.assert_eq(#decoded, 2)
		end)
	end)

	helpers.it("says why a reference cannot be used", function()
		local answer = {}
		with_daemon({ ["core.fs.adapters.file_system"] = files({ ["lost.png"] = false, ["game.png"] = "bytes" }, {}),
			["platform.system.vision.png_codec"] = { decode_gray = function() return nil, answer.reason end } }, function(Focus)
			local template = Focus.look_ports().template
			answer.reason = "never asked"
			local function refused(image) return { select("#", template({ image = image })), select(2, template({ image = image })) } end
			helpers.assert_eq(refused("lost.png"), { 2, "template_unreadable" })
			answer.reason = "image_too_large"
			helpers.assert_eq(refused("game.png"), { 2, "image_too_large" })
			answer.reason = nil
			helpers.assert_eq(refused("game.png"), { 2, "template_unreadable" })
		end)
	end)
end

local function match_cases()
	helpers.it("matches with the shipped defaults, read once, and answers the best hit", function()
		local reads, asked, seen = {}, {}, {}
		local service = {
			window_frame = function(window) return { window = window } end,
			capture_window_part = function(window, part, callback) callback({ window = window, part = part }) end,
			match = function(image, templates, options, callback)
				asked = { image, templates, options.coarse_candidates }
				callback({ "best", "second" })
			end,
		}
		with_daemon({ ["core.fs.adapters.file_system"] = files({}, reads),
			["platform.system.vision.session"] = { service = function() return service end } }, function(Focus)
			local ports = Focus.look_ports()
			ports.match("image", "template", function(hit) seen[#seen + 1] = hit end)
			helpers.assert_eq(asked, { "image", { "template" }, 8 })
			helpers.assert_eq(seen, { "best" })
			helpers.assert_eq(ports.threshold(), 0.92)
			helpers.assert_eq(count(reads, "auto_click_defaults.json"), 1)
			helpers.assert_eq(ports.frame(42), { window = 42 })
			ports.capture(42, "part", function(image) seen[#seen + 1] = image end)
			helpers.assert_eq(seen[2], { window = 42, part = "part" })
		end)
	end)

	helpers.it("refuses matcher defaults that are no table", function()
		with_daemon({ ["core.fs.adapters.file_system"] = files({ ["auto_click_defaults.json"] = "3" }, {}) }, function(Focus)
			local ok, err = pcall(Focus.look_ports().threshold)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("auto_click_defaults.json is unreadable", 1, true) ~= nil, tostring(err))
		end)
	end)
end

local function loop_cases()
	helpers.it("arms a look in seconds and cancels that timer alone", function()
		local armed, cancelled = {}, {}
		with_daemon({ ["core.events.timer_scheduler"] = {
			after = function(delay, callback) armed[#armed + 1] = { delay, callback }; return "handle" .. #armed end,
			cancel = function(handle) cancelled[#cancelled + 1] = handle end } }, function(Focus)
			local ports = Focus.look_ports()
			local callback = function() end
			ports.after(250, callback)
			local timer = ports.after(2000, callback)
			helpers.assert_eq({ armed[1][1], armed[2][1] }, { 0.25, 2 })
			helpers.assert_true(rawequal(armed[1][2], callback))
			timer.stop()
			helpers.assert_eq(cancelled, { "handle2" })
		end)
	end)

	helpers.it("feeds the looks the settings, the limits, the clock and the mode, and hears the screen", function()
		local settings = {}
		World.with_modules({
			["layouts.engine.registry.emulation_preferences"] = { game_chat_vision = function() return settings end },
			["core.logger.engine.monotonic"] = { now_ms = function() return 1234 end },
		}, function()
			local Focus, world = World.build({ choices = { World.choice("us", true) } })
			World.enter(Focus, world, "game")
			local ports = Focus.look_ports()
			helpers.assert_true(rawequal(ports.settings(), settings))
			helpers.assert_eq(ports.now_ms(), 1234)
			helpers.assert_true(ports.limits().max_region_px > 0, "the timings registry's limits")
			helpers.assert_eq(ports.state(), "game")
			ports.visible(true)
			helpers.assert_eq(ports.state(), "chat", "the chat seen on the screen opens chat mode")
			ports.visible(false)
			helpers.assert_eq(ports.state(), "game")
		end)
	end)
end

helpers.describe("game keys focus: the daemon's collaborators", collaborator_cases)
helpers.describe("game keys focus: the daemon's start", start_cases)
helpers.describe("game keys focus: the game's window", window_cases)
helpers.describe("game keys focus: the reference of a chat box", reference_cases)
helpers.describe("game keys focus: the match of a chat box", match_cases)
helpers.describe("game keys focus: the looks' clock and settings", loop_cases)
