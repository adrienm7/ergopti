--- tests/unit/metrics/engine/storage/ledger/test_publication_answers.lua

--- ==============================================================================
--- MODULE: What Publishing A Ledger Answers Once It Is Over
--- DESCRIPTION:
--- The last step answers "done" by that word, in the step that put the file in
--- place and in every later one, whether the folder's flush answered or not.
--- ==============================================================================

local helpers = require("tests.helpers")

--- A publication of `text` whose flushes are answered by `sync`.
local function publication(text, sync)
	local renames = {}
	local function stream()
		local fed = ""
		return { update = function(chunk) fed = fed .. chunk return true end, digest = function() return fed end }
	end
	local self = assert(require("metrics.engine.journal.ledger_publication").new({
		source = "new", destination = "ledger", folder = "dir", digest_stream = stream,
		fs = { sync = sync, read_range = function(_, offset, length) return text:sub(offset + 1, offset + length) end,
			rename = function(from, to) renames[#renames + 1] = from .. ">" .. to return true end },
	}))
	assert(self.append(text))
	return self, renames
end

helpers.describe("ledger publication: its last word", function()
	helpers.it("is done in the step that put the file in place, and stays so", function()
		local self, renames = publication("rows", function(_, done) done(true) end)
		helpers.assert_eq(self.step(4), "done")
		helpers.assert_eq(self.step(4), "done")
		helpers.assert_eq(renames, { "new>ledger" }, "the ledger is put in place once")
	end)

	helpers.it("waits for the folder's flush, then is done even if that flush was refused", function()
		local flushed
		local self = publication("rows", function(path, done)
			if path == "dir" then flushed = done else done(true) end
		end)
		helpers.assert_eq(self.step(4), "more")
		helpers.assert_eq(self.step(4), "more")
		flushed(false)
		helpers.assert_eq(self.step(4), "done")
	end)
end)
