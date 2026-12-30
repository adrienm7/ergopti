--- tests/unit/platform/system/adapters/game_chat/test_detection_ports.lua

--- ==============================================================================
--- MODULE: Game Chat Detection Port Tests
--- DESCRIPTION:
--- The ports that look for the chat on the screen and save its reference: the
--- front window, the matcher's options, the files and the user's guidance.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.platform.focus_world")
local GameChat = require("tests.support.platform.system_game_chat")

local MODULE = "platform.system.game_chat_ports"
local DEFAULTS = "/shared/shortcuts/data/auto_click_defaults.json"
local nothing = World.nothing

helpers.describe("game chat detection: the window and the captures", function()
	helpers.it("frames only a front window with a surface", function()
		GameChat.with_ports(function(module, state)
			local window = module.vision_ports().window
			state.frame = { x = 3, y = 4, w = 1, h = 1 }
			helpers.assert_eq(window(), { x = 3, y = 4, width = 1, height = 1 }, "one point is a surface")
			local unusable = { { x = 3, y = 4, w = 0, h = 9 }, { x = 3, y = 4, w = 9, h = 0 }, { x = 3, y = 4, h = 9 },
				{ x = 3, y = 4, w = 9 } }
			for index, frame in ipairs(unusable) do
				state.frame = frame
				helpers.assert_nil(window(), "unusable frame " .. index)
			end
			state.frame = nil
			helpers.assert_nil(window(), "no front window")
		end)
	end)

	helpers.it("hands captures and matches to the vision service", function()
		GameChat.with_ports(function(module, state)
			local ports = module.vision_ports()
			ports.capture_region("rect", nothing)
			ports.match("image", "templates", "options", nothing)
			helpers.assert_eq(state.taken(), { { "capture_region", "rect", nothing },
				{ "match", "image", "templates", "options", nothing } }, "the service's own calls")
		end)
	end)

	helpers.it("keeps the references beside the configuration, whatever its trailing slashes", function()
		GameChat.with_ports(function(module, state)
			local path = module.vision_ports().reference_path
			for _, folder in ipairs({ "/config", "/config/", "/config//" }) do
				state.config_dir = folder
				helpers.assert_eq(path("a.png"), "/config/game_chat/a.png", "folder " .. folder)
			end
		end)
	end)
end)

helpers.describe("game chat detection: time and options", function()
	helpers.it("schedules a look in milliseconds and cancels it", function()
		GameChat.with_ports(function(module, state, reported)
			local ports = module.vision_ports()
			helpers.assert_eq(ports.after(200, nothing), "timer 1", "the scheduler's handle")
			helpers.assert_eq(state.delays, { 0.2 }, "200 ms")
			helpers.assert_eq(reported(), {}, "a scheduled look is no incident")
			ports.cancel("timer 1")
			helpers.assert_eq(state.cancelled, "timer 1", "that very look")
			helpers.assert_eq(ports.now(), 2.5, "the clock in milliseconds")
			state.refuse_timers = true
			helpers.assert_nil(ports.after(200, nothing), "no handle")
			helpers.assert_eq(reported(), { "error " .. MODULE }, "a look that will not happen is reported")
		end)
	end)

	helpers.it("bounds the looks by the timings registry", function()
		GameChat.with_ports(function(module)
			local limits = module.vision_ports().limits()
			for _, name in ipairs({ "budget_ms", "max_interval_ms", "grace_ms", "confirmations", "max_region_px" }) do
				helpers.assert_true(type(limits[name]) == "number" and limits[name] > 0, name .. " is bounded")
			end
		end)
	end)

	helpers.it("reads the shared matcher defaults once", function()
		GameChat.with_ports(function(module, state)
			local ports = module.vision_ports()
			state.files[DEFAULTS] = '{"threshold":0.92}'
			helpers.assert_eq(ports.matcher_options(), { threshold = 0.92 }, "the shared defaults")
			state.files[DEFAULTS] = nil
			helpers.assert_eq(ports.matcher_options(), { threshold = 0.92 }, "read once")
		end)
	end)

	helpers.it("refuses missing or broken matcher defaults, then reads them again", function()
		for _, broken in ipairs({ false, "{" }) do
			GameChat.with_ports(function(module, state)
				local ports = module.vision_ports()
				state.files[DEFAULTS] = broken or nil
				local ok, message = pcall(ports.matcher_options)
				helpers.assert_eq(ok, false, "no matcher without its options")
				helpers.assert_contains(message, "auto_click_defaults.json is not valid JSON", "the file to repair")
				state.files[DEFAULTS] = '{"threshold":1}'
				helpers.assert_eq(ports.matcher_options(), { threshold = 1 }, "a repaired file is read")
			end)
		end
	end)
end)

