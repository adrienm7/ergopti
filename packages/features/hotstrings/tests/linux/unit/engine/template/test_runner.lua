--- tests/unit/hotstrings/engine/template/test_runner.lua

--- ==============================================================================
--- MODULE: Hotstring Template Runner (Linux)
--- DESCRIPTION:
--- The worked examples of the template feature end to end through the real
--- matcher, the real shared template engine and the real runner, against a fake
--- operating system (tests/support/template_fakes.lua): the trigger is typed
--- into the matcher, the matched result is fired, and the transactions the fake
--- sink received are replayed onto a model of the screen.
--- Also pins every refusal (trigger left, nothing typed, one warning, one
--- notice), the secure-field gate, the single-use counters and cancellation.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fakes = require("tests.support.template_fakes")

local Matcher = require("hotstrings.engine.matcher")
local Paths = require("core.fs.engine.paths")
local Runner = require("hotstrings.engine.template.runner")
local TemplateEntry = require("hotstrings.engine.template.entry")

local TRIGGER = "@t"
local DESTINATION = { tag = "destination" }
-- Wednesday 2026-12-02 09:07:05, local time.
local CLOCK = {
	time = function() return 1796202425 end,
	date = function() return { year = 2026, month = 12, day = 2, hour = 9, min = 7, sec = 5 } end,
}

--- A counters file path that does not exist yet.
--- @return string path
local function fresh_counters_path()
	local path = os.tmpname()
	os.remove(path)
	return path
end

