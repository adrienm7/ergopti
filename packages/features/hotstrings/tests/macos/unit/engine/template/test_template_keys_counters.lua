--- tests/unit/hotstrings/engine/template/test_template_keys_counters.lua

--- ==============================================================================
--- MODULE: Template Key Names And Counters (macOS)
--- DESCRIPTION:
--- Which key ids and chords the template executor accepts, and what the
--- persistent counters answer and write when their file is absent, broken,
--- hand edited or refuses the write.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local VOCABULARY = { keys = {
	{ id = "enter", hs = "return", aliases = { "ret", "cr" } },
	{ id = "tab", hs = "tab" },
	{ id = "minus", hs = "padminus" },
} }

local function keys()
	package.loaded["hotstrings.engine.template.keys"] = nil
	return require("hotstrings.engine.template.keys").new(VOCABULARY)
end

local function joined(resolved)
	return table.concat(resolved.modifiers, "+") .. "|" .. resolved.key
end

helpers.describe("macOS template key names (template-keys-names)", function()
	helpers.it("names the vocabulary ids and their aliases (template-keys-names)", function()
		local k = keys()
		helpers.assert_eq(k.key_name("enter"), "return")
		helpers.assert_eq(k.key_name("ret"), "return")
		helpers.assert_eq(k.key_name("cr"), "return")
		helpers.assert_eq(k.key_name("tab"), "tab")
		helpers.assert_eq(k.supported("enter"), true)
	end)

	helpers.it("types each punctuation word as its character (template-keys-names)", function()
		local k = keys()
		local expected = { equal = "=", comma = ",", period = ".", slash = "/", backslash = "\\", semicolon = ";",
			quote = "'", bracket_left = "[", bracket_right = "]", backquote = "`" }
		for id, character in pairs(expected) do helpers.assert_eq(k.key_name(id), character, id) end
		helpers.assert_eq(k.key_name("minus"), "padminus", "the vocabulary wins over the punctuation table")
		local plain = require("hotstrings.engine.template.keys").new({ keys = {} })
		helpers.assert_eq(plain.key_name("minus"), "-")
	end)

	helpers.it("accepts one lower-case letter or digit and nothing wider (template-keys-names)", function()
		local k = keys()
		for _, id in ipairs({ "a", "z", "0", "9" }) do helpers.assert_eq(k.key_name(id), id, id) end
		for _, id in ipairs({ "A", "ab", "a1", "12", "f21", "é", "", " a", "a " }) do
			helpers.assert_eq(k.key_name(id), nil, "refused: " .. id)
			helpers.assert_eq(k.supported(id), false, "unsupported: " .. id)
		end
	end)

	helpers.it("splits a chord into its modifiers and key, in order (template-keys-names)", function()
		local k = keys()
		helpers.assert_eq(joined(k.resolve("ctrl+alt+shift+cmd+a")), "ctrl+alt+shift+cmd|a")
		helpers.assert_eq(joined(k.resolve("cmd+ctrl+enter")), "cmd+ctrl|return")
		helpers.assert_eq(joined(k.resolve("7")), "|7")
	end)

	helpers.it("answers bad_key for an unknown key, modifier or empty chord (template-keys-names)", function()
		local k = keys()
		for _, chord in ipairs({ "cmd+f21", "hyper+a", "cmd+hyper+a", "super+a", "a+cmd", "", "+" }) do
			local resolved, reason = k.resolve(chord)
			helpers.assert_eq(resolved, nil, chord)
			helpers.assert_eq(reason, "bad_key", chord)
		end
	end)

	helpers.it("refuses to be built over an unreadable vocabulary (template-keys-names)", function()
		local Keys = require("hotstrings.engine.template.keys")
		for _, broken in ipairs({ false, "keys", {}, { keys = "a" } }) do
			local ok, err = pcall(Keys.new, broken)
			helpers.assert_eq(ok, false)
			helpers.assert_true(tostring(err):find("vocabulary is unreadable", 1, true) ~= nil, tostring(err))
		end
		helpers.assert_eq((pcall(Keys.new, nil)), false)
	end)
end)

