--- tests/unit/ai/engine/settings/choices/test_agent_config_outcomes.lua

--- ==============================================================================
--- MODULE: AI Agent Configuration Outcomes (Linux)
--- DESCRIPTION:
--- Every agent.json rule at its boundary, the loading of the shared file, and the
--- local time context of a System 2 request.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.ai.agent_outcome_world")
local Json = require("core.text.engine.json")

local SOURCE = (function()
	local file = assert(io.open(require("core.fs.engine.paths").shared("ai/data/agent.json"), "rb"))
	local text = assert(file:read("*a"))
	assert(file:close())
	return text
end)()

local function it(name, body)
	helpers.it(name, function() World.with(body) end)
end

--- Parses the shipped file after one change.
local function parse(agent, change)
	local config = assert(Json.decode(SOURCE))
	change(config)
	return agent.parse_config(Json.encode(config))
end

local function holder(config, path)
	local node = config
	for index = 1, #path - 1 do node = node[path[index]] end
	return node, path[#path]
end

local RANGES = {
	{ { "system1", "pause_ms" }, 0, 60000 }, { { "system1", "min_chars" }, 1, 10000, true },
	{ { "system1", "max_tokens" }, 1, 100000, true }, { { "system1", "threshold" }, 0, 1 },
	{ { "system2", "max_actions" }, 1, 100, true }, { { "system2", "max_tokens" }, 1, 100000, true },
	{ { "learning", "step" }, 0, 1 }, { { "default_duration_minutes" }, 1, 100000 },
	{ { "max_tools" }, 0, 1000, true },
}
local DAMAGE = {
	{ { "intents" }, "none" }, { { "intents" }, {} }, { { "default_models" }, "x" },
	{ { "system1" }, false }, { { "system1", "prompt" }, "" }, { { "system1", "prompt" }, 4 },
	{ { "system1", "jev" }, "x" }, { { "system1", "jev", "question_id" }, 3 },
	{ { "system1", "jev", "instructions" }, "" }, { { "system1", "jev", "instructions" }, 3 },
	{ { "system1", "jev", "criteria" }, "x" }, { { "system1", "jev", "criteria", "mail" }, "" },
	{ { "system1", "jev", "criteria", "mail" }, 3 }, { { "intents", 2 }, "" }, { { "intents", 2 }, 7 },
	{ { "system2" }, false }, { { "system2", "prompt" }, "" }, { { "system2", "prompt" }, 4 },
	{ { "system2", "tag" }, "" }, { { "system2", "tag" }, 4 }, { { "system2", "user_prefix" }, 4 },
	{ { "actions" }, 1 }, { { "source_kinds" }, 1 }, { { "learning" }, 1 }, { { "ics" }, 1 },
	{ { "actions", "reminder" }, 1 }, { { "actions", "mail" }, 1 }, { { "actions", "shortcut" }, 1 },
	{ { "actions", "other" }, 1 }, { { "actions", "mail", "body" }, 1 },
	{ { "actions", "mail", "body", "required" }, "yes" }, { { "actions", "mail", "body", "max" }, -1 },
	{ { "actions", "mail", "body", "max" }, 1.5 }, { { "actions", "mail", "to", "max" }, "3" },
	{ { "actions", "calendar", "start" }, 1 }, { { "actions", "calendar", "start", "type" }, "tool" },
	{ { "actions", "calendar", "start", "required" }, nil },
	{ { "actions", "reminder" }, nil }, { { "actions", "mail" }, nil }, { { "actions", "shortcut" }, nil },
	{ { "source_kinds", "selection" }, nil }, { { "source_kinds", "typing" }, "" },
	{ { "source_kinds", "command" }, 5 },
	{ { "ics", "prodid" }, "" }, { { "ics", "prodid" }, 2 },
}

helpers.describe("agent.json rules", function()
	it("accepts the shipped file", function(agent)
		local config, reason = agent.parse_config(SOURCE)
		helpers.assert_eq(config.system2.tag, "ACTIONS:")
		helpers.assert_nil(reason)
	end)

	it("refuses text that is not a JSON object", function(agent)
		for _, text in ipairs({ "{", "5", "" }) do
			local config, reason = agent.parse_config(text)
			helpers.assert_nil(config)
			helpers.assert_eq(reason, "agent.json is missing or not JSON")
		end
		helpers.assert_nil(agent.parse_config(nil))
	end)

	for _, range in ipairs(RANGES) do
		local path, low, high, whole = range[1], range[2], range[3], range[4]
		it("bounds " .. table.concat(path, "."), function(agent)
			for _, case in ipairs({ { low, true }, { high, true }, { low - 1, false }, { high + 1, false },
				{ tostring(low), false }, { (low + high) / 2 + (whole and 0.25 or 0), not whole } }) do
				local value = case[1]
				if whole and case[2] then value = math.floor(value) end
				local config, reason = parse(agent, function(document)
					local node, key = holder(document, path)
					node[key] = value
				end)
				helpers.assert_eq(config ~= nil, case[2], tostring(value) .. " " .. tostring(reason))
			end
		end)
	end

	it("bounds the learning thresholds by each other", function(agent)
		local function thresholds(low, high)
			return parse(agent, function(config)
				config.learning.min_threshold, config.learning.max_threshold = low, high
			end) ~= nil
		end
		helpers.assert_eq(thresholds(0, 1), true)
		helpers.assert_eq(thresholds(1, 1), true)
		helpers.assert_eq(thresholds(0.5, 0.5), true)
		helpers.assert_eq(thresholds(0.6, 0.5), false)
		helpers.assert_eq(thresholds(-0.1, 0.5), false)
		helpers.assert_eq(thresholds(0.5, 1.1), false)
	end)

	for index, case in ipairs(DAMAGE) do
		it("refuses damage " .. index .. " at " .. table.concat(case[1], "."), function(agent)
			local config, reason = parse(agent, function(document)
				local node, key = holder(document, case[1])
				node[key] = case[2]
			end)
			helpers.assert_nil(config)
			helpers.assert_type(reason, "string")
		end)
	end

	it("refuses an empty intent even when a criterion is written for it", function(agent)
		helpers.assert_nil(parse(agent, function(config)
			config.intents[#config.intents + 1] = ""
			config.system1.jev.criteria[""] = "nothing"
		end))
	end)

	it("admits the optional shapes a schema may take", function(agent)
		helpers.assert_true(parse(agent, function(config)
			config.actions.mail.body.max = 0
			config.actions.mail.body.required = false
			config.actions.calendar.start.max = nil
			config.system2.user_prefix = ""
		end) ~= nil)
	end)
end)

helpers.describe("agent.json rules (2)", function()
	it("reads the shared file once and reports an unusable one", function(agent, world)
		local paths, reads, status = {}, 0, "absent"
		package.loaded["core.fs.engine.paths"] = { shared = function(rel) paths[#paths + 1] = rel; return "/shared/" .. rel end }
		package.loaded["core.text.engine.toml_codec.writer"] = { read_classified = function(path)
			reads = reads + 1
			world.read_path = path
			return SOURCE, status
		end }
		helpers.assert_nil(agent.config())
		helpers.assert_eq(#world.errors, 1)
		status = "ok"
		local config = agent.config()
		helpers.assert_eq(config.system2.tag, "ACTIONS:")
		helpers.assert_eq(world.read_path, "/shared/ai/data/agent.json")
		helpers.assert_true(agent.config() == config)
		helpers.assert_eq(reads, 2)
		agent._reset_for_test()
		helpers.assert_true(agent.config() ~= config)
	end)

	it("is unavailable without a shared directory", function(agent, world)
		package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
		package.loaded["core.text.engine.toml_codec.writer"] = { read_classified = function() return SOURCE, "ok" end }
		helpers.assert_nil(agent.config())
		helpers.assert_eq(#world.errors, 1)
	end)
end)

--- Runs a body over a scripted time zone: environment, files and readlink.
local function zone_world(options, body)
	World.with(function(agent)
		local getenv, open = os.getenv, io.open
		local seen = { opened = {}, commands = {}, closed = 0 }
		package.loaded["core.process.adapters.shell_runner"] = { exec_line = function(command)
			seen.commands[#seen.commands + 1] = command
			return options.link
		end }
		os.getenv = function(name)
			if name == "TZ" then return options.tz end
			return getenv(name)
		end
		io.open = function(path, mode)
			if path ~= "/etc/timezone" then return open(path, mode) end
			seen.opened[#seen.opened + 1] = mode
			if options.file == nil then return nil end
			return { read = function(_, format) seen.format = format; return options.file end,
				close = function() seen.closed = seen.closed + 1 end }
		end
		local ok, err = pcall(body, agent.timezone(), seen)
		os.getenv, io.open = getenv, open
		if not ok then error(err, 0) end
	end)
end

local CASES = {
	{ "a TZ zone name", { tz = "Europe/Paris" }, "Europe/Paris" },
	{ "a TZ with a colon prefix", { tz = ":America/Argentina/Salta" }, "America/Argentina/Salta" },
	{ "a TZ naming the zoneinfo file", { tz = ":/usr/share/zoneinfo/Asia/Tokyo" }, "Asia/Tokyo" },
	{ "a signed TZ zone", { tz = "Etc/GMT+3" }, "Etc/GMT+3" },
	{ "UTC", { tz = "UTC" }, "UTC" },
	{ "an abbreviation in TZ, falling back to the file", { tz = "CET", file = "Europe/Oslo" }, "Europe/Oslo" },
	{ "a POSIX rule in TZ, falling back to the file", { tz = "CET-1CEST,M3.5.0", file = "Europe/Oslo" }, "Europe/Oslo" },
	{ "the timezone file", { file = "Europe/Rome" }, "Europe/Rome" },
	{ "an unusable file, falling back to the link",
		{ file = "CET", link = "/usr/share/zoneinfo/Europe/Madrid" }, "Europe/Madrid" },
	{ "the localtime link", { link = "/usr/share/zoneinfo/Europe/Lisbon" }, "Europe/Lisbon" },
	{ "a link outside zoneinfo", { link = "/etc/localtime" }, nil },
	{ "an unanswered link", {}, nil },
}

helpers.describe("agent local time", function()
	for _, case in ipairs(CASES) do
		helpers.it("names the zone from " .. case[1], function()
			zone_world(case[2], function(zone) helpers.assert_eq(zone, case[3]) end)
		end)
	end

	helpers.it("reads one line, closes the file and runs the trusted readlink", function()
		zone_world({ file = "Europe/Rome" }, function(_, seen)
			helpers.assert_eq(seen.opened, { "r" })
			helpers.assert_eq(seen.format, "*l")
			helpers.assert_eq(seen.closed, 1)
			helpers.assert_eq(#seen.commands, 0)
		end)
		zone_world({}, function(_, seen)
			local readlink = require("core.process.engine.system_commands").path("readlink")
			helpers.assert_eq(seen.commands, { readlink .. " -f /etc/localtime 2>/dev/null" })
		end)
	end)

	it("states the local minute and the English weekday", function(agent)
		local stamp = os.time({ year = 2024, month = 3, day = 3, hour = 9, min = 5, sec = 30 })
		helpers.assert_eq(agent.time_context(stamp), { now = "2024-03-03T09:05", weekday = "Sunday" })
		local days = { "Monday", "Tuesday", "Wednesday", "Thursday", "Friday", "Saturday" }
		for offset, name in ipairs(days) do
			local at = os.time({ year = 2024, month = 3, day = 3 + offset, hour = 12 })
			helpers.assert_eq(agent.time_context(at).weekday, name)
		end
		local before = os.date("%Y-%m-%dT%H:%M")
		local now = agent.time_context().now
		helpers.assert_true(now == before or now == os.date("%Y-%m-%dT%H:%M"))
	end)
end)
