--- tests/unit/core/network/engine/proxy/test_proxy_override_edges.lua

--- ==============================================================================
--- MODULE: Proxy Override Setting Boundaries
--- DESCRIPTION:
--- Each way the override declaration can be damaged, the canonical value stored
--- for each mode, and the exact titles, texts and log lines the edit row shows,
--- for a modal dialog and for one that answers later.
--- ==============================================================================

local helpers = require("tests.helpers")
local Override = require("core.network.engine.proxy_override")

local KEY = "network.proxy_override"
local RELAY = "http://proxy.corp.example:3128"

--- @param changes table|nil Fields to replace; the string "absent" removes one.
--- @return table
local function declaration(changes)
	local value = { schema_version = 1, storage_key = KEY, default = "", direct = "direct" }
	for key, change in pairs(changes or {}) do
		if change == "absent" then value[key] = nil else value[key] = change end
	end
	return value
end

--- Ports that record every call in order; translations are the key in brackets.
--- @param options table { stored, readable, writable, typed, later, opened }
--- @return table ports, table events
local function ports(options)
	local events = {}
	local function add(...) events[#events + 1] = table.concat({ ... }, "|") end
	return {
		get = function(key) add("get", key); return options.stored, options.readable end,
		set = function(key, value) add("set", key, value); return options.writable end,
		prompt = function(title, text, initial, on_answer)
			add("prompt", title, text, initial)
			events.answer = on_answer
			if not options.later then events.answered = on_answer(options.typed) end
			return options.opened
		end,
		error = function(title, text) add("error", title, text) end,
		info = function(title, text) add("info", title, text) end,
		t = function(key) return "[" .. key .. "]" end,
		log = function(level, message, ...) add("log", level, string.format(message, ...)) end,
	}, events
end

local GET = "get|network.proxy_override"
local PROMPT = "prompt|[proxy_override.title]|[proxy_override.prompt]|"
local ERROR = "error|[proxy_override.title]|"

--- @param events table
--- @param expected table
local function saw(events, expected)
	local lines = {}
	for index, line in ipairs(events) do lines[index] = line end
	helpers.assert_eq(lines, expected)
end

helpers.describe("proxy override: declaration", function()
	helpers.it("publishes what it declares", function()
		local setting = assert(Override.new(declaration()))
		helpers.assert_eq({ setting.storage_key, setting.default, setting.direct }, { KEY, "", "direct" })
	end)

	helpers.it("refuses each damaged field with the declaration's own reason", function()
		local cases = { { schema_version = 2 }, { storage_key = "absent" }, { storage_key = 1 }, { storage_key = "network" },
			{ storage_key = "Network.proxy" }, { storage_key = "xN.proxy" }, { storage_key = "1network.proxy" }, { storage_key = "network.proxy!" },
			{ storage_key = "network.1proxy" }, { default = "direct" }, { default = "absent" }, { direct = "absent" }, { direct = 1 }, { direct = "" },
			{ direct = "Direct" }, { direct = "direct1" }, { direct = "1direct" } }
		for index, change in ipairs(cases) do
			local setting, reason = Override.new(declaration(change))
			helpers.assert_eq({ setting == nil, reason }, { true, "proxy-override-declaration-invalid" }, "case " .. index)
		end
		helpers.assert_eq(select(2, Override.new(7)), "proxy-override-declaration-invalid")
	end)
end)

helpers.describe("proxy override: values", function()
	helpers.it("classifies a value and gives the form it is stored under", function()
		local setting = assert(Override.new(declaration()))
		for _, case in ipairs({ { nil, { mode = "automatic" }, "" }, { " \t", { mode = "automatic" }, "" },
			{ " DIRECT ", { mode = "direct" }, "direct" }, { " " .. RELAY, { mode = "relay", relay = RELAY }, RELAY } }) do
			helpers.assert_eq({ setting.parse(case[1]) }, { case[2] })
			helpers.assert_eq({ setting.normalize(case[1]) }, { case[3] })
		end
		for _, value in ipairs({ 5, false, "proxy", "http://proxy" }) do
			helpers.assert_eq({ setting.parse(value) }, { nil, "proxy-override-invalid" })
			helpers.assert_eq({ setting.normalize(value) }, { nil, "proxy-override-invalid" })
		end
	end)

	helpers.it("does not read the route plan's own word as a relay when the token is another", function()
		local setting = assert(Override.new(declaration({ direct = "none" })))
		helpers.assert_eq({ setting.parse("direct") }, { nil, "proxy-override-invalid" })
		helpers.assert_eq(setting.normalize("None"), "none")
	end)
end)

helpers.describe("proxy override: edit row", function()
	local setting = assert(Override.new(declaration()))

	helpers.it("does not open a dialog over a store it cannot read", function()
		local active, events = ports({ readable = false, typed = "direct", writable = true, opened = true })
		helpers.assert_eq(Override.edit(setting, active), false)
		saw(events, { GET, "log|error|Proxy override not saved: the settings store refused the read.",
			ERROR .. "[proxy_override.not_saved]" })
	end)

	helpers.it("stores each mode and says what downloads now do", function()
		for _, case in ipairs({ { "", "", "automatic" }, { "Direct", "direct", "direct" }, { RELAY, RELAY, "relay" } }) do
			local active, events = ports({ stored = "direct", readable = true, typed = case[1], writable = true, opened = false })
			helpers.assert_eq(Override.edit(setting, active), true)
			helpers.assert_eq(events.answered, true)
			saw(events, { GET, PROMPT .. "direct", "set|" .. KEY .. "|" .. case[2], "log|info|Proxy override saved: " .. case[3] .. ".",
				"info|[proxy_override.title]|[proxy_override.saved_" .. case[3] .. "]" })
		end
	end)

	helpers.it("starts from the default when the stored value is not text", function()
		local active, events = ports({ stored = 12, opened = true })
		helpers.assert_eq(Override.edit(setting, active), false, "a cancelled modal dialog saved nothing")
		helpers.assert_eq(events.answered, false)
		saw(events, { GET, PROMPT })
	end)

	helpers.it("refuses an invalid answer without writing it", function()
		local active, events = ports({ typed = "proxy", writable = true, opened = true })
		helpers.assert_eq(Override.edit(setting, active), false)
		saw(events, { GET, PROMPT, "log|warn|Proxy override refused: the typed value is not a relay URL, direct or empty.",
			ERROR .. "[proxy_override.invalid]" })
	end)

	helpers.it("reports a refused write, and one the store does not confirm", function()
		for _, writable in ipairs({ false, "queued" }) do
			local active, events = ports({ typed = "direct", writable = writable, opened = true })
			helpers.assert_eq(Override.edit(setting, active), false)
			saw(events, { GET, PROMPT, "set|" .. KEY .. "|direct",
				"log|error|Proxy override not saved: the settings store refused the write.", ERROR .. "[proxy_override.not_saved]" })
		end
	end)

	helpers.it("answers whether a dialog that replies later opened, then stores its reply", function()
		local active, events = ports({ later = true, writable = true, opened = true })
		helpers.assert_eq(Override.edit(setting, active), true)
		saw(events, { GET, PROMPT })
		helpers.assert_eq(events.answer("direct"), true)
		helpers.assert_eq(events[3], "set|" .. KEY .. "|direct")
		for _, opened in ipairs({ false, "pending" }) do
			helpers.assert_eq(Override.edit(setting, (ports({ later = true, opened = opened }))), false)
		end
	end)
end)
