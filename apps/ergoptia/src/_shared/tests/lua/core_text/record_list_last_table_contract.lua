--- _shared/tests/lua/core_text/record_list_last_table_contract.lua

--- ==============================================================================
--- MODULE: Saved Model List As Last Table Contract
--- DESCRIPTION:
--- When the saved model records end the file, the blank line of a section
--- appended after them extended the last record, and the list owner refused the
--- whole batch as a change made to the record. The writer puts a new section
--- above such a list; another writer may still append one. Trailing line breaks
--- separate tables; they are no part of a record. Any other byte still is.
--- ==============================================================================

local Codec   = require("core.text.engine.toml_codec.codec")
local Records = require("core.text.engine.toml_codec.record_list")
local Writer  = require("core.text.engine.toml_codec.writer")
local LeafRows = require("core.text.engine.toml_codec.leaf_rows")

local HEAD = "[llm]\nenabled = true\n\n"
local FIRST = "[[llm.models.user_models]]\nbackend = \"mlx\"\nname = \"first\"\nfuture = 1\n"
local LAST = "[[llm.models.user_models]]\nbackend = \"ollama\"\nname = \"last\" # kept comment"
local NEW_ROW = { section = "metrics", key = "enabled", value = true }
local NEW_SECTION = "\n[metrics]\nenabled = true\n"
local NEW_SECTION_ABOVE = "[metrics]\nenabled = true\n\n"

--- Detached desired rows of a source.
local function rows_of(source)
	return LeafRows.clone_value(Records.capture(source).rows)
end

--- Prepares one ordinary row with the model operation over a fixed source.
local function prepare(source, desired, path)
	local adapter = { read_with_status = function() return source, "ok" end }
	local operation = Records.prepare(source, desired, path)
	local ok, detail, content = Writer.prepare_batch(path, { NEW_ROW, operation }, adapter, { status = "ok", content = source })
	return ok, detail, content, operation
end

return function(helpers)
	helpers.describe("saved model records at the end of the file (record-list-last-table-2026-12-24)", function()
		for label, ending in pairs({ ["no line break"] = "", ["one line break"] = "\n", ["blank lines"] = "\n\n\n",
			["Windows line breaks"] = "\r\n" }) do
			helpers.it("accepts a new section after " .. label, function()
				local source = HEAD .. FIRST .. LAST .. ending
				local ok, detail, content = prepare(source, rows_of(source), "last-table-keep-" .. label)
				helpers.assert_eq(ok, true, detail)
				-- Added lines take CRLF when the file holds one.
				local above = ending == "\r\n" and NEW_SECTION_ABOVE:gsub("\n", "\r\n") or NEW_SECTION_ABOVE
				helpers.assert_eq(content, HEAD .. above .. FIRST .. LAST .. ending)
			end)
		end

		helpers.it("edits the last record while a new section comes above the list", function()
			local source = HEAD .. FIRST .. LAST .. "\n"
			local desired = rows_of(source)
			desired[2].name = "renamed"
			local ok, detail, content = prepare(source, desired, "last-table-edit")
			helpers.assert_eq(ok, true, detail)
			helpers.assert_eq(content, HEAD .. NEW_SECTION_ABOVE .. FIRST .. LAST:gsub("last\"", "renamed\"") .. "\n")
		end)

		helpers.it("restores a removed last record beside the section added with its removal", function()
			local source = HEAD .. FIRST .. LAST
			local path = "last-table-inverse"
			local all = rows_of(source)
			local ok, detail, content, operation = prepare(source, { all[1] }, path)
			helpers.assert_eq(ok, true, detail)
			helpers.assert_eq(#Codec.decode(content).llm.models.user_models, 1)
			Records.acknowledge(operation, content)

			local restored = Records.apply(Records.prepare(content, all, path), content, content)
			local document = Codec.decode(restored)
			helpers.assert_eq(document.metrics, { enabled = true }, restored)
			helpers.assert_eq(document.llm.models.user_models,
				{ { backend = "mlx", name = "first", future = 1 }, { backend = "ollama", name = "last" } })
		end)

		helpers.it("keeps a row's origin when another writer appended a section", function()
			local source = HEAD .. FIRST .. LAST
			local desired = rows_of(source)
			desired[2].name = "renamed"
			local current = source .. NEW_SECTION
			local rendered = Records.apply(Records.prepare(current, desired, "last-table-origin"), current, current)
			helpers.assert_eq(rendered, HEAD .. FIRST .. LAST:gsub("last\"", "renamed\"") .. NEW_SECTION)
		end)

		helpers.it("adds a record after an invalid last one without a line break", function()
			local invalid = "[[llm.models.user_models]]\nbackend = \"mlx\"\nname = \"\""
			local source = HEAD .. invalid
			local operation = Records.prepare(source, { { backend = "ollama", name = "added" } }, "last-table-invalid")
			helpers.assert_eq(Records.apply(operation, source, source),
				source .. "\n[[llm.models.user_models]]\nbackend = \"ollama\"\nname = \"added\"\n")
		end)

		helpers.it("still refuses a real change of the last record", function()
			local source = HEAD .. FIRST .. LAST .. "\n"
			local operation = Records.prepare(source, rows_of(source), "last-table-changed")
			for _, changed in ipairs({ source:gsub("kept comment", "other comment"), source .. "added = 1\n",
				source .. "# added\n" }) do
				local ok, detail = pcall(Records.apply, operation, source, changed)
				helpers.assert_eq(ok, false)
				helpers.assert_true(detail:find("another update changed a saved model physical record", 1, true) ~= nil, detail)
			end
		end)
	end)
end
