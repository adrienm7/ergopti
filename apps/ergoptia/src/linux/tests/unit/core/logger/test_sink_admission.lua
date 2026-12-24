--- tests/unit/core/logger/test_sink_admission.lua

--- ==============================================================================
--- MODULE: Logger Sink Privacy Admission And Install
--- DESCRIPTION:
--- The sink writes nothing until it holds an account identity and a readable,
--- well-formed redaction policy. These cases refuse each of them in turn, then
--- check what a successful install wires into the core and what it reports when
--- no file can be opened.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.logger_sink_world")
local Json = require("core.text.engine.json")

--- The shipped policy with one field replaced.
--- @param change function Receives the decoded policy.
--- @return string encoded
local function policy_with(change)
	local rules = Json.decode(World.shipped_policy())
	change(rules)
	return Json.encode(rules)
end

--- Asserts that an install refuses and leaves no trace of a live sink.
--- @param Sink table
--- @param W table
--- @param opts table|nil Install options; the world's folder and identity by default.
--- @param label string
local function refused(Sink, W, opts, label)
	local ok = pcall(Sink.install, W.logger, opts or { log_dir = World.DIR,
		redaction_context = { home = World.HOME, user = World.USER } })
	helpers.assert_true(not ok, label .. ": the install must refuse")
	helpers.assert_eq(#W.opens, 0, label .. ": no file may be opened")
	helpers.assert_eq(#W.logger.sinks, 0, label .. ": no sink may be published")
	helpers.assert_eq(Sink.is_installed(), false, label)
end




-- =================================
-- =================================
-- ======= 1/ Refusals =============
-- =================================
-- =================================

helpers.describe("linux-logger-sink-admission", function()
	local bad_policies = {
		{ "a missing policy file", false },
		{ "a read that raises", "raise" },
		{ "a read that is not text", 42 },
		{ "a policy that is not JSON", "{nope" },
		{ "a policy that is not an object", "3" },
		{ "a numeric home placeholder", policy_with(function(r) r.home_placeholder = 4 end) },
		{ "an empty home placeholder", policy_with(function(r) r.home_placeholder = "" end) },
		{ "an empty account placeholder", policy_with(function(r) r.account_placeholder = "" end) },
		{ "a missing account placeholder", policy_with(function(r) r.account_placeholder = nil end) },
		{ "an empty secret placeholder", policy_with(function(r) r.secret_placeholder = "" end) },
		{ "a zero account name bound", policy_with(function(r) r.min_account_name_length = 0 end) },
		{ "a fractional account name bound", policy_with(function(r) r.min_account_name_length = 2.5 end) },
		{ "a textual account name bound", policy_with(function(r) r.min_account_name_length = "3" end) },
		{ "a zero bearer bound", policy_with(function(r) r.bearer_min_length = 0 end) },
		{ "no token prefixes", policy_with(function(r) r.token_prefixes = nil end) },
		{ "no secret keys", policy_with(function(r) r.secret_keys = nil end) },
		{ "rules the redactor rejects", policy_with(function(r) r.path_name_max_words = nil end) },
	}
	helpers.it("an unusable policy refuses before any output", function()
		for _, case in ipairs(bad_policies) do
			World.run(function(Sink, W)
				W.policy = case[2]
				refused(Sink, W, nil, case[1])
			end)
		end
	end)

	helpers.it("a policy whose descriptor does not close refuses", function()
		for _, receipt in ipairs({ false, "yes" }) do
			World.run(function(Sink, W)
				W.policy_close = receipt
				refused(Sink, W, nil, "close answered " .. tostring(receipt))
			end)
		end
	end)

	helpers.it("an unresolved privacy tree refuses", function()
		World.run(function(Sink, W)
			W.shared_root = ""
			refused(Sink, W, nil, "empty shared root")
		end)
	end)

	helpers.it("an identity without a home or an account name refuses", function()
		for label, context in pairs({
			["empty home"] = { home = "", user = World.USER },
			["numeric home"] = { home = 1, user = World.USER },
			["empty user"] = { home = World.HOME, user = "" },
			["no user"] = { home = World.HOME },
			["not a table"] = "identity",
		}) do
			World.run(function(Sink, W)
				refused(Sink, W, { log_dir = World.DIR, redaction_context = context }, label)
			end)
		end
	end)

	helpers.it("a bound of exactly one is admitted", function()
		World.run(function(Sink, W)
			W.policy = policy_with(function(r) r.min_account_name_length = 1; r.bearer_min_length = 1 end)
			helpers.assert_eq(World.install(Sink, W), true)
		end)
	end)

	helpers.it("the policy is read from the shared tree and its descriptor closed", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			helpers.assert_contains(W.policy_path, "/diagnostics/data/redaction.json")
			helpers.assert_eq(W.policy_closed, true)
		end)
	end)

	helpers.it("without a supplied identity the account's home and name are masked, case as spelled", function()
		World.run(function(Sink, W)
			Sink.install(W.logger, { log_dir = World.DIR })
			W.logger.emit(World.line("at " .. World.HOME .. "/x by " .. World.USER
				.. ", then FIXTUREUSER."), "info")
			local text = W.text(World.MAIN)
			helpers.assert_contains(text, "at ~/x by <user>")
			helpers.assert_contains(text, "FIXTUREUSER", "a differently cased word is not the account name")
		end)
	end)

	helpers.it("a logger that is not the shared core is refused without touching anything", function()
		for label, logger in pairs({
			["nil"] = false,
			["no set_sink"] = { enable_repeat_collapsing = function() end },
			["no collapsing"] = { set_sink = function() end },
		}) do
			World.run(function(Sink, W)
				local durable, reason = Sink.install(logger or nil, { log_dir = World.DIR })
				helpers.assert_eq(durable, false, label)
				helpers.assert_eq(type(reason), "string", label)
				helpers.assert_eq(#W.opens, 0, label)
				helpers.assert_eq(Sink.is_installed(), false, label)
			end)
		end
	end)
end)




-- =================================
-- =================================
-- ======= 2/ Install ==============
-- =================================
-- =================================

helpers.describe("linux-logger-sink-install", function()
	helpers.it("a durable install opens both daily files for appending and arms the core", function()
		World.run(function(Sink, W)
			helpers.assert_eq(World.install(Sink, W), true)
			helpers.assert_eq(W.opens, { { path = World.MAIN, mode = "a" }, { path = World.ERRORS, mode = "a" } })
			helpers.assert_eq(W.logger.armed, 1)
			helpers.assert_eq(type(W.logger.emit), "function")
			helpers.assert_eq(Sink.is_installed(), true)
			helpers.assert_eq(Sink.is_file_sink_active(), true)
			helpers.assert_eq(#W.stderr, 0)
			helpers.assert_eq(W.listed, World.DIR, "the retention sweep runs at install")
			helpers.assert_eq(World.install(Sink, W), true, "a second install is a no-op")
			helpers.assert_eq(W.logger.armed, 1)
			helpers.assert_eq(#W.opens, 2)
		end)
	end)

	helpers.it("without an explicit folder the configured logs folder is used", function()
		World.run(function(Sink, W)
			W.logs_dir = "/configured"
			Sink.install(W.logger, { redaction_context = { home = World.HOME, user = World.USER } })
			helpers.assert_eq(W.opens[1].path, "/configured/Ergoptia_" .. World.DAY .. ".log")
		end)
	end)

	helpers.it("lines carry milliseconds unless a caller already owns the clock face", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			helpers.assert_true(W.logger.timestamp_fn():match("^%d%d%d%d%-%d%d%-%d%d %d%d:%d%d:%d%d:%d%d%d$") ~= nil)
		end)
		World.run(function(Sink, W)
			local custom = function() return "custom" end
			W.logger.timestamp_fn = custom
			World.install(Sink, W)
			helpers.assert_true(W.logger.timestamp_fn == custom)
		end)
	end)

	helpers.it("a main file that will not open leaves stdout only and says so once", function()
		World.run(function(Sink, W)
			W.refuse[World.MAIN] = true
			helpers.assert_eq(World.install(Sink, W), false)
			helpers.assert_eq(Sink.is_installed(), true)
			helpers.assert_eq(Sink.is_file_sink_active(), false)
			helpers.assert_eq(#W.stderr, 1, "one notice: the errors mirror is not reported when main failed too")
			helpers.assert_contains(W.stderr[1], World.DIR)
			local opens = #W.opens
			W.refuse[World.MAIN] = nil
			W.clock = W.clock + 10000
			W.logger.emit(World.line("later", "ERROR"), "error")
			helpers.assert_eq(#W.opens, opens, "a degraded install stays on stdout")
			helpers.assert_eq(W.console, { World.line("later", "ERROR") .. "\n" })
			helpers.assert_eq(World.install(Sink, W), false)
		end)
	end)

	helpers.it("a folder that cannot be created opens nothing", function()
		for _, result in ipairs({ 1, false }) do
			World.run(function(Sink, W)
				W.dir_kind, W.mkdir_result = nil, result
				helpers.assert_eq(World.install(Sink, W), false)
				helpers.assert_eq(#W.opens, 0)
				helpers.assert_eq(Sink.is_file_sink_active(), false)
				helpers.assert_eq(#W.stderr, 1)
			end)
		end
	end)

	helpers.it("an existing folder spawns no process; a missing one is created quoted and silent", function()
		World.run(function(Sink, W)
			World.install(Sink, W)
			helpers.assert_eq(W.probed, World.DIR)
			helpers.assert_eq(#W.commands, 0)
		end)
		for _, case in ipairs({ { "file", true }, { nil, 0 }, { nil, true } }) do
			World.run(function(Sink, W)
				W.dir_kind, W.mkdir_result = case[1], case[2]
				helpers.assert_eq(World.install(Sink, W), true, "mkdir answered " .. tostring(case[2]))
				helpers.assert_eq(W.commands, { helpers.program("mkdir") .. " -p '" .. World.DIR .. "' 2>/dev/null" })
			end)
		end
	end)

	helpers.it("an absent errors file is reported while the main file keeps logging", function()
		World.run(function(Sink, W)
			W.refuse[World.ERRORS] = true
			helpers.assert_eq(World.install(Sink, W), true)
			helpers.assert_eq(#W.stderr, 1)
			helpers.assert_contains(W.stderr[1], World.ERRORS)
			helpers.assert_contains(W.stderr[1], "open refused")
		end)
	end)

	helpers.it("a notice on stderr is redacted", function()
		World.run(function(Sink, W)
			local dir = World.HOME .. "/logs"
			W.refuse[dir .. "/Ergoptia_" .. World.DAY .. ".log"] = true
			Sink.install(W.logger, { log_dir = dir, redaction_context = { home = World.HOME, user = World.USER } })
			helpers.assert_contains(W.stderr[1], "~/logs")
			helpers.assert_eq(W.stderr[1]:find(World.HOME, 1, true), nil)
		end)
	end)
end)
