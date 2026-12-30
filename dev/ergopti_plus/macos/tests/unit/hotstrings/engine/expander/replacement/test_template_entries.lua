--- tests/unit/hotstrings/engine/expander/replacement/test_template_entries.lua

--- ==============================================================================
--- MODULE: Hotstrings That Run a Template
--- DESCRIPTION:
--- A template entry over a scripted executor: what is typed for its end
--- character, what is told when it lands or is refused, what a slow one types
--- back while it waits, and what a choice window may ask of the engine.
--- ==============================================================================

local helpers = require("tests.helpers")
local Ledger = require("tests.support.hotstrings.worlds.expander_ledger_world")

local count = Ledger.count
local eq = helpers.assert_eq

--- An executor that renders `script.ops`, deferred or private as scripted.
local function executor(script, seen)
	return {
		is_private = function() return script.private == true end,
		is_deferred = function() return script.deferred == true end,
		resolve = function(_, done)
			seen.answer = done
			if not script.deferred then done({ ok = true, ops = script.ops }) end
		end,
		begin = function()
			return {
				emit = function() return 1, "Y", "Y", 0 end,
				settled = function() seen.settled = true end,
				abandon = function() seen.abandoned = true end,
			}
		end,
	}
end

--- Runs `body` with a "td" template entry over `script`.
local function with_template(script, body, options)
	Ledger.with(function(w)
		local seen = {}
		script.ops = script.ops or { { text = "Y" } }
		local Runtime = require("hotstrings.engine.template.runtime")
		Runtime.install(executor(script, seen))
		Runtime.take = function(compiled) return compiled, function() seen.typed = true end end
		local Utils = require("hotstrings.engine.expander.utils")
		Utils.capture_text_destination = function() return script.place end
		Utils.owns_text_destination = function() return true end
		Utils.is_back_at = function() return script.back == true end
		Utils.send_vocabulary = function() return {} end
		w.add("td", "unused", { auto_expand = script.auto == true, group = "mine" })
		if script.longer then w.add(script.longer, "long", { auto_expand = true }) end
		local mapping = Ledger.entry(w, "td")
		mapping.template = { ok = true }
		w.fire = function(ignored)
			if script.auto then
				w.state.buffer = "td"
				return w.expander.try_auto_expand(mapping, 1, ignored == true)
			end
			w.state.buffer = "td "
			return w.expander.try_terminator_expand(mapping, " ", 1, ignored == true)
		end
		body(w, seen)
	end, options)
end

helpers.describe("template typed at once", function()
	helpers.it("types its end character after plain text and reports it as such", function()
		with_template({}, function(w, seen)
			eq(w.fire(), true)
			local told = w.asked.notify[1]
			eq(told[1], "Y ")
			eq(told[2], "hotstring")
			eq(told[4], "mine")
			eq(told[5], "Y ")
			eq(w.asked.perf_done[1][3], "2 event(s)")
			eq(seen.settled, true)
			eq(seen.typed, true)
			eq(count(w, "log_private"), 1)
		end)
	end)

	helpers.it("is final: the typography layer holds its text", function()
		with_template({ auto = true }, function(w)
			eq(w.fire(), true)
			eq(count(w, "hold"), 1)
		end)
	end)

	helpers.it("abandons its sequence and counts nothing when refused", function()
		with_template({}, function(w, seen)
			w.fail.seal = true
			eq(w.fire(), false)
			eq(seen.abandoned, true)
			helpers.assert_nil(seen.settled)
			helpers.assert_nil(seen.typed)
			eq(count(w, "log_private"), 0)
		end)
	end)

	helpers.it("fires without any statistics", function()
		with_template({}, function(w)
			eq(w.fire(), true)
		end, { no_metrics = true })
	end)
end)

helpers.describe("template that waited for a longer hotstring", function()
	helpers.it("erases its trigger and types the ruling key after its text", function()
		with_template({ auto = true, longer = "tdx" }, function(w)
			w.state.buffer = ""
			eq(w.type("td"), false)
			eq(w.type("z"), true)
			eq(w.asked.erase[#w.asked.erase][1], 2)
			eq(w.asked.notify[#w.asked.notify][1], "Yz")
		end)
	end)
end)

helpers.describe("template that reads the desktop slowly", function()
	helpers.it("types back the held key, final, under its group", function()
		with_template({ auto = true, deferred = true }, function(w)
			eq(w.fire(), true)
			eq(w.typed[#w.typed], "d")
			local told = w.asked.notify[1]
			eq(told[2], "hotstring")
			eq(told[3], 0)
			eq(told[4], "mine")
			eq(count(w, "hold"), 1)
		end)
	end)

	helpers.it("types nothing back for an event longer than the text", function()
		with_template({ auto = true, deferred = true }, function(w)
			local template = Ledger.entry(w, "td")
			w.state.buffer = "td"
			eq(w.expander.try_auto_expand(template, 9, false), true)
			eq(w.typed[#w.typed], "")
		end)
	end)

	helpers.it("does not wait when that key cannot be typed", function()
		with_template({ auto = true, deferred = true }, function(w, seen)
			w.fail.seal = true
			eq(w.fire(), false)
			helpers.assert_nil(seen.answer)
		end)
	end)
end)

--- Runs `body(w, host, seen)` with the host a choice window is given.
local function with_choice(script, body)
	with_template(script, function(w, seen)
		local Chooser = require("hotstrings.engine.template.chooser")
		local host
		local handles, run = Chooser.handles, Chooser.run
		Chooser.handles = function() return true end
		Chooser.run = function(_, asked) host = asked return true end
		require("hotstrings.engine.template.runtime").set_palette(function() return {} end)
		local ok, problem = pcall(function()
			eq(w.fire(), true)
			body(w, host, seen)
		end)
		Chooser.handles, Chooser.run = handles, run
		if not ok then error(problem, 0) end
	end)
end

helpers.describe("template that offers a choice", function()
	helpers.it("types the held key back as a secret", function()
		with_choice({ auto = true }, function(w, host)
			host.type_back()
			eq(w.typed[#w.typed], "d")
			eq(w.asked.notify[1][6], true)
		end)
	end)

	helpers.it("resumes only where the text was typed, with a fresh guard", function()
		with_choice({ place = {}, back = false }, function(w, host)
			w.state.last_key_time = 99
			eq(host.resume(), false)
			eq(host.wanted(), false)
		end)
		with_choice({ place = {}, back = true }, function(w, host)
			w.state.last_key_time = 99
			eq(host.wanted(), false)
			eq(host.resume(), true)
			eq(host.wanted(), true)
		end)
		with_choice({ back = false }, function(_, host)
			eq(host.resume(), true)
		end)
	end)
end)
