--- tests/unit/ai/engine/agent/test_learning_refusal_outcomes.lua

--- ==============================================================================
--- MODULE: Agent Learning, What A Refusal Says
--- DESCRIPTION:
--- Each refused read or save is logged once under the module's tag and leaves
--- the file as it was, each record says how the threshold moved, and a rebased
--- order keeps the applications in the order they were last used.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")

local MODULE, LOGGER = "ai.engine.agent.learning", "core.logger.engine.shim"
local TAG = " ai.engine.agent.learning "
local SOURCE = '{"version":1,"apps":{"Mail":{"used":7,"thresholds":{"calendar":0.2}}}}'

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

--- Runs body(world) with the learning owner over a private file.
local function with_learning(source, body)
	local path = os.tmpname()
	if source then write(path, source) else os.remove(path) end
	local saved = { package.loaded[MODULE], package.loaded[LOGGER] }
	local world = { path = path, lines = {} }
	package.loaded[LOGGER] = setmetatable({}, { __index = function(_, level)
		return function(tag, format, ...)
			world.lines[#world.lines + 1] = level .. " " .. tag .. " " .. string.format(format, ...)
		end
	end })
	package.loaded[MODULE] = nil
	local ok, err = pcall(function()
		world.learning = require(MODULE)
		world.scheduler = { after = function() return { armed = true } end, cancel = function() return true end }
		world.learning._reset_for_test({ path = path, scheduler = world.scheduler })
		world.config = assert(Json.decode_lossless(assert(read(helpers.driver_root() .. "/../_shared/ai/data/agent.json"))))
		body(world)
	end)
	package.loaded[MODULE], package.loaded[LOGGER] = saved[1], saved[2]
	for _, suffix in ipairs({ "", ".corrupt", ".tmp" }) do os.remove(path .. suffix) end
	os.execute("rmdir '" .. path .. ".tmp' 2>/dev/null")
	assert(ok, err)
end

local function threshold(world) return world.learning.threshold(world.config, "Mail", "calendar") end

helpers.describe("Agent learning log", function()
	helpers.it("has nothing to save before anything was read", function()
		local previous = package.loaded[MODULE]
		package.loaded[MODULE] = nil
		local flushed = require(MODULE).flush()
		package.loaded[MODULE] = previous
		helpers.assert_eq(flushed, true)
	end)

	helpers.it("says it loaded, then how each record moved the threshold", function()
		with_learning(SOURCE, function(world)
			helpers.assert_eq(threshold(world), 0.2)
			local after = world.learning.record(world.config, "Mail", "calendar", true)
			local again = world.learning.record(world.config, "Mail", "calendar", false)
			helpers.assert_eq(world.lines, {
				"debug" .. TAG .. "Agent learning loaded.",
				"info" .. TAG .. string.format("Agent accepted for 'calendar': threshold %.3f -> %.3f.", 0.2, after),
				"info" .. TAG .. string.format("Agent dismissed for 'calendar': threshold %.3f -> %.3f.", after, again),
			})
		end)
	end)

	helpers.it("says a source that cannot be read blocks every change", function()
		with_learning(nil, function(world)
			assert(os.execute("mkdir '" .. world.path .. "'"))
			threshold(world)
			helpers.assert_eq(world.lines[1]:find("error" .. TAG .. "The agent's learning ", 1, true), 1)
			local said = #world.lines
			helpers.assert_eq(world.learning.flush(), false)
			helpers.assert_eq(#world.lines, said, "a blocked save is refused without another line")
			os.execute("rmdir '" .. world.path .. "'")
		end)
	end)

	helpers.it("says an unreadable file is kept aside", function()
		with_learning("not json", function(world)
			threshold(world)
			helpers.assert_eq(world.lines,
				{ "warn" .. TAG .. "The agent's learning file is unreadable — it is kept aside and learning restarts." })
		end)
	end)

	helpers.it("says a file changed by someone else is not overwritten", function()
		with_learning(SOURCE, function(world)
			world.learning.record(world.config, "Mail", "calendar", true)
			write(world.path, SOURCE .. " ")
			helpers.assert_eq(world.learning.flush(), false)
			helpers.assert_eq(world.lines[#world.lines], "warn" .. TAG .. "The agent's learning source changed; save refused.")
			helpers.assert_eq(read(world.path), SOURCE .. " ")
		end)
	end)

	helpers.it("says a staging file it cannot create", function()
		with_learning(SOURCE, function(world)
			world.learning.record(world.config, "Mail", "calendar", true)
			assert(os.execute("mkdir '" .. world.path .. ".tmp'"))
			helpers.assert_eq(world.learning.flush(), false)
			helpers.assert_eq(world.lines[#world.lines], "error" .. TAG .. "The agent's learning could not be written.")
			helpers.assert_eq(read(world.path), SOURCE)
		end)
	end)

	helpers.it("reads the file again after a reset", function()
		with_learning(SOURCE, function(world)
			helpers.assert_eq(threshold(world), 0.2)
			write(world.path, (SOURCE:gsub("0%.2", "0.4")))
			world.learning._reset_for_test({ path = world.path, scheduler = world.scheduler })
			helpers.assert_eq(threshold(world), 0.4)
		end)
	end)
end)

helpers.describe("Agent learning order", function()
	helpers.it("keeps the last-used order when it renumbers a huge counter", function()
		local source = '{"version":1,"apps":{'
			.. '"Alpha":{"used":9007199254740991,"thresholds":{}},'
			.. '"Charlie":{"used":5,"thresholds":{}},'
			.. '"Bravo":{"used":5,"thresholds":{}}}}'
		with_learning(source, function(world)
			world.learning.record(world.config, "Delta", "calendar", true)
			helpers.assert_eq(world.learning.flush(), true)
			local apps = assert(Json.decode_lossless(assert(read(world.path)))).apps
			helpers.assert_eq({ apps.Bravo.used, apps.Charlie.used, apps.Alpha.used, apps.Delta.used }, { 1, 2, 3, 4 })
		end)
	end)
end)
