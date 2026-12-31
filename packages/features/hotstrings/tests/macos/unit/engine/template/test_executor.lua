--- tests/unit/hotstrings/engine/template/test_executor.lua

--- ==============================================================================
--- MODULE: Template Executor (macOS)
--- DESCRIPTION:
--- Drives every operation of the hotstring output templates through the macOS
--- executor with a fake desktop and a fake timer: text, key chords, waits that
--- never block, paste, notify, beep, open, workflow and the caret steps; the
--- secure-field gate, the prefetch deadline, the refusals, the cancellations and
--- the counters that commit only after success. The worked examples of
--- packages/features/hotstrings/docs/hotstring-templates.md run end to end.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local function build(options)
	return Fixture.build(helpers, options)
end

--- The logged text of one level, joined.
local function logged(fixture, level)
	local parts = {}
	for _, line in ipairs(fixture.lines) do
		if line.level == level then parts[#parts + 1] = line.text end
	end
	return table.concat(parts, "\n")
end

helpers.describe("macOS template executor: operations (template-executor)", function()
	helpers.it("types text and a date as one batch (template-executor)", function()
		local fixture = build()
		local outcome = fixture.run("Today is {date:YYYY-MM-DD}.")
		helpers.assert_true(outcome.finished.completed, "the sequence completed")
		helpers.assert_eq(#fixture.batches, 1, "one transaction batch")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]), "text:Today is 2026-12-01.")
		helpers.assert_eq(#fixture.notices, 0, "a success shows no notice")
	end)

	helpers.it("presses the chords of the worked example after the text (template-executor)", function()
		local fixture = build()
		fixture.run("bonjour, ça va{key:ctrl+a}{key:ctrl+x}{key:ctrl+v}")
		helpers.assert_eq(#fixture.batches, 1, "text and chords are one batch")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]),
			"text:bonjour, ça va|chord:ctrl+a|chord:ctrl+x|chord:ctrl+v")
	end)

	helpers.it("resolves mod to Command and names the keys Hammerspoon presses (template-executor)", function()
		local fixture = build()
		fixture.run("{key:mod+shift+left}{enter}{tab}{key:mod+v*2}{key:f5}{key:minus}")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]),
			"chord:shift+cmd+left|key:return|key:tab|chord:cmd+v|chord:cmd+v|key:f5|key:-")
	end)

	helpers.it("types {space} and {type:} text, and pastes {paste:} through the clipboard token (template-executor)", function()
		local fixture = build()
		fixture.run([[a{space}b{type:\{wait:5\}}{paste:long text}]])
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]), "text:a b{wait:5}|paste:long text")
	end)

	helpers.it("presses Left once per user-perceived character after the cursor (template-executor)", function()
		local fixture = build()
		fixture.run("Hello {clipboard|trim|title}{cursor}e\u{301}!")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]),
			"text:Hello Ada Lovelacee\u{301}!|key:left|key:left")
	end)

	helpers.it("a cursor with nothing after it presses nothing (template-executor)", function()
		local fixture = build()
		fixture.run("ab{cursor}")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]), "text:ab")
	end)

	helpers.it("waits on a timer instead of blocking, then continues (template-executor)", function()
		local fixture = build()
		local compiled = fixture.compile("a{wait:250}b{wait:1s}{key:cmd+c}")
		local result
		fixture.executor.resolve(compiled, function(rendered) result = rendered end)
		local execution = fixture.executor.begin(result, { current = function() return true end, finished = function() end })
		execution.emit()
		helpers.assert_eq(#fixture.batches, 1, "only the head is emitted inside the transaction")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]), "text:a")
		execution.settled()
		helpers.assert_eq(#fixture.batches, 1, "nothing else runs before the timers")
		helpers.assert_true(fixture.timer.pending() >= 1, "a timer is pending")
		fixture.timer.run_all()
		helpers.assert_eq(#fixture.batches, 3, "the later batches ran")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[2]), "text:b")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[3]), "chord:cmd+c")
		local sleeps = {}
		for _, delay in ipairs(fixture.timer.delays) do if delay > 0 then sleeps[#sleeps + 1] = delay end end
		helpers.assert_eq(#sleeps, 2)
		helpers.assert_eq(sleeps[1], 0.25, "the waits are the timers' delays")
		helpers.assert_eq(sleeps[2], 1, "a second is a thousand milliseconds")
	end)

	helpers.it("orders a batch after the paste fence of the batch before it (template-executor)", function()
		local fixture = build({ fence = 0.08 })
		fixture.run("{paste:abc}{wait:10}{key:cmd+z}")
		helpers.assert_eq(#fixture.batches, 2)
		local waits = {}
		for _, delay in ipairs(fixture.timer.delays) do if delay > 0 then waits[#waits + 1] = delay end end
		helpers.assert_eq(waits[1], 0.08, "the next step first waits out the paste fence")
		helpers.assert_eq(waits[2], 0.01, "then the wait itself")
	end)

	helpers.it("runs the effect operations in order, off the event tap (template-executor)", function()
		local fixture = build()
		local compiled = fixture.compile("text{notify:Done}{beep}{open:https://example.com/a}{workflow:wf_3f9a}")
		local result
		fixture.executor.resolve(compiled, function(rendered) result = rendered end)
		local execution = fixture.executor.begin(result, { current = function() return true end, finished = function() end })
		execution.emit()
		execution.settled()
		helpers.assert_eq(#fixture.desktop.calls, 0, "no effect runs before the timer turn")
		fixture.timer.run_all()
		helpers.assert_eq(table.concat(fixture.desktop.calls, ","),
			"notify:Done,beep,open:https://example.com/a,workflow:wf_3f9a")
	end)

	helpers.it("stops the sequence with an ERROR naming the failing operation (template-executor)", function()
		local fixture = build({ desktop = { beep = function() return false end } })
		local outcome = fixture.run("a{notify:x}{beep}{notify:y}")
		helpers.assert_eq(outcome.finished.completed, false)
		helpers.assert_eq(outcome.finished.reason, "failed")
		helpers.assert_true(logged(fixture, "error"):find("operation 3 of 4", 1, true) ~= nil, "the index is logged")
		helpers.assert_eq(table.concat(fixture.desktop.calls, ","), "notify:x", "the later effect never ran")
	end)

	helpers.it("a refused chord emission stops the later batches (template-executor)", function()
		local fixture = build({ emit_fails = 2 })
		local outcome = fixture.run("a{wait:5}b{wait:5}c")
		helpers.assert_eq(outcome.finished.completed, false)
		helpers.assert_eq(#fixture.batches, 1, "the third batch never ran")
	end)
end)

helpers.describe("macOS template executor: gate, prefetch and refusals (template-executor)", function()
	helpers.it("never calls a provider in a secure field (template-executor)", function()
		local asked = 0
		local fixture = build({ secure = true, desktop = { clipboard_text = function() asked = asked + 1 return "secret" end } })
		local outcome = fixture.run("{clipboard}")
		helpers.assert_eq(outcome.result.ok, false)
		helpers.assert_eq(outcome.result.reason, "secure_field")
		helpers.assert_eq(asked, 0, "the clipboard was not read")
		helpers.assert_eq(#fixture.batches, 0)
		helpers.assert_eq(table.concat(fixture.notices, "\n"), "[hotstring_template.refusal.secure_field] ",
			"the secure-field refusal is shown, as on Windows and Linux")
	end)

	helpers.it("refuses an empty clipboard and leaves one WARNING with the name only (template-executor)", function()
		local fixture = build({ desktop = { clipboard_text = function() return nil end } })
		local outcome = fixture.run("x{clipboard}")
		helpers.assert_eq(outcome.result.reason, "empty_value")
		helpers.assert_eq(outcome.result.name, "clipboard")
		helpers.assert_eq(#fixture.batches, 0)
		helpers.assert_true(logged(fixture, "warn"):find("empty_value (clipboard)", 1, true) ~= nil)
		-- Issue #113: the refusal was only logged on macOS, so an empty clipboard
		-- looked like a hotstring that does nothing.
		helpers.assert_eq(table.concat(fixture.notices, "\n"), "[hotstring_template.refusal.empty_value] clipboard",
			"one translated notice names the empty variable")
	end)

	helpers.it("refuses with a notice when the prefetch timer cannot be armed (template-executor)", function()
		local fixture = build()
		fixture.timer.after = function() return nil, false end
		local outcome = fixture.run("{url}")
		helpers.assert_eq(outcome.result.reason, "cancelled", "a reason the locales translate")
		helpers.assert_eq(table.concat(fixture.notices, "\n"), "[hotstring_template.refusal.cancelled] ")
	end)

	helpers.it("lets a refused prefetch be canceled without a second answer (template-executor)", function()
		local fixture = build()
		fixture.timer.after = function() return nil, false end
		local answers = 0
		local cancel = fixture.executor.resolve(fixture.compile("{url}"), function() answers = answers + 1 end)
		cancel()
		helpers.assert_eq(answers, 1)
		helpers.assert_eq(#fixture.batches, 0, "nothing is typed")
		helpers.assert_eq(#fixture.notices, 1, "one notice")
	end)

	helpers.it("refuses while another family borrows the clipboard (template-executor)", function()
		local fixture = build({ desktop = { clipboard_holder = function() return "keymap_output" end } })
		local outcome = fixture.run("{clipboard}")
		helpers.assert_eq(outcome.result.reason, "provider_unavailable")
	end)

	helpers.it("never logs a value, only names and lengths (template-executor)", function()
		local secret = "hunter2-SECRET-clipboard"
		local fixture = build({ desktop = { clipboard_text = function() return secret end } })
		fixture.run("{clipboard}{key:cmd+a}")
		for _, line in ipairs(fixture.lines) do
			helpers.assert_true(line.text:find(secret, 1, true) == nil, "a log line leaked a value: " .. line.text)
		end
		helpers.assert_true(logged(fixture, "debug"):find("clipboard: %d+ character"), "the length is logged")
	end)

	helpers.it("maps every provider refusal to its closed reason (template-executor)", function()
		local cases = {
			{ "{url}", { run_osascript = function(_, done) done(false, "", "execution error: (-1743)") return function() end end },
				"permission_missing" },
			{ "{url}", { run_osascript = function(_, done) done(false, "", "execution error: (-1719)\n") return function() end end },
				"no_browser_url" },
			{ "{url}", { run_osascript = function(_, done) done(true, "", "") return function() end end }, "no_browser_url" },
			{ "{url}", { frontmost = function() return { name = "Notes", bundle_id = "com.apple.Notes" } end },
				"no_browser_url" },
			{ "{url}", { frontmost = function() return nil end }, "provider_unavailable" },
			{ "{url}", { run_osascript = function(_, done) done(false, "", "boom (-600)") return function() end end },
				"provider_unavailable" },
			{ "{selection}", { selection_copy = function() return false end }, "provider_unavailable" },
			{ "{battery}", { battery_percent = function() return nil end }, "provider_unavailable" },
			{ "{pi:iban}", { personal_info = function() return nil, "unavailable" end }, "provider_unavailable" },
			{ "{file:notes.txt}", { read_file = function() return nil, "absent" end }, "provider_unavailable" },
			{ "{user}", { user = function() return nil end }, "provider_unavailable" },
		}
		for _, case in ipairs(cases) do
			local fixture = build({ desktop = case[2] })
			local outcome = fixture.run(case[1])
			helpers.assert_eq(outcome.result.ok, false, case[1])
			helpers.assert_eq(outcome.result.reason, case[3], case[1] .. " " .. case[3])
			helpers.assert_eq(#fixture.batches, 0, "nothing was typed")
		end
	end)

	helpers.it("refuses the clipboard history macOS does not keep at load (template-executor)", function()
		local fixture = build()
		local compiled = fixture.engine.compile("{clipboard_history:2}", { os = "macos" })
		helpers.assert_eq(compiled.ok, false)
		helpers.assert_eq(compiled.reason, "unavailable_on_os")
	end)

	helpers.it("gives up at the one prefetch deadline when a value never arrives (template-executor)", function()
		local cancelled = false
		local fixture = build({ desktop = { run_osascript = function() return function() cancelled = true end end } })
		local outcome = fixture.run("{url}")
		helpers.assert_eq(outcome.result.reason, "provider_unavailable")
		helpers.assert_eq(outcome.result.name, "url")
		helpers.assert_true(cancelled, "the AppleScript child was stopped")
		helpers.assert_true(logged(fixture, "warn"):find("deadline", 1, true) ~= nil)
	end)

	helpers.it("ignores an answer that arrives after the deadline (template-executor)", function()
		local late
		local fixture = build({ desktop = { run_osascript = function(_, done) late = done return function() end end } })
		local outcome = fixture.run("{url}")
		helpers.assert_eq(outcome.result.ok, false)
		late(true, "https://late.example/", "")
		helpers.assert_eq(#fixture.batches, 0, "the late value typed nothing")
	end)

	helpers.it("canceling the prefetch calls nobody back (template-executor)", function()
		local fixture = build()
		local called = false
		local cancel = fixture.executor.resolve(fixture.compile("{selection}"), function() called = true end)
		cancel()
		fixture.timer.run_all()
		helpers.assert_eq(called, false)
	end)

	helpers.it("answers an immediate template inside the call and a deferred one on a timer (template-executor)", function()
		local fixture = build()
		local immediate, deferred = false, false
		fixture.executor.resolve(fixture.compile("{clipboard}"), function() immediate = true end)
		helpers.assert_true(immediate, "the clipboard answers at once")
		fixture.executor.resolve(fixture.compile("{selection}"), function() deferred = true end)
		helpers.assert_eq(deferred, false, "the selection waits for a timer turn")
		fixture.timer.run_all()
		helpers.assert_true(deferred)
		helpers.assert_eq(fixture.executor.is_deferred(fixture.compile("{clipboard}{date}")), false)
		helpers.assert_eq(fixture.executor.is_deferred(fixture.compile("{title}")), true)
		helpers.assert_eq(fixture.executor.is_private(fixture.compile("{date}{key:cmd+a}")), false)
		helpers.assert_eq(fixture.executor.is_private(fixture.compile("{clipboard}")), true)
	end)
end)

helpers.describe("macOS template executor: cancellation and counters (template-executor)", function()
	helpers.it("a new physical key stops the remaining operations and burns no counter (template-executor)", function()
		local fixture = build({ counters = { invoice = 7 } })
		local typed = true
		local result
		fixture.executor.resolve(fixture.compile("n{counter:invoice}{wait:100}after"), function(rendered) result = rendered end)
		local outcome = {}
		local execution = fixture.executor.begin(result, { current = function()
			if typed then return true end
			return false, "new_input"
		end, finished = function(completed, reason) outcome.finished = { completed = completed, reason = reason } end })
		execution.emit()
		execution.settled()
		fixture.timer.run_all(1)
		helpers.assert_eq(outcome.finished, nil, "the sequence waits on its timer")
		typed = false
		fixture.timer.run_all()
		helpers.assert_eq(outcome.finished.completed, false)
		helpers.assert_eq(outcome.finished.reason, "new_input")
		helpers.assert_eq(#fixture.batches, 1, "the text after the wait was never typed")
		helpers.assert_eq(fixture.counters.next_value("invoice"), 8, "the counter stays at 7")
		helpers.assert_true(logged(fixture, "warn"):find("canceled after", 1, true) ~= nil)
	end)

	helpers.it("a pause or a reload stops every running sequence at once (template-executor)", function()
		local fixture = build()
		local compiled = fixture.compile("a{wait:500}b")
		local result
		fixture.executor.resolve(compiled, function(rendered) result = rendered end)
		local finished
		local execution = fixture.executor.begin(result, { current = function() return true end,
			finished = function(completed, reason) finished = { completed, reason } end })
		execution.emit()
		execution.settled()
		fixture.timer.run_all(1)
		fixture.executor.stop("paused")
		fixture.timer.run_all()
		helpers.assert_eq(finished[1], false)
		helpers.assert_eq(finished[2], "paused")
		helpers.assert_eq(#fixture.batches, 1, "the text after the wait never ran")
	end)

	helpers.it("persists a counter only after the whole sequence succeeded (template-executor)", function()
		local fixture = build({ counters = { invoice = 7 } })
		local outcome = fixture.run("INV-{counter:invoice}-{counter:invoice}{wait:5}{notify:ok}")
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]), "text:INV-8-8")
		helpers.assert_true(outcome.finished.completed)
		local saved = require("core.text.engine.json").decode(fixture.files["/config/template_counters.json"])
		helpers.assert_eq(saved.counters.invoice, 8)
		helpers.assert_eq(fixture.counters.next_value("invoice"), 9)
	end)

	helpers.it("a refused render burns no counter, a failed effect neither (template-executor)", function()
		local fixture = build({ counters = { invoice = 7 }, desktop = { clipboard_text = function() return "" end,
			beep = function() return false end } })
		fixture.run("{counter:invoice}{clipboard}")
		fixture.run("{counter:invoice}{beep}")
		helpers.assert_eq(fixture.counters.next_value("invoice"), 8)
		helpers.assert_eq(fixture.files["/config/template_counters.json"],
			require("core.text.engine.json").encode({ version = 1, counters = { invoice = 7 } }))
	end)

	helpers.it("a counter starts at 1 and refuses an unreadable file instead of restarting (template-executor)", function()
		local fixture = build()
		helpers.assert_eq(fixture.run("{counter:visits}").result.ok, true)
		helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]), "text:1")
		local broken = build()
		broken.files["/config/template_counters.json"] = "{not json"
		local outcome = broken.run("{counter:visits}")
		helpers.assert_eq(outcome.result.reason, "counter_unavailable")
		helpers.assert_eq(broken.files["/config/template_counters.json"], "{not json", "the file is left alone")
	end)

	helpers.it("a counter file that cannot be written keeps the old value and says so (template-executor)", function()
		local fixture = build({ counters = { n = 3 }, counter_write = false })
		fixture.run("{counter:n}")
		helpers.assert_eq(fixture.counters.next_value("n"), 4)
		helpers.assert_true(logged(fixture, "error"):find("could not be written", 1, true) ~= nil)
	end)
end)

helpers.describe("macOS template executor: the worked examples (template-executor)", function()
	local function type_of(output, desktop)
		local fixture = build({ desktop = desktop })
		fixture.run(output)
		local parts = {}
		for _, batch in ipairs(fixture.batches) do parts[#parts + 1] = Fixture.describe_tokens(batch) end
		return table.concat(parts, " / ")
	end

	helpers.it("builds the sheet link from a pasted ID and from a pasted full URL (template-executor)", function()
		local link = "https://docs.google.com/spreadsheets/d/{clipboard|trim|between:/d/,/|or_raw}/"
		helpers.assert_eq(type_of(link, { clipboard_text = function() return "1AbC-dEf_123" end }),
			"text:https://docs.google.com/spreadsheets/d/1AbC-dEf_123/")
		helpers.assert_eq(type_of(link, { clipboard_text = function() return
			"https://docs.google.com/spreadsheets/d/1AbC-dEf_123/edit#gid=0" end }),
			"text:https://docs.google.com/spreadsheets/d/1AbC-dEf_123/")
	end)

	helpers.it("types the domain of the browser tab address (template-executor)", function()
		helpers.assert_eq(type_of("{url|between://,/}"), "text:www.example.com")
	end)

	helpers.it("greets with the cleaned clipboard and leaves the caret before the mark (template-executor)", function()
		helpers.assert_eq(type_of("Hello {clipboard|trim|title}{cursor}!"), "text:Hello Ada Lovelace!|key:left")
	end)

	helpers.it("builds the Safari, Chrome and Arc scripts from the bundle id (template-executor)", function()
		local cases = {
			{ "com.apple.Safari", "current tab" },
			{ "com.google.Chrome", "active tab" },
			{ "com.microsoft.edgemac", "active tab" },
			{ "com.brave.Browser", "active tab" },
			{ "company.thebrowser.Browser", "active tab" },
			{ "com.vivaldi.Vivaldi", "active tab" },
		}
		for _, case in ipairs(cases) do
			local script
			local fixture = build({ desktop = {
				frontmost = function() return { name = "Browser", bundle_id = case[1] } end,
				run_osascript = function(source, done) script = source done(true, "https://a.example/b", "") return function() end end,
			} })
			local outcome = fixture.run("{domain}")
			helpers.assert_eq(outcome.result.ok, true, case[1])
			helpers.assert_eq(script, string.format('tell application id "%s" to return URL of %s of front window',
				case[1], case[2]))
			helpers.assert_eq(Fixture.describe_tokens(fixture.batches[1]), "text:a.example")
		end
	end)

	helpers.it("reads the Firefox address bar through Accessibility or says it cannot (template-executor)", function()
		local firefox = function() return { name = "Firefox", bundle_id = "org.mozilla.firefox" } end
		local found = build({ desktop = { frontmost = firefox, address_bar = function(find)
			local tree = { role = "AXWindow", kids = { { role = "AXToolbar", kids = { { role = "AXTextField",
				value = "https://fx.example/page", kids = {} } } } } }
			return find(tree, { children = function(node) return node.kids end, role = function(node) return node.role end,
				value = function(node) return node.value end })
		end } })
		local outcome = found.run("{url}")
		helpers.assert_eq(Fixture.describe_tokens(found.batches[1]), "text:https://fx.example/page")
		helpers.assert_true(outcome.finished.completed)
		local hidden = build({ desktop = { frontmost = firefox, address_bar = function(find)
			local tree = { role = "AXWindow", kids = { { role = "AXTextField", value = "example.org/page", kids = {} } } }
			return find(tree, { children = function(node) return node.kids end, role = function(node) return node.role end,
				value = function(node) return node.value end })
		end } })
		helpers.assert_eq(hidden.run("{url}").result.reason, "no_browser_url")
	end)

	helpers.it("copies the selection when Accessibility reads none, and prefers the direct read (template-executor)", function()
		local direct = build({ desktop = { selection_ax = function() return "direct" end,
			selection_copy = function() error("the clipboard must stay untouched") end } })
		direct.run("{selection}")
		helpers.assert_eq(Fixture.describe_tokens(direct.batches[1]), "text:direct")
		local copied = build()
		copied.run("{selection|upper}")
		helpers.assert_eq(Fixture.describe_tokens(copied.batches[1]), "text:SELECTED TEXT")
		local empty = build({ desktop = { selection_copy = function(done) done(nil) return true end } })
		helpers.assert_eq(empty.run("{selection}").result.reason, "empty_value")
		local fallback = build({ desktop = { selection_copy = function(done) done(nil) return true end } })
		fallback.run("{selection|default:none}")
		helpers.assert_eq(Fixture.describe_tokens(fallback.batches[1]), "text:none")
	end)

	helpers.it("types the system fields the desktop reports (template-executor)", function()
		helpers.assert_eq(type_of("{user}@{host} {locale} {lang} {battery}% {os} {app}"),
			"text:ada@ada-laptop fr-FR fr 87% macos Google Chrome")
		helpers.assert_eq(type_of("{title}"), "text:Notes - Document")
		helpers.assert_eq(type_of("{pi:first_name}"), "text:Ada")
		helpers.assert_eq(type_of("{file:snippet.txt}"), "text:file text")
	end)

	helpers.it("types the generators and the localized names (template-executor)", function()
		helpers.assert_eq(type_of("{uuid} {random:5-9} {date:dddd DD MMMM YYYY}"),
			"text:" .. Fixture.UUID .. " 5 mardi 01 décembre 2026")
		helpers.assert_eq(type_of("{date:long}", { language = function() return "ru" end }), "text:1 декабря 2026 г.")
	end)

	helpers.it("keeps a drawn password private and refuses a silent generator (template-executor)", function()
		local built = build()
		helpers.assert_true(built.executor.is_private(built.compile("{password}")), "a password is private")
		helpers.assert_eq(built.executor.is_private(built.compile("{short_id} {date}")), false, "an identifier is not")
		helpers.assert_eq(#type_of("{password:12}"), #"text:" + 12, "twelve characters are typed")
		local silent = build({ desktop = { secure_random = function() return nil end } })
		helpers.assert_eq(silent.run("{password}").result.reason, "provider_unavailable")
	end)
end)
