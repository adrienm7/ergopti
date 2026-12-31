--- tests/unit/hotstrings/engine/common/personal/test_editor_model_edges.lua

--- Rewriting a personal file from the editor's rows: moved, renamed, removed
--- and added rows keep what the editor does not own.
local helpers = require("tests.helpers")
local Model = require("hotstrings.engine.catalogue.personal_model")
local Codec = require("core.text.engine.toml_codec")

local function line(trigger, extra)
	return '"' .. trigger .. '" = { output = "' .. trigger .. '!", is_word = true, auto_expand = false, '
		.. 'is_case_sensitive = false, final_result = false, is_case_sensitive_strict = false' .. (extra or "") .. " }"
end

local function row(trigger, overrides)
	local entry = { trigger = trigger, output = trigger .. "!", is_word = true, auto_expand = false,
		is_case_sensitive = false, final_result = false, is_case_sensitive_strict = false }
	for key, value in pairs(overrides or {}) do entry[key] = value end
	return entry
end

local function model(sections)
	local out = { sections_order = {}, sections = {} }
	for _, section in ipairs(sections) do
		out.sections_order[#out.sections_order + 1] = section[1]
		out.sections[section[1]] = { entries = section[2], description = section[3] }
	end
	return out
end

local function source(lines)
	return { status = "ok", content = table.concat(lines, "\n") .. "\n" }
end

local function prepare(from, sections)
	local candidate, refusal = Model.prepare(from, model(sections))
	helpers.assert_nil(refusal)
	return candidate, Codec.decode(candidate)
end

local TWO = { "[[one]]", line("a", ', future = "kept"') .. " # about a", line("b"), "[[two]]", line("c") }

helpers.describe("common personal editor rows", function()
	helpers.it("carries a moved or renamed row's hidden fields and comment", function()
		local origin = { section = "one", trigger = "a" }
		local moved, document = prepare(source(TWO), { { "one", { row("b") } },
			{ "two", { row("c"), row("a", { _origin = origin }) } } })
		helpers.assert_eq(document.one[1].a, nil)
		helpers.assert_eq(document.two[1].a.future, "kept")
		helpers.assert_contains(moved, "# about a")
		local _, renamed = prepare(source(TWO), { { "one", { row("z", { _origin = origin }), row("b") } },
			{ "two", { row("c") } } })
		helpers.assert_eq({ renamed.one[1].z.future, renamed.one[1].a }, { "kept" })
	end)

	helpers.it("gives a row marked new nothing of the row it replaces", function()
		local _, document = prepare(source(TWO), { { "one", { row("a", { _identity_new = true }), row("b") } },
			{ "two", { row("c") } } })
		helpers.assert_nil(document.one[1].a.future)
	end)

	helpers.it("refuses an origin that names no row, or one claimed twice", function()
		local origin = { section = "one", trigger = "a" }
		for _, rows in ipairs({ { row("a", { _origin = 1 }) }, { row("a", { _origin = { section = "one" } }) },
			{ row("a", { _origin = { trigger = "a" } }) }, { row("a", { _origin = { section = "no", trigger = "a" } }) },
			{ row("a", { _origin = { section = "one", trigger = "q" } }) },
			{ row("x", { _origin = origin }), row("y", { _origin = origin }) } }) do
			helpers.assert_eq({ Model.prepare(source(TWO), model({ { "one", rows }, { "two", { row("c") } } })) },
				{ nil, "invalid-personal-origin" })
		end
	end)

	helpers.it("removes a whole section and appends a new one", function()
		local from = source({ "[[one]] # kept note", line("a"), "[[two]]", line("c") })
		local candidate, document = prepare(from, { { "two", { row("c") } }, { "three", { row("d") } } })
		helpers.assert_nil(document.one)
		helpers.assert_contains(candidate, "# kept note")
		helpers.assert_eq({ document.two[1].c.output, document.three[1].d.output }, { "c!", "d!" })
		helpers.assert_eq(document._meta.sections_order, { "two", "three" })
		helpers.assert_eq(document._meta.sections.three, "three", "a section without description keeps its name")
	end)
end)

helpers.describe("common personal editor rows: fields and descriptions", function()
	helpers.it("keeps rows it does not project in place", function()
		local from = source({ "[[one]]", line("a"), "extra = 5", line("b") })
		local _, document = prepare(from, { { "one", { row("a"), row("b"), row("d") } } })
		helpers.assert_eq({ document.one[1].extra, document.one[1].d.output }, { 5, "d!" })
		helpers.assert_eq({ Model.prepare(from, model({ { "one", { row("b"), row("a") } } })) },
			{ nil, "unowned-personal-order" })
		helpers.assert_eq({ Model.prepare(from, model({})) }, { nil, "unowned-personal-section" })
	end)

	helpers.it("rewrites a row whose flag, state or priority changed", function()
		for _, change in ipairs({ { "is_word", false }, { "auto_expand", true }, { "is_case_sensitive", true },
			{ "final_result", true }, { "is_case_sensitive_strict", true }, { "priority", 4 }, { "template", true },
			{ "enabled", false } }) do
			local _, document = prepare(source(TWO), { { "one", { row("a", { [change[1]] = change[2] }), row("b") } },
				{ "two", { row("c") } } })
			helpers.assert_eq(document.one[1].a[change[1]], change[2], change[1])
			helpers.assert_eq(document.one[1].a.future, "kept")
		end
	end)

	helpers.it("removes an owned optional field the editor cleared", function()
		local from = source({ "[[one]]", line("a", ", priority = 4, enabled = false") })
		local _, document = prepare(from, { { "one", { row("a") } } })
		helpers.assert_eq({ document.one[1].a.priority, document.one[1].a.enabled }, {})
	end)

	helpers.it("stores a section description, and refuses to replace one it cannot read", function()
		local from = source({ "[_meta.sections.one]", 'description = "Old"', "[[one]]", line("a") })
		local _, document = prepare(from, { { "one", { row("a") }, "New" } })
		helpers.assert_eq(document._meta.sections.one.description, "New")
		local odd = source({ "[_meta.sections.one]", "description = 4", "[[one]]", line("a") })
		helpers.assert_eq({ Model.prepare(odd, model({ { "one", { row("a") }, "New" } })) },
			{ nil, "unowned-personal-description" })
		local _, kept = prepare(odd, { { "one", { row("a") } } })
		helpers.assert_eq(kept._meta.sections.one.description, 4)
		helpers.assert_eq({ Model.prepare(source({ "[_meta]", "Sections_order = []" }), model({})) },
			{ nil, "ambiguous-personal-metadata" })
	end)

	helpers.it("writes the description of a new file", function()
		local value = model({ { "one", {} } })
		value.meta = { description = "Mine" }
		local candidate = assert(Model.prepare({ status = "absent" }, value))
		helpers.assert_eq(Codec.decode(candidate)._meta.description, "Mine")
		local bare = assert(Model.prepare({ status = "absent" }, model({})))
		helpers.assert_eq(Codec.decode(bare)._meta.description, "")
	end)
end)
