--- common/tests/lua/hotstrings/editor/readable_source_reading_contract.lua

--- ==============================================================================
--- MODULE: What a Driver Is Given of a Damaged File (shared contract)
--- DESCRIPTION:
--- The answers of readable_source.lua over a driver's ports: which file is the
--- build's own, what is told and how often, what the log says and under which
--- name, and the refusal of an incomplete driver.
--- ==============================================================================

local MODULE = "hotstrings.engine.catalogue.readable_source"
local LOGGER, SHIM = "core.logger.engine.logger", "core.logger.engine.shim"
local I18N = "core.i18n.engine.i18n"
local LOG = "hotstrings.readable_source"
local MINE = "/home/u/mine.toml"

local HEAD = '[_meta]\nsections_order = ["a"]\n[[a]]\n'
local HEALTHY = HEAD .. '"first" = { output = "y" }\n'
local BROKEN = '"second" = "bad \\q"\n'
local DAMAGED = HEALTHY .. BROKEN
-- The first broken line of DAMAGED, and how many of them one text names.
local FIRST_BROKEN, TOLD_MAX = 5, 20

--- A parse that refuses every file, as a driver's does for a damaged one.
local function refuse() return nil, false end

--- @param text string
--- @param status string|nil "ok" without one.
--- @return function A read port that gives that text for every path.
local function reading_text(text, status) return function() return text, status or "ok" end end

