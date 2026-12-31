--- tests/unit/core/lifecycle/daemon/test_daemon_loop_hooks.lua

--- ==============================================================================
--- MODULE: The Running Daemon's Keyboard Hook
--- DESCRIPTION:
--- The layout republished on a new capture, the restart of a hook that stopped,
--- the publication at startup, and what a lost input leaves behind.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.daemon_world")
local Optional = require("tests.support.core.daemon_optional")
local Ports = require("tests.support.core.daemon_ports")

local function port(name) return package.loaded[name] end

local LAYOUT = "layouts.adapters.keyboard_layout"

helpers.describe("a capture acquired again", function()
	--- Publishes on the new capture after one fact changed.
	local function republish(change)
		local answer, published
		World.ready({}, function(world)
			world.forget()
			change(world)
			answer = world.cb.onCaptureReacquired()
			published = world.count("layout.publish")
		end)
		return { answer, published }
	end

	helpers.it("gets the layout published, and says it did", function()
		helpers.assert_eq(republish(function() end), { true, 1 })
	end)

	helpers.it("is refused when the publication or the layout is not ready", function()
		helpers.assert_eq(republish(function(world) world.capture_published = false end), { false, 1 })
		helpers.assert_eq(republish(function(world) world.layout_ready = false end), { false, 1 })
	end)

	helpers.it("publishes nothing once another owner holds the layout", function()
		for _, change in ipairs({
			function() port(LAYOUT).is_ready = function() return true end end,
			function() port(LAYOUT).publish_current_capture = function() return true end end,
			function() package.loaded[LAYOUT] = {} end,
		}) do
			helpers.assert_eq(republish(change), { false, 0 })
		end
	end)

	helpers.it("is refused when the owner changes while the layout answers", function()
		World.ready({ prepare = function(world)
			port(LAYOUT).is_ready = function()
				if world.swap then package.loaded[LAYOUT] = {} end
				return true
			end
		end }, function(world)
			world.swap = true
			helpers.assert_eq(world.cb.onCaptureReacquired(), false)
		end)
	end)
end)

--- Boots with the restart the supervisor was given, to call it directly.
local function supervised(names, facts, body)
	facts.prepare = Optional.with(names or {}, function(world)
		local supervisor = require("platform.input.hook_supervisor")
		local new = supervisor.new
		package.loaded["platform.input.hook_supervisor"] = setmetatable({ new = function(options)
			world.restart, world.restored = options.restart, options.restored
			return new(options)
		end }, { __index = supervisor })
	end)
	World.ready(facts, body)
end

