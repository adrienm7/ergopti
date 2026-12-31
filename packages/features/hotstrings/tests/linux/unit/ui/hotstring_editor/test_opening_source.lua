--- tests/unit/hotstrings/ui/hotstring_editor/test_opening_source.lua

--- ==============================================================================
--- MODULE: Hotstring Editor Opening (Linux)
--- DESCRIPTION:
--- Which source the editor admits and what it shows of it: the personal file is
--- read only for the sending page, a source that cannot be proven sound shows
--- nothing, and every field of the model reaches the page with its own type.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.editor_bridge_world")

-- The owner of the notice about the lines left out, loaded over the case's own log.
local READABLE = "hotstrings.engine.catalogue.readable_source"

local function refused(w, context, why)
	helpers.assert_eq(w.ready(context), false, why)
	helpers.assert_eq(w.payload(), nil, why)
	helpers.assert_true(not w.logged("payload encoding failed"), why)
end

helpers.describe("hotstring editor admission of a page", function()
	helpers.it("reads the personal file only for the sending, current page", function()
		World.with(function(w)
			local reads = {}
			local read = w.writer.read_classified
			w.writer.read_classified = function(path) reads[#reads + 1] = path; return read(path) end
			refused(w, { app_name = "other", epoch = 51 }, "another window")
			refused(w, { app_name = "hotstring_editor", epoch = 50 }, "an old page")
			refused(w, { app_name = "hotstring_editor" }, "no epoch")
			helpers.assert_eq(w.bridge.push_init(w.state), false, "no context")
			for _, epoch in ipairs({ "51", 0, -1, 1.5 }) do
				w.page.epoch = epoch
				refused(w, { app_name = "hotstring_editor", epoch = epoch }, "epoch " .. tostring(epoch))
			end
			w.page.on_current_epoch = function() error(51, 0) end
			refused(w, w.context, "a raising host")
			helpers.assert_eq(reads, {})
			w.page.on_current_epoch = nil
			w.page.epoch = 1
			helpers.assert_true(w.ready({ app_name = "hotstring_editor", epoch = 1 }), "the first page has epoch 1")
			helpers.assert_eq(reads, { w.path })
		end)
	end)

	helpers.it("needs the manager's epoch question", function()
		World.with(function(w)
			w.manager.current_epoch = nil
			refused(w, w.context, "no current_epoch")
		end)
	end)

	helpers.it("needs a hotstrings folder to find the personal file", function()
		for label, state in pairs({ ["no state"] = false, ["no config"] = {}, ["no folder question"] = { config = {} } }) do
			World.with(function(w)
				w.state = state or nil
				refused(w, w.context, label)
				helpers.assert_true(w.logged("error bridge.hsEditor No hotstrings config module"), label)
			end)
		end
		for _, dir in ipairs({ "", 7 }) do
			World.with(function(w)
				w.dir = dir
				refused(w, w.context, "folder " .. tostring(dir))
				helpers.assert_true(w.logged("error bridge.hsEditor The hotstrings config directory is unset"))
			end)
		end
	end)

	helpers.it("shows nothing when the page closes while the file is read", function()
		World.with(function(w)
			local read = w.writer.read_classified
			w.writer.read_classified = function(path) w.page.epoch = 52; return read(path) end
			refused(w, w.context, "closed during the read")
		end)
	end)
end)

--- Sources that cannot be proven sound: each rewires one owner of the read.
local UNSOUND = {
	{ "the read raises", function(w) w.writer.read_classified = function() error("io") end end },
	{ "the read fails", function(w) w.writer.read_classified = function() return nil, "error" end end },
	{ "a read file has no text", function(w) w.writer.read_classified = function() return nil, "ok" end end },
	{ "a read file has no text, whatever decodes it", function(w)
		w.writer.read_classified = function() return nil, "ok" end
		w.codec.decode = function() return {} end
		w.reader.parse_text = function() return { meta = {}, sections_order = {}, sections = {} }, true end
	end },
	{ "an absent file has a text", function(w) w.writer.read_classified = function() return "x", "absent" end end },
	{ "no decoder", function(w) w.codec.decode = nil end },
	{ "the parser raises", function(w) w.reader.parse_text = function() error("bad") end end },
	{ "the parser does not commit", function(w)
		w.reader.parse_text = function() return { meta = {}, sections_order = {}, sections = {} }, false end
	end },
	{ "the projection is not a table", function(w) w.reader.parse_text = function() return "x", true end end },
	{ "the projection has no meta", function(w)
		w.reader.parse_text = function() return { sections_order = {}, sections = {} }, true end
	end },
	{ "the projection has no order", function(w)
		w.reader.parse_text = function() return { meta = {}, sections = {} }, true end
	end },
	{ "the projection has no sections", function(w)
		w.reader.parse_text = function() return { meta = {}, sections_order = {} }, true end
	end },
	{ "no writer", function(w) w.writer.write = nil end },
	{ "the writer is no module", function() package.loaded["core.text.engine.toml_codec.writer"] = true end },
	{ "the writer cannot classify", function(w) w.writer.read_classified = nil end },
	{ "no parser", function(w) w.reader.parse = nil end },
	{ "the parser is no module", function() package.loaded["core.text.engine.toml.reader"] = true end },
	{ "the parser cannot take a snapshot", function(w) w.reader.parse_text = nil end },
}

helpers.describe("hotstring editor opening of an unsound source", function()
	for _, case in ipairs(UNSOUND) do
		helpers.it("shows nothing when " .. case[1], function()
			World.with(function(w)
				case[2](w)
				refused(w, w.context, case[1])
			end)
		end)
	end
end)

helpers.describe("hotstring editor opening of a source the codec refused", function()
	for name, decode in pairs({ raises = function() error("bad") end, refuses = function() return nil end }) do
		helpers.it("lists what the reader still reads when the decoder " .. name .. ", and says so", function()
			local restore = helpers.keep_loaded({ READABLE })
			package.loaded[READABLE] = nil
			local ok, problem = pcall(World.with, function(w)
				w.codec.decode = decode
				helpers.assert_eq(w.ready(), true)
				helpers.assert_eq(type(w.payload().sections), "table")
				helpers.assert_contains(w.said(), "the editor lists the others and saves nothing.")
			end)
			restore()
			if not ok then error(problem, 0) end
		end)
	end
end)

--- A projection holding every shape the model can take.
local function odd_projection()
	local full = { trigger = "a", output = "A", is_word = true, auto_expand = true, is_case_sensitive = true,
		final_result = true, is_case_sensitive_strict = true, template = true, alternatives = { "x" },
		pick = "random", priority = 9, action = "select_all", workflow = "w", erase_trigger = false,
		enabled = false }
	local odd = { trigger = 1, output = false, is_word = "yes", auto_expand = 1, is_case_sensitive = "no",
		final_result = 0, is_case_sensitive_strict = "x", template = "x", priority = "9" }
	return { meta = {}, sections_order = { "-", "one", "scalar", "two", "none" }, sections = {
		["-"] = { description = "separator", entries = { full } },
		one = { description = "One", entries = { full, odd } },
		scalar = "text",
		two = { description = 3, entries = "x" },
	} }
end

helpers.describe("hotstring editor payload of a model", function()
	helpers.it("sends every field with its own type and skips what is no section", function()
		World.with(function(w)
			w.reader.parse_text = function() return odd_projection(), true end
			w.workflows = { { value = "wf" } }
			helpers.assert_true(w.ready())
			local sections = w.payload().sections
			helpers.assert_eq(#sections, 2)
			helpers.assert_eq({ sections[1].name, sections[1].description }, { "one", "One" })
			helpers.assert_eq({ sections[2].name, sections[2].description, sections[2].entries }, { "two", "two", {} })
			helpers.assert_eq(sections[1].entries[1], { origin_id = "row:1", trigger = "a", output = "A",
				is_word = true, auto_expand = true, is_case_sensitive = true, final_result = true,
				is_case_sensitive_strict = true, template = true, alternatives = { "x" }, pick = "random",
				priority = 9, action = "select_all", workflow = "w", erase_trigger = false, enabled = false })
			helpers.assert_eq(sections[1].entries[2], { origin_id = "row:2", trigger = "", output = "",
				is_word = false, auto_expand = false, is_case_sensitive = false, final_result = false,
				is_case_sensitive_strict = false, template = false, enabled = true })
		end)
	end)

	helpers.it("sends the host's settings beside the sections", function()
		World.with(function(w)
			w.stored["hotstring_editor.view"] = "text"
			w.stored["hotstring_editor.auto_close"] = true
			w.stored["hotstring_editor.default_section"] = "english"
			w.workflows = { { value = "wf" } }
			helpers.assert_true(w.ready())
			local payload = w.payload()
			payload.sections = nil
			helpers.assert_eq(payload, { row_identity = true, trigger_char = "K", star = "M", view = "text", side_form = true,
				auto_close = true, default_section = "english", default_priority = 42, open_mode = "menu",
				platform = "linux", actions = { { value = "select_all" } }, workflows = { { value = "wf" } },
				import_detected = { "tool" } })
			helpers.assert_eq(w.priority_category, "personal")
			helpers.assert_true(w.logged("success bridge.hsEditor Hotstring editor initialized"))
			helpers.assert_true(w.logged("mode 'menu'"))
		end)
	end)

	helpers.it("sends off switches as false and no priority it cannot read", function()
		local answers = { function() error("x") end, function() return "5" end, false }
		for _, answer in ipairs(answers) do
			World.with(function(w)
				w.priority.source_priority = answer or nil
				helpers.assert_true(w.ready())
				local payload = w.payload()
				helpers.assert_eq(payload.default_priority, nil)
				helpers.assert_eq({ payload.view, payload.side_form, payload.auto_close, payload.workflows }, { "", true, false, {} })
			end)
		end
	end)
end)

helpers.describe("hotstring editor opening that does not reach the page", function()
	helpers.it("fails on an encoder that is missing, raises or answers no text", function()
		for _, encode in ipairs({ false, function() error("x") end, function() return nil end }) do
			World.with(function(w)
				package.loaded["core.text.engine.json"] = { encode = encode or nil }
				helpers.assert_eq(w.ready(), false)
				helpers.assert_true(w.logged(type(encode) == "function" and "payload encoding failed"
					or "the shared json module is unavailable"), w.said())
				helpers.assert_eq(#w.page.scripts, 0)
			end)
		end
	end)

	helpers.it("fails without a manager that evaluates", function()
		World.with(function(w)
			w.manager.eval_js = nil
			helpers.assert_eq(w.ready(), false)
			helpers.assert_true(w.logged("error bridge.hsEditor Cannot push initData(): webview_manager.eval_js"))
		end)
	end)

	helpers.it("keeps the pending mode when the evaluation raises", function()
		World.with(function(w)
			w.bridge.set_pending_mode("shortcut")
			w.page.on_eval = function() error("gone") end
			helpers.assert_eq(w.ready(), false)
			w.page.on_eval = nil
			helpers.assert_true(w.ready())
			helpers.assert_eq(w.payload().open_mode, "shortcut")
		end)
	end)

	helpers.it("admits no source when the page did not take the data", function()
		for label, effect in pairs({ refused = function() return false end, odd = function() return 1 end,
			closed = function(w) w.page.epoch = 52; return true end }) do
			World.with(function(w)
				w.page.on_eval = function() return effect(w) end
				helpers.assert_eq(w.ready(), false, label)
				helpers.assert_true(w.logged("warn bridge.hsEditor The editor reported ready but its window is gone"), label)
				w.page.epoch = 51
				w.page.on_eval = nil
				helpers.assert_eq(w.save(), { saved = false }, label)
				helpers.assert_eq(w.read(), World.SOURCE, label)
			end)
		end
	end)

	helpers.it("forgets the previous opening when a new one fails", function()
		World.with(function(w)
			helpers.assert_true(w.ready())
			w.page.on_eval = function() return false end
			helpers.assert_eq(w.ready(), false)
			w.page.on_eval = nil
			helpers.assert_eq(w.save(), { saved = false })
			helpers.assert_eq(w.read(), World.SOURCE)
		end)
	end)
end)
