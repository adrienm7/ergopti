--- tests/unit/metrics/engine/privacy/test_saved_context.lua

--- ==============================================================================
--- MODULE: Saved Walking Context Tests
--- DESCRIPTION:
--- What a restart finds in the store: no typed character, and no word counted
--- that was not typed.
--- ==============================================================================

local helpers = require("tests.helpers")
local with_aggregator = require("tests.support.metrics.aggregator_world")

local DAY = "2026-11-04"

--- Runs a body against a real aggregator and the module under test.
--- @param body function Receives (walk, restart, words, aggregator, saved_context).
local function with_walker(body)
	with_aggregator(function(aggregator)
		local saved_context = require("metrics.adapters.saved_context")
		local function walk(text)
			local events = {}
			for char in text:gmatch(".") do events[#events + 1] = { char, 100, { kc = 4 } } end
			aggregator.walk_typing({ app = "Editor", timestamp = DAY .. " 09:00:00.000", events = events })
		end
		local function restart()
			local stored = saved_context.encode(aggregator.get_ngram_ctx())
			aggregator.set_ngram_ctx(saved_context.restore(require("hs.json").decode(stored)))
			return stored
		end
		--- The words and pairs one flush writes to the store.
		local function words()
			local written = {}
			aggregator.flush({ exec = function(_, sql)
				if sql:find("ngram_word", 1, true) then written[#written + 1] = sql end
				return 0
			end })
			return table.concat(written, "\n")
		end
		body(walk, restart, words, aggregator, saved_context)
	end)
end

--- A row as an older version wrote it.
local function old_row()
	return require("hs.json").encode({ Editor = { cur_word = "secre", prev_word = "my", p1 = "e",
		hist = { { c = "e" } }, last_char = "e", bs_run_len = 0 } })
end

--- A database holding one stored context.
local function database(value)
	local db = { written = {} }
	function db:nrows()
		local done = false
		return function()
			if not done then done = true; return { value = value } end
		end
	end
	function db:exec(sql) self.written[#self.written + 1] = sql; return 0 end
	return db
end

helpers.describe("the context saved for a restart", function()
	helpers.it("holds no character of the current or previous words", function()
		with_walker(function(walk, restart)
			walk("qzj wkv")
			local stored = restart()
			for _, typed in ipairs({ "qzj", "wkv", '"v"', '"k"' }) do
				helpers.assert_eq(stored:find(typed, 1, true), nil, stored)
			end
		end)
	end)

	helpers.it("counts no part of a word cut by the restart, and the next word whole", function()
		with_walker(function(walk, restart, words)
			walk("hel")
			restart()
			walk("lo yes ")
			local written = words()
			helpers.assert_eq(written:find("'lo'", 1, true), nil, written)
			helpers.assert_eq(written:find("lo yes", 1, true), nil, written)
			helpers.assert_true(written:find("'yes'", 1, true) ~= nil, written)
		end)
	end)

	helpers.it("stays cut across a second restart and a backspace", function()
		with_walker(function(walk, restart, words, aggregator)
			walk("hel")
			restart()
			walk("l")
			restart()
			aggregator.walk_typing({ app = "Editor", timestamp = DAY .. " 09:00:01.000",
				events = { { "[BS]", 100, { kc = 51 } } } })
			walk("o ")
			helpers.assert_eq(words():find("ngram_words", 1, true), nil)
		end)
	end)

	helpers.it("counts a word typed after a restart between two words", function()
		with_walker(function(walk, restart, words)
			walk("one ")
			words()
			restart()
			walk("two ")
			local written = words()
			helpers.assert_true(written:find("'two'", 1, true) ~= nil, written)
			helpers.assert_eq(written:find("one two", 1, true), nil, written)
		end)
	end)

	helpers.it("counts no word when the day closes after a restart", function()
		with_walker(function(walk, restart, words, aggregator)
			walk("hel")
			words()
			restart()
			helpers.assert_true(aggregator.settle_contexts())
			helpers.assert_eq(words():find("ngram_words", 1, true), nil)
		end)
	end)

	helpers.it("keeps the burst under way", function()
		with_walker(function(walk, restart, _, aggregator)
			walk("abcd")
			local before = aggregator.get_ngram_ctx().Editor.current_burst.char_count
			restart()
			helpers.assert_eq(aggregator.get_ngram_ctx().Editor.current_burst.char_count, before)
		end)
	end)
end)

helpers.describe("a row an older version wrote", function()
	helpers.it("is rewritten without its words", function()
		with_walker(function(_, _, _, _, saved_context)
			local db = database(old_row())
			helpers.assert_true(saved_context.scrub_all(db, {}))
			-- The words are overwritten in the file, not only replaced
			helpers.assert_eq({ #db.written, db.written[1] }, { 2, "PRAGMA secure_delete = ON;" })
			local update = db.written[2]
			helpers.assert_eq(update:find("secre", 1, true), nil, update)
			helpers.assert_eq(update:find('"my"', 1, true), nil, update)
			helpers.assert_true(update:find('"cut":true', 1, true) ~= nil, update)
		end)
	end)

	helpers.it("is left alone once it holds none", function()
		with_walker(function(walk, _, _, aggregator, saved_context)
			walk("hel")
			local db = database(saved_context.encode(aggregator.get_ngram_ctx()))
			helpers.assert_true(saved_context.scrub_all(db, {}))
			helpers.assert_eq(#db.written, 0)
		end)
	end)

	helpers.it("is rewritten in every store and kept copy, the store opened or not", function()
		with_walker(function(_, _, _, _, saved_context)
			helpers.with_stub_scope({ "core.fs.engine.dir" }, function()
				local listings = { ["/cache/"] = { "mine" },
					["/cache/mine"] = { "db.sqlite", "db.sqlite-journal", "db.sqlite.before", "note.txt" } }
				package.loaded["core.fs.engine.dir"] = { try_entries_quiet = function(folder)
					return listings[folder] end }
				package.loaded["metrics.adapters.saved_context"] = nil
				local fresh = require("metrics.adapters.saved_context")
				local opened, rows = {}, {}
				local saved_open, saved_attributes = _G.hs.sqlite3.open, _G.hs.fs.attributes
				_G.hs.fs.attributes = function() return "file" end
				_G.hs.sqlite3.open = function(path)
					opened[#opened + 1] = path
					local db = database(old_row())
					function db:close() rows[#rows + 1] = self.written[#self.written] end
					return db
				end
				local ok, clean = pcall(fresh.scrub_stores, "/cache/")
				_G.hs.sqlite3.open, _G.hs.fs.attributes = saved_open, saved_attributes
				helpers.assert_true(ok and clean, tostring(clean))
				table.sort(opened)
				helpers.assert_eq(opened, { "/cache/mine/db.sqlite", "/cache/mine/db.sqlite.before" })
				helpers.assert_eq(#rows, 2)
			end)
		end)
	end)
end)
