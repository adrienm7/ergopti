--- tests/unit/core/logger/test_engine_core_reentry.lua

--- ==============================================================================
--- MODULE: Logger Core Under Reentrant Ports (Linux)
--- DESCRIPTION:
--- A sink, a clock or a message can call the logger back while it writes a line:
--- a sink reports its own failure, a driver stops collapsing at shutdown. The
--- lines written afterwards must be those of a logger in its new state.
--- ==============================================================================

local helpers = require("tests.helpers")

local CORE_PATH = helpers.driver_root() .. "/../_shared/core/logger/engine/init.lua"
local CAPACITY = 64

--- A fresh core with a still clock and the bodies its sink received.
--- @param armed boolean|nil Whether repeats are collapsed.
local function fresh(armed)
	local core, bodies = dofile(CORE_PATH), {}
	core.clock_fn = function() return 0 end
	core.timestamp_fn = function() return "2026-03-04 05:06:07:000" end
	core.set_sink(function(line) bodies[#bodies + 1] = line:sub(25) end)
	if armed then core.enable_repeat_collapsing() end
	return core, bodies
end

--- A message that stops the collapsing the second time it is turned into text,
--- once the logger has already looked whether it collapses.
local function disarming(core, text)
	local reads = 0
	return setmetatable({}, { __tostring = function()
		reads = reads + 1
		if reads == 2 then core.disable_repeat_collapsing() end
		return text
	end })
end

local function log_distinct(core, count)
	for index = 1, count do core.info("m", "line " .. index) end
end

helpers.describe("logger core: ports that call it back", function()
	helpers.it("labels a summary by its own lines, not by those a sink logged inside the previous one", function()
		local core, bodies = fresh()
		local reported = false
		core.set_sink(function(line)
			bodies[#bodies + 1] = line:sub(25)
			if reported or not line:find("suppressed", 1, true) then return end
			reported = true
			core.warn("sink", "slow")
			core.warn("sink", "slow")
		end)
		for _, body in ipairs({ "a", "a", "b", "c" }) do core.info("m", body) end
		helpers.assert_eq(reported, true)
		local summaries = {}
		for _, body in ipairs(bodies) do if body:find("suppressed", 1, true) then summaries[#summaries + 1] = body:match("%[(%u+)%]") end end
		helpers.assert_eq(summaries, { "INFO", "INFO" })
	end)

	helpers.it("writes no summary once the clock it asked has stopped the collapsing", function()
		local core, bodies = fresh(true)
		for _, body in ipairs({ "a", "b", "a" }) do core.info("m", body) end
		local before = #bodies
		core.clock_fn = function() core.disable_repeat_collapsing(); return 1 end
		core.flush_repeats(true)
		helpers.assert_eq(#bodies, before)
	end)

	helpers.it("starts from nothing when armed again after a message stopped it", function()
		local core, bodies = fresh(true)
		core.info("m", disarming(core, "a"))
		helpers.assert_eq(core.repeat_collapsing_enabled(), false)
		core.enable_repeat_collapsing()
		local before = #bodies
		core.info("m", "b")
		core.info("m", "a")
		helpers.assert_eq(#bodies, before + 2, "a line of the earlier session withholds nothing")
	end)

	helpers.it("keeps its whole capacity when armed again after a message stopped it", function()
		local core, bodies = fresh(true)
		core.info("m", disarming(core, "a"))
		core.enable_repeat_collapsing()
		log_distinct(core, CAPACITY)
		local before = #bodies
		core.info("m", "line 1")
		helpers.assert_eq(#bodies, before, "the first of the " .. CAPACITY .. " lines is still remembered")
	end)

	helpers.it("still writes the message that stops it while its memory is full", function()
		local core, bodies = fresh(true)
		log_distinct(core, CAPACITY)
		core.info("m", disarming(core, "stop"))
		helpers.assert_eq(#bodies, CAPACITY + 1)
		helpers.assert_contains(bodies[#bodies], "stop")
	end)
end)

helpers.describe("logger core: collapsing stopped by a message inside a message", function()
	helpers.it("reports no repeat of the lines under way once it is stopped", function()
		local core, bodies = fresh(true)
		local reads = 0
		core.info("m", setmetatable({}, { __tostring = function()
			reads = reads + 1
			if reads == 2 then core.info("m", disarming(core, "a")) end
			return "a"
		end }))
		helpers.assert_eq(core.repeat_collapsing_enabled(), false)
		core.info("m", "b")
		helpers.assert_eq(bodies, { "[INFO] [m] a", "[INFO] [m] b" })
	end)
end)