helpers.describe("game chat reference capture", function()
	helpers.it("needs the port that saves the reference", function()
		GameChat.with_ports(function(module)
			local ok, message = pcall(module.capture_ports, nil)
			helpers.assert_eq(ok, false, "a capture that cannot be saved is refused")
			helpers.assert_contains(message, "save port", "what is missing")
			helpers.assert_true(rawequal(module.capture_ports(nothing).save, nothing), "the caller's own port")
		end)
	end)

	helpers.it("names the front application and window, or nothing", function()
		GameChat.with_ports(function(module, state)
			local ports = module.capture_ports(nothing)
			helpers.assert_nil(ports.front_app(), "no application")
			helpers.assert_nil(ports.front_window(), "no window")
			state.front, state.window = { pid = 1, bundle_id = "com.example.game" }, 77
			helpers.assert_eq(ports.front_app(), "com.example.game", "the application")
			helpers.assert_eq(ports.front_window(), { id = 77 }, "the window")
		end)
	end)

	helpers.it("shows the translated hint, and reports one that cannot be shown", function()
		GameChat.with_ports(function(module, state, reported)
			local ports = module.capture_ports(nothing)
			ports.hint()
			helpers.assert_eq(state.taken()[1], { "notify", "text of menu.layout.game_chat_vision_hint", nil, "info" },
				"an information notice")
			helpers.assert_eq(reported(), {}, "nothing to report")
			state.notify_raises = true
			ports.hint()
			helpers.assert_eq(reported(), { "error " .. MODULE }, "the lost hint is reported")
		end)
	end)

	helpers.it("selects, captures and matches through the shared tools", function()
		GameChat.with_ports(function(module, state)
			local ports = module.capture_ports(nothing)
			ports.select_region(nothing)
			ports.capture_window(77, nothing)
			ports.match("image", "templates", "options", nothing)
			ports.remove("/tmp/a.png")
			helpers.assert_eq(state.taken(), { { "select_region", nothing }, { "capture_window", 77, nothing },
				{ "match", "image", "templates", "options", nothing }, { "remove", "/tmp/a.png" } }, "each owner is asked once")
			helpers.assert_eq(ports.reference_path("a.png"), "/config/game_chat/a.png", "the same folder as the looks")
			state.files[DEFAULTS] = '{"threshold":1}'
			helpers.assert_eq(ports.matcher_options(), { threshold = 1 }, "the same options as the looks")
		end)
	end)

	helpers.it("copies a file only when it was read and written", function()
		GameChat.with_ports(function(module, state)
			local ports = module.capture_ports(nothing)
			state.files["/a"] = "png"
			helpers.assert_eq(ports.copy("/a", "/b"), true, "copied")
			helpers.assert_eq(state.files["/b"], "png", "the same bytes")
			helpers.assert_eq(ports.copy("/missing", "/c"), false, "nothing to copy")
			helpers.assert_nil(state.files["/c"], "nothing written")
			state.write_answer = "partly"
			helpers.assert_eq(ports.copy("/a", "/b"), false, "a write that is not confirmed")
			for _, case in ipairs({ { nil, true }, { true, true }, { false, false } }) do
				state.ensure_answer = case[1]
				helpers.assert_eq(ports.ensure_dir("/config/game_chat"), case[2], "folder " .. tostring(case[1]))
			end
			helpers.assert_eq(state.ensured, "/config/game_chat", "that very folder")
		end)
	end)
end)
