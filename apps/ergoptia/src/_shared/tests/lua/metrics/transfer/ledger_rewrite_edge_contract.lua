--- _shared/tests/lua/metrics/transfer/ledger_rewrite_edge_contract.lua

--- ==============================================================================
--- MODULE: Ledger Rewrite Edge Contract
--- DESCRIPTION:
--- The parsing and resume cases of the ledger rewrite: where a statement ends,
--- what each conversion answers, what the read-back accepts, and how a copy
--- stops at its deadline, resumes and refuses without leaving clear text behind.
--- ==============================================================================

local M = {}

local DEVICE = "local-device"

-- Set by register().
local helpers, Rewrite, Vault

--- A reversible cipher of the vault's envelope.
local function cipher()
	return {
		legacy_available = function() return true end,
		encrypt = function(_, _, value) return Vault.MARKER .. ":" .. value:reverse() end,
		decrypt = function(value) return value:sub(#Vault.MARKER + 2):reverse() end,
	}
end

local function sealed(text) return "'" .. Vault.MARKER .. ":" .. text:reverse() .. "'" end

local HEAD = "INSERT OR IGNORE INTO events_typing (device_id, id, text, rich_text, events_json)"

--- One typing row; the values are SQL literals.
local function row(text, rich, json, id)
	return HEAD .. " VALUES ('" .. DEVICE .. "', " .. (id or 1) .. ", " .. (text or "'clear'") .. ", "
		.. (rich or "NULL") .. ", " .. (json or "NULL") .. ");"
end

local function sealed_row(id) return row(sealed("clear"), nil, nil, id) end

--- The three results of a conversion, as one comparable value.
local function converted(sql, device, used)
	local text, changed, kept = Rewrite.convert(sql, device or DEVICE, used or cipher())
	return { text or false, changed or false, kept or false }
end

--- An in-memory ledger behind the file ports.
local function disk(text)
	local store = { ledger = text, stage = "" }
	store.files = {
		read = function(offset, count) return store.ledger:sub(offset + 1, offset + count) end,
		write = function(offset, bytes)
			store.stage = store.stage:sub(1, offset) .. bytes .. store.stage:sub(offset + #bytes + 1)
			return true
		end,
		read_stage = function(offset, count) return store.stage:sub(offset + 1, offset + count) end,
		publish = function() store.ledger = store.stage return "done" end,
		discard = function() end,
	}
	return store
end

local function rewrite_of(store, options)
	options = options or {}
	return Rewrite.new({ device_id = DEVICE, cipher = cipher(), files = store.files, state = options.state,
		now_ms = options.now_ms or function() return 0 end, budget_ms = options.budget_ms or 1000 })
end

--- Steps a rewrite until it stops asking for more.
local function finish(rewrite)
	for _ = 1, 200 do
		local status, reason = rewrite.step()
		if status ~= "more" then return status, reason end
	end
	error("the rewrite never ended")
end

--- Where one statement ends.
local function boundary_cases()
	helpers.it("(ledger-rewrite-edge) ends a statement at the first semicolon outside text and comments", function()
		for _, case in ipairs({
			{ "VALUES ('a','b;c');", 19 }, { "('a' 'b;');", 11 }, { "'a'(;", 5 }, { "-1;", 3 }, { "-;", 2 },
			{ "--x\n;", 5 }, { "-- a;\n;", 7 }, { "a-b--;\n c;", 10 },
		}) do
			helpers.assert_eq(Rewrite.statement_end(case[1], 1), case[2], case[1])
		end
		for _, cut in ipairs({ "-- no newline ;", "'open;", "abc" }) do
			helpers.assert_nil(Rewrite.statement_end(cut, 1), cut)
		end
	end)
end

--- What one statement converts to.
local function conversion_cases()
	helpers.it("(ledger-rewrite-edge) seals a row written under a comment, and only its clear values", function()
		local note = "-- a marker\n"
		helpers.assert_eq(converted(note .. row()), { note .. sealed_row(), 1, 0 })
		helpers.assert_eq(converted(sealed_row()), { sealed_row(), 0, 0 })
		helpers.assert_eq(converted(row("NULL")), { row("NULL"), 0, 0 })
		helpers.assert_eq(converted(row(), "other-device"), { row(), 0, 0 })
		local bare = "INSERT OR IGNORE INTO events_typing (device_id, id) VALUES ('" .. DEVICE .. "', 1);"
		helpers.assert_eq(converted(bare), { bare, 0, 0 })
		local tight = "INSERT OR IGNORE INTO events_typing(device_id,id,app,text)VALUES('" .. DEVICE .. "',max(1,2),',','x');"
		helpers.assert_eq(converted(tight)[1],
			(tight:gsub("'x'", function() return " " .. sealed("x") end)))
	end)

	helpers.it("(ledger-rewrite-edge) keeps the layout whichever column comes first", function()
		local function statement(first, second)
			return "INSERT OR IGNORE INTO events_typing (text, events_json, device_id, id) VALUES (" .. first .. "," .. second
				.. ",'" .. DEVICE .. "',1);"
		end
		helpers.assert_eq(converted(statement("'a'", "'b'")),
			{ statement(sealed("a"), " " .. sealed("b")), 2, 0 })
	end)

	helpers.it("(ledger-rewrite-edge) passes through what writes no typed text", function()
		for _, sql in ipairs({ "DELETE FROM events_typing WHERE id = 1;", "PRAGMA foreign_keys=OFF;", "   ",
			"INSERT OR IGNORE INTO other (id) VALUES (1);" }) do
			helpers.assert_eq(converted(sql), { sql, 0, 0 }, sql)
		end
	end)

	helpers.it("(ledger-rewrite-edge) says why it refuses a statement", function()
		local start = "INSERT OR IGNORE INTO events_typing "
		local refusing = cipher()
		refusing.encrypt = function(_, _, value) return value end
		for _, case in ipairs({
			{ "UPDATE events_typing SET text = 'x';", "unsupported statement on events_typing" },
			{ start .. "(device_id, id) VALUES ('x;", "unreadable row" },
			{ start .. "(device_id, id) VALUES (1);", "unreadable row" },
			{ start .. "(id, text) VALUES (1, 'x');", "row without an identity" },
			{ start .. "(device_id, text) VALUES ('" .. DEVICE .. "', 'x');", "row without an identity" },
			{ row("upper('x')"), "unreadable text" },
			{ row(), "a value could not be sealed", refusing },
		}) do
			helpers.assert_eq(converted(case[1], nil, case[3]), { false, case[2], false }, case[1])
		end
	end)
end

--- What the read-back of the stage accepts.
local function holds_cases()
	helpers.it("(ledger-rewrite-edge) accepts a staged row that only seals or clears, short as it is", function()
		for _, sql in ipairs({ row(), row(nil, "'rich'"), row(nil, "'rich'", "'[]'") }) do
			local staged = Rewrite.convert(sql, DEVICE, cipher())
			helpers.assert_eq(Rewrite.holds(sql, staged, cipher()), true, sql)
		end
		local short = "INSERT OR IGNORE INTO events_typing(id,device_id,text)VALUES(1,'d','x');"
		helpers.assert_eq(Rewrite.holds(short, (short:gsub("'x'", function() return " " .. sealed("x") end)), cipher()), true)
		local empty = "INSERT OR IGNORE INTO events_typing(id,rich_text,device_id)VALUES(1,NULL,'d');"
		helpers.assert_eq(Rewrite.holds(empty, empty, cipher()), true)
		local none = "INSERT OR IGNORE INTO events_typing (id, device_id) VALUES (1, 'd');"
		helpers.assert_eq(Rewrite.holds(none, none, cipher()), true)
	end)

	helpers.it("(ledger-rewrite-edge) refuses a staged row that says something else", function()
		for label, staged in pairs({ ["another text"] = row(sealed("other")),
			["rich text kept"] = row(nil, "'rich'"), ["another id"] = sealed_row(2) }) do
			helpers.assert_eq(Rewrite.holds(row(nil, "'rich'"), staged, cipher()), false, label)
		end
	end)
end

--- A stage whose row is gone: the check must answer, never raise.
local function lost_row_cases()
	helpers.it("(ledger-rewrite-edge) refuses a staged statement that lost its row", function()
		for _, staged in ipairs({ "COMMIT;", ";", "-- cut;" }) do
			helpers.assert_eq(Rewrite.holds(row(), staged, cipher()), false, staged)
		end
	end)
end

--- The other conversion: one column of one table.
local function replace_cases()
	local head = "INSERT OR IGNORE INTO events_system (device_id, id, metadata_json)"
	local function event(value) return head .. " VALUES ('d', 1, " .. value .. ");" end
	local function replaced(sql, answer, reason)
		local asked = {}
		local text, changed, kept = Rewrite.replace_value(sql, "events_system", "metadata_json", function(value, field)
			asked[#asked + 1] = { value, field("device_id"), field("absent") }
			return answer, reason
		end)
		return { text or false, changed or false, kept or false }, asked
	end

	helpers.it("(ledger-rewrite-edge) replaces one column and hands the replacer its row", function()
		local result, asked = replaced(event("'old'"), "new")
		helpers.assert_eq(result, { event("'new'"), 1, 0 })
		helpers.assert_eq(asked, { { "old", "d" } })
		helpers.assert_eq((replaced(event("'old'"), nil)), { event("'old'"), 0, 0 })
	end)

	helpers.it("(ledger-rewrite-edge) asks nothing about another table or an empty value", function()
		for _, sql in ipairs({ event("NULL"), "COMMIT;", (event("'old'"):gsub("events_system", "events_other")) }) do
			local result, asked = replaced(sql, "new")
			helpers.assert_eq({ result, #asked }, { { sql, 0, 0 }, 0 }, sql)
		end
	end)

	helpers.it("(ledger-rewrite-edge) gives the reason of a row it cannot replace", function()
		helpers.assert_eq((replaced(head .. " VALUES ('d');", "new")), { false, "unreadable row", false })
		helpers.assert_eq((replaced(event("'old'"), nil, "no hash")), { false, "no hash", false })
	end)
end

--- Where a copy stops and starts again.
local function step_cases()
	helpers.it("(ledger-rewrite-edge) copies one statement a step once its time is up", function()
		local first, second = ";", row() .. "\n"
		local store = disk(first .. second .. ";")
		local rewrite = rewrite_of(store, { budget_ms = 0 })
		helpers.assert_eq(rewrite.step(), "more")
		helpers.assert_eq(rewrite.state(), { source = 1, stage = 1, changed = 0, kept = 0 })
		helpers.assert_eq((finish(rewrite)), "done")
		helpers.assert_eq(store.ledger, ";" .. sealed_row() .. "\n;")
	end)

	helpers.it("(ledger-rewrite-edge) goes on when its clock steps back during a step", function()
		for _, rest in ipairs({ row(nil, nil, nil, 3), ";" }) do
			local times, asked = { 0, 20, 0, 20, 20 }, 0
			local store = disk(row() .. row(nil, nil, nil, 2) .. rest)
			local rewrite = rewrite_of(store, { budget_ms = 10, now_ms = function()
				asked = asked + 1
				return times[asked] or 0
			end })
			helpers.assert_eq(rewrite.step(), "more")
			helpers.assert_eq((finish(rewrite)), "done")
		end
	end)

	helpers.it("(ledger-rewrite-edge) reads a ledger larger than one block whole", function()
		local rows = {}
		for index = 1, 700 do rows[index] = row(nil, nil, nil, index) .. "\n" end
		local store = disk(table.concat(rows))
		helpers.assert_true(#store.ledger > 65536, "the case needs two blocks")
		helpers.assert_eq((finish(rewrite_of(store))), "done")
		helpers.assert_nil(store.ledger:find("'clear'", 1, true))
	end)

	helpers.it("(ledger-rewrite-edge) keeps a trailing marker and refuses trailing code", function()
		local store = disk(row() .. "\n-- marker without newline")
		helpers.assert_eq((finish(rewrite_of(store))), "done")
		helpers.assert_eq(store.ledger, sealed_row() .. "\n-- marker without newline")
		local status, reason = finish(rewrite_of(disk(row() .. "x")))
		helpers.assert_eq({ status, reason }, { "failed", "the ledger ends inside a statement" })
	end)
end

--- What a rewrite is given.
local function setup_cases()
	helpers.it("(ledger-rewrite-edge) resumes only from offsets it can have written", function()
		local zero = { source = 0, stage = 0, changed = 0, kept = 0 }
		local good = { source = 3, stage = 4, changed = 1, kept = 2 }
		helpers.assert_eq(rewrite_of(disk(""), { state = good }).state(), good)
		helpers.assert_eq(rewrite_of(disk(""), { state = "3" }).state(), zero)
		for _, key in ipairs({ "source", "stage", "changed", "kept" }) do
			for _, bad in ipairs({ -1, 1.5, "3", false }) do
				local state = { source = 3, stage = 4, changed = 1, kept = 2 }
				state[key] = bad
				helpers.assert_eq(rewrite_of(disk(""), { state = state }).state(), zero, key .. " " .. tostring(bad))
			end
		end
	end)

	helpers.it("(ledger-rewrite-edge) says when the ledger or its stage fails it", function()
		for _, case in ipairs({ { "read", function() return nil end, "the ledger could not be read" },
			{ "write", function() return false end, "the stage could not be written" } }) do
			local store = disk(row())
			store.files[case[1]] = case[2]
			local status, reason = rewrite_of(store).step()
			helpers.assert_eq({ status, reason }, { "failed", case[3] })
		end
	end)

	helpers.it("(ledger-rewrite-edge) leaves no stage behind an abandoned copy", function()
		local store = disk(row() .. "\n" .. row(nil, nil, nil, 2) .. "\n")
		store.files.discard = function() store.stage = nil end
		local rewrite = rewrite_of(store, { budget_ms = 0 })
		helpers.assert_eq(rewrite.step(), "more")
		rewrite.cancel()
		helpers.assert_nil(store.stage)
	end)

	helpers.it("(ledger-rewrite-edge) refuses to start without its device or a port", function()
		for _, device in ipairs({ false, "", 4 }) do
			local ok, why = pcall(Rewrite.new, { device_id = device or nil, cipher = cipher(), files = disk("").files })
			helpers.assert_eq(ok, false, tostring(device))
			helpers.assert_contains(tostring(why), "a ledger rewrite needs its device")
		end
		for _, port in ipairs({ "read", "write", "read_stage", "publish", "discard" }) do
			local files = disk("").files
			files[port] = nil
			local ok, why = pcall(Rewrite.new, { device_id = DEVICE, cipher = cipher(), files = files })
			helpers.assert_eq(ok, false, port)
			helpers.assert_contains(tostring(why), "a ledger rewrite needs the port " .. port)
		end
	end)
end

--- A typing row padded so that its column list opens at the given character.
local function padded(at, text)
	local prefix = "INSERT OR IGNORE INTO events_typing "
	return (row(text):gsub("events_typing %(", "events_typing " .. string.rep(" ", at - #prefix - 1) .. "(", 1))
end

--- What a statement's head is read over, and the statements it does not name.
local function head_cases()
	helpers.it("(ledger-rewrite-edge) reads the head of a statement over 81 characters", function()
		local within, beyond = padded(81), padded(82)
		helpers.assert_eq(converted(within), { padded(81, sealed("clear")), 1, 0 })
		helpers.assert_eq(converted(beyond), { false, "unsupported statement on events_typing", false })
		helpers.assert_eq(Rewrite.holds(within, padded(81, sealed("clear")), cipher()), true)
		helpers.assert_eq(Rewrite.holds(beyond, padded(82, sealed("clear")), cipher()), false)
		local function upper(value) return value:upper() end
		local replaced, changed = Rewrite.replace_value(within, "events_typing", "text", upper)
		helpers.assert_eq({ replaced, changed }, { padded(81, "'CLEAR'"), 1 })
		helpers.assert_eq({ Rewrite.replace_value(beyond, "events_typing", "text", upper) }, { beyond, 0, 0 })
	end)

	helpers.it("(ledger-rewrite-edge) refuses a sealed table read into another one", function()
		helpers.assert_eq(converted("INSERT OR IGNORE INTO other SELECT * FROM events_typing;"),
			{ false, "unsupported statement on events_typing", false })
	end)

	helpers.it("(ledger-rewrite-edge) holds nothing for a row of another table", function()
		local other = "INSERT OR IGNORE INTO other (device_id, id) VALUES ('" .. DEVICE .. "', 1);"
		helpers.assert_eq(Rewrite.holds(other, other, cipher()), false)
	end)
end

--- Registers the contract with a driver's test helpers.
--- @param test_helpers table Test helpers of the driver suite.
function M.register(test_helpers)
	helpers = test_helpers
	Rewrite = require("metrics.engine.journal.ledger_rewrite")
	Vault = require("metrics.engine.privacy.vault_codec")
	helpers.describe("metrics ledger rewrite edges (ledger-rewrite-edge)", function()
		boundary_cases()
		conversion_cases()
		holds_cases()
		lost_row_cases()
		head_cases()
		replace_cases()
		step_cases()
		setup_cases()
	end)
end

return M
