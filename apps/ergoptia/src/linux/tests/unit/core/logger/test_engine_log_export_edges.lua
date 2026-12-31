-- tests/unit/core/logger/test_engine_log_export_edges.lua

--- ==============================================================================
--- MODULE: Log Export Rule and Repeat Window Edges (Linux)
--- DESCRIPTION:
--- The shipped privacy rules are exactly those of their owner file, a cut or a
--- marker touching the matched marker is still seen, and every repeat streak is summarized when its own window ends.
--- ==============================================================================

local helpers = require("tests.helpers")
local Toml = require("core.text.engine.toml_codec")

local shared = helpers.driver_root() .. "/../common"
local Export = dofile(shared .. "/core/logger/engine/log_export.lua")
local Data = dofile(shared .. "/core/logger/_generated/log_export_data.lua")

local W = "<text withheld>"

local function read(path)
	local handle = assert(io.open(path, "rb"))
	local text = handle:read("*a")
	handle:close()
	return text
end

helpers.describe("log export: owner rules", function()
	helpers.it("withholds by exactly the markers and cuts of log_export.toml", function()
		local owner = Toml.decode(read(shared .. "/core/logger/data/log_export.toml")).scrub.rules
		local declared, shipped = {}, {}
		for _, rule in ipairs(owner) do declared[#declared + 1] = { rule.marker, rule.cut or "" } end
		for _, rule in ipairs(Data.rules) do shipped[#shipped + 1] = { rule.marker, rule.cut } end
		helpers.assert_true(#declared > 0, "the owner declares rules")
		helpers.assert_eq(shipped, declared)
	end)
end)

helpers.describe("log export: adjacent cuts and markers", function()
	helpers.it("keeps a cut that starts right after its marker", function()
		helpers.assert_eq((Export.scrub_line("PROMPT ( -> SECRET")), "PROMPT ( -> " .. W)
	end)

	helpers.it("keeps the whole space-cut word after a marker ending in a space", function()
		helpers.assert_eq((Export.scrub_line("Opening the selected file SECRET")),
			"Opening the selected file " .. W)
	end)

	helpers.it("never cuts past a marker that starts right after the matched one", function()
		helpers.assert_eq((Export.scrub_line("PROMPT («SECRET -> more")), "PROMPT (" .. W)
	end)
end)

helpers.describe("logger: repeat windows", function()
	helpers.it("summarizes each streak when its own window ends", function()
		local Logger = dofile(shared .. "/core/logger/engine/init.lua")
		local now, lines = 0, {}
		Logger.clock_fn = function() return now end
		Logger.timestamp_fn = function() return "2026-05-05 10:00:00:000" end
		Logger.set_sink(function(line) lines[#lines + 1] = line end)
		Logger.enable_repeat_collapsing()
		local count = 12
		for index = 1, count do
			now = index * 10
			Logger.info("m", "streak " .. index .. " end")
		end
		for index = 1, count do Logger.info("m", "streak " .. index .. " end") end
		-- The last line repeats the previous one, so consecutive dedup takes it.
		count = count - 1

		for index = 1, count do
			now = index * 10 + 600
			Logger.flush_repeats(false)
			helpers.assert_true(lines[#lines]:find('"streak ' .. index .. ' end" repeated', 1, true) ~= nil,
				lines[#lines])
		end
	end)
end)
