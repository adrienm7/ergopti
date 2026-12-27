--- tests/unit/keyboard/engine/config/test_tap_hold_file_edits.lua

--- ==============================================================================
--- MODULE: Which Lines A Tap-Hold Save Touches (macOS)
--- DESCRIPTION:
--- A save compares the file it read with the document to publish, leaf by leaf:
--- the sign and the kind of a number count, an array changes as one value, and a
--- change with no line of its own rewrites the file wherever it is nested.
--- ==============================================================================

local helpers = require("tests.helpers")

local FileLog = require("tests.unit.keyboard.engine.config.tap_hold_file_log")
local TomlCodec = require("core.text.engine.toml.codec")

local REWRITTEN = "rewritten whole"

--- The source every case edits: a comment on top, then `body`.
local function source_with(File, body)
	return "# top\n[_meta]\nschema_version = " .. File.registry().current .. "\n\n" .. body
end

--- What a save publishes when `change` edits the document decoded from `source`.
local function publish(File, source, change)
	local document, shapes = TomlCodec.decode_with_shapes(source)
	change(document, shapes)
	local file = File.read(document, shapes, "u.toml")
	file.source_text = source
	return File.encode(file, file.model)
end

--- Asserts that a change of `body` by `change` gives `wanted`, line by line.
local function edits(File, lines, body, change, wanted)
	helpers.assert_eq(publish(File, source_with(File, body), change), source_with(File, wanted))
	helpers.assert_eq(lines, {})
end

local function number_cases()
	helpers.it("leaves a file with zeros, fractions and arrays as it is", function()
		FileLog.with_file(function(File, lines)
			local body = "[box]\nnone = 0 # zero\nminus = -0.0\nplus = 0.0\npart = 0.5\noff = false\nlist = [0, 1]\nword = \"\"\n"
			edits(File, lines, body, function() end, body)
		end)
	end)

	helpers.it("writes a zero whose sign changed", function()
		FileLog.with_file(function(File)
			for from, to in pairs({ ["0.0"] = -0.0, ["-0.0"] = 0.0 }) do
				local text = publish(File, source_with(File, "[box]\nleaf = " .. from .. "\n"), function(d) d.box.leaf = to end)
				helpers.assert_eq(1 / TomlCodec.decode(text).box.leaf, 1 / to, "from " .. from)
			end
		end)
	end)

	helpers.it("writes one leaf of an array that changed, grew or shrank as the whole array", function()
		FileLog.with_file(function(File, lines)
			local body = "[box]\nlist = [1, 2]\n"
			edits(File, lines, body, function(d) d.box.list[2] = 3 end, "[box]\nlist = [1, 3]\n")
			edits(File, lines, body, function(d) d.box.list[3] = 3 end, "[box]\nlist = [1, 2, 3]\n")
			edits(File, lines, body, function(d) d.box.list[2] = nil end, "[box]\nlist = [1]\n")
		end)
	end)

	helpers.it("takes two numbers of one value as the same where Lua has one kind of number", function()
		FileLog.with_file(function(File, lines)
			local kind_of = math.type
			math.type = nil
			local ok, text = pcall(publish, File, source_with(File, "[box]\nleaf = 1\n"), function(d) d.box.leaf = 1.0 end)
			math.type = kind_of
			helpers.assert_eq({ ok, text }, { true, source_with(File, "[box]\nleaf = 1\n") })
			helpers.assert_eq(lines, {})
		end)
	end)
end

