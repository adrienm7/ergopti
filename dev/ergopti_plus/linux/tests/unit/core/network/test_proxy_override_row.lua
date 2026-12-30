--- tests/unit/core/network/test_proxy_override_row.lua

--- ==============================================================================
--- MODULE: Proxy Override Menu Row
--- DESCRIPTION:
--- Drives the Debug row over the shipped declaration with scripted dialogs and
--- settings receipts: what the dialog shows, what is stored, what the user is
--- told, and what never happens when a step refuses.
--- ==============================================================================

local helpers = require("tests.helpers")
local Setting = require("core.network.engine.proxy_policy").override_setting()

local eq = helpers.assert_eq
local MODULE = "core.network.proxy_override"
local KEY = "network.proxy_override"

--- Runs the row once over a scripted world.
--- @param world table { stored, unreadable, answer, cancel, unopened, refuse_commit, setting_reason }.
--- @return any saved The row's answer.
--- @return table trace { events = ordered calls, logs = ordered levels and tags }.
--- @return function|nil answer The dialog's pending callback.
local function run(world)
	local trace, pending = { events = {}, logs = {} }, nil
	local function record(...) trace.events[#trace.events + 1] = { ... } end
	local receipt = {}
	local doubles = {
		["menu.ui.builder.dialogs"] = {
			prompt_text_async = function(title, text, initial, on_answer)
				record("prompt", title, text, initial)
				pending = on_answer
				if world.answer ~= nil then on_answer(world.answer) end
				if world.cancel then on_answer(nil) end
				return not world.unopened
			end,
			show_error = function(text, title) record("error", title, text) end,
			show_info = function(title, text) record("info", title, text) end,
		},
		["core.i18n.engine.i18n"] = { get = function(key) return "<" .. key .. ">" end },
		["core.logger.engine.shim"] = setmetatable({}, { __index = function(_, level)
			return function(tag, format, ...)
				trace.logs[#trace.logs + 1] = { level, tag, string.format(format, ...) }
			end
		end }),
		["core.fs.adapters.storage"] = {
			capture_string_edit = function(key)
				record("capture", key)
				if world.unreadable then return nil end
				return world.stored, receipt
			end,
			commit_string_edit = function(given, value)
				record("commit", rawequal(given, receipt), value)
				return not world.refuse_commit
			end,
		},
		["core.network.engine.proxy_policy"] = { override_setting = function()
			if world.setting_reason then return nil, world.setting_reason end
			return Setting
		end },
	}
	local names = {}
	for name in pairs(doubles) do names[#names + 1] = name end
	local restore = helpers.keep_loaded(names)
	for name, double in pairs(doubles) do package.loaded[name] = double end
	local ok, saved = pcall(function() return helpers.fresh_module(MODULE).run() end)
	restore()
	if not ok then error(saved, 0) end
	return saved, trace, pending
end

--- The dialog's own title and prompt, as the row translates them.
local TITLE = "<proxy_override.title>"

--- The events every opened dialog starts with.
--- @param initial string Text the dialog shows.
--- @param ... table Later events.
--- @return table events
local function opened(initial, ...)
	return { { "capture", KEY }, { "prompt", TITLE, "<proxy_override.prompt>", initial }, ... }
end

helpers.describe("proxy override row", function()
	helpers.it("stores the canonical answer under the receipt it read and says what downloads now do", function()
		for _, case in ipairs({
			{ "http://relay.test:3128", "http://relay.test:3128", "relay" }, { " Direct ", "direct", "direct" }, { "", "", "automatic" },
		}) do
			local saved, trace = run({ stored = "direct", answer = case[1] })
			eq(saved, true)
			eq(trace.events, opened("direct", { "commit", true, case[2] },
				{ "info", TITLE, "<proxy_override.saved_" .. case[3] .. ">" }))
			eq(#trace.logs, 1)
			eq(trace.logs[1][1], "info")
			eq(trace.logs[1][2], MODULE)
			assert(trace.logs[1][3]:find(case[3], 1, true), "the log names the mode")
			eq(trace.logs[1][3]:find("relay.test", 1, true), nil, "a relay may carry credentials")
		end
	end)
	helpers.it("stays open until the user answers, then saves", function()
		local saved, trace, answer = run({ stored = "" })
		eq(saved, true, "an open dialog answers later")
		eq(trace.events, opened(""))
		eq(answer("direct"), true)
		eq(trace.events, opened("", { "commit", true, "direct" }, { "info", TITLE, "<proxy_override.saved_direct>" }))
	end)
	helpers.it("saves nothing when the dialog is cancelled or cannot open", function()
		for _, world in ipairs({ { stored = "", cancel = true }, { stored = "", unopened = true } }) do
			local saved, trace = run(world)
			eq(saved, false)
			eq(trace.events, opened(""))
		end
	end)
	helpers.it("shows a value the row cannot display as empty", function()
		local _, trace = run({ stored = 7 })
		eq(trace.events, opened(""))
	end)
	helpers.it("tells the user which step refused", function()
		local saved, trace = run({ stored = "", answer = "not a relay" })
		eq(saved, false)
		eq(trace.events, opened("", { "error", TITLE, "<proxy_override.invalid>" }))
		saved, trace = run({ stored = "", answer = "direct", refuse_commit = true })
		eq(saved, false)
		eq(trace.events, opened("", { "commit", true, "direct" }, { "error", TITLE, "<proxy_override.not_saved>" }))
		saved, trace = run({ unreadable = true })
		eq(saved, false)
		eq(trace.events, { { "capture", KEY }, { "error", TITLE, "<proxy_override.not_saved>" } })
	end)
	helpers.it("opens no dialog without the declaration and reports why", function()
		local saved, trace = run({ setting_reason = "declaration refusal" })
		eq(saved, false)
		eq(trace.events, {})
		eq(#trace.logs, 1)
		eq(trace.logs[1][1], "error")
		eq(trace.logs[1][2], MODULE)
		assert(trace.logs[1][3]:find("declaration refusal", 1, true), "the report names the refusal")
	end)
end)