--- A store over an in-memory file, with what was asked of the ports.
local function store_over(options)
	options = options or {}
	local logger, lines = Fixture.recording_logger()
	package.loaded["core.logger.engine.logger"] = logger
	package.loaded["hotstrings.engine.template.counters"] = nil
	local Counters = require("hotstrings.engine.template.counters")
	local world = { lines = lines, reads = {}, writes = {}, decoded = options.decoded, Counters = Counters }
	world.store = Counters.new({
		path = function() return "/cfg/counters.json" end,
		read = function(path)
			world.reads[#world.reads + 1] = path
			return options.content or "content", options.status or "ok"
		end,
		write = function(path, content)
			world.writes[#world.writes + 1] = { path = path, content = content }
			return options.refuse_write ~= true
		end,
		encode = function(value) return value end,
		decode = function() return options.decoded end,
	})
	return world
end

local function errors(world)
	local found = {}
	for _, line in ipairs(world.lines) do if line.level == "error" then found[#found + 1] = line.text end end
	return found
end

helpers.describe("macOS template counters (template-counters)", function()
	helpers.it("names its file after the shared identifier (template-counters)", function()
		local world = store_over({ status = "absent" })
		helpers.assert_eq(world.Counters.FILE_NAME,
			require("core.text._generated.identifiers").hotstring_template.counters_file)
	end)

	helpers.it("starts at 1 with no file and writes nothing by asking (template-counters)", function()
		local world = store_over({ status = "absent", decoded = { version = 1, counters = { t = 8 } } })
		helpers.assert_eq(world.store.next_value("t"), 1)
		helpers.assert_eq(world.store.next_value("t"), 1, "asking burns no number")
		helpers.assert_eq(#world.writes, 0)
		helpers.assert_eq(#world.reads, 1, "the file is read once")
		helpers.assert_eq(world.reads[1], "/cfg/counters.json")
		helpers.assert_eq(world.store.load(), true)
	end)

	helpers.it("continues from the file and keeps only whole non-negative numbers (template-counters)", function()
		local world = store_over({ decoded = { version = 1, counters = {
			a = 41, zero = 0, negative = -1, half = 2.5, float = 3.0, text = "7", [5] = 9 } } })
		helpers.assert_eq(world.store.next_value("a"), 42)
		helpers.assert_eq(world.store.next_value("zero"), 1)
		for _, name in ipairs({ "negative", "half", "float", "text", "unknown", 5 }) do
			helpers.assert_eq(world.store.next_value(name), 1, tostring(name))
		end
		helpers.assert_eq(#world.reads, 1)
		helpers.assert_eq(#errors(world), 0)
	end)

	helpers.it("refuses every counter when the file cannot be used, and says why once (template-counters)", function()
		local cases = {
			{ status = "error", decoded = { version = 1, counters = {} }, why = "unreadable_file" },
			{ decoded = nil, why = "unreadable_content" },
			{ decoded = "text", why = "unreadable_content" },
			{ decoded = { version = 2, counters = {} }, why = "unreadable_content" },
			{ decoded = { counters = {} }, why = "unreadable_content" },
			{ decoded = { version = 1 }, why = "unreadable_content" },
			{ decoded = { version = 1, counters = 4 }, why = "unreadable_content" },
		}
		for index, case in ipairs(cases) do
			local world = store_over(case)
			helpers.assert_eq(world.store.load(), false, "case " .. index)
			helpers.assert_eq(world.store.next_value("t"), nil, "case " .. index)
			helpers.assert_eq(world.store.commit({ { counter = "t", value = 1 } }), false, "case " .. index)
			helpers.assert_eq(#world.writes, 0, "the user's file is never overwritten")
			helpers.assert_eq(#world.reads, 1, "a failure is remembered")
			helpers.assert_eq(#errors(world), 1)
			helpers.assert_eq(world.lines[#world.lines].tag, "hotstrings.template.counters")
			helpers.assert_true(errors(world)[1]:find(case.why, 1, true) ~= nil, errors(world)[1])
		end
	end)

	helpers.it("an expansion without counters touches no file (template-counters)", function()
		local world = store_over({ status = "error" })
		helpers.assert_eq(world.store.commit({}), true)
		helpers.assert_eq(#world.reads, 0)
		helpers.assert_eq(#world.writes, 0)
	end)

	helpers.it("writes the commits over the other counters, then answers from them (template-counters)", function()
		local world = store_over({ decoded = { version = 1, counters = { a = 1, b = 10 } } })
		helpers.assert_eq(world.store.commit({ { counter = "a", value = 2 }, { counter = "c", value = 5 } }), true)
		helpers.assert_eq(#world.writes, 1)
		helpers.assert_eq(world.writes[1].path, "/cfg/counters.json")
		helpers.assert_eq(world.writes[1].content.version, 1)
		local written = world.writes[1].content.counters
		helpers.assert_eq(written.a, 2)
		helpers.assert_eq(written.b, 10)
		helpers.assert_eq(written.c, 5)
		helpers.assert_eq(world.store.next_value("a"), 3)
		helpers.assert_eq(world.store.next_value("c"), 6)
		helpers.assert_eq(world.store.next_value("b"), 11)
	end)
end)

helpers.describe("macOS template counters, part 2 (template-counters)", function()
	helpers.it("keeps the old numbers when the write fails, and reports how many (template-counters)", function()
		local world = store_over({ decoded = { version = 1, counters = { a = 4 } }, refuse_write = true })
		helpers.assert_eq(world.store.commit({ { counter = "a", value = 5 }, { counter = "n", value = 1 } }), false)
		helpers.assert_eq(world.store.next_value("a"), 5)
		helpers.assert_eq(world.store.next_value("n"), 1)
		helpers.assert_eq(#errors(world), 1)
		helpers.assert_true(errors(world)[1]:find("2 counter(s)", 1, true) ~= nil, errors(world)[1])
	end)
end)

helpers.describe("macOS template counters, part 3 (template-counters)", function()
	helpers.it("rewrites a counter left at zero and drops only what is no count (template-counters)", function()
		local world = store_over({ decoded = { version = 1, counters = { zero = 0, low = -1, text = "2" } } })
		helpers.assert_eq(world.store.commit({ { counter = "a", value = 1 } }), true)
		helpers.assert_eq(world.writes[1].content.counters, { zero = 0, a = 1 })
	end)
end)
