--- tests/unit/core/fs/adapters/storage/test_clipboard_ownership.lua

--- ==============================================================================
--- MODULE: Clipboard Snapshot and Ownership
--- DESCRIPTION:
--- The snapshot of a whole clipboard, its restore, and the receipt that refuses to
--- write over a copy made by somebody else meanwhile.
---
--- WHY:
--- An expansion borrows the clipboard of the user. A partial snapshot loses an
--- image for good, and a late restore replaces what the user copied since.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.core.clipboard_world")

local boom, answer = World.boom, World.answer
local TEXT, IMAGE = "public.text", "public.png"

helpers.describe("clipboard: a snapshot", function()
	helpers.it("holds every type, with its generation", function()
		World.with(function(clipboard, f)
			local data = { [TEXT] = "", [IMAGE] = "png", ["public.more"] = "unlisted" }
			f.board.allContentTypes, f.board.readAllData = answer({ { TEXT, IMAGE } }), answer(data)
			local saved, ok, count = clipboard.save()
			helpers.assert_eq({ rawequal(saved, data), ok, count }, { true, true, 0 })
			helpers.assert_eq(f.log(), { "debug save(): clipboard snapshot taken (3 type(s))." })
			helpers.assert_eq({ clipboard.save(true) == data, f.log() }, { true, {} })
			f.count = 7
			f.board.allContentTypes, f.board.readAllData = answer({}), answer({})
			helpers.assert_eq({ clipboard.save() }, { nil, true, 7 })
			f.board.allContentTypes = answer({ {} })
			helpers.assert_eq({ clipboard.save() }, { nil, true, 7 })
			helpers.assert_eq(f.log(), {})
		end)
	end)

	helpers.it("is refused, in its own words, when it would lose something", function()
		for _, case in ipairs({
			{ "changeCount", answer(), "pasteboard generation is unavailable." },
			{ "allContentTypes", boom, "cannot preserve every pasteboard item." }, { "allContentTypes", answer(), "cannot preserve every pasteboard item." },
			{ "allContentTypes", answer({ { TEXT }, { TEXT } }), "cannot preserve every pasteboard item." },
			{ "readAllData", boom, "pasteboard error — boom" }, { "readAllData", answer(), "pasteboard returned nil instead of a data table" },
			{ "allContentTypes", answer({}), "pasteboard changed during the snapshot." },
			{ "allContentTypes", answer({ TEXT }), "pasteboard item types are unavailable." },
			{ "allContentTypes", answer({ { TEXT, IMAGE } }), "a pasteboard type could not be preserved." },
			{ "readAllData", answer({ [TEXT] = 5 }), "a pasteboard type could not be preserved." },
		}) do
			World.with(function(clipboard, f)
				f.board.allContentTypes, f.board.readAllData = answer({ { TEXT } }), answer({ [TEXT] = "x" })
				f.board[case[1]] = case[2]
				helpers.assert_eq({ clipboard.save() }, { nil, false })
				helpers.assert_eq(f.log(), { "error save(): " .. case[3] })
				helpers.assert_eq({ clipboard.save(true) }, { nil, false })
				helpers.assert_eq(f.log(), {})
			end)
		end
	end)

	helpers.it("is refused when the pasteboard moves while it is read", function()
		for _, after in ipairs({ 4, -1, false }) do
			World.with(function(clipboard, f)
				f.count = 3
				f.board.allContentTypes = answer({ { TEXT } })
				f.board.readAllData = function() f.count = after; return { [TEXT] = "x" } end
				helpers.assert_eq({ clipboard.save() }, { nil, false })
				helpers.assert_eq(f.log(), { "error save(): pasteboard changed or became unavailable during the snapshot." })
			end)
		end
	end)
end)