--- Replays the transactions onto a model of the screen.
--- @param events table What the fake sink received.
--- @param typed string What the application held before the first transaction.
--- @return string screen Text with `[chord]` and `<left n>` markers where keys were pressed.
local function screen_of(events, typed)
	local screen = typed
	for _, event in ipairs(events) do
		if event[1] == "inject" then
			screen = screen:sub(1, #screen - event[2])
			for _, atom in ipairs(event[3]) do
				if atom.text then screen = screen .. atom.text
				elseif atom.paste then screen = screen .. "<paste " .. atom.paste .. ">"
				elseif atom.chord then screen = screen .. "[" .. atom.chord.key .. "]"
				elseif atom.left then screen = screen .. "<left " .. atom.left .. ">"
				elseif atom.terminator then screen = screen .. atom.terminator end
			end
		end
	end
	return screen
end

--- Types a trigger into the real matcher and returns the result that fired.
--- @param output string Template output.
--- @return table result The matcher result, carrying the compiled template.
--- @param more table|nil { alternatives, pick } of an entry with several results.
local function fired(output, more)
	local engine = TemplateEntry.shared_engine(Paths.shared, require("core.fs.engine.file_head").read)
	more = more or {}
	local admitted, refusal = TemplateEntry.admit(engine,
		{ template = true, output = output, alternatives = more.alternatives, pick = more.pick },
		{ os = "linux", executor = true })
	helpers.assert_true(admitted ~= nil, "the example must compile: " .. tostring(refusal and refusal.reason))
	local matcher = Matcher.new()
	matcher:load_mappings({ { trigger = TRIGGER, replacement = output, has_key_tokens = true,
		template = admitted.template, auto_expand = true } })
	local result
	for character in TRIGGER:gmatch(".") do
		result = matcher:on_char(character, { is_terminator = false }) or result
	end
	helpers.assert_not_nil(result, "the trigger must fire")
	return result
end

--- Fires a template with the fake system.
--- @param output string Template output.
--- @param options table|nil { sources, sink, counters_path, destination, deadline_ms, now_ms }.
--- @return table outcome
--- @return table events
--- @return table calls Provider sources read.
--- @return table notices Notices shown.
--- @return table timers
local function fire(output, options)
	options = options or {}
	local sources, calls = Fakes.sources(options.sources)
	local sink, events, timers = Fakes.sink(options.sink)
	local notices = {}
	local destination = DESTINATION
	if options.destination ~= nil then destination = options.destination or nil end
	if options.no_destination then destination = nil end
	local outcome = Runner.fire(options.matched or fired(output), destination, {
		sink = sink, provider_sources = sources, clock = CLOCK, counters_path = options.counters_path or fresh_counters_path(),
		uuid = function() return "123e4567-e89b-42d3-a456-426614174000" end,
		random = function(low) return low end,
		secure_random = function(low) return low end,
		language = function() return "fr" end,
		notify = function(text) notices[#notices + 1] = text end,
		deadline_ms = options.deadline_ms or 1500,
		now_ms = options.now_ms or function() return 0 end,
	})
	return outcome, events, calls, notices, timers
end

--- Captures the warnings the runner and the providers log during `body`.
--- @param body function
--- @return table warnings
local function with_warnings(body)
	local Logger = require("core.logger.engine.shim")
	local original, warnings = Logger.warn, {}
	Logger.warn = function(_, format, ...) warnings[#warnings + 1] = string.format(format, ...) end
	local ok, failure = pcall(body)
	Logger.warn = original
	if not ok then error(failure, 0) end
	return warnings
end

helpers.describe("template runner: the worked examples end to end (hotstring-templates)", function()
	helpers.it("types a sheet link from a pasted ID (hotstring-templates)", function()
		local _, events = fire("https://docs.google.com/spreadsheets/d/{clipboard|trim}/", {
			sources = { clipboard = { read_checked = function() return true, "  1AbC_dEf-9\n" end } } })
		helpers.assert_eq(screen_of(events, TRIGGER), "https://docs.google.com/spreadsheets/d/1AbC_dEf-9/")
		helpers.assert_eq(events[1][2], #TRIGGER, "the trigger is erased by the one transaction")
	end)

	helpers.it("extracts the sheet ID from a pasted full URL with between (hotstring-templates)", function()
		local _, events = fire("https://docs.google.com/spreadsheets/d/{clipboard|trim|between:/d/,/|or_raw}/")
		helpers.assert_eq(screen_of(events, TRIGGER), "https://docs.google.com/spreadsheets/d/1AbC_dEf-9/")
	end)

	helpers.it("types today's date (hotstring-templates)", function()
		local _, events = fire("{date:YYYY-MM-DD}")
		helpers.assert_eq(screen_of(events, TRIGGER), "2026-12-02")
	end)

	helpers.it("types a text then selects, cuts and pastes it back (hotstring-templates)", function()
		local _, events = fire("bonjour, ça va{key:ctrl+a}{key:ctrl+x}{key:ctrl+v}")
		helpers.assert_eq(screen_of(events, TRIGGER), "bonjour, ça va[ctrl+a][ctrl+x][ctrl+v]")
		helpers.assert_eq(#events, 1, "text and chords are one transaction")
	end)

	helpers.it("types the host of the browser address (hotstring-templates)", function()
		local _, events = fire("{url|between://,/}")
		helpers.assert_eq(screen_of(events, TRIGGER), "example.org")
	end)

	helpers.it("types a greeting from the clipboard and leaves the caret before the mark (hotstring-templates)", function()
		local _, events = fire("Hello {clipboard|trim|title}{cursor}!", {
			sources = { clipboard = { read_checked = function() return true, "  ada lovelace " end } } })
		helpers.assert_eq(screen_of(events, TRIGGER), "Hello Ada Lovelace!<left 1>")
	end)

	helpers.it("reads the window, the user and the personal information (hotstring-templates)", function()
		local _, events = fire("{app}|{title}|{user}|{host}|{locale}|{lang}|{battery}|{pi:first_name}|{file:notes/greeting.txt}")
		helpers.assert_eq(screen_of(events, TRIGGER),
			"org.example.Editor|notes.txt - Editor|ada|workstation|fr-FR|fr|87|value of first_name|hello from a file")
	end)

	helpers.it("types the selection and a generated id (hotstring-templates)", function()
		local _, events = fire("{selection|upper} {uuid} {random:5-9}")
		helpers.assert_eq(screen_of(events, TRIGGER), "SELECTED WORDS 123e4567-e89b-42d3-a456-426614174000 5")
	end)
end)

helpers.describe("template runner: several results, languages and passwords (hotstring-templates)", function()
	helpers.it("types one of several results, never the same twice, and draws again after a refusal (hotstring-templates)", function()
		local matched = fired("one", { alternatives = { "two {clipboard}", "three" }, pick = "random" })
		local clip = "ready"
		local function typed()
			local outcome, events = fire(nil, { matched = matched,
				sources = { clipboard = { read_checked = function() return true, clip end } } })
			return screen_of(events, TRIGGER), outcome
		end
		-- The random source answers its lower bound: the first result that is not the last.
		helpers.assert_eq(typed(), "one")
		clip = ""
		local _, refused = typed()
		helpers.assert_eq(refused.reason, "empty_value", "the drawn result is refused as any template")
		clip = "ready"
		helpers.assert_eq(typed(), "two ready", "a refused draw was not remembered")
		helpers.assert_eq(typed(), "one")
	end)

	helpers.it("types the date and an amount in the driver language (hotstring-templates)", function()
		local _, events = fire("{date:full}: {clipboard|amount_words}", {
			sources = { clipboard = { read_checked = function() return true, "80,71" end } } })
		helpers.assert_eq(screen_of(events, TRIGGER),
			"mercredi 2 décembre 2026: quatre-vingts euros et soixante et onze centimes")
	end)

	helpers.it("types a password and logs none of it (hotstring-templates)", function()
		local lines, Logger, originals = {}, require("core.logger.engine.shim"), {}
		for _, level in ipairs({ "trace", "done", "debug", "info", "warn", "error" }) do
			originals[level] = Logger[level]
			Logger[level] = function(_, format, ...) lines[#lines + 1] = string.format(format, ...) end
		end
		local _, events = fire("{password:8}")
		for level, original in pairs(originals) do Logger[level] = original end
		local typed = screen_of(events, TRIGGER)
		helpers.assert_eq(#typed, 8, "eight characters")
		helpers.assert_true(#lines > 0, "the run is logged")
		helpers.assert_eq(table.concat(lines, "\n"):find(typed, 1, true), nil, "no log line holds the password")
	end)
end)

helpers.describe("template runner: every refusal leaves the trigger (hotstring-templates)", function()
	local REFUSALS = {
		{ "{url}", { browser_url = function() return nil, "no_browser_url" end }, "no_browser_url" },
		{ "{url}", { browser_url = function() return nil, "permission_missing" end }, "permission_missing" },
		{ "{url}", { browser_url = function() return nil, "not_supported" end }, "provider_unavailable" },
		{ "{clipboard}", { clipboard = { read_checked = function() return false, "", "no tool" end } }, "provider_unavailable" },
		{ "{clipboard}", { clipboard = { read_checked = function() return true, "" end } }, "empty_value" },
		{ "{battery}", { list_directory = function() return {} end }, "provider_unavailable" },
		{ "{pi:first_name}", { personal_field = function() return nil, "unavailable" end }, "provider_unavailable" },
		{ "{file:missing.txt}", {}, "provider_unavailable" },
		{ "{user}", { getenv = function() return nil end }, "provider_unavailable" },
	}
	for _, case in ipairs(REFUSALS) do
		helpers.it("refuses " .. case[1] .. " as " .. case[3] .. " (hotstring-templates)", function()
			local outcome, events, notices
			local warnings = with_warnings(function()
				outcome, events, _, notices = fire(case[1], { sources = case[2] })
			end)
			helpers.assert_eq(outcome.ok, false)
			helpers.assert_eq(outcome.refused, true)
			helpers.assert_eq(outcome.reason, case[3])
			helpers.assert_eq(#events, 0, "nothing is typed and the trigger is not erased")
			helpers.assert_eq(#warnings, 1, "one warning for the refusal")
			helpers.assert_true(warnings[1]:find(case[3], 1, true) ~= nil, "the warning names the reason")
			helpers.assert_eq(#notices, 1, "the driver's notice is shown once")
		end)
	end

	helpers.it("never logs or shows a value read from a source (hotstring-templates)", function()
		local secret = "tok3n-SECRET-value"
		local _, events, _, notices
		local warnings = with_warnings(function()
			_, events, _, notices = fire("{clipboard|regex:^zzz$}", {
				sources = { clipboard = { read_checked = function() return true, secret end } } })
		end)
		helpers.assert_eq(#events, 0)
		for _, line in ipairs(warnings) do helpers.assert_eq(line:find(secret, 1, true), nil, "no value in the log") end
		for _, line in ipairs(notices) do helpers.assert_eq(line:find(secret, 1, true), nil, "no value in the notice") end
	end)

	helpers.it("refuses a link that leaves the personal folder (hotstring-templates)", function()
		local outcome, events = fire("{file:notes/link.txt}", { sources = { realpath = function(path)
			if path == "/config" then return "/config" end
			return "/etc/passwd"
		end } })
		helpers.assert_eq(outcome.reason, "provider_unavailable")
		helpers.assert_eq(#events, 0)
	end)

	helpers.it("cancels the expansion when the prefetch deadline has passed (hotstring-templates)", function()
		local clock = 0
		local outcome, events = fire("{app}{title}", { deadline_ms = 100, now_ms = function() clock = clock + 150; return clock end })
		helpers.assert_eq(outcome.reason, "cancelled")
		helpers.assert_eq(#events, 0)
	end)

	helpers.it("reads its prefetch deadline from the timing registry when none is given (hotstring-templates)", function()
		local deadline = require("core.timing.engine.timings").ms("hotstrings", "template_prefetch_deadline_ms")
		helpers.assert_true(type(deadline) == "number" and deadline > 0, "the registry declares the deadline")
		local sources = Fakes.sources()
		local sink, events = Fakes.sink()
		local outcome = Runner.fire(fired("{user}"), DESTINATION, { sink = sink, provider_sources = sources, clock = CLOCK,
			counters_path = fresh_counters_path() })
		helpers.assert_eq(outcome.ok, true)
		helpers.assert_eq(screen_of(events, TRIGGER), "ada")
	end)

	helpers.it("calls no provider and types nothing in a secure field (hotstring-templates)", function()
		local outcome, events, calls = fire("{clipboard}{url}", { no_destination = true })
		helpers.assert_eq(outcome.reason, "secure_field")
		helpers.assert_eq(#calls, 0, "the gate comes before any provider")
		helpers.assert_eq(#events, 0)
	end)

	helpers.it("reports an output that fails and names no value (hotstring-templates)", function()
		local outcome = fire("abc", { sink = { inject = function() return { ok = false, error = "refused" } end } })
		helpers.assert_eq(outcome.ok, false)
		helpers.assert_eq(outcome.error, "refused")
	end)
end)

helpers.describe("template runner: counters and waits (hotstring-templates)", function()
	helpers.it("takes the next counter value and persists it only after the output (hotstring-templates)", function()
		local path = fresh_counters_path()
		local _, first = fire("INV-{date:YYYY}-{counter:invoice|pad:4}", { counters_path = path })
		helpers.assert_eq(screen_of(first, TRIGGER), "INV-2026-0001")
		local _, second = fire("INV-{date:YYYY}-{counter:invoice|pad:4}", { counters_path = path })
		helpers.assert_eq(screen_of(second, TRIGGER), "INV-2026-0002")
		os.remove(path)
	end)

	helpers.it("does not consume a number when the expansion is refused or its output fails (hotstring-templates)", function()
		local path = fresh_counters_path()
		with_warnings(function() fire("{counter:n}{clipboard}", { counters_path = path,
			sources = { clipboard = { read_checked = function() return true, "" end } } }) end)
		fire("{counter:n}", { counters_path = path, sink = { inject = function() return { ok = false, error = "x" } end } })
		local _, events = fire("{counter:n}", { counters_path = path })
		helpers.assert_eq(screen_of(events, TRIGGER), "1", "the counter still starts at one")
		os.remove(path)
	end)

	helpers.it("refuses a counter whose file cannot be trusted instead of restarting at one (hotstring-templates)", function()
		local path = fresh_counters_path()
		local handle = assert(io.open(path, "wb"))
		handle:write("not json")
		handle:close()
		local outcome, events
		with_warnings(function() outcome, events = fire("{counter:n}", { counters_path = path }) end)
		helpers.assert_eq(outcome.reason, "counter_unavailable")
		helpers.assert_eq(#events, 0)
		os.remove(path)
	end)

	helpers.it("reads and writes the counters file in the macOS and Windows layout (hotstring-templates)", function()
		local path = fresh_counters_path()
		local handle = assert(io.open(path, "wb"))
		handle:write('{"counters":{"invoice":11},"version":1}\n')
		handle:close()
		local _, events = fire("{counter:invoice}", { counters_path = path })
		helpers.assert_eq(screen_of(events, TRIGGER), "12", "the shared layout's value is continued")
		handle = assert(io.open(path, "rb"))
		local written = require("core.text.engine.json").decode(handle:read("*a"))
		handle:close()
		helpers.assert_eq(written.version, 1)
		helpers.assert_eq(written.counters.invoice, 12)
		helpers.assert_eq(written.invoice, nil, "no flat name at the top level")
		os.remove(path)
	end)

	helpers.it("refuses a flat counters object instead of reading it (hotstring-templates)", function()
		local path = fresh_counters_path()
		local handle = assert(io.open(path, "wb"))
		handle:write('{"n":3}\n')
		handle:close()
		local outcome, events
		with_warnings(function() outcome, events = fire("{counter:n}", { counters_path = path }) end)
		helpers.assert_eq(outcome.reason, "counter_unavailable")
		helpers.assert_eq(#events, 0)
		os.remove(path)
	end)

	helpers.it("commits a counter only once the last operation after a wait ran (hotstring-templates)", function()
		local path = fresh_counters_path()
		local outcome, events, _, _, timers = fire("{counter:n}{wait:250}x", { counters_path = path })
		helpers.assert_eq(outcome.ok, true)
		helpers.assert_eq(#timers, 1)
		helpers.assert_eq(timers[1].ms, 250)
		local handle = io.open(path, "rb")
		helpers.assert_eq(handle, nil, "nothing is persisted while the template is waiting")
		timers[1].fn()
		helpers.assert_eq(screen_of(events, TRIGGER), "1x")
		handle = assert(io.open(path, "rb"))
		helpers.assert_true(handle:read("*a"):find('"n":1', 1, true) ~= nil, "persisted after the last operation")
		handle:close()
		os.remove(path)
	end)

	helpers.it("cancels a pending template when a newer one starts or the daemon stops (hotstring-templates)", function()
		local _, events, _, _, timers = fire("a{wait:100}b")
		Runner.cancel_all()
		timers[1].fn()
		helpers.assert_eq(screen_of(events, TRIGGER), "a", "the rest of the cancelled template is never typed")
		local _, older, _, _, older_timers = fire("c{wait:100}d")
		fire("e")
		older_timers[1].fn()
		helpers.assert_eq(screen_of(older, TRIGGER), "c", "a newer expansion supersedes the waiting one")
	end)

	helpers.it("runs the side operations in order (hotstring-templates)", function()
		local _, events = fire("a{notify:hi}b{beep}{open:https://example.org/x}{workflow:wf_9}c")
		local names = {}
		for _, event in ipairs(events) do names[#names + 1] = event[1] end
		helpers.assert_eq(table.concat(names, ","), "inject,notify,inject,beep,open,workflow,inject")
		helpers.assert_eq(events[5][2], "https://example.org/x")
		helpers.assert_eq(events[6][2], "wf_9")
	end)

	helpers.it("the matcher keeps a template out of cascades and carries it on the result (hotstring-templates)", function()
		local result = fired("x{clipboard}")
		helpers.assert_not_nil(result.template)
		helpers.assert_eq(result.has_key_tokens, true, "the caret is no longer where the matcher left it")
	end)
end)
