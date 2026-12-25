--- _shared/tests/lua/layouts/emulation/game_chat_vision_bounds_contract.lua

--- ==============================================================================
--- MODULE: Game Chat Vision Bounds Contract
--- DESCRIPTION:
--- The bounds of layouts/engine/emulation/game_chat_vision.lua: which chat-box
--- references are usable, where on screen they are looked for, how often, and
--- when the looks flip the chat state.
--- ==============================================================================

local Vision = require("layouts.engine.emulation.game_chat_vision")
local Chat = require("layouts.engine.emulation.game_chat")

local M = {}

local INTERVAL_KEY = "layout.game_chat_vision_interval_ms"

local function ref(over)
	local result = { image = "a.png", x = 0.1, y = 0.2, width = 0.5, height = 0.25 }
	for key, value in pairs(over or {}) do result[key] = value end
	return result
end

local function presets()
	for _, feature in ipairs(require("settings.engine.features.manifest_data").features) do
		if feature.path == INTERVAL_KEY then return feature.preset_values end
	end
end

local function default_for(path)
	if path == INTERVAL_KEY then return 1234 end
	return {}
end

local function ref_cases(helpers)
	helpers.it("accepts a reference inside its window only", function()
		for _, over in ipairs({ {}, { x = 0, y = 0, width = 1, height = 1 }, { x = 0.5 }, { y = 0.75 },
			{ threshold = 0.5 }, { threshold = 1 }, { x = 1e-9, width = 1 }, { y = 1e-9, height = 1 }, { detector = "template" }, { image = "A_1.-.png" } }) do
			helpers.assert_eq(Vision.valid_ref(ref(over)), true)
		end
		for index, over in ipairs({ { image = 3 }, { image = "a.jpg" }, { image = "a/b.png" }, { image = ".png" },
			{ x = -0.1 }, { x = 1.1 }, { x = "0" }, { x = 0 / 0 }, { y = -0.1 }, { width = 0 }, { height = 0 },
			{ width = 1.1, x = 0 }, { x = 0.6 }, { y = 0.8 }, { threshold = 0.4 }, { threshold = 1.1 },
			{ threshold = "1" }, { detector = 1 } }) do
			helpers.assert_eq(Vision.valid_ref(ref(over)), false, "case " .. index)
		end
		helpers.assert_eq(Vision.valid_ref("ref"), false)
		helpers.assert_eq(Vision.valid_ref(4), false)
	end)

	helpers.it("reads the five limits from the timings", function()
		local function read(section, name) return section .. "/" .. name end
		local limits = Vision.limits({ ms = read, count = read })
		for field, name in pairs({ budget_ms = "budget_ms", max_interval_ms = "max_interval_ms",
			grace_ms = "grace_ms", confirmations = "confirmations", max_region_px = "max_region_px" }) do
			helpers.assert_eq(limits[field], "screen_vision/game_chat_vision_" .. name)
		end
	end)
end