--- Runs body(Source, open, seen) over a fresh module. open(ports) completes the
--- ports; seen.sent and seen.logged keep each notice and each error.
--- @param driver_logger any What the driver's logger module gives; nil for a recording one.
--- @param body function
local function with_source(driver_logger, body)
	local seen, previous = { sent = {}, logged = {} }, {}
	local function recording(name)
		return { error = function(tag, format, ...)
			seen.logged[#seen.logged + 1] = { name, tag, string.format(format, ...) }
		end }
	end
	local doubles = { [LOGGER] = driver_logger or recording("driver"), [SHIM] = recording("shared"),
		[I18N] = { get = function(key) return key .. "|{1}|{2}" end } }
	for _, name in ipairs({ LOGGER, SHIM, I18N, MODULE }) do
		previous[name], package.loaded[name] = package.loaded[name], doubles[name]
	end
	local ok, problem = pcall(function()
		local Source = require(MODULE)
		body(Source, function(ports)
			return Source.new({ read = ports.read, shipped_root = ports.shipped_root or function() return nil end,
				send = function(text) seen.sent[#seen.sent + 1] = text; return true end })
		end, seen)
	end)
	for _, name in ipairs({ LOGGER, SHIM, I18N, MODULE }) do package.loaded[name] = previous[name] end
	if not ok then error(problem, 0) end
end

--- @return string|nil What a call that raises says, without the place it said it from.
local function refusal(...)
	local ok, problem = pcall(...)
	return not ok and problem:gsub("^.-:%d+: ", "") or nil
end

--- @param first integer
--- @param last integer
--- @return string The numbers in between, as one text names them.
local function numbered(first, last)
	local list = {}
	for number = first, last do list[#list + 1] = number end
	return table.concat(list, ", ")
end

--- @return string The log line that names these lines.
local function log_line(numbers)
	return "Line(s) " .. numbers .. " of a hotstring file cannot be read and are left out; the others load."
end

--- What is told of the lines left out.
local function telling_cases(helpers)
	helpers.it("(readable-source-reading) logs the lines in the driver's log, or the shared one without it", function()
		for name, logger in pairs({ driver = false, shared = "not a logger" }) do
			with_source(logger or nil, function(_, open, seen)
				local ok, document, committed, numbers = open({ read = reading_text(DAMAGED) }).registered(MINE)
				helpers.assert_eq({ ok, #document.sections.a.entries, committed, numbers }, { true, 1, true, { FIRST_BROKEN } })
				helpers.assert_eq(seen.logged, { { name, LOG, log_line(tostring(FIRST_BROKEN)) } }, name)
			end)
		end
	end)

	helpers.it("(readable-source-reading) names the first lines only of a file damaged throughout", function()
		for extra, tail in pairs({ [0] = { "", "" }, [1] = { ", …", " and 1 more" }, [2] = { ", …", " and 2 more" } }) do
			with_source(nil, function(_, open, seen)
				local text = HEALTHY .. BROKEN:rep(TOLD_MAX + extra)
				open({ read = reading_text(text) }).read(nil, MINE, refuse)
				local numbers = numbered(FIRST_BROKEN, FIRST_BROKEN + TOLD_MAX - 1)
				helpers.assert_eq(seen.sent, { "dialog.hotstrings.lines_left_out|mine.toml|" .. numbers .. tail[1] })
				helpers.assert_eq(seen.logged[1][3], log_line(numbers .. tail[2]))
			end)
		end
	end)

	helpers.it("(readable-source-reading) says nothing of a file whose every line reads", function()
		with_source(nil, function(_, open, seen)
			local _, document, committed = open({ read = reading_text(HEALTHY) }).read(nil, MINE, refuse)
			helpers.assert_eq({ #document.sections.a.entries, committed }, { 1, true })
			helpers.assert_eq(seen, { sent = {}, logged = {} })
		end)
	end)

	helpers.it("(readable-source-reading) tells the lines again after a load at which nothing could be read", function()
		with_source(nil, function(_, open, seen)
			local texts = { { DAMAGED, "ok" }, { DAMAGED, "ok" }, { nil, "busy" }, { DAMAGED, "ok" } }
			local load = 0
			local reading = open({ read = function() return texts[load][1], texts[load][2] end })
			for index, expected in ipairs({ { true, 1 }, { true, 1 }, { false, 1 }, { true, 2 } }) do
				load = index
				local _, _, committed = reading.read(nil, MINE, refuse, true)
				helpers.assert_eq({ committed, #seen.sent }, expected, "load " .. index)
			end
		end)
	end)
end

--- Which files are the build's own, and what takes the place of the others.
local function origin_cases(helpers)
	helpers.it("(readable-source-reading) reads a shipped file as a whole, however its folder is written", function()
		for _, root in ipairs({ "/s/ship", "/s/ship/", "/s/ship//", "/s/other/../ship/" }) do
			with_source(nil, function(_, open)
				local reading = open({ read = reading_text(DAMAGED), shipped_root = function() return root end })
				helpers.assert_eq(select(3, reading.read(nil, "/s/ship/words.toml", refuse)), false, root)
				helpers.assert_eq(select(3, reading.read(nil, "/s/shipped/words.toml", refuse)), true, root)
			end)
		end
	end)

	helpers.it("(readable-source-reading) follows every detour of a path out of the shipped folder", function()
		with_source(nil, function(_, open)
			local reading = open({ read = reading_text(DAMAGED), shipped_root = function() return "/s/ship" end })
			local path = "/s/ship/x/y/z/../../../../own/words.toml"
			helpers.assert_eq(select(3, reading.read(nil, path, refuse)), true, "the file is the user's own")
		end)
	end)

	helpers.it("(readable-source-reading) gives nothing when no shipped file can take the place", function()
		with_source(nil, function(_, open)
			local ok, document, committed = open({ read = reading_text(nil, "busy") }).load("mine", MINE, refuse)
			helpers.assert_eq({ ok, document == nil, committed }, { true, true, false })
		end)
	end)
end

--- @param helpers table The driver's test helpers (describe/it/assert_*).
return function(helpers)
	helpers.describe("damaged hotstring file: what a driver is given (shared contract)", function()
		telling_cases(helpers)
		origin_cases(helpers)

		helpers.it("(readable-source-reading) refuses a driver without one of its ports, and names it", function()
			with_source(nil, function(Source)
				for _, missing in ipairs({ "read", "shipped_root", "send" }) do
					local ports = { read = refuse, shipped_root = refuse, send = refuse }
					ports[missing] = nil
					helpers.assert_eq(refusal(Source.new, ports), "readable_source.new needs the '" .. missing .. "' port")
				end
				helpers.assert_eq(refusal(Source.new), "readable_source.new needs the 'read' port")
			end)
		end)
	end)
end