helpers.describe("the restart of a stopped hook", function()
	local CLOSED = "the uinput output channel could not be reopened"

	helpers.it("says why it was refused", function()
		for _, case in ipairs({
			{ CLOSED, function(world) world.channel_reopens = false end },
			{ "start refused", function(world) world.hook_starts = false end },
			{ "start refused", function() port("platform.input.keyboard_hook").isRunning = function() return false end end },
			{ "capture publication refused", function(world) world.capture_published = false end },
		}) do
			supervised(nil, {}, function(world)
				case[2](world)
				helpers.assert_eq({ world.restart() }, { false, case[1] })
			end)
		end
	end)

	helpers.it("ends the new capture when its publication raises, so that the next attempt starts clean", function()
		supervised(nil, {}, function(world)
			local stopped = {}
			port("platform.input.keyboard_hook").emergency_stop = function(reason) stopped[#stopped + 1] = reason end
			world.capture_published = nil
			setmetatable(world, { __index = function(_, name)
				if name == "capture_published" then error("XKB went away", 0) end
			end })
			helpers.assert_eq({ world.restart() }, { false, "capture publication refused: XKB went away" })
			helpers.assert_eq(stopped, { "capture publication refused after a restart" })
		end)
	end)

	helpers.it("forgets the line even when a window on it cannot close", function()
		supervised({ "preview" }, { mappings = { World.mapping("ab", "word", { is_word = true }) } }, function(world)
			world.type("x ")
			package.loaded["core.ui.ui.tooltip.preview"].hide = function() error("no display", 0) end
			helpers.assert_eq({ world.restart() }, { true })
			pcall(world.restored)
			world.type("ab")
			helpers.assert_eq(#world.injected, 0, "the line is unknown all the same")
		end)
	end)

	helpers.it("forwards through the reopened channel and forgets what was typed", function()
		supervised({ "preview", "prediction" }, {}, function(world)
			port("hotstrings.engine.injector").output_broker = function() return { id = "reopened" } end
			world.forget()
			helpers.assert_eq({ world.restart() }, { true })
			world.restored()
			helpers.assert_eq(world.called("hook.start")[1][1].outputBroker, { id = "reopened" })
			helpers.assert_eq(world.count("preview.hide"), 1)
			helpers.assert_eq(world.count("prediction.cancel"), 1)
		end)
	end)
end)

helpers.describe("lost input", function()
	helpers.it("leaves the line unknown: a word-start hotstring stays quiet", function()
		World.ready({ mappings = { World.mapping("ab", "word", { is_word = true }) } }, function(world)
			world.type("x ")
			world.cb.onDesync()
			world.type("ab")
			helpers.assert_eq(#world.injected, 0)
		end)
	end)

	helpers.it("lets the same suggestion be counted again", function()
		World.ready({ mappings = { World.mapping("z", "zed", { auto_expand = false }) },
			prepare = Optional.with({ "preview" }) }, function(world)
			local function offer_and_draw()
				world.type("z")
				local calls = world.called("preview.request")
				calls[#calls][3](calls[#calls][1])
			end
			offer_and_draw()
			world.cb.onDesync()
			offer_and_draw()
			helpers.assert_eq(world.count("keys.record_suggestion"), 2)
		end)
	end)
end)

helpers.describe("a held key that stands for a custom modifier", function()
	helpers.it("is answered by the layout emulation", function()
		World.ready({ prepare = function()
			port("layouts.engine.registry.emulation").on_held_modifier_key = function(detail)
				return "plain " .. detail
			end
		end }, function(world)
			helpers.assert_eq(world.cb.onHeldModifierKey("capslock"), "plain capslock")
		end)
	end)
end)

--- Changes one owner from inside the startup publication.
local function during_publication(change)
	return function(world)
		local layout = port(LAYOUT)
		local publish = layout.publish_current_capture
		layout.publish_current_capture = function(...)
			local answer = publish(...)
			change(world)
			return answer
		end
	end
end

helpers.describe("the layout published at startup", function()
	local REFUSED = "Current capture inverse publication refused at startup"

	for label, change in pairs({
		["the publisher is replaced"] = function() port(LAYOUT).publish_current_capture = function() return true end end,
		["its readiness is replaced"] = function() port(LAYOUT).is_ready = function() return true end end,
		["the hook's running answer is replaced"] = function()
			port("platform.input.keyboard_hook").isRunning = function() return true end
		end,
		["the loop changes hands"] = function() port("core.events.loop").run = function() end end,
		["the hook stops just after"] = function(world)
			local hook = port("platform.input.keyboard_hook")
			local running = world.running_answer
			running.hook = hook
			running.left = 1
		end,
	}) do
		helpers.it("is refused when " .. label, function()
			World.run({ prepare = function(world)
				world.running_answer = {}
				local hook = port("platform.input.keyboard_hook")
				local is_running = hook.isRunning
				hook.isRunning = function()
					local running = world.running_answer
					if running.left then
						if running.left == 0 then return false end
						running.left = running.left - 1
					end
					return is_running()
				end
				during_publication(change)(world)
			end }, function(world)
				helpers.assert_eq(world.exit, 1)
				helpers.assert_true(world.logged("error", "unhandled error: " .. REFUSED))
			end)
		end)
	end

	helpers.it("names the hook's mode and the layout's state when the stage closes", function()
		for _, case in ipairs({ { "mode intercept, layout resolved" }, { "mode unknown, layout unresolved", true } }) do
			World.ready({ prepare = function()
				local ready = 0
				if case[2] then
					port("platform.input.keyboard_hook").get_mode = nil
					port(LAYOUT).is_ready = function()
						ready = ready + 1
						return ready == 1
					end
				end
			end }, function(world)
				local closed
				for _, entry in ipairs(world.called("boot.done")) do
					if entry[1] == "input hooks" then closed = entry[2] end
				end
				helpers.assert_eq(closed, case[1])
			end)
		end
	end)
end)

helpers.describe("the tray stage", function()
	helpers.it("closes saying whether a tray was loaded", function()
		for _, case in ipairs({ { "headless", {}, {} }, { "headless", { "--tray" }, {} },
			{ "headless", {}, { "tray_icon" } }, { "tray loaded", { "--tray" }, { "tray_icon", "menu_builder" } } }) do
			local args = { "--device", "/d", "--config", "/c", case[2][1] }
			World.ready({ args = args, prepare = Optional.with(case[3]) }, function(world)
				local closed
				for _, entry in ipairs(world.called("boot.done")) do
					if entry[1] == "tray" then closed = entry[2] end
				end
				helpers.assert_eq(closed, case[1])
				Ports.note(world, "checked")
			end)
		end
	end)
end)
