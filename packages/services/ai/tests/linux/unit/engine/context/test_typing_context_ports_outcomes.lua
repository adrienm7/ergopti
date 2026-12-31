--- tests/unit/ai/engine/context/test_typing_context_ports_outcomes.lua

--- ==============================================================================
--- MODULE: AI Typing Context Ports Outcomes (Linux)
--- DESCRIPTION:
--- Drives the real typing context over scripted settings: what it retains
--- while the AI is off or its length limit cannot be read, and how it refuses
--- an incomplete port.
--- ==============================================================================

local helpers = require("tests.helpers")

--- Runs one case over a fresh context and scripted settings.
--- @param body function Receives (context, world).
local function scenario(body)
	local names = { "ai.engine.api.context", "ai.engine.settings.settings" }
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
	local world = { on = true, limit = 100, reset_on_nav = false }
	package.loaded["ai.engine.settings.settings"] = {
		get = function(leaf)
			if leaf == require("settings._generated.keys").LEAF.CONTEXT_LENGTH then
				if world.raises then error("store unavailable") end
				return world.limit
			end
			return world.reset_on_nav
		end,
	}
	local ok, err = xpcall(function()
		world.module = require("ai.engine.api.context")
		body(world.module.new({ is_active = function() return world.on end }), world)
	end, debug.traceback)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

local function case(name, body)
	helpers.it(name, function() scenario(body) end)
end

helpers.describe("AI typing context ports", function()
	case("refuses missing or incomplete ports at the caller's line", function(_, world)
		for _, ports in ipairs({ false, {}, { is_active = true } }) do
			local ok, err = pcall(function()
				local context = world.module.new(ports or nil)
				return context
			end)
			helpers.assert_eq(ok, false)
			helpers.assert_contains(tostring(err), "llm context needs an is_active port")
			helpers.assert_contains(tostring(err), "test_typing_context_ports_outcomes.lua", "blames the caller")
		end
	end)

	case("counts only an explicit true as AI on", function(context, world)
		world.on = "yes"
		context:typed("abc")
		helpers.assert_eq(context:text(), "")
	end)

	for label, break_limit in pairs({
		["raises"] = function(world) world.raises = true end,
		["is not a usable length"] = function(world) world.limit = "many" end,
	}) do
		case("forgets, and keeps nothing, while the length setting " .. label, function(context, world)
			context:typed("abc")
			break_limit(world)
			helpers.assert_eq(context:text(), "")
			context:typed("unseen")
			world.raises, world.limit = false, 100
			helpers.assert_eq(context:text(), "")
		end)
	end

	for label, edit in pairs({
		["a single retained character is read"] = function() end,
		["a Backspace arrives"] = function(context) context:backspaced() end,
		["a replacement arrives"] = function(context) context:replaced(0, "off secret") end,
		["a navigation arrives"] = function(context) context:navigated() end,
	}) do
		case("forgets while off when " .. label, function(context, world)
			context:typed(label == "a single retained character is read" and "a" or "abc")
			world.on = false
			if label == "a single retained character is read" then context:text() else edit(context) end
			world.on = true
			helpers.assert_eq(context:text(), "")
		end)
	end

	case("replaces exactly the deleted tail and forgets on a reset", function(context)
		context:typed("abcdef")
		context:replaced(2, "XY", false)
		helpers.assert_eq(context:text(), "abcdXY")
		context:reset()
		helpers.assert_eq(context:text(), "")
	end)
end)
