--- tests/unit/hotstrings/ui/hotstring_editor/test_save_publication.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Save Publication (Linux)
--- DESCRIPTION:
--- A save replaces exactly the source the page was shown, and only for that
--- page: an external edit, an unreadable source, a closed page or a writer that
--- cannot account for its bytes leave the file and the consent as they were.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.editor_bridge_world")

local entry, model = World.entry, World.model

local function opened(w)
	helpers.assert_true(w.ready())
end

--- Asserts a refused save that wrote nothing and names why.
local function assert_refused(w, message, label)
	local before = w.read()
	local writes = #w.writes
	helpers.assert_eq(w.save(), { saved = false }, label)
	helpers.assert_eq(#w.writes, writes, label)
	helpers.assert_eq(w.read(), before, label)
	if message then helpers.assert_true(w.logged("error bridge.hsEditor " .. message), label) end
end

--- Changes made after the opening that must stop the save before any write.
local BEFORE_WRITE = {
	{ "the file was edited elsewhere", "Personal source differs", function(w) w.put(World.SOURCE .. "\n[x]\n") end },
	{ "the file is read differently", "Personal source differs", function(w)
		w.writer.read_classified = function() return World.SOURCE, "error" end
	end },
	{ "the file can no longer be read", "Personal source differs", function(w)
		w.writer.read_classified = function() error(World.SOURCE, 0) end
	end },
	{ "the page closes during the read", "Personal source differs", function(w)
		local read = w.writer.read_classified
		w.writer.read_classified = function(path) w.page.epoch = 52; return read(path) end
	end },
	{ "the folder changed", nil, function(w) w.dir = "/elsewhere" end },
	{ "the writer lost its classified read", "Personal save requires classified source", function(w)
		w.writer.read_classified = nil
	end },
	{ "the parser lost its snapshot read", "Personal save requires classified source", function(w)
		w.reader.parse_text = nil
	end },
	{ "the decoder is gone", "Personal save requires the canonical TOML decoder.", function(w) w.codec.decode = nil end },
	{ "the codec is no module", "Personal save requires the canonical TOML decoder.", function()
		package.loaded["core.text.engine.toml_codec"] = true
	end },
	{ "the decoder raises", "Personal source TOML validation refused", function(w)
		w.codec.decode = function() error({}) end
	end },
	{ "the decoder refuses", "Personal source TOML validation refused", function(w)
		w.codec.decode = function() return nil end
	end },
	{ "the parser raises", "Personal source parse refused", function(w) w.reader.parse_text = function() error({}) end end },
	{ "the parser does not commit", "Personal source parse refused", function(w)
		w.reader.parse_text = function() return { meta = {} }, false end
	end },
	{ "the parser answers no projection", "Personal source parse refused", function(w)
		w.reader.parse_text = function() return "x", true end
	end },
	{ "the projection has no meta", "Personal source parse refused", function(w)
		w.reader.parse_text = function() return {}, true end
	end },
	{ "the page closes during the parse", nil, function(w)
		local parse = w.reader.parse_text
		w.reader.parse_text = function(content) w.page.epoch = 52; return parse(content) end
	end },
}

helpers.describe("hotstring editor save of a source that moved", function()
	for _, case in ipairs(BEFORE_WRITE) do
		helpers.it("writes nothing when " .. case[1], function()
			World.with(function(w)
				opened(w)
				case[3](w)
				assert_refused(w, case[2], case[1])
			end)
		end)
	end

	helpers.it("refuses a save from a page that was never shown the file", function()
		World.with(function(w)
			assert_refused(w, nil, "no opening")
			opened(w)
			helpers.assert_eq(w.save(model(), { app_name = "other", epoch = 51 }), { saved = false })
			helpers.assert_eq(w.writes, {})
		end)
	end)

	helpers.it("saves an absent file as a new one", function()
		World.with(function(w)
			os.remove(w.path)
			opened(w)
			helpers.assert_eq(w.save(), { saved = true })
			helpers.assert_true(w.read():find('"abc"', 1, true) ~= nil)
			helpers.assert_eq(w.enabled, { { category = "personal", names = { "english" } } })
		end)
	end)
end)

helpers.describe("hotstring editor save the writer cannot account for", function()
	helpers.it("reports a refusing or raising writer", function()
		local answers = { function() return false, "conflict" end, function() return "yes" end, function() error("disk") end,
			function() error(true, 0) end }
		local reasons = { "conflict", "nil", "nil", "nil" }
		for index, answer in ipairs(answers) do
			World.with(function(w)
				opened(w)
				w.on_write = answer
				helpers.assert_eq(w.save(), { saved = false })
				helpers.assert_true(w.logged("error bridge.hsEditor Could not write '" .. w.path .. "': " .. reasons[index]))
				helpers.assert_eq(w.reloads, 0)
				w.on_write = nil
				helpers.assert_eq(w.save(), { saved = true }, "the opening survives a refused write")
			end)
		end
	end)

	helpers.it("drops the consent when the write lacks its committed bytes or its page", function()
		for label, answer in pairs({ ["no bytes"] = function() return true end,
			["a closed page"] = function(w) w.page.epoch = 52; return true, nil, "bytes" end }) do
			World.with(function(w)
				opened(w)
				w.on_write = function() return answer(w) end
				helpers.assert_eq(w.save(), { saved = false }, label)
				helpers.assert_true(w.logged("error bridge.hsEditor Personal write lacks an owned committed payload"), label)
				helpers.assert_eq(w.reloads, 0, label)
				w.page.epoch = 51
				w.on_write = nil
				w.put(World.SOURCE)
				assert_refused(w, nil, label)
			end)
		end
	end)

	helpers.it("leaves a page opened during the write with its own consent", function()
		World.with(function(w)
			opened(w)
			w.on_write = function()
				w.on_write = nil
				w.ready()
				return true, nil, "bytes"
			end
			helpers.assert_eq(w.save(), { saved = false })
			helpers.assert_eq(w.save(), { saved = true })
		end)
	end)

	helpers.it("keeps the comments and the layout the user wrote in the file", function()
		World.with(function(w)
			w.put(World.SOURCE:gsub("%[english%]", "# My own note\n[english]"))
			opened(w)
			helpers.assert_eq(w.save(), { saved = true })
			helpers.assert_true(w.read():find("# My own note", 1, true) ~= nil, w.read())
			helpers.assert_true(w.read():find('"abc"', 1, true) ~= nil, w.read())
		end)
	end)

	helpers.it("saves again over its own bytes, keeping the rows' identities", function()
		World.with(function(w)
			opened(w)
			helpers.assert_eq(w.save(model({ entry({ origin_id = "new:1" }) })), { saved = true })
			helpers.assert_eq(w.save(model({ entry({ origin_id = "new:1", trigger = "renamed" }) })), { saved = true })
			helpers.assert_eq(w.writes[2].sections.english.entries[1]._origin, { section = "english", trigger = "abc" })
			helpers.assert_eq(w.writes[2].sections.english.entries[1]._identity_new, false)
			helpers.assert_true(w.read():find('"renamed"', 1, true) ~= nil)
		end)
	end)
end)

helpers.describe("hotstring editor after a committed save", function()
	helpers.it("reloads the engine and reports the counts", function()
		World.with(function(w)
			opened(w)
			helpers.assert_eq(w.save(model({ entry(), entry({ trigger = "b" }) })), { saved = true })
			helpers.assert_eq(w.reloads, 1)
			helpers.assert_true(not w.logged("reload failed"))
			helpers.assert_true(w.logged("success bridge.hsEditor Personal hotstrings saved (1 section(s), 2 entrie(s))."))
			helpers.assert_eq(w.enabled, {}, "a section already in the file is not switched back on")
			helpers.assert_true(not w.logged("new personal section"))
		end)
	end)

	helpers.it("stays saved without a reload and warns about a failing one", function()
		World.with(function(w)
			opened(w)
			w.state.config.reload = nil
			helpers.assert_eq(w.save(), { saved = true })
			helpers.assert_true(not w.logged("reload failed"), "nothing was there to fail")
			w.state.config.reload = function() error("x") end
			helpers.assert_eq(w.save(), { saved = true })
			helpers.assert_true(w.logged("warn bridge.hsEditor Saved, but the reload failed"))
		end)
	end)

	helpers.it("switches on the sections the save created, and says when it could not", function()
		local answers = {
			{ function() return true end, "success bridge.hsEditor 1 new personal section(s) enabled." },
			{ function() return false, "locked" end, "could not be enabled (locked)" },
			{ function() return "yes", "odd" end, "could not be enabled (odd)" },
			{ function() error("boom", 0) end, "could not be enabled (boom)" },
			{ false, "could not be enabled (the hotstring configuration is unavailable)" },
		}
		for _, case in ipairs(answers) do
			World.with(function(w)
				opened(w)
				w.state.config.enable_new_sections = case[1] or nil
				local data = model()
				data.sections_order = { "english", "fresh" }
				data.sections.fresh = { description = "Fresh", entries = {} }
				helpers.assert_eq(w.save(data), { saved = true })
				helpers.assert_true(w.logged(case[2]), case[2] .. " — " .. w.said())
				helpers.assert_true(w.logged("enabled") ~= nil)
			end)
		end
	end)
end)
