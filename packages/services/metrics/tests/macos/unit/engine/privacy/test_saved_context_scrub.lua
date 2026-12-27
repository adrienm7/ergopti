--- tests/unit/metrics/engine/privacy/test_saved_context_scrub.lua

--- ==============================================================================
--- MODULE: Saved Walking Context Scrub Refusals
--- DESCRIPTION:
--- A store that could still hold typed words is never called clean: every way
--- a rewrite can fail is answered, and the other files are rewritten all the
--- same. Unreadable rows are emptied, clean and absent ones left alone.
--- ==============================================================================

local helpers = require("tests.helpers")

local OK, BUSY = 0, 5
local TYPED_ROW = '{"Editor":{"cur_word":"secre","prev_word":"my","bs_run_len":0}}'
local CLEAN_ROW = '{"Editor":{"bs_run_len":0,"cut":false}}'

--- A database holding one stored row.
--- @param options table { row, code, raises }
local function database(options)
	local db = { statements = {}, closed = 0 }
	function db:nrows(sql)
		if options.raises then error("malformed database") end
		local given = options.row == nil or not sql:find("FROM meta WHERE key='ngram_ctx_json'", 1, true)
		return function()
			if not given then given = true; return { value = options.row } end
		end
	end
	function db:exec(sql) self.statements[#self.statements + 1] = sql; return options.code or OK end
	function db:close() self.closed = self.closed + 1 end
	return db
end

--- Loads the module over files that exist only in the test.
--- @param files table Database options by path; false for a file that does not open.
--- @param listings table|nil Folder entries by path.
--- @param body function Receives the module and the databases opened by path.
local function with_files(files, listings, body)
	helpers.with_stub_scope({ "hs", "tests.stubs.hs", "core.fs.engine.dir", "metrics.adapters.saved_context" }, function()
		local opened = {}
		package.loaded["core.fs.engine.dir"] = { try_entries_quiet = function(folder) return listings and listings[folder] end }
		local context = helpers.load_with_stubs("metrics.adapters.saved_context", {
			fs = { attributes = function(path, name)
				if files[path] == nil then return nil end
				return name == "mode" and "file" or { mode = "file" }
			end },
			sqlite3 = { OK = OK, open = function(path)
				if not files[path] then return nil end
				opened[path] = database(files[path])
				return opened[path]
			end },
		})
		body(context, opened)
	end)
end

--- The value the last statement of a database stores.
local function stored(db)
	return db.statements[#db.statements]:match("^UPDATE meta SET value='(.*)' WHERE key='ngram_ctx_json';$")
end

helpers.describe("scrubbing the opened store", function()
	helpers.it("removes every trace of typed text, each one enough to rewrite the row", function()
		with_files({}, nil, function(context)
			for _, name in ipairs({ "cur_word", "word_err", "prev_word", "p1", "p2", "p3", "p4", "p5", "p6", "hist",
				"last_char", "prev_sc" }) do
				local db = database({ row = '{"Editor":{"bs_run_len":4,"' .. name .. '":"secre"}}' })
				helpers.assert_eq(context.scrub_all(db, {}), true)
				helpers.assert_eq(#db.statements, 2, name)
				helpers.assert_contains(db.statements[1], "secure_delete")
				helpers.assert_nil(stored(db):find("secre", 1, true), name)
				helpers.assert_nil(context.encode({ Editor = { [name] = "secre" } }):find("secre", 1, true), name)
			end
		end)
	end)

	helpers.it("is not clean when the rewrite is refused", function()
		with_files({}, nil, function(context)
			helpers.assert_eq(context.scrub_all(database({ row = TYPED_ROW, code = BUSY }), {}), false)
			helpers.assert_eq(context.scrub_all(database({ row = TYPED_ROW }), {}), true)
		end)
	end)

	helpers.it("leaves an absent, a clean and a wordless row alone", function()
		with_files({}, nil, function(context)
			for _, row in ipairs({ false, CLEAN_ROW, '{"session":3}', 7 }) do
				local db = database({ row = row or nil })
				helpers.assert_eq(context.scrub_all(db, {}), true)
				helpers.assert_eq(db.statements, {})
			end
		end)
	end)

	helpers.it("empties a row it cannot read, whose words it cannot tell", function()
		with_files({}, nil, function(context)
			for _, row in ipairs({ '{"Editor":{"cur_word":"secre', '"secre"' }) do
				local db = database({ row = row })
				helpers.assert_eq(context.scrub_all(db, {}), true)
				helpers.assert_eq(#stored(db), 2, "an empty document")
			end
		end)
	end)

	helpers.it("keeps the application's name, quote included, and its counts", function()
		with_files({}, nil, function(context)
			local db = database({ row = '{"L\'app":{"prev_sc":"secre","bs_run_len":4}}' })
			context.scrub_all(db, {})
			helpers.assert_eq(stored(db), '{"L\'\'app":{"bs_run_len":4}}')
		end)
	end)
end)

helpers.describe("scrubbing the kept copies", function()
	helpers.it("rewrites every copy even after one that fails, and is then not clean", function()
		for label, broken in pairs({ closed = false, refused = { row = TYPED_ROW, code = BUSY }, raising = { raises = true } }) do
			with_files({ first = broken, second = { row = TYPED_ROW } }, nil, function(context, opened)
				helpers.assert_eq(context.scrub_all(database({}), { "first", "second" }), false, label)
				helpers.assert_eq(context.scrub_all(database({}), { "second", "first" }), false, label)
				helpers.assert_nil(stored(opened.second):find("secre", 1, true))
				helpers.assert_eq(opened.second.closed, 1)
				if broken then helpers.assert_eq(opened.first.closed, 1, label) end
			end)
		end
	end)

	helpers.it("does not call the store clean because its copies are", function()
		with_files({ copy = { row = TYPED_ROW } }, nil, function(context, opened)
			helpers.assert_eq(context.scrub_all(database({ row = TYPED_ROW, code = BUSY }), { "copy" }), false)
			helpers.assert_true(stored(opened.copy) ~= nil)
		end)
	end)

	helpers.it("opens no copy that is not there", function()
		with_files({}, nil, function(context, opened)
			helpers.assert_eq(context.scrub_all(database({}), { "gone" }), true)
			helpers.assert_nil(next(opened))
		end)
	end)
end)

helpers.describe("restoring a stored context", function()
	helpers.it("keeps what is not an application's context as it was", function()
		with_files({}, nil, function(context)
			helpers.assert_eq(context.restore({ version = 3 }), { version = 3 })
			helpers.assert_eq(context.restore({ Editor = { bs_run_len = 2 } }), { Editor = { bs_run_len = 2 } })
		end)
	end)

	helpers.it("marks only a word that was open as cut", function()
		with_files({}, nil, function(context)
			local open = context.restore({ Editor = { cur_word = "sec", bs_run_len = 2 } }).Editor
			helpers.assert_eq({ context.is_cut(open.cur_word), open.bs_run_len, open.cut }, { true, 2, nil })
			local between = context.restore({ Editor = { cut = false, bs_run_len = 2 } }).Editor
			helpers.assert_eq({ context.is_cut(between.cur_word or ""), between.bs_run_len }, { false, 2 })
			local ended = context.restore({ Editor = { cur_word = "", bs_run_len = 2 } }).Editor
			helpers.assert_eq(context.is_cut(ended.cur_word), false)
			helpers.assert_eq(context.is_cut("whole"), false)
			helpers.assert_eq(context.is_cut(open.cur_word:sub(-1) .. "rest"), true, "one mark left is enough")
		end)
	end)
end)

helpers.describe("scrubbing the stores of a disabled collection", function()
	helpers.it("rewrites the store of every device, never a journal or another file", function()
		local typed = { row = TYPED_ROW }
		local files = {}
		for _, name in ipairs({ "db.sqlite", "db.sqlite.before", "db.sqlite-journal", "db.sqlite-wal", "db.sqlite-shm",
			"old-db.sqlite" }) do files["/cache/mine/" .. name] = typed end
		files["/cache/theirs/db.sqlite"], files["/cache/./db.sqlite"], files["/cache/../db.sqlite"] = typed, typed, typed
		local names = { "db.sqlite", "db.sqlite.before", "db.sqlite-journal", "db.sqlite-wal", "db.sqlite-shm",
			"old-db.sqlite" }
		local listings = { ["/cache/"] = { ".", "..", "mine", "theirs", "empty" }, ["/cache/mine"] = names,
			["/cache/theirs"] = { "db.sqlite" }, ["/cache/."] = { "db.sqlite" }, ["/cache/.."] = { "db.sqlite" } }
		with_files(files, listings, function(context, opened)
			helpers.assert_eq(context.scrub_stores("/cache/"), true)
			local paths = {}
			for path in pairs(opened) do paths[#paths + 1] = path end
			table.sort(paths)
			helpers.assert_eq(paths, { "/cache/mine/db.sqlite", "/cache/mine/db.sqlite.before", "/cache/theirs/db.sqlite" })
		end)
	end)

	helpers.it("is not clean when one store of several is not", function()
		for _, order in ipairs({ { "a", "b" }, { "b", "a" } }) do
			with_files({ ["/cache/a/db.sqlite"] = { row = TYPED_ROW, code = BUSY }, ["/cache/b/db.sqlite"] = { row = TYPED_ROW } },
				{ ["/cache"] = order, ["/cache/a"] = { "db.sqlite" }, ["/cache/b"] = { "db.sqlite" } },
				function(context, opened)
					helpers.assert_eq(context.scrub_stores("/cache"), false)
					helpers.assert_true(stored(opened["/cache/b/db.sqlite"]) ~= nil)
				end)
		end
	end)

	helpers.it("is clean without any cache folder", function()
		with_files({}, nil, function(context) helpers.assert_eq(context.scrub_stores("/cache"), true) end)
	end)
end)
