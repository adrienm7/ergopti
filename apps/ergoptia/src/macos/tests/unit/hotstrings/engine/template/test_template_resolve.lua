--- tests/unit/hotstrings/engine/template/test_template_resolve.lua

--- ==============================================================================
--- MODULE: Template Resolution (macOS)
--- DESCRIPTION:
--- How the executor fetches the values of a template before anything is typed:
--- at once or from a timer turn, under one deadline, cancellable, with the
--- refusal notice the user reads and no value in the log.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local function world(options) return Fixture.build(helpers, options) end

--- Resolves and collects every answer of the callback.
local function resolve(f, output)
	local answers = {}
	local cancel = f.executor.resolve(f.compile(output), function(result) answers[#answers + 1] = result end)
	return answers, cancel
end

local function logged(f, level)
	local parts = {}
	for _, line in ipairs(f.lines) do if line.level == level then parts[#parts + 1] = line.text end end
	return parts
end

--- The text of the operations of a resolved result.
local function text_of(result)
	local parts = {}
	for _, op in ipairs(result.ops) do parts[#parts + 1] = op.text end
	return table.concat(parts)
end

--- A desktop whose selection copy answers when the test says so.
local function held_selection()
	local held = {}
	return held, { selection_copy = function(done) held.done = done return true end }
end

helpers.describe("macOS template resolution (template-resolve)", function()
	helpers.it("classifies a template by whether a value needs a timer turn (template-resolve)", function()
		local f = world()
		helpers.assert_eq(f.executor.is_deferred(f.compile("abc")), false)
		helpers.assert_eq(f.executor.is_deferred(f.compile("{clipboard}{user}")), false)
		helpers.assert_eq(f.executor.is_deferred(f.compile("{selection}")), true)
		helpers.assert_eq(f.executor.is_deferred(f.compile("{clipboard}{url}")), true)
	end)

	helpers.it("keeps the output private when it reads the desktop or draws a password (template-resolve)", function()
		local f = world()
		helpers.assert_eq(f.executor.is_private(f.compile("{date:YYYY}")), false)
		helpers.assert_eq(f.executor.is_private(f.compile("{clipboard}")), true)
		helpers.assert_eq(f.executor.is_private(f.compile("{selection}")), true)
		local secret = f.compile("{password:12}")
		helpers.assert_eq(f.executor.is_private(secret), true)
	end)

	helpers.it("answers inside the call, with the fetched values (template-resolve)", function()
		local f = world()
		local answers, cancel = resolve(f, "{user}@{host} {lang} {counter:n} {uuid}")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].ok, true)
		helpers.assert_eq(text_of(answers[1]), "ada@ada-laptop fr 1 " .. Fixture.UUID)
		helpers.assert_eq(answers[1].commits[1].counter, "n")
		helpers.assert_eq(f.timer.pending(), 0, "no timer for values already in memory")
		cancel()
		helpers.assert_eq(#answers, 1)
	end)

	helpers.it("renders with the driver's clock, language and random generators (template-resolve)", function()
		local f = world()
		local answers = resolve(f, "{date:YYYY-MM-DD} {time:HH:mm:ss} {timestamp}")
		helpers.assert_eq(text_of(answers[1]), "2026-12-01 09:05:07 " .. Fixture.TIMESTAMP)
	end)

	helpers.it("refuses a password field before any value is read (template-resolve)", function()
		local f = world({ secure = true, desktop = { user = function() error("must not be read") end } })
		local answers, cancel = resolve(f, "{user}")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].ok, false)
		helpers.assert_eq(answers[1].reason, "secure_field")
		helpers.assert_eq(f.notices[1], "[hotstring_template.refusal.secure_field] ")
		helpers.assert_eq(logged(f, "warn")[1], "A template hotstring was refused: secure_field.")
		helpers.assert_eq(type(cancel), "function")
		cancel()
		helpers.assert_eq(#answers, 1)
		for _, state in ipairs({ false }) do
			local open = world({ secure = state })
			helpers.assert_eq(resolve(open, "x")[1].ok, true)
		end
	end)

	helpers.it("names the refused variable in the notice and the log (template-resolve)", function()
		local f = world({ desktop = { user = function() return "" end } })
		local answers = resolve(f, "{user}")
		helpers.assert_eq(answers[1].ok, false)
		helpers.assert_eq(answers[1].reason, "provider_unavailable")
		helpers.assert_eq(answers[1].name, "user")
		helpers.assert_eq(f.notices[1], "[hotstring_template.refusal.provider_unavailable] user")
		helpers.assert_eq(logged(f, "warn")[1], "A template hotstring was refused: provider_unavailable (user).")
		helpers.assert_eq(#f.notices, 1)
	end)

	helpers.it("shows a refusal asked from outside, a percent sign kept, and answers false (template-resolve)", function()
		local f = world()
		helpers.assert_eq(f.executor.refuse("empty_category", "100%1 %"), false)
		helpers.assert_eq(f.notices[1], "[hotstring_template.refusal.empty_category] 100%1 %")
		helpers.assert_eq(logged(f, "warn")[1], "A template hotstring was refused: empty_category (100%1 %).")
	end)
end)

helpers.describe("macOS template resolution, part 2 (template-resolve)", function()
	helpers.it("logs only the name and the length of a value (template-resolve)", function()
		local f = world({ desktop = { user = function() return "zoé" end, host = function() return "\255\254" end } })
		resolve(f, "{user}{host}")
		local debugs = table.concat(logged(f, "debug"), "\n")
		helpers.assert_true(debugs:find("Template value user: 3 character(s).", 1, true) ~= nil, debugs)
		helpers.assert_true(debugs:find("Template value host: 2 character(s).", 1, true) ~= nil, debugs)
		helpers.assert_true(debugs:find("zoé", 1, true) == nil)
		local refused = world({ desktop = { user = function() return "" end } })
		resolve(refused, "{user}")
		helpers.assert_eq(logged(refused, "debug")[1], "Template value user: refused (unavailable).")
	end)

	helpers.it("needs a translation and a notice to be built (template-resolve)", function()
		local f = world()
		local ok, err = pcall(f.Executor.new, { notice = function() end })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("translate", 1, true) ~= nil)
		ok, err = pcall(f.Executor.new, { translate = function() end })
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("notice", 1, true) ~= nil)
	end)

	helpers.it("previews each result from memory, leaving slow values unread (template-resolve)", function()
		local f = world({ desktop = { user = function() return "zed" end,
			selection_copy = function() error("a preview copies nothing") end } })
		local one, two = f.compile("by {user}"), f.compile("got {selection}")
		local lines = f.executor.lines({ results = { one, two }, texts = { "by {user}", "got {selection}" } })
		helpers.assert_eq(lines[1], "by zed")
		helpers.assert_true(lines[2]:find("‹", 1, true) ~= nil, lines[2])
		local borrowed = world({ desktop = { clipboard_holder = function() return "other" end } })
		local none = borrowed.compile("{clipboard}")
		helpers.assert_eq(borrowed.executor.lines({ results = { none }, texts = { "as written" } })[1], "as written",
			"a result the preview refuses shows its own text")
		helpers.assert_eq(f.timer.pending(), 0)
	end)
end)

helpers.describe("macOS template resolution from a timer turn (template-deadline)", function()
	helpers.it("waits for a timer turn, then answers once and drops the deadline (template-deadline)", function()
		local f = world()
		local answers = resolve(f, "{user} {selection}")
		helpers.assert_eq(#answers, 0, "the key callback is not blocked")
		f.timer.run_all(1)
		helpers.assert_eq(f.timer.delays[1], 0)
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(text_of(answers[1]), "ada Selected text")
		helpers.assert_eq(f.timer.pending(), 0, "the deadline timer is cancelled")
	end)

	helpers.it("ignores a second answer from the same provider (template-deadline)", function()
		local held, desktop = held_selection()
		local f = world({ desktop = desktop })
		local answers = resolve(f, "{selection}-{user}")
		f.timer.run_all(1)
		held.done("one")
		held.done("two")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(text_of(answers[1]), "one-ada")
	end)

	helpers.it("refuses a value that misses the deadline, and ignores it afterwards (template-deadline)", function()
		local held, desktop = held_selection()
		local f = world({ desktop = desktop })
		local answers = resolve(f, "{selection}{title}")
		f.timer.run_all()
		helpers.assert_eq(f.timer.delays[2], 1.5)
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].ok, false)
		helpers.assert_eq(answers[1].reason, "provider_unavailable")
		helpers.assert_eq(answers[1].name, "selection")
		local warnings = table.concat(logged(f, "warn"), "\n")
		helpers.assert_true(warnings:find("did not arrive before the deadline: selection.", 1, true) ~= nil, warnings)
		helpers.assert_true(warnings:find("did not arrive before the deadline: title.", 1, true) ~= nil, warnings)
		held.done("late")
		helpers.assert_eq(#answers, 1)
	end)

	helpers.it("keeps the values that did arrive and stops the pending process (template-deadline)", function()
		local stopped = 0
		local f = world({ desktop = { run_osascript = function() return function() stopped = stopped + 1 end end } })
		local answers = resolve(f, "{user}{url}")
		f.timer.run_all()
		helpers.assert_eq(stopped, 1)
		helpers.assert_eq(answers[1].name, "url")
		local warnings = table.concat(logged(f, "warn"), "\n")
		helpers.assert_true(warnings:find("deadline: user.", 1, true) == nil, warnings)
	end)

	helpers.it("never stops a process that already answered (template-deadline)", function()
		local stopped = 0
		local held = held_selection()
		local f = world({ desktop = {
			run_osascript = function(_, done) done(true, "http://a.b/") return function() stopped = stopped + 1 end end,
			selection_copy = function(done) held.done = done return true end,
		} })
		local answers = resolve(f, "{url}{selection}")
		f.timer.run_all()
		helpers.assert_eq(answers[1].name, "selection")
		helpers.assert_eq(stopped, 0)
	end)

	helpers.it("a cancel stops the process and the timers and never answers (template-deadline)", function()
		local stopped, late = 0, nil
		local f = world({ desktop = { run_osascript = function(_, done) late = done
			return function() stopped = stopped + 1 error("already gone") end end } })
		local answers, cancel = resolve(f, "{url}")
		f.timer.run_all(1)
		cancel()
		helpers.assert_eq(stopped, 1)
		helpers.assert_eq(f.timer.pending(), 0)
		late(true, "http://a.b/", "")
		f.timer.run_all()
		helpers.assert_eq(#answers, 0)
		helpers.assert_eq(#f.notices, 0)
	end)
end)

helpers.describe("macOS template resolution from a timer turn, part 2 (template-deadline)", function()
	helpers.it("a cancel before the first turn fetches nothing (template-deadline)", function()
		local f = world({ desktop = { selection_ax = function() error("nothing may be read") end } })
		local answers, cancel = resolve(f, "{selection}")
		cancel()
		f.timer.run_all()
		helpers.assert_eq(#answers, 0)
		helpers.assert_eq(f.timer.pending(), 0)
	end)

	helpers.it("refuses as cancelled when the deadline cannot be armed (template-deadline)", function()
		for _, answer in ipairs({ { nil, true }, { {}, false }, { {}, nil }, { true, true } }) do
			local f = world()
			local afters = 0
			f.timer.after = function() afters = afters + 1 return answer[1], answer[2] end
			local answers, cancel = resolve(f, "{selection}")
			helpers.assert_eq(afters, 1, "nothing else is scheduled")
			helpers.assert_eq(#answers, 1)
			helpers.assert_eq(answers[1].reason, "cancelled")
			helpers.assert_eq(type(cancel), "function")
		end
	end)

	helpers.it("refuses as cancelled when the first turn cannot be scheduled (template-deadline)", function()
		local f = world()
		local after, afters = f.timer.after, 0
		f.timer.after = function(delay, fn)
			afters = afters + 1
			if afters == 2 then return nil, false end
			return after(delay, fn)
		end
		local answers = resolve(f, "{selection}")
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].reason, "cancelled")
		helpers.assert_eq(f.timer.pending(), 0, "the deadline is disarmed")
		f.timer.run_all()
		helpers.assert_eq(#answers, 1)
	end)

	helpers.it("answers even when the deadline cannot be cancelled (template-deadline)", function()
		local f = world()
		f.timer.cancel = function() error("gone") end
		local answers = resolve(f, "{selection}")
		f.timer.run_all()
		helpers.assert_eq(#answers, 1, "the deadline firing afterwards answers nothing more")
		helpers.assert_eq(answers[1].ok, true)
		helpers.assert_eq(#logged(f, "warn"), 0)
	end)
end)


helpers.describe("macOS template resolution: what is left of the deadline (template-deadline-left)", function()
	helpers.it("cancels no timer for a template that armed none (template-deadline-left)", function()
		local f = world()
		local cancels = 0
		f.timer.cancel = function() cancels = cancels + 1 end
		local _, cancel = resolve(f, "{user}")
		cancel()
		helpers.assert_eq(cancels, 0)
	end)

	helpers.it("answers once when a timer it could not commit fires anyway (template-deadline-left)", function()
		local f = world()
		local late
		f.timer.after = function(_, fn) late = fn return {}, false end
		local answers = resolve(f, "{selection}")
		late()
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].reason, "cancelled")
	end)
end)

helpers.describe("macOS template resolution: a provider answering late or twice (template-late-answers)", function()
	helpers.it("renders once when stopping a process makes it answer at the deadline (template-late-answers)", function()
		local f = world({ desktop = { run_osascript = function(_, done)
			return function() done(false, "", "") end
		end } })
		local answers = resolve(f, "{url}")
		f.timer.run_all()
		helpers.assert_eq(#answers, 1)
		helpers.assert_eq(answers[1].ok, false)
	end)

	helpers.it("answers nothing when a cancelled process answers as it is stopped (template-late-answers)", function()
		local f = world({ desktop = { run_osascript = function(_, done)
			return function() done(true, "http://a.b/", "") end
		end } })
		local answers, cancel = resolve(f, "{url}")
		f.timer.run_all(1)
		cancel()
		helpers.assert_eq(#answers, 0)
		helpers.assert_eq(#f.notices, 0)
	end)

	helpers.it("keeps the first answer while the next value is still read (template-late-answers)", function()
		local held, desktop = held_selection()
		local asked, answer_url = 0, nil
		desktop.run_osascript = function(_, done) asked, answer_url = asked + 1, done end
		local f = world({ desktop = desktop })
		local answers = resolve(f, "{selection} {url}")
		f.timer.run_all(1)
		held.done("one")
		held.done("two")
		helpers.assert_eq(asked, 1, "the next provider is asked once")
		answer_url(true, "http://a.b/", "")
		helpers.assert_eq(text_of(answers[1]), "one http://a.b/")
	end)

	helpers.it("never stops a process that answered after a timer turn (template-late-answers)", function()
		local stopped, answer_url = 0, nil
		local f = world({ desktop = { run_osascript = function(_, done)
			answer_url = done
			return function() stopped = stopped + 1 end
		end } })
		local answers, cancel = resolve(f, "{url}{user}")
		f.timer.run_all(1)
		answer_url(true, "http://a.b/", "")
		helpers.assert_eq(#answers, 1)
		cancel()
		helpers.assert_eq(stopped, 0)
	end)

	helpers.it("warns of no deadline after a cancel that could not disarm it (template-late-answers)", function()
		local f = world({ desktop = { run_osascript = function() return function() end end } })
		f.timer.cancel = function() error("gone") end
		local _, cancel = resolve(f, "{url}")
		f.timer.run_all(1)
		cancel()
		f.timer.run_all()
		helpers.assert_eq(f.timer.delays[2], 1.5, "the deadline still fired")
		helpers.assert_eq(#logged(f, "warn"), 0)
	end)
end)

helpers.describe("macOS template resolution: a provider that must answer at once (template-immediate)", function()
	helpers.it("fails loudly when a value expected at once does not arrive (template-immediate)", function()
		local f = world()
		local executor = f.Executor.new({
			engine = f.engine,
			providers = { is_deferred = function() return false end, fetch = function() end },
			secure_field = function() return false end,
			translate = function(key) return key end,
			notice = function() end,
		})
		local ok, err = pcall(executor.resolve, f.compile("{user}"), function() error("nothing to answer") end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("an immediate template provider did not answer at once", 1, true) ~= nil,
			tostring(err))
	end)

	helpers.it("logs a refusal under the executor's own name (template-immediate)", function()
		local f = world()
		f.executor.refuse("empty_category", "x")
		helpers.assert_eq(f.lines[#f.lines].tag, "hotstrings.template.executor")
	end)
end)