local function resolve_cases(helpers)
	helpers.it("resolves references and an interval inside the presets", function()
		local low, high = presets()[1], presets()[#presets()]
		local stored = { game = ref() }
		local reports = {}
		local function report(segments, detail) reports[#reports + 1] = table.concat(segments, ".") .. ": " .. detail end
		for _, interval in ipairs({ low, high }) do
			local settings = Vision.resolve({ layout = { game_chat_vision = stored,
				game_chat_vision_interval_ms = interval } }, default_for, report)
			helpers.assert_eq(settings.interval_ms, interval)
			helpers.assert_true(settings.apps.game ~= stored.game)
			helpers.assert_eq(settings.apps.game.image, "a.png")
			helpers.assert_eq(settings.apps.game.width, 0.5)
		end
		helpers.assert_eq(#reports, 0)
		for _, interval in ipairs({ low - 1, high + 1, low + 0.5, "300" }) do
			reports = {}
			local settings = Vision.resolve({ layout = { game_chat_vision_interval_ms = interval } }, default_for, report)
			helpers.assert_eq(settings.interval_ms, 1234)
			helpers.assert_eq(reports[1], "layout.game_chat_vision_interval_ms: the value is not one of the intervals")
			helpers.assert_eq(Vision.resolve({ layout = { game_chat_vision_interval_ms = interval } },
				default_for).interval_ms, 1234)
		end
		reports = {}
		helpers.assert_eq(Vision.resolve({ layout = "junk" }, default_for, report).interval_ms, 1234)
		helpers.assert_eq(#reports, 0, "an absent interval is not reported")
	end)

	helpers.it("reports references it cannot use", function()
		for _, apps in ipairs({ "apps", { [""] = ref() }, { [1] = ref() }, { game = ref({ x = 2 }) } }) do
			local reports = {}
			local settings = Vision.resolve({ layout = { game_chat_vision = apps } }, default_for,
				function(segments, detail) reports[#reports + 1] = table.concat(segments, ".") .. ": " .. detail end)
			helpers.assert_eq(reports[1], "layout.game_chat_vision: the table holds something other than games to references")
			helpers.assert_nil(next(settings.apps))
			helpers.assert_nil(next(Vision.resolve({ layout = { game_chat_vision = apps } }, default_for).apps))
		end
		for _, case in ipairs({ { nil, default_for }, { {}, nil } }) do
			local ok, failure = pcall(Vision.resolve, case[1], case[2])
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(failure):find("parsed configuration", 1, true) ~= nil, tostring(failure))
		end
	end)

	helpers.it("refuses a manifest that declares no interval", function()
		local name = "settings.engine.features.manifest_data"
		local saved = package.loaded[name]
		package.loaded[name] = { features = {} }
		local ok, failure = pcall(Vision.resolve, {}, default_for)
		package.loaded[name] = saved
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(failure):find("declares no " .. INTERVAL_KEY, 1, true) ~= nil, tostring(failure))
	end)
end

local function write_cases(helpers)
	helpers.it("finds a game's reference, case aside off macOS", function()
		local one = ref()
		local settings = { apps = { ["Game.exe"] = one } }
		helpers.assert_true(Vision.ref_for(settings, "linux", "game.exe") == one)
		helpers.assert_true(Vision.ref_for(settings, "macos", "Game.exe") == one)
		helpers.assert_nil(Vision.ref_for(settings, "macos", "game.exe"))
		helpers.assert_nil(Vision.ref_for(settings, "linux", "other"))
		helpers.assert_nil(Vision.ref_for(settings, "linux", " "))
	end)

	helpers.it("replaces or removes one game's reference", function()
		local one, two, new = ref(), ref(), ref()
		local settings = { apps = { ["Game.exe"] = one, other = two } }
		local values = Vision.write_values(settings, "linux", "game.exe", new)["layout.game_chat_vision"]
		helpers.assert_nil(values["Game.exe"])
		helpers.assert_true(values["game.exe"] == new and values.other == two)
		values = Vision.write_values(settings, "macos", "game.exe", new)["layout.game_chat_vision"]
		helpers.assert_true(values["Game.exe"] == one and values["game.exe"] == new)
		values = Vision.write_values(settings, "macos", "Game.exe", nil)["layout.game_chat_vision"]
		helpers.assert_nil(values["Game.exe"])
		helpers.assert_true(values.other == two)
		for _, case in ipairs({ { " ", new, "required to set its chat reference" }, { "a", ref({ x = 2 }), "Not a chat reference" } }) do
			local written, reason = pcall(Vision.write_values, settings, "linux", case[1], case[2])
			helpers.assert_eq(written, false)
			helpers.assert_contains(tostring(reason), case[3])
		end
	end)

	helpers.it("publishes a reference, or refuses it with one error", function()
		local published, errors = {}, {}
		local logger = { error = function(tag) errors[#errors + 1] = tag end }
		local function publish(values) published[#published + 1] = values; return "committed" end
		local settings = { apps = {} }
		helpers.assert_eq(Vision.set_reference(settings, "linux", "a", ref(), publish, logger, "tag"), "committed")
		helpers.assert_eq(published[1]["layout.game_chat_vision"].a.image, "a.png")
		helpers.assert_eq(Vision.set_reference(settings, "linux", "a", ref({ x = 2 }), publish, logger, "tag"), false)
		helpers.assert_eq(#published, 1)
		helpers.assert_eq(errors[1], "tag")
		helpers.assert_eq(Vision.image_name("linux", "My Game!.exe"), "my_game_.exe.png")
		local named, reason = pcall(Vision.image_name, "linux", " ")
		helpers.assert_eq(named, false)
		helpers.assert_contains(tostring(reason), "required to name its chat reference")
		helpers.assert_eq(Vision.FOLDER, "game_chat")
		helpers.assert_eq(Vision.TEMPLATE_ID, "chat")
	end)
end

local FRAME = { x = 100, y = 50, width = 200, height = 100 }

local function screen_cases(helpers)
	helpers.it("turns a selection inside the window into fractions of it", function()
		local result = Vision.ref_of_selection({ x = 150, y = 75, width = 100, height = 50 }, FRAME, "i.png")
		helpers.assert_eq(result.image, "i.png")
		helpers.assert_eq(result.x, 0.25)
		helpers.assert_eq(result.y, 0.25)
		helpers.assert_eq(result.width, 0.5)
		helpers.assert_eq(result.height, 0.5)
		helpers.assert_true(Vision.ref_of_selection(FRAME, FRAME, "i.png") ~= nil, "the whole window")
		local inside = { x = 150, y = 75, width = 10, height = 10 }
		for index, case in ipairs({
			{ "s", FRAME }, { inside, "f" }, { inside, { x = 100, y = 50, width = 0, height = 100 } },
			{ inside, { x = 100, y = 50, width = 200, height = 0 } }, { { x = 150, y = 75, width = 0, height = 10 }, FRAME },
			{ { x = 150, y = 75, width = 10, height = 0 }, FRAME }, { { x = 99, y = 75, width = 10, height = 10 }, FRAME },
			{ { x = 150, y = 49, width = 10, height = 10 }, FRAME }, { { x = 291, y = 75, width = 10, height = 10 }, FRAME },
			{ { x = 150, y = 141, width = 10, height = 10 }, FRAME },
		}) do
			local value, reason = Vision.ref_of_selection(case[1], case[2], "i.png")
			helpers.assert_nil(value, "case " .. index)
			helpers.assert_eq(reason, Vision.REASON_OUTSIDE_WINDOW)
		end
	end)
end

local function region_cases(helpers)
	helpers.it("accepts a one-pixel window and refuses a look narrower than one", function()
		local pixel = { x = 0, y = 0, width = 1, height = 1 }
		helpers.assert_eq(Vision.ref_of_selection(pixel, pixel, "i.png").width, 1)
		local rect = assert(Vision.region(ref({ x = 0, y = 0, width = 1, height = 1 }), pixel, { max_region_px = 1 }))
		helpers.assert_eq(rect.width, 1)
		helpers.assert_eq(rect.height, 1)
		for _, over in ipairs({ { x = 0.1, width = 0.1, y = 0, height = 1 }, { x = 0, width = 1, y = 0.1, height = 0.1 } }) do
			local value, reason = Vision.region(ref(over), pixel, { max_region_px = 1 })
			helpers.assert_nil(value)
			helpers.assert_eq(reason, Vision.REASON_OUTSIDE_WINDOW)
		end
	end)

	helpers.it("looks a quarter around the reference, inside the window", function()
		local function expect(over, x, y, width, height)
			local rect = assert(Vision.region(ref(over), FRAME, { max_region_px = 20000 }))
			helpers.assert_eq(rect.x, x)
			helpers.assert_eq(rect.y, y)
			helpers.assert_eq(rect.width, width)
			helpers.assert_eq(rect.height, height)
		end
		expect({ x = 0.25, y = 0.4, width = 0.2, height = 0.2 }, 140, 85, 60, 30)
		expect({ x = 0, y = 0, width = 0.2, height = 0.2 }, 100, 50, 50, 25)
		expect({ x = 0.8, y = 0.8, width = 0.2, height = 0.2 }, 250, 125, 50, 25)
		helpers.assert_true(Vision.region(ref({ x = 0, y = 0, width = 1, height = 1 }), FRAME,
			{ max_region_px = 20000 }) ~= nil, "the bound itself is allowed")
		local value, reason = Vision.region(ref({ x = 0, y = 0, width = 1, height = 1 }), FRAME, { max_region_px = 19999 })
		helpers.assert_nil(value)
		helpers.assert_eq(reason, Vision.REASON_REGION_TOO_LARGE)
		for _, frame in ipairs({ "f", { x = 0, y = 0, width = 0, height = 10 }, { x = 0, y = 0, width = 10, height = 0 },
			{ x = 0, y = 0, width = 1, height = 100 } }) do
			value, reason = Vision.region(ref({ width = 0.1 }), frame, { max_region_px = 20000 })
			helpers.assert_nil(value)
			helpers.assert_eq(reason, Vision.REASON_OUTSIDE_WINDOW)
		end
	end)

	helpers.it("names the detector it lacks and each refusal's row text", function()
		helpers.assert_eq(Vision.detector_ok(ref()), true)
		helpers.assert_eq(Vision.detector_ok(ref({ detector = "template" })), true)
		local ok, reason = Vision.detector_ok(ref({ detector = "model" }))
		helpers.assert_eq(ok, false)
		helpers.assert_eq(reason, "detector_unavailable")
		for code, key in pairs({
			capture_permission_missing = "keepawake.reason.capture_permission_missing",
			capture_unavailable = "keepawake.reason.capture_unavailable",
			capture_fullscreen = "platform_reason.game_chat_vision_fullscreen",
			capture_refused = "menu.layout.game_chat_vision_reason.capture_refused",
			capture_empty = "menu.layout.game_chat_vision_reason.capture_empty",
			capture_wayland_region = "menu.layout.game_chat_vision_reason.capture_wayland_region",
			region_too_large = "menu.layout.game_chat_vision_reason.region_too_large",
			detector_unavailable = "menu.layout.game_chat_vision_reason.detector_unavailable",
			outside_window = "menu.layout.game_chat_vision_outside",
			unknown = "keepawake.reason.capture_unavailable",
		}) do
			helpers.assert_eq(Vision.reason_key(code), key, code)
		end
		helpers.assert_eq(Vision.REASON_FULLSCREEN, "capture_fullscreen")
	end)
end

local LIMITS = { grace_ms = 50, confirmations = 2, budget_ms = 10, max_interval_ms = 500 }

local function observe(tracker, state, visible, now)
	return Vision.observe(tracker, state, { visible = visible }, now or 1000, LIMITS)
end

local function tracker_cases(helpers)
	helpers.it("flips the chat only after enough agreeing looks, past the grace", function()
		local tracker = Vision.new(100)
		helpers.assert_nil(observe(tracker, Chat.GAME, true).visible)
		helpers.assert_eq(observe(tracker, Chat.GAME, true).visible, true)
		helpers.assert_nil(observe(tracker, Chat.GAME, false).visible)
		helpers.assert_nil(observe(tracker, Chat.GAME, true).visible, "a disagreeing look restarts the count")
		helpers.assert_nil(observe(tracker, Chat.CHAT, false).visible)
		helpers.assert_eq(observe(tracker, Chat.CHAT, false).visible, false)
		helpers.assert_nil(observe(tracker, Chat.CHAT, true).visible)
		helpers.assert_nil(observe(tracker, Chat.NONE, true).visible)
		helpers.assert_nil(observe(tracker, Chat.NONE, true).visible)
		tracker = Vision.new(100)
		observe(tracker, Chat.GAME, true)
		Vision.key_changed(tracker, 1000, LIMITS)
		helpers.assert_eq(tracker.quiet_until, 1050)
		helpers.assert_nil(observe(tracker, Chat.GAME, true, 1010).visible)
		helpers.assert_nil(observe(tracker, Chat.GAME, true, 1049).visible)
		helpers.assert_eq(observe(tracker, Chat.GAME, true, 1050).visible, true)
		Vision.key_changed(tracker, 2000, LIMITS)
		helpers.assert_nil(observe(tracker, Chat.GAME, true, 3000).visible, "a chat key restarts the count")
	end)

	helpers.it("starts each count from nothing", function()
		local one = { grace_ms = 50, confirmations = 1, budget_ms = 10, max_interval_ms = 500 }
		helpers.assert_eq(Vision.observe(Vision.new(100), Chat.GAME, { visible = true }, 0, one).visible, true)
		helpers.assert_nil(observe(Vision.new(100), Chat.CHAT, false).visible)
		local tracker = Vision.new(100)
		observe(tracker, Chat.GAME, false)
		observe(tracker, Chat.GAME, true)
		helpers.assert_eq(observe(tracker, Chat.GAME, true).visible, true)
		Vision.key_changed(tracker, 1000, LIMITS)
		helpers.assert_nil(observe(tracker, Chat.CHAT, false, 2000).visible)
	end)

	helpers.it("stops on a refused look and needs an outcome and an interval", function()
		local tracker = Vision.new(100)
		helpers.assert_eq(tracker.base_ms, 100)
		helpers.assert_eq(tracker.interval_ms, 100)
		local result = Vision.observe(tracker, Chat.GAME, { reason = "capture_empty", visible = true }, 1000, LIMITS)
		helpers.assert_eq(result.stop, "capture_empty")
		helpers.assert_eq(tracker.refused, "capture_empty")
		helpers.assert_eq(tracker.seen, 0)
		local observed, reason = pcall(Vision.observe, tracker, Chat.GAME, nil, 1000, LIMITS)
		helpers.assert_eq(observed, false)
		helpers.assert_contains(tostring(reason), "needs its outcome")
		for _, interval in ipairs({ 0, -1, "1" }) do
			local built, refusal = pcall(Vision.new, interval)
			helpers.assert_eq(built, false)
			helpers.assert_contains(tostring(refusal), "needs its interval")
		end
		helpers.assert_eq(pcall(Vision.new, 1), true)
	end)

	helpers.it("spaces the looks out while they overrun and closes back in", function()
		local tracker = Vision.new(100)
		helpers.assert_eq(Vision.next_delay(tracker, 10, LIMITS), 100, "the budget itself is no overrun")
		helpers.assert_eq(Vision.next_delay(tracker, 11, LIMITS), 200)
		helpers.assert_eq(Vision.next_delay(tracker, 11, LIMITS), 400)
		helpers.assert_eq(Vision.next_delay(tracker, 11, LIMITS), 500)
		helpers.assert_eq(Vision.next_delay(tracker, 1, LIMITS), 250)
		helpers.assert_eq(Vision.next_delay(tracker, 1, LIMITS), 125)
		helpers.assert_eq(Vision.next_delay(tracker, 1, LIMITS), 100, "never under the base")
		helpers.assert_eq(Vision.next_delay(tracker, 1, LIMITS), 100)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers.
function M.register(helpers)
	helpers.describe("game chat vision bounds: references (shared contract)", function()
		ref_cases(helpers)
		resolve_cases(helpers)
		write_cases(helpers)
	end)
	helpers.describe("game chat vision bounds: screen and looks (shared contract)", function()
		screen_cases(helpers)
		region_cases(helpers)
		tracker_cases(helpers)
	end)
end

return M