local function nested_cases()
	helpers.it("publishes the bytes it read when all that changed is an empty table", function()
		FileLog.with_file(function(File, lines)
			local body = "[box]\none = 1\n"
			edits(File, lines, body, function(d) d.box.fresh = {} end, body)
		end)
	end)

	helpers.it("removes a table with all it holds", function()
		FileLog.with_file(function(File, lines)
			edits(File, lines, "[box]\none = 1\n\n[box.inner]\nleaf = 1\n", function(d) d.box.inner = nil end, "[box]\none = 1\n\n")
		end)
	end)

	helpers.it("writes a table where a value was, and a value where a table was", function()
		FileLog.with_file(function(File, lines)
			local text = publish(File, source_with(File, "[box]\none = 1\ntwo = 2 # kept\n"), function(d) d.box.one = { leaf = 5 } end)
			helpers.assert_eq(TomlCodec.decode(text).box, { one = { leaf = 5 }, two = 2 })
			helpers.assert_contains(text, "two = 2 # kept")
			text = publish(File, source_with(File, "[box]\ntwo = 2 # kept\n\n[box.one]\nleaf = 5\n"), function(d) d.box.one = 1 end)
			helpers.assert_eq(TomlCodec.decode(text).box, { one = 1, two = 2 })
			helpers.assert_contains(text, "two = 2 # kept")
			helpers.assert_eq(lines, {})
		end)
	end)

	helpers.it("rewrites the file for a list of tables, however deep it is", function()
		FileLog.with_file(function(File, lines)
			local source = source_with(File, "[box]\none = 1\n\n[box.inner]\nleaf = 1\n")
			-- An array is one by the codec's own record, not by its keys.
			local function rows(shapes, first)
				local list = { first or { x = 1 }, { x = 2 } }
				shapes.arrays[list] = true
				return list
			end
			for index, change in ipairs({
				function(d, shapes) d.box.inner.rows = rows(shapes) end,
				function(d, shapes) d.box.fresh = { rows = rows(shapes) } end,
				function(d, shapes) d.box.fresh = { deep = { rows = rows(shapes) } } end,
				function(d, shapes) d.box.mixed = rows(shapes, 1) end,
			}) do
				local text = publish(File, source, change)
				helpers.assert_nil(text:find("# top", 1, true), "change " .. index)
				helpers.assert_eq(TomlCodec.decode(text).box.one, 1)
				helpers.assert_eq(FileLog.count(lines, REWRITTEN), index)
			end
		end)
	end)

	helpers.it("rewrites the file when a leaf before any table changes, keeping the new value", function()
		FileLog.with_file(function(File, lines)
			local source = "loose = 1\n" .. source_with(File, "[box]\none = 1\n")
			local text = publish(File, source, function(d) d.loose, d.box.one = 2, 7 end)
			local document = TomlCodec.decode(text)
			helpers.assert_eq({ document.loose, document.box.one }, { 2, 7 })
			helpers.assert_eq(FileLog.count(lines, REWRITTEN), 1)
		end)
	end)

	helpers.it("publishes the change of a source whose lines the editor cannot follow", function()
		FileLog.with_file(function(File)
			for _, body in ipairs({ "[box]\ninner = { leaf = 1 }\n", "[box]\ninner.leaf = 1\n", "[[rows]]\nx = 1\n[box.inner]\nleaf = 1\n",
				"[box]\n\"inner\" = { leaf = 1, other = 2 }\n" }) do
				local text = publish(File, source_with(File, body), function(d) d.box.inner.leaf = 9 end)
				helpers.assert_eq(TomlCodec.decode(text).box.inner.leaf, 9, body)
			end
		end)
	end)

	helpers.it("stamps a file whose stamp is no table", function()
		FileLog.with_file(function(File)
			local document, shapes = TomlCodec.decode_with_shapes("[box]\none = 1\n")
			local text = File.encode({ writable = true, document = document, shapes = shapes, before = {} }, {})
			helpers.assert_eq(TomlCodec.decode(text), { _meta = { schema_version = File.registry().current }, box = { one = 1 } })
			document._meta = { schema_version = 0, note = "mine" }
			text = File.encode({ writable = true, document = document, before = {} }, {})
			helpers.assert_eq(TomlCodec.decode(text)._meta, { schema_version = File.registry().current, note = "mine" })
		end)
	end)
end

helpers.describe("Tap-hold save: leaves (tap-hold-file-edits)", number_cases)
helpers.describe("Tap-hold save: nested changes (tap-hold-file-edits)", nested_cases)
