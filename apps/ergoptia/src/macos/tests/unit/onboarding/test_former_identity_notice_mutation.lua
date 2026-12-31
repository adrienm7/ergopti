--- tests/unit/onboarding/test_former_identity_notice_mutation.lua

--- ==============================================================================
--- MODULE: Former Identity Notice, Exact Behaviour
--- DESCRIPTION:
--- Pins the order (flag cleared, then shown), the arguments, the answers and
--- the log line of each of the three one-time notices, and the production
--- ports' wiring to storage, notifications, i18n and the app path.
--- ==============================================================================

local helpers = require("tests.helpers")
local Log = require("tests.support.onboarding.mutation_log")

local TAG = "onboarding.former_identity_notice"
local MODULES = { "core.logger.engine.logger", "onboarding.engine.former_identity_notice",
	"core.fs.adapters.storage", "core.ui.engine.notifications", "core.i18n.engine.i18n",
	"onboarding.adapters.accessibility_permission" }

--- Runs a case against a fresh notice module over recording deps.
--- @param fn function Receives the module and the harness.
local function with_notice(fn)
	helpers.with_fresh_modules(MODULES, function()
		local logger, lines = Log.new()
		package.loaded["core.logger.engine.logger"] = logger
		local Notice = require("onboarding.engine.former_identity_notice")
		local h = { lines = lines, settings = {}, calls = {}, result = { true } }
		h.deps = {
			get = function(key) return h.settings[key] end,
			clear = function(key) h.calls[#h.calls + 1] = { "clear", key }; h.settings[key] = nil end,
			notify = function(...)
				h.calls[#h.calls + 1] = { "notify", select("#", ...), ... }
				if h.raise then error(h.raise, 0) end
				return table.unpack(h.result)
			end,
			text = function(key) return "text:" .. key end,
			format = function(key, a, b, c) return table.concat({ key, a, b, c }, "|") end,
			bundle_path = function() return h.path end,
		}
		fn(Notice, h)
	end)
end

local FLAGGED = {
	{ run = "run", key = "SETTING_KEY", text = "text:startup.former_identity_regrant", subject = "renamed app" },
	{ run = "run_engine_rename", key = "ENGINE_RENAME_KEY", text = "text:startup.engine_renamed_regrant",
		subject = "renamed engine" },
}

--- The two notices a stored flag raises.
local function flagged_notices()
for _, case in ipairs(FLAGGED) do
	helpers.it(case.run .. " clears the flag before showing an info notice", function()
		with_notice(function(Notice, h)
			h.settings[Notice[case.key]] = true
			helpers.assert_eq(Notice[case.run](h.deps), true)
			helpers.assert_eq(h.calls, { { "clear", Notice[case.key] }, { "notify", 3, case.text, nil, "info" } })
			helpers.assert_eq(h.lines,
				{ "info|" .. TAG .. "|The " .. case.subject .. "'s permission notice was shown once." })
		end)
	end)

	helpers.it(case.run .. " ignores any flag but true", function()
		with_notice(function(Notice, h)
			for _, flag in ipairs({ "true", 1, false }) do
				h.settings[Notice[case.key]] = flag
				helpers.assert_eq(Notice[case.run](h.deps), false)
			end
			helpers.assert_eq(h.calls, {})
			helpers.assert_eq(h.lines, {})
		end)
	end)

	helpers.it(case.run .. " logs why the notice was not shown", function()
		local prefix = "error|" .. TAG .. "|The " .. case.subject .. "'s permission notice could not be shown: "
		for _, failure in ipairs({
			{ result = { false, "refused" }, reason = "refused" },
			{ result = { "yes", "odd answer" }, reason = "odd answer" },
			{ raise = "boom", reason = "boom" },
		}) do
			with_notice(function(Notice, h)
				h.settings[Notice[case.key]] = true
				h.result, h.raise = failure.result or h.result, failure.raise
				helpers.assert_eq(Notice[case.run](h.deps), false)
				helpers.assert_eq(h.lines, { prefix .. failure.reason .. "." })
			end)
		end
	end)
end
end


--- The warning of a refused rename.
local function rename_failure_notices()
helpers.it("a refused rename names the path, the new name and the reason as a warning", function()
	with_notice(function(Notice, h)
		local Identifiers = require("core.text._generated.identifiers")
		h.settings[Notice.RENAME_FAILURE_KEY] = "read only"
		h.path = "/X/Old.app"
		helpers.assert_eq(Notice.run_rename_failure(h.deps), true)
		local message = "startup.former_bundle_rename_failed|/X/Old.app|" .. Identifiers.app.bundle .. "|read only"
		helpers.assert_eq(h.calls, { { "clear", Notice.RENAME_FAILURE_KEY },
			{ "notify", 3, message, nil, "warning" } })
		helpers.assert_eq(h.lines, {
			"error|" .. TAG .. "|The app kept its former name /X/Old.app: read only.",
			"info|" .. TAG .. "|The rename failure notice was shown once.",
		})
	end)
end)

helpers.it("falls back to the former bundle name when the path is unreadable", function()
	with_notice(function(Notice, h)
		local Identifiers = require("core.text._generated.identifiers")
		h.settings[Notice.RENAME_FAILURE_KEY] = "denied"
		Notice.run_rename_failure(h.deps)
		helpers.assert_eq(h.lines[1], "error|" .. TAG .. "|The app kept its former name "
			.. Identifiers.macos_former.bundle .. ": denied.")
	end)
end)

helpers.it("says nothing without a recorded rename failure", function()
	with_notice(function(Notice, h)
		helpers.assert_eq(Notice.run_rename_failure(h.deps), false)
		helpers.assert_eq(h.calls, {})
		helpers.assert_eq(h.lines, {})
	end)
end)

helpers.it("logs a rename failure notice that could not be shown", function()
	for _, failure in ipairs({
		{ result = { false, "refused" }, reason = "refused" },
		{ result = { 1, "odd answer" }, reason = "odd answer" },
		{ raise = "boom", reason = "boom" },
	}) do
		with_notice(function(Notice, h)
			h.settings[Notice.RENAME_FAILURE_KEY] = "denied"
			h.result, h.raise = failure.result or h.result, failure.raise
			helpers.assert_eq(Notice.run_rename_failure(h.deps), false)
			helpers.assert_eq(h.lines[2], "error|" .. TAG .. "|The rename failure notice could not be shown: "
				.. failure.reason .. ".")
			helpers.assert_eq(#h.lines, 2)
		end)
	end
end)
end


helpers.describe("former identity notices: exact trail", function()
	flagged_notices()
	rename_failure_notices()
end)

helpers.describe("former identity notices: production ports", function()
	helpers.it("wires each port to its owner with every argument and answer", function()
		with_notice(function(Notice)
			local calls = {}
			local function record(...) calls[#calls + 1] = { ... } end
			package.loaded["core.fs.adapters.storage"] = {
				get = function(key) record("get", key); return "stored" end,
				delete = function(key) record("delete", key) end,
			}
			package.loaded["core.ui.engine.notifications"] = {
				notify = function(title, body, kind) record("notify", title, body, kind); return false, "muted" end,
			}
			package.loaded["core.i18n.engine.i18n"] = {
				get = function(key) return "got:" .. key end,
				format = function(key, a, b) return key .. "/" .. a .. "/" .. b end,
			}
			package.loaded["onboarding.adapters.accessibility_permission"] = {
				grant_app_path = function() return "/App.app", "detail" end,
			}
			local deps = Notice.production_deps()
			helpers.assert_eq(deps.get("k1"), "stored")
			deps.clear("k2")
			helpers.assert_eq({ deps.notify("t", "b", "warning") }, { false, "muted" })
			helpers.assert_eq(calls, { { "get", "k1" }, { "delete", "k2" }, { "notify", "t", "b", "warning" } })
			helpers.assert_eq(deps.text("a.b"), "got:a.b")
			helpers.assert_eq(deps.format("f", "1", "2"), "f/1/2")
			helpers.assert_eq(table.pack(deps.bundle_path()), { n = 1, "/App.app" })
		end)
	end)
end)
