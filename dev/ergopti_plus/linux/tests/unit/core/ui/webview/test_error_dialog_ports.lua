--- tests/unit/core/ui/webview/test_error_dialog_ports.lua

--- ==============================================================================
--- MODULE: Error Window Core Ports (Linux)
--- DESCRIPTION:
--- The report's identity, the Debug switch, the GitHub report that gives up
--- whenever its owner changed, and the page's first message, with every host
--- dependency under control.
--- ==============================================================================

local helpers = require("tests.helpers")

local CORE = "core.ui.engine.error_dialog_core"

--- Loads a fresh core over stubbed modules, runs the case, then restores.
--- @param stubs table Module name -> double.
--- @param case function case(core)
local function with_core(stubs, case)
	local names = { CORE }
	for name in pairs(stubs) do names[#names + 1] = name end
	local saved = {}
	for _, name in ipairs(names) do saved[name] = package.loaded[name] end
	package.loaded[CORE] = nil
	for name, double in pairs(stubs) do package.loaded[name] = double end
	local ok, err = pcall(function() case(require(CORE)) end)
	for _, name in ipairs(names) do package.loaded[name] = saved[name] end
	if not ok then error(err, 0) end
end

local function message_of(fn, ...)
	local ok, err = pcall(fn, ...)
	helpers.assert_eq(ok, false, "must raise")
	return (tostring(err):gsub("^.-:%d+: ", ""))
end

local function recording_logger()
	local lines = {}
	local logger = {}
	for _, level in ipairs({ "start", "success", "error", "debug" }) do
		logger[level] = function(tag, template, ...)
			lines[#lines + 1] = level .. " " .. tag .. " " .. string.format(template, ...)
		end
	end
	return logger, lines
end

local Core = require(CORE)

helpers.describe("error window policy and switch", function()
	helpers.it("names why the policy cannot be read", function()
		local message = message_of(Core.load_policy, "/nonexistent/error_policy.json")
		helpers.assert_true(message:find("^the error policy cannot be read: /nonexistent/error_policy%.json") ~= nil, message)
	end)

	helpers.it("closes the policy file it read", function()
		local open, closed = io.open, 0
		local Paths = require("core.fs.engine.paths")
		local path = Paths.shared("diagnostics/data/error_policy.json")
		io.open = function(name, mode)
			local handle = assert(open(name, mode))
			if name ~= path then return handle end
			return { read = function(_, what) return handle:read(what) end,
				close = function() closed = closed + 1; return handle:close() end }
		end
		local ok, policy = pcall(Core.load_policy, path)
		io.open = open
		helpers.assert_true(ok, tostring(policy))
		helpers.assert_eq(closed, 1)
	end)

	helpers.it("loads the shared policy on the driver's behalf", function()
		local logger, lines = recording_logger()
		local adopted
		helpers.assert_eq(Core.init_shared(logger, "host", false, function(policy) adopted = policy; return true end), true)
		local Paths = require("core.fs.engine.paths")
		helpers.assert_eq(adopted, Core.load_policy(Paths.shared("diagnostics/data/error_policy.json")))
		helpers.assert_eq(lines, { "start host Initialising the error window…", "success host Error window ready (enabled)." })
		helpers.assert_eq(Core.init_shared(logger, "host", true, function() error("never") end), false)
	end)

	helpers.it("names a feature without a boolean default", function()
		local storage = { get = function() return nil end }
		helpers.assert_eq(message_of(Core.stored_enabled, storage, function() return "yes" end, "a.b"),
			"the features manifest declares no boolean default for a.b")
	end)

	helpers.it("ends a saved change and only a saved one", function()
		local logger, lines = recording_logger()
		local retired, asked = 0, nil
		local function retire() retired = retired + 1 end
		local answer = false
		local function persist(value) asked = value; return answer end
		helpers.assert_eq(Core.set_enabled(logger, "host", false, persist, retire), false)
		helpers.assert_eq({ retired, #lines, asked }, { 0, 0, false })
		answer = true
		helpers.assert_eq(Core.set_enabled(logger, "host", false, persist, retire), true)
		helpers.assert_eq(retired, 1)
		helpers.assert_eq(Core.set_enabled(logger, "host", true, persist, retire), true)
		helpers.assert_eq(retired, 1, "a window stays scheduled when the switch is on")
		helpers.assert_eq(lines, { "debug host Error window disabled.", "debug host Error window enabled." })
		helpers.assert_eq(Core.enabled_changed(logger, "host", false, retire), true)
		helpers.assert_eq(retired, 2)
	end)
end)

helpers.describe("error window report identity", function()
	local function compose(sections, generated)
		local seen, out = {}, nil
		with_core({ ["diagnostics.engine.reports.error_report"] = {
			compose = function(err, identity)
				seen.err, seen.identity = err, identity
				return { text = "T" }
			end,
		} }, function(core)
			local ok, result = pcall(core.compose, { kind = "error", module = "m", message = "x", time = "t", extra = 1 },
				{ generated_at = generated, sections = sections }, "drv")
			out = ok and result or (tostring(result):gsub("^.-:%d+: ", ""))
		end)
		return seen, out
	end

	helpers.it("hands over what the snapshot knows", function()
		local seen, out = compose({ versions = { ergopti_version = 3, commit = "c1" }, system = { os = "O" },
			issues = { warn_count = "4", err_count = 2, recent = { "r", 7 } },
			paths = { errors_today = "/e", other = "/o" } }, 12)
		helpers.assert_eq(seen.identity, { version = "3", commit = "c1", os = "O", driver = "drv",
			generated_utc = "12", warn_count = 4, err_count = 2 })
		helpers.assert_eq(seen.err, { kind = "error", module = "m", message = "x", time = "t", recent = { "r", "7" } })
		helpers.assert_eq(out, { report = { text = "T" }, paths = { errors_today = "/e", other = "/o" },
			open_id = "errors_today", log_path = "/e" })
	end)

	helpers.it("states what is unknown", function()
		local seen = compose({ paths = { errors_today = "/e" } }, "now")
		helpers.assert_eq(seen.identity, { version = "unknown", commit = "", os = "unknown", driver = "drv",
			generated_utc = "now", warn_count = 0, err_count = 0 })
		helpers.assert_eq(seen.err.recent, {})
	end)

	helpers.it("refuses a snapshot that does not say where the error is logged", function()
		for _, sections in ipairs({ {}, { paths = {} }, { paths = { errors_today = "" } }, { paths = { errors_today = 4 } } }) do
			local _, out = compose(sections, "now")
			helpers.assert_eq(out, "the file this error is logged in is unknown")
		end
	end)
end)

--- A report world: every dependency recorded, ownership switchable.
local function report_world()
	local w = { calls = {}, completed = {}, errors = {}, is_current = true, idle = true, generation = 1 }
	w.module = {}
	w.fields = { snapshot = { "snapshot" }, paths = { "paths" },
		documents = { schema = { share_policy = { notice_key = "notice.key" } } } }
	w.scope = { idle = function() return w.idle end, generation = function() return w.generation end }
	w.current = function() return w.is_current end
	w.complete = function(...) w.completed[#w.completed + 1] = { n = select("#", ...), ... } end
	w.ports = {
		module = w.module, log = "tag",
		logger = { error = function(tag, template, ...)
			w.errors[#w.errors + 1] = tag .. " " .. string.format(template, ...)
			if w.on_error then w.on_error() end
		end },
		build = function(record)
			w.calls[#w.calls + 1] = { "build", record }
			if w.on_build then w.on_build() end
			return w.fields
		end,
		context = function(fields)
			helpers.assert_true(fields == w.fields)
			return { "context" }
		end,
	}
	w.stubs = {
		["diagnostics.engine.healthcheck.share"] = { document = function(snapshot, schema, notice)
			w.calls[#w.calls + 1] = { "document", snapshot, schema, notice }
			if w.on_document then w.on_document() end
			return { text = "shared text", fields = { "shared fields" } }
		end },
		["core.i18n.engine.i18n"] = { get = function(key) return "notice for " .. key end },
		["diagnostics.ui.healthcheck.report"] = { perform = function(action, paths, documents, context, overrides, snapshot, owner)
			w.performed = { action = action, paths = paths, documents = documents, context = context,
				overrides = overrides, snapshot = snapshot, owner = owner }
			return { "request" }
		end },
	}
	return w
end

local function with_report(case)
	local w = report_world()
	local saved = package.loaded["diagnostics.ui.error_dialog"]
	package.loaded["diagnostics.ui.error_dialog"] = w.module
	local ok, err = pcall(with_core, w.stubs, function(core)
		case(w, function(record) return core.report(w.ports, record, w.complete, w.current, w.scope) end, core)
	end)
	package.loaded["diagnostics.ui.error_dialog"] = saved
	if not ok then error(err, 0) end
end

local RECORD = { kind = "error", module = "mod", message = "msg", time = "t" }

helpers.describe("error window report", function()
	helpers.it("performs the report action with the shared document", function()
		with_report(function(w, report)
			helpers.assert_eq(report(RECORD), { "request" })
			helpers.assert_eq(w.calls, { { "build", RECORD },
				{ "document", w.fields.snapshot, w.fields.documents.schema, "notice for notice.key" } })
			local p = w.performed
			helpers.assert_eq(p.action, { action = "report", text = "shared text", fields = { "shared fields" } })
			helpers.assert_true(p.paths == w.fields.paths and p.documents == w.fields.documents
				and p.snapshot == w.fields.snapshot)
			helpers.assert_eq(p.context, { "context" })
			helpers.assert_nil(p.overrides)
			helpers.assert_eq(p.owner.current(), true)
			p.owner.complete({ ok = true })
			p.owner.complete({ ok = false, missing = true })
			p.owner.complete({ ok = 1, missing = 1 })
			helpers.assert_eq(w.completed, { { n = 2, true, false }, { n = 2, false, true }, { n = 2, false, false } })
			w.is_current = false
			helpers.assert_eq(p.owner.current(), false)
			p.owner.complete({ ok = true })
			helpers.assert_eq(#w.completed, 3, "a stale owner is told nothing")
		end)
	end)

	local losses = {
		action = function(w) w.is_current = false end,
		truthy_action = function(w) w.is_current = 1 end,
		generation = function(w) w.generation = 2 end,
		busy_scope = function(w) w.idle = false end,
		replaced_module = function() package.loaded["diagnostics.ui.error_dialog"] = {} end,
	}

	helpers.it("does nothing for a stale owner", function()
		for name, lose in pairs(losses) do
			-- The generation is captured at the call, so it can only change later.
			if name ~= "generation" then
				with_report(function(w, report)
					lose(w)
					helpers.assert_nil(report(RECORD), name)
					helpers.assert_eq(#w.calls, 0, name)
					helpers.assert_eq(#w.completed, 0, name)
				end)
			end
		end
	end)

	helpers.it("gives up when the owner changes while building or sharing", function()
		for name, lose in pairs(losses) do
			with_report(function(w, report)
				w.on_build = function() lose(w) end
				helpers.assert_nil(report(RECORD), name)
				helpers.assert_eq(#w.calls, 1, name .. ": nothing is shared")
				helpers.assert_nil(w.performed)
				helpers.assert_eq(#w.completed, 0)
			end)
			with_report(function(w, report)
				w.on_document = function() lose(w) end
				helpers.assert_nil(report(RECORD), name)
				helpers.assert_nil(w.performed, name)
				helpers.assert_eq(#w.completed, 0)
			end)
		end
	end)

end)

helpers.describe("error window report failures", function()
	helpers.it("reports a build failure once, to a current owner only", function()
		with_report(function(w, report)
			w.on_build = function() error("broken", 0) end
			helpers.assert_nil(report(RECORD))
			helpers.assert_eq(w.errors, { "tag The report of 'mod' could not be built: broken." })
			helpers.assert_eq(w.completed, { { n = 1, false } })
			helpers.assert_nil(w.performed)
		end)
		with_report(function(w, report)
			w.on_build = function() error("broken", 0) end
			helpers.assert_nil(report(nil))
			helpers.assert_eq(w.errors, { "tag The report of 'nil' could not be built: broken." })
		end)
		with_report(function(w, report)
			w.on_build = function() w.is_current = false; error("broken", 0) end
			helpers.assert_nil(report(RECORD))
			helpers.assert_eq({ #w.errors, #w.completed }, { 0, 0 })
		end)
		with_report(function(w, report)
			w.on_build = function() error("broken", 0) end
			w.on_error = function() w.is_current = false end
			helpers.assert_nil(report(RECORD))
			helpers.assert_eq({ #w.errors, #w.completed }, { 1, 0 })
		end)
	end)

	helpers.it("needs its owner and completion", function()
		with_report(function(w, _, core)
			for _, pair in ipairs({ { nil, w.current }, { "f", w.current }, { w.complete, nil }, { w.complete, "f" } }) do
				helpers.assert_eq(message_of(core.report, w.ports, RECORD, pair[1], pair[2], w.scope),
					"Error reporting needs its current owner and completion")
			end
			helpers.assert_eq(#w.calls, 0)
		end)
	end)
end)

helpers.describe("error window page message", function()
	helpers.it("redacts under the given rules and shows the share document", function()
		local rules, context, documents = {}, {}, { schema = { share_policy = { notice_key = "k" } } }
		local session = { record = RECORD, report = { text = "report" }, log_path = "/p", snapshot = {}, documents = documents }
		local seen
		with_core({
			["diagnostics.engine.reports.redact"] = { apply = function(text, r, c)
				helpers.assert_true(r == rules and c == context)
				return "~" .. text
			end },
			["diagnostics.engine.healthcheck.share"] = { document = function(snapshot, schema, notice)
				seen = { snapshot, schema, notice }
				return { text = "exact share" }
			end },
			["core.i18n.engine.i18n"] = { get = function(key) return "notice " .. key end },
		}, function(core)
			helpers.assert_eq(core.page_message(session, 2, rules, context), { type = "init", kind = "error",
				module = "~mod", message = "~msg", log_path = "~/p", text = "exact share", more = 2 })
		end)
		helpers.assert_true(seen[1] == session.snapshot and seen[2] == documents.schema)
		helpers.assert_eq(seen[3], "notice k")
	end)
end)