helpers.describe("clipboard: a restore", function()
	helpers.it("writes every type back, or empties the clipboard", function()
		World.with(function(clipboard, f)
			local data, written, cleared = {}, nil, 0
			f.board.writeAllData = function(saved) written = saved; return true end
			f.board.clearContents = function() cleared = cleared + 1 end
			helpers.assert_eq({ clipboard.restore(data) }, { true })
			helpers.assert_eq({ rawequal(written, data), cleared, f.log() }, { true, 0, { "debug restore(): clipboard restored" } })
			helpers.assert_eq({ clipboard.restore(nil), cleared, f.log() }, { true, 1, { "debug restore(): clipboard cleared" } })
			for _, case in ipairs({ { answer(false), "false" }, { answer(1), "1" }, { boom, "boom" }, { function() error(true, 0) end, "true" } }) do
				f.board.writeAllData = case[1]
				helpers.assert_eq({ clipboard.restore(data) }, { false })
				helpers.assert_eq(f.log(), { "error restore(): pasteboard error — " .. case[2] })
			end
			f.board.clearContents = boom
			helpers.assert_eq({ clipboard.restore(nil) }, { false })
		end)
	end)
end)

helpers.describe("clipboard: a receipt of ownership", function()
	helpers.it("knows the generation as a whole number from zero", function()
		World.with(function(clipboard, f)
			for _, count in ipairs({ 0, 1 }) do
				f.count = count
				helpers.assert_eq({ clipboard._change_count() }, { count })
			end
			for _, count in ipairs({ -1, 1.5, 1.0, "1", false }) do
				f.count = count
				helpers.assert_eq({ clipboard._change_count() }, { nil, "native clipboard change count is unavailable" })
			end
			f.board.changeCount = boom
			helpers.assert_eq({ clipboard._change_count() }, { nil, "native clipboard change count is unavailable" })
		end)
	end)

	--- The two calls that take a receipt, with what each logs of a refusal.
	local CALLS = {
		{ "write", function(clipboard, receipt) return clipboard.write("x", receipt) end },
		{ "restore", function(clipboard, receipt) return clipboard.restore({}, receipt) end },
	}

	--- Runs a body for each call, over a pasteboard that counts its writes.
	local function each(body)
		for _, call in ipairs(CALLS) do
			World.with(function(clipboard, f)
				f.writes = 0
				local function write() f.writes = f.writes + 1; f.count = f.count + 1; return f.accepts ~= false end
				f.board.setContents, f.board.writeAllData = write, write
				body(call[1], function(receipt)
					local ok, returned = call[2](clipboard, receipt)
					helpers.assert_true(rawequal(returned, receipt))
					return ok
				end, f)
			end)
		end
	end

	helpers.it("lets the call through while nobody else wrote, and learns the new generation", function()
		each(function(_, call, f)
			f.count = 4
			for _, expected in ipairs({ 4, false }) do
				local receipt = { expected_count = expected or nil }
				helpers.assert_eq(call(receipt), true)
				helpers.assert_eq(receipt, { expected_count = expected or nil, attempted = true, count = expected and 5 or 6, count_ok = true })
			end
		end)
	end)

	helpers.it("stops the call when somebody else wrote or when the generation is unknown", function()
		each(function(name, call, f)
			f.count = 4
			local receipt = { expected_count = 3 }
			helpers.assert_eq(call(receipt), false)
			helpers.assert_eq(receipt, { expected_count = 3, attempted = false, count = 4, count_ok = true, detail = "native clipboard ownership changed" })
			f.count = false
			local unknown = { attempted = true }
			helpers.assert_eq(call(unknown), false)
			helpers.assert_eq(unknown, { attempted = false, count_ok = false, detail = "native clipboard change count is unavailable" })
			helpers.assert_eq({ f.writes, f.log() }, { 0, { "error " .. name .. "(): ownership check refused — native clipboard ownership changed",
				"error " .. name .. "(): ownership check refused — native clipboard change count is unavailable" } })
		end)
	end)

	helpers.it("keeps the trace of a call the pasteboard refused", function()
		each(function(_, call, f)
			f.accepts = false
			local receipt = {}
			helpers.assert_eq(call(receipt), false)
			helpers.assert_eq(receipt, { attempted = true, count = 1, count_ok = true })
		end)
	end)
end)

return true
