--- tests/unit/hotstrings/engine/common/personal/test_editor_model_bytes.lua

--- ==============================================================================
--- MODULE: Personal File as Saved
--- DESCRIPTION:
--- The bytes a save leaves in the user's personal file: where each row lands,
--- which lines and comments stay as written and where a newline is added.
--- ==============================================================================

local helpers = require("tests.helpers")
local Model = require("hotstrings.engine.catalogue.personal_model")
local Codec = require("core.text.engine.toml_codec")

local FLAG_TAIL = "is_word = true, auto_expand = false, is_case_sensitive = false, "
	.. "final_result = false, is_case_sensitive_strict = false"

local function row(trigger, overrides)
	local entry = { trigger = trigger, output = trigger .. "!", is_word = true, auto_expand = false,
		is_case_sensitive = false, final_result = false, is_case_sensitive_strict = false }
	for key, value in pairs(overrides or {}) do entry[key] = value end
	return entry
end

--- A row as the file already holds it, in a hand-written spelling.
local function held(trigger) return '"' .. trigger .. '" = { output = "' .. trigger .. '!", is_word = true }' end

--- A row as a save writes a new one.
local function fresh(trigger)
	return '"' .. trigger .. '" = { auto_expand = false, final_result = false, is_case_sensitive = false, '
		.. 'is_case_sensitive_strict = false, is_word = true, output = "' .. trigger .. '!" }'
end

--- A held row as a save rewrites it.
local function rewritten(trigger, output)
	return '"' .. trigger .. '" = { output = "' .. (output or trigger .. "!") .. '", ' .. FLAG_TAIL .. " }"
end

