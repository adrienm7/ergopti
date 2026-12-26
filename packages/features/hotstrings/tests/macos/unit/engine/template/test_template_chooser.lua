--- tests/unit/hotstrings/engine/template/test_template_chooser.lua

--- ==============================================================================
--- MODULE: Template Chooser Decisions (macOS)
--- DESCRIPTION:
--- What happens to the trigger of a choice or category entry for every answer of
--- the window: chosen, closed, focus lost, refused values, a newer keystroke, a
--- window that cannot open and a category that names nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local ENTRIES = {
	{ id = "h1", trigger = "bjr", category = "personal", category_label = "Yours" },
	{ id = "h2", trigger = "iban", category = "personal", category_label = "Yours" },
}
local RECORDS = {
	h1 = { trigger = "bjr", output = "Bonjour", kind = "text" },
	h2 = { trigger = "iban", output = "FR76", kind = "text", is_private = true },
}

--- Builds a chooser and a host that records everything done to the screen.
--- @param options table|nil { opens, resume, wanted, rendered, private, replaces, random }
local function world(options)
	options = options or {}
	local logger, lines = Fixture.recording_logger()
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["hotstrings.engine.template.chooser"] = nil
	local w = { lines = lines, done = {}, asked = {}, replaced = {}, resolved = {}, refused = {}, typed = {} }
	local function note(what) w.done[#w.done + 1] = what end
	local function ask(request)
		w.asked[#w.asked + 1] = request
		return options.opens ~= false
	end
	w.host = {
		executor = {
			lines = function(compiled) return { "line for " .. compiled.name } end,
			resolve = function(result, on_done)
				w.resolved[#w.resolved + 1] = result
				on_done(options.rendered or { ok = true, ops = result })
			end,
			is_private = function(result) return result == "second" and true or false end,
			refuse = function(reason, name) w.refused[#w.refused + 1] = reason .. ":" .. name; return false end,
		},
		random = options.random or function(low) return low end,
		vocabulary = function() return { keys = {} } end,
		replace = function(rendered, private, typed)
			w.replaced[#w.replaced + 1] = { rendered = rendered, private = private }
			w.typed[#w.typed + 1] = typed
			return options.replaces ~= false
		end,
		type_back = function() note("type_back") end,
		forget = function() note("forget") end,
		resume = function() note("resume"); return options.resume ~= false end,
		wanted = function() return options.wanted ~= false end,
		palette = { catalogue = function() return ENTRIES, RECORDS end, open = ask, choose = ask },
	}
	w.Chooser = require("hotstrings.engine.template.chooser")
	return w
end

local function warnings(w)
	local found = {}
	for _, line in ipairs(w.lines) do if line.level == "warn" then found[#found + 1] = line.text end end
	return found
end

local CHOICE = { pick = "choose", name = "hi", results = { "first", "second" } }

helpers.describe("macOS template chooser (template-chooser)", function()
	helpers.it("handles category draws and choose entries only (template-chooser)", function()
		local C = world().Chooser
		helpers.assert_eq(C.handles({ draw = { from = "random" } }), true)
		helpers.assert_eq(C.handles({ pick = "choose" }), true)
		helpers.assert_eq(C.handles({ pick = "random" }), false)
		helpers.assert_eq(C.handles({}), false)
	end)

	helpers.it("shows the lines of the entry, holds the key and clears the buffer (template-chooser)", function()
		local w = world()
		helpers.assert_eq(w.Chooser.run(CHOICE, w.host), true)
		helpers.assert_eq(w.asked[1].lines[1], "line for hi")
		helpers.assert_eq(table.concat(w.done, ","), "forget", "nothing is typed while the window is open")
		helpers.assert_eq(#w.replaced, 0)
	end)

	helpers.it("lets the key through when the list cannot open (template-chooser)", function()
		local w = world({ opens = false })
		helpers.assert_eq(w.Chooser.run(CHOICE, w.host), false)
		helpers.assert_eq(#w.done, 0, "the buffer is kept")
		helpers.assert_eq(#warnings(w), 1)
		helpers.assert_eq(w.lines[#w.lines].tag, "hotstrings.engine.template.chooser")
		helpers.assert_true(warnings(w)[1]:find("could not open", 1, true) ~= nil)
	end)

	helpers.it("types the chosen result in place of the trigger with its privacy (template-chooser)", function()
		for index, name in ipairs({ "first", "second" }) do
			local w = world()
			w.Chooser.run(CHOICE, w.host)
			w.asked[1].chosen(index)
			helpers.assert_eq(w.resolved[1], name)
			helpers.assert_eq(#w.replaced, 1)
			helpers.assert_eq(w.replaced[1].rendered.ops, name)
			helpers.assert_eq(w.replaced[1].private, index == 2)
			helpers.assert_eq(type(w.typed[1]), "function")
			w.typed[1]()
			helpers.assert_eq(table.concat(w.done, ","), "forget,resume")
			helpers.assert_eq(#warnings(w), 0)
		end
	end)

	helpers.it("types the held key alone when the window is closed (template-chooser)", function()
		local w = world()
		w.Chooser.run(CHOICE, w.host)
		w.asked[1].cancelled()
		helpers.assert_eq(table.concat(w.done, ","), "forget,resume,type_back")
		helpers.assert_eq(#w.replaced, 0)
	end)

	helpers.it("does nothing but warn when the focus did not come back (template-chooser)", function()
		for _, answer in ipairs({ "chosen", "cancelled" }) do
			local w = world({ resume = false })
			w.Chooser.run(CHOICE, w.host)
			w.asked[1][answer](1)
			helpers.assert_eq(table.concat(w.done, ","), "forget,resume", answer)
			helpers.assert_eq(#w.resolved, 0)
			helpers.assert_eq(#w.replaced, 0)
			helpers.assert_true(warnings(w)[1]:find("focus did not come back", 1, true) ~= nil)
		end
	end)

	helpers.it("types the held key when the chosen result is refused (template-chooser)", function()
		local w = world({ rendered = { ok = false, reason = "x" } })
		w.Chooser.run(CHOICE, w.host)
		w.asked[1].chosen(1)
		helpers.assert_eq(table.concat(w.done, ","), "forget,resume,type_back")
		helpers.assert_eq(#w.replaced, 0)
	end)

	helpers.it("types nothing when a key came while the values were read (template-chooser)", function()
		local w = world({ wanted = false })
		w.Chooser.run(CHOICE, w.host)
		w.asked[1].chosen(1)
		helpers.assert_eq(#w.replaced, 0)
		helpers.assert_eq(table.concat(w.done, ","), "forget,resume")
		helpers.assert_true(warnings(w)[1]:find("while its values were read", 1, true) ~= nil)
	end)
end)

helpers.describe("macOS template chooser: a category (template-chooser-draw)", function()
	helpers.it("refuses an empty category by name before any window (template-chooser-draw)", function()
		for _, from in ipairs({ "random", "palette" }) do
			local w = world()
			helpers.assert_eq(w.Chooser.run({ draw = { from = from, category = "nothing" } }, w.host), false)
			helpers.assert_eq(w.refused[1], "empty_category:nothing")
			helpers.assert_eq(#w.asked, 0)
			helpers.assert_eq(#w.replaced, 0)
		end
	end)

	helpers.it("types one drawn hotstring at once, remembering it only once typed (template-chooser-draw)", function()
		local bounds
		local w = world({ random = function(low, high) bounds = low .. ".." .. high; return high end })
		local entry = { draw = { from = "random", category = "personal" } }
		helpers.assert_eq(w.Chooser.run(entry, w.host), true)
		helpers.assert_eq(bounds, "1..2")
		helpers.assert_eq(w.replaced[1].rendered.ops[1].text, "FR76")
		helpers.assert_eq(w.replaced[1].private, true)
		helpers.assert_eq(entry.last, nil)
		w.typed[1]()
		helpers.assert_eq(entry.last, "iban")
		helpers.assert_eq(#w.asked, 0, "no window")
		local public = world()
		public.Chooser.run({ draw = { from = "random", category = "personal" } }, public.host)
		helpers.assert_eq(public.replaced[1].private, false)
		helpers.assert_eq(public.replaced[1].rendered.ops[1].text, "Bonjour")
	end)

	helpers.it("answers what the replacement answered for a draw (template-chooser-draw)", function()
		local w = world({ replaces = false })
		helpers.assert_eq(w.Chooser.run({ draw = { from = "random", category = "personal" } }, w.host), false)
	end)

	helpers.it("opens the palette on the category and types the record picked (template-chooser-draw)", function()
		local w = world()
		local entry = { draw = { from = "palette", category = "Yours" } }
		helpers.assert_eq(w.Chooser.run(entry, w.host), true)
		local catalogue = w.asked[1].catalogue
		helpers.assert_eq(#catalogue.entries, 2)
		helpers.assert_eq(catalogue.entries[2].id, "h2")
		helpers.assert_eq(catalogue.records, RECORDS)
		helpers.assert_eq(#w.replaced, 0)
		w.asked[1].chosen(RECORDS.h2)
		helpers.assert_eq(w.replaced[1].rendered.ops[1].text, "FR76")
		helpers.assert_eq(w.replaced[1].private, true)
		w.typed[1]()
		helpers.assert_eq(entry.last, nil, "a picked text is not a draw to avoid")
		w.asked[1].cancelled()
		helpers.assert_eq(w.done[#w.done], "type_back")
	end)
end)
