--- _shared/tests/lua/diagnostics/healthcheck_report/sentences_behaviour_contract.lua

--- ==============================================================================
--- TEST: Diagnostics action runner, exact sentences and reentrancy
--- DESCRIPTION:
--- Each refusal and log sentence word for word, and what a port that calls
--- back into the runner may not disturb.
--- ==============================================================================

local Runner = require("diagnostics.engine.healthcheck.report")
local Share = require("diagnostics.engine.healthcheck.share")

-- Set by the entry point below, before any case is registered.
local helpers, DOCUMENTS, make_snapshot, with_i18n, harness, sentence, ends_with

--- Asserts fn raises exactly message; located says the error blames this file's
--- caller rather than the module (error level).
local function raises_exactly(fn, message, located)
	local err = tostring(helpers.assert_throws(fn, message))
	helpers.assert_eq(err:sub(-#message), message)
	if located then helpers.assert_contains(err, "_behaviour_contract.lua:", "the error blames the caller") end
end

--- A copy of the shipped documents whose bug form names no report field.
local function without_report_field()
	local json = require("core.text.engine.json")
	local templates = json.decode(json.encode(DOCUMENTS.templates))
	templates.templates.bug.report_field = nil
	return { schema = DOCUMENTS.schema, templates = templates, repository = DOCUMENTS.repository,
		redaction = DOCUMENTS.redaction }
end

--- Registers cases of "diagnostics runner: exact sentences".
local function port_sentence_cases()
	helpers.it("names each missing port and owner part word for word", function()
		local good = { logger = {}, log = "l", effects_with = print, reveal_outcome = print, module_current = print,
			url_effects = {}, perform_requires_loaded_owner = false }
		for key, message in pairs({ logger = "a diagnostics runner needs a logger and a log namespace",
			module_current = "a diagnostics runner needs the port module_current",
			url_effects = "a diagnostics runner needs url_effects and perform_requires_loaded_owner" }) do
			local ports = {}
			for k, v in pairs(good) do ports[k] = v end
			ports[key] = nil
			raises_exactly(function() Runner.new(ports) end, message)
		end
		raises_exactly(function() harness().runner.perform({}, {}, {}, {}, nil, nil, {}) end,
			"Diagnostics action needs its current owner and completion")
		for _, identity in ipairs({ {}, { home = "" } }) do
			raises_exactly(function() Runner.redaction_context(identity, false) end,
				"the home folder is unknown, so nothing could be redacted", true)
		end
		local record = harness()
		raises_exactly(function() record.runner.report_field_run("x", "t", print) end,
			"a field report issue needs its evidence line")
		raises_exactly(function()
			record.runner.report_field_run("check=field_report verdict=ok request=a", 1, print)
		end, "a field report issue needs its report and snapshot")
	end)
end

--- Registers cases of "diagnostics runner: exact sentences".
local function logged_sentence_cases()
	helpers.it("logs the start, the missing file and each failure word for word", function()
		local record = harness({ effects = { exists = function() return false end } })
		record.perform({ action = "open_path", id = "log_today" }, { log_today = "/f" })
		helpers.assert_eq(record.log[1], { "start", "tag", "Diagnostics action 'open_path'…" })
		helpers.assert_eq(record.log[2][3], "Diagnostics action 'open_path': the file does not exist yet.")
		record = harness()
		record.perform({ action = "open_path", id = "log_today" }, {})
		helpers.assert_contains(sentence(record), "Diagnostics action 'open_path' failed: ")
		ends_with(sentence(record), "the path log_today is unknown")
		record = harness({ effects = { exists = function() return false end } })
		record.perform({ action = "open_path", id = "logs_dir" }, { logs_dir = "/p" })
		ends_with(sentence(record), "/p does not exist")
		record = harness({ effects = { open_url = function(_, done) done("junk") end } })
		record.perform({ action = "suggest_feature", url = "u" })
		ends_with(sentence(record), "failed: invalid launcher receipt")
		record = harness({ effects = { open_url = function(_, done) done({ ok = true }); error("late", 0) end } })
		record.perform({ action = "suggest_feature", url = "u" })
		helpers.assert_eq(sentence(record), "The completed launcher port failed: late")
		with_i18n(function()
			local snapshot = make_snapshot()
			local text = Share.document(snapshot, DOCUMENTS.schema, "").text
			local function run(action, options, paths)
				local r = harness(options)
				r.perform(action, paths, snapshot)
				return sentence(r)
			end
			ends_with(run({ action = "save", text = text }, nil, {}), "the diagnostics folder is unknown")
			ends_with(run({ action = "copy", text = "old" }), "Diagnostic sharing preview is stale or invalid")
			ends_with(run({ action = "copy", text = text }, { effects = { copy = function() return false end } }),
				"the clipboard refused the report")
			ends_with(run({ action = "copy", text = text, day_log = true }),
				"the day log is saved with the report, never copied")
			local r = harness()
			r.runner.report_field_run("check=field_report verdict=ok request=a", "t",
				function() return snapshot, without_report_field(), {} end)
			ends_with(sentence(r, 1):match("^[^\n]*"), "the bug template names no report field")
			helpers.assert_eq(r.calls[1][1], "notify")
		end)
	end)

	helpers.it("fails a report whose bug form names no report field", function()
		with_i18n(function()
			local record, snapshot = harness(), make_snapshot()
			local text = Share.document(snapshot, DOCUMENTS.schema, "").text
			record.runner.perform({ action = "report", text = text }, { diagnostics_dir = "/d" }, without_report_field(),
				{}, nil, snapshot, record.owner)
			record.launches[1].done({ ok = true })
			helpers.assert_eq(record.results, { { ok = false } })
			helpers.assert_eq(#record.launches, 1)
			ends_with(sentence(record), "the bug template names no report field")
		end)
	end)
end

--- Registers the "diagnostics runner: exact sentences" cases.
local function describe_exact_sentences()
	helpers.describe("diagnostics runner: exact sentences", function()
		port_sentence_cases()
		logged_sentence_cases()
	end)
end

--- Registers the "diagnostics runner: reentrancy" cases.
local function describe_reentrancy()
	helpers.describe("diagnostics runner: reentrancy", function()
		local function two_step(effects, body)
			with_i18n(function()
				local record, snapshot = harness({ effects = effects }), make_snapshot()
				local text = Share.document(snapshot, DOCUMENTS.schema, "").text
				local request = record.perform({ action = "report", text = text }, nil, snapshot)
				body(record, request)
			end)
		end

		helpers.it("ignores a repeated reveal receipt while the form is opening", function()
			two_step(nil, function(record)
				record.launches[1].done({ ok = true })
				record.launches[1].done({ ok = true })
				helpers.assert_eq(#record.launches, 2)
			end)
		end)

		helpers.it("keeps the successor child, not an inline launcher's handle", function()
			local cancelled = {}
			two_step({ reveal = function(_, done)
				done({ ok = true })
				return { cancel = function() cancelled[#cancelled + 1] = "reveal" end }
			end }, function(record, request)
				helpers.assert_eq(cancelled, { "reveal" })
				request.cancel()
				helpers.assert_eq(record.cancelled, { "open_url" })
				helpers.assert_eq(cancelled, { "reveal" })
			end)
		end)

		helpers.it("accepts an inline launcher handle that cannot be cancelled", function()
			two_step({ reveal = function(_, done) done({ ok = true }); return {} end }, function(record)
				record.launches[1].done({ ok = true })
				helpers.assert_eq(#record.results, 1)
				helpers.assert_eq(record.results[1].ok, true)
			end)
		end)

		helpers.it("completes once even when the completion raises", function()
			local record, completions = harness(), 0
			record.runner.perform({ action = "suggest_feature", url = "u" }, {}, DOCUMENTS, {}, nil, nil,
				{ current = function() return true end, complete = function() completions = completions + 1; error("x") end })
			record.launches[1].done({ ok = true })
			helpers.assert_eq(completions, 1)
		end)
	end)
end

--- Registers the "diagnostics runner: Debug menu slots" cases.
local function describe_menu_slots()
	helpers.describe("diagnostics runner: Debug menu slots", function()
		local function collect() return make_snapshot(), DOCUMENTS end

		helpers.it("returns the running request, also through menu_request", function()
			with_i18n(function()
				local record = harness()
				record.runner.suggest_feature(collect).cancel()
				helpers.assert_eq(record.cancelled, { "open_url" })
				local own = { cancel = function() end }
				helpers.assert_true(record.runner.menu_request("field_report", nil, nil, function() return own end) == own)
			end)
		end)

		helpers.it("does not complete a request superseded by its own failure notice", function()
			with_i18n(function()
				local record, first = nil, {}
				record = harness({ effects = { notify = function()
					record.runner.suggest_feature(collect)
				end } })
				record.runner.suggest_feature(collect, nil, function(ok) first[#first + 1] = ok end)
				record.launches[1].done({ ok = false })
				helpers.assert_eq(first, {})
				helpers.assert_eq(#record.launches, 2)
			end)
		end)

		helpers.it("keeps the newer request when the older one is superseded while starting", function()
			with_i18n(function()
				local record = harness()
				local cancelled, started = {}, 0
				record.effects.open_url = function()
					started = started + 1
					local mine = started
					if mine == 1 then record.runner.suggest_feature(collect) end
					return { cancel = function() cancelled[#cancelled + 1] = mine end }
				end
				record.runner.suggest_feature(collect)
				record.runner.suggest_feature(collect)
				helpers.assert_eq(cancelled, { 1, 2 })
			end)
		end)
	end)
end

return function(contract_helpers, fixture)
	helpers = contract_helpers
	DOCUMENTS = fixture.DOCUMENTS
	make_snapshot = fixture.make_snapshot
	with_i18n = fixture.with_i18n
	harness = fixture.harness
	sentence = fixture.sentence
	ends_with = fixture.ends_with
	describe_exact_sentences()
	describe_reentrancy()
	describe_menu_slots()
end