local function save(content, sections)
	local model = { sections_order = {}, sections = {} }
	for _, section in ipairs(sections) do
		model.sections_order[#model.sections_order + 1] = section[1]
		model.sections[section[1]] = { entries = section[2] }
	end
	local source = content and { status = "ok", content = content } or { status = "absent" }
	local candidate, refusal = Model.prepare(source, model)
	helpers.assert_nil(refusal)
	return candidate
end

--- The candidate up to the metadata a save writes after the rows.
local function body(content, sections)
	local candidate = save(content, sections)
	return candidate:sub(1, (assert(candidate:find("[_meta", 1, true), candidate)) - 1):gsub("\n+$", "\n")
end

local function lines(...) return table.concat({ ... }, "\n") .. "\n" end

helpers.describe("common personal file: rows that stay", function()
	helpers.it("keeps an unchanged row byte for byte and each comment once", function()
		local spaced = '"a"  =  { output = "a!", is_word = true }   # hi'
		local text = body(lines("[[one]]", spaced, held("b") .. " # yo"),
			{ { "one", { row("a", { _origin = { section = "one", trigger = "a" } }),
				row("b", { output = "c" }) } } })
		helpers.assert_eq(text, lines("[[one]]", spaced, rewritten("b", "c") .. " # yo"))
	end)

	helpers.it("renames a row even when nothing else changed, its comment following", function()
		local text = body(lines("[[one]]", held("a") .. " # hi"),
			{ { "one", { row("z", { output = "a!", _origin = { section = "one", trigger = "a" } }) } } })
		helpers.assert_eq(text, lines("[[one]]", rewritten("z", "a!") .. " # hi"))
	end)

	helpers.it("adds no space to a rewritten row without a comment", function()
		local text = body(lines("[[one]]", held("a")), { { "one", { row("a", { output = "c" }) } } })
		helpers.assert_eq(text, lines("[[one]]", rewritten("a", "c")))
	end)

	helpers.it("leaves no line behind a deleted row, and keeps its comment", function()
		helpers.assert_eq(body(lines("[[one]]", held("a"), held("b")), { { "one", { row("a") } } }),
			lines("[[one]]", held("a")))
		helpers.assert_eq(body(lines("[[one]]", held("a"), held("b") .. " # why"), { { "one", { row("a") } } }),
			lines("[[one]]", held("a"), "# why"))
	end)
end)

helpers.describe("common personal file: where rows land", function()
	helpers.it("writes rows where the section's first row was, between its comments", function()
		local text = body(lines("[[one]]", "# head", held("a"), "# tail"), { { "one", { row("n"), row("a") } } })
		helpers.assert_eq(text, lines("[[one]]", "# head", fresh("n"), held("a"), "# tail"))
	end)

	helpers.it("writes the first row of an empty section under its header", function()
		local text = body(lines("[[one]]", "# head", "[[two]]", held("a")),
			{ { "one", { row("n") } }, { "two", { row("a") } } })
		helpers.assert_eq(text, lines("[[one]]", fresh("n"), "# head", "[[two]]", held("a")))
	end)

	helpers.it("adds a row to a section with hidden assignments before the next section", function()
		local text = body(lines("[[one]]", held("a"), "extra = 5", "[[two]]", held("c")),
			{ { "one", { row("a"), row("d") } }, { "two", { row("c") } } })
		helpers.assert_eq(text, lines("[[one]]", held("a"), "extra = 5", fresh("d"), "[[two]]", held("c")))
	end)

	helpers.it("deletes a row of a section with hidden assignments", function()
		local text = body(lines("[[one]]", held("a"), held("b"), "extra = 5"), { { "one", { row("b") } } })
		helpers.assert_eq(text, lines("[[one]]", held("b"), "extra = 5"))
	end)
end)

helpers.describe("common personal file: newlines", function()
	helpers.it("starts a new file with its first section", function()
		local candidate = save(nil, { { "one", { row("a") } } })
		helpers.assert_eq(candidate:sub(1, #lines("[[one]]", fresh("a"))), lines("[[one]]", fresh("a")))
	end)

	helpers.it("puts a new section on its own line, with no blank one before it", function()
		local two = { { "one", {} }, { "two", { row("c") } } }
		for _, content in ipairs({ "[[one]]", "[[one]]\n" }) do
			helpers.assert_eq(body(content, two), lines("[[one]]", "[[two]]", fresh("c")))
		end
	end)

	helpers.it("puts the first row of a file without a final newline on its own line", function()
		helpers.assert_eq(body("[[one]]", { { "one", { row("n") } } }), lines("[[one]]", fresh("n")))
	end)

	helpers.it("adds no blank line when the file ends without a newline", function()
		local content = lines("[[one]]", held("a")) .. held("b")
		local candidate = save(content, { { "one", { row("a"), row("b") } } })
		helpers.assert_contains(candidate, held("b") .. "\n[_meta]")
		helpers.assert_contains(save("[[one]]", { { "one", {} } }), "[[one]]\n[_meta]")
	end)

	helpers.it("leaves no blank line in a section emptied of its rows", function()
		local text = body(lines("[[one]]", held("a"), "[[two]]", held("c")),
			{ { "one", {} }, { "two", { row("c") } } })
		helpers.assert_eq(text, lines("[[one]]", "[[two]]", held("c")))
	end)

	helpers.it("ends a moved last line before the row written after it", function()
		local content = lines("[[two]]", held("c"), "[[one]]") .. held("b")
		local text = body(content, { { "one", {} },
			{ "two", { row("b", { _origin = { section = "one", trigger = "b" } }), row("c") } } })
		helpers.assert_eq(text, lines("[[two]]", rewritten("b"), held("c"), "[[one]]"))
	end)

	helpers.it("adds no blank line after a moved line that already ends", function()
		local content = lines("[[two]]", held("c"), "[[one]]", held("a"), held("b"))
		local text = body(content, { { "one", { row("b") } },
			{ "two", { row("a", { _origin = { section = "one", trigger = "a" } }), row("c") } } })
		helpers.assert_eq(text, lines("[[two]]", rewritten("a"), held("c"), "[[one]]", held("b")))
	end)

	helpers.it("answers a reordered file without a final newline with no unreadable bytes", function()
		local content = lines("[[one]]", held("a")) .. held("b")
		local candidate, refusal = Model.prepare({ status = "ok", content = content },
			{ sections_order = { "one" }, sections = { one = { entries = { row("b"), row("a") } } } })
		if candidate then helpers.assert_not_nil(Codec.decode(candidate))
		else helpers.assert_type(refusal, "string") end
	end)
end)

helpers.describe("common personal file: headers", function()
	helpers.it("finds a section behind a byte order mark or a comment glued to it", function()
		for _, header in ipairs({ "\239\187\191[[one]]", "[[one]]# note" }) do
			local text = body(lines(header, held("a")), { { "one", { row("a"), row("n") } } })
			helpers.assert_eq(text, lines(header, held("a"), fresh("n")))
		end
	end)

	helpers.it("keeps rows written before any section, beside a metadata table", function()
		local content = lines(held("t"), "[_meta]", "future = 1", "[[one]]", held("a"))
		local out = Codec.decode(save(content, { { "one", { row("a") } } }))
		helpers.assert_eq({ out.t.output, out._meta.future, out.one[1].a.output }, { "t!", 1, "a!" })
	end)
end)

helpers.describe("common personal file: a last row without a final newline", function()
	helpers.it("saves a new row under it", function()
		helpers.assert_eq(body("[[one]]\n" .. held("a"), { { "one", { row("a"), row("b") } } }),
			lines("[[one]]", held("a"), fresh("b")))
	end)

	helpers.it("swaps it with the row above", function()
		helpers.assert_eq(body("[[one]]\n" .. held("a") .. "\n" .. held("b"), { { "one", { row("b"), row("a") } } }),
			lines("[[one]]", held("b"), held("a")))
	end)
end)

helpers.describe("common personal file: a section name the file cannot hold", function()
	helpers.it("refuses a name with a colon as an invalid section", function()
		local candidate, refusal = Model.prepare({ status = "absent" },
			{ sections_order = { "a:b" }, sections = { ["a:b"] = { entries = { row("x") } } } })
		helpers.assert_nil(candidate)
		helpers.assert_eq(refusal, "invalid-personal-section")
	end)
end)

helpers.describe("common personal file: a last row moved to a new section", function()
	local content = "[[a]]\n" .. held("k") .. "\n" .. held("x")
	local moved = row("x", { _origin = { section = "a", trigger = "x" } })

	helpers.it("saves it when it comes first there", function()
		helpers.assert_eq(body(content, { { "a", { row("k") } }, { "b", { moved, row("y") } } }),
			lines("[[a]]", held("k"), "[[b]]", rewritten("x"), fresh("y")))
	end)

	helpers.it("saves it when it comes last there", function()
		helpers.assert_eq(body(content, { { "a", { row("k") } }, { "b", { row("y"), moved } } }),
			lines("[[a]]", held("k"), "[[b]]", fresh("y"), rewritten("x")))
	end)
end)

helpers.describe("common personal file: a last row moved into a section with foreign content", function()
	local content = '[[a]]\n"bad" = 3\n[[b]]\n' .. held("x")
	local moved = row("x", { _origin = { section = "b", trigger = "x" } })

	helpers.it("keeps the row inserted after it on its own line", function()
		local candidate = save(content, { { "a", { moved, row("y") } } })
		helpers.assert_contains(candidate, "\n" .. rewritten("x") .. "\n" .. fresh("y") .. "\n")
	end)
end)
