--- tests/unit/hotstrings/engine/expander/keymap_utils/test_text_emission.lua

--- ==============================================================================
--- MODULE: Keymap Text Emission Tests
--- DESCRIPTION:
--- What an output puts in front of the user: typed or pasted text, the counts it
--- reports, and the send-input vocabulary that decides which names are keys.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.keymap_output_fixture")

helpers.describe("keymap output: a text", function()
	helpers.it("types a short text and reports its characters", function()
		local utils, world = Fixture.new()
		local count, echo, logical, delay = utils.emit_text("café")
		helpers.assert_eq({ count, echo, logical, delay }, { 4, "café", "café", 0 })
		helpers.assert_eq(world.output, { "café" })
		helpers.assert_eq(world.calls, {})
		helpers.assert_true(Fixture.logged(world, "trace: ", "(5 byte(s))"))
		helpers.assert_true(Fixture.logged(world, "done: ", "keystrokes (4 char(s))"))
	end)

	helpers.it("counts a text that is not valid UTF-8 as one character", function()
		local utils, world = Fixture.new()
		local count = utils.emit_text("\128\128\255")
		helpers.assert_eq(world.output, { "\128\128\255" })
		helpers.assert_eq(count, 3, "an unreadable text counts its bytes")
		helpers.assert_true(Fixture.logged(world, "done: ", "(3 char(s))"))
	end)

	helpers.it("pastes a long text and asks the caller to wait for it", function()
		local utils, world = Fixture.new()
		local count, echo, logical, delay = utils.emit_text(Fixture.LONG)
		helpers.assert_eq({ count, echo, logical, delay }, { 60, "", Fixture.LONG, 0.08 })
		helpers.assert_eq(world.output, { "cmd+<v>" })
		helpers.assert_eq(world.pasted, { Fixture.LONG })
		helpers.assert_eq(world.transient, 1)
		helpers.assert_true(Fixture.logged(world, "done: ", "Text pasted via clipboard."))
	end)

	helpers.it("types the long text while another feature holds the clipboard", function()
		local utils, world = Fixture.new()
		world.borrowers.register("search", function() return true end)
		local count, _, _, delay = utils.emit_text(Fixture.LONG)
		helpers.assert_eq({ count, delay }, { 60, 0 })
		helpers.assert_eq(world.output, { Fixture.LONG })
		helpers.assert_eq(world.board.data, { text = "user copy" })
		helpers.assert_true(Fixture.logged(world, "debug: ", "search borrows the clipboard"))
	end)

	helpers.it("presses the line breaks of an output that holds nothing else", function()
		local utils, world = Fixture.new()
		local count = utils.emit_text("\n\n")
		helpers.assert_eq(count, 2)
		helpers.assert_eq(world.output, { "shift+<return>", "shift+<return>" })
	end)

	helpers.it("answers zero for something that is no text", function()
		local utils, world = Fixture.new()
		helpers.assert_eq(table.pack(utils.emit_text(12)), { 0, "", "", 0, n = 4 })
		helpers.assert_eq(world.output, {})
		helpers.assert_true(Fixture.logged(world, "error: ", "got number"))
	end)

	helpers.it("types a borrowed multi-line paste with the application's line break", function()
		local utils, world = Fixture.new()
		world.borrowers.register("search", function() return true end)
		utils.emit_text("a\nb")
		helpers.assert_eq(world.output, { "a", "shift+<return>", "b" })
	end)

	helpers.it("pastes a long token no output marked, and logs under its module", function()
		local utils, world = Fixture.new()
		utils.emit_tokens({ { kind = "text", value = Fixture.LONG } })
		helpers.assert_eq(world.pasted, { Fixture.LONG })
		helpers.assert_eq(world.tags, { ["layouts.engine.utils"] = true })
		helpers.assert_eq(world.transactions[1].effect, "action")
		helpers.assert_eq(world.transactions[2].effect, "replacement")
	end)
end)

helpers.describe("keymap output: a text, continued", function()
	helpers.it("pastes a long text inside the caller's transaction", function()
		local utils, world = Fixture.new()
		local tx = world.synthetic.begin("expansion", "replacement")
		world.synthetic.with_transaction(tx, function() utils.emit_text(Fixture.LONG) end)
		helpers.assert_eq(Fixture.armed(world, "after"), 0)
		Fixture.complete(tx, "complete")
		helpers.assert_eq(Fixture.armed(world, "after"), 1)
	end)

	helpers.it("raises when the keystrokes are refused", function()
		local utils, world = Fixture.new()
		world.refuse.strokes = "false"
		local ok, err = pcall(utils.emit_text, "a")
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "synthetic text could not be dispatched")
	end)

	helpers.it("raises when the paste is refused", function()
		local utils, world = Fixture.new()
		world.refuse.setContents = "false"
		local ok, err = pcall(utils.emit_text, Fixture.LONG)
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "clipboard text paste could not be dispatched")
	end)
end)

helpers.describe("keymap output: the send-input vocabulary", function()
	helpers.it("names the keys once, from one read", function()
		local utils = Fixture.new()
		local vocabulary = utils.send_vocabulary()
		helpers.assert_eq(type(vocabulary.keys), "table")
		helpers.assert_true(rawequal(vocabulary, utils.send_vocabulary()))
	end)

	helpers.it("resolves escapes but keeps an output that presses a key", function()
		local utils = Fixture.new()
		helpers.assert_eq(table.pack(utils.resolve_output("a{U+0062}c")), { "abc", false, n = 2 })
		helpers.assert_eq(table.pack(utils.resolve_output("a{Enter}b")), { "a{Enter}b", true, n = 2 })
	end)

	for label, content in pairs({
		["is absent"] = false,
		["holds no key list"] = "{\"keys\": 1}",
		["is not an object"] = "3",
	}) do
		helpers.it("refuses to type when the vocabulary " .. label, function()
			local utils = Fixture.new()
			local name = "core.fs.adapters.file_system"
			local saved = package.loaded[name]
			package.loaded[name] = { read = function() return content or nil end }
			local ok, err = pcall(utils.send_vocabulary)
			package.loaded[name] = saved
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "the send-input vocabulary is unreadable at ")
			helpers.assert_contains(err, "send_keys.json")
		end)
	end
end)

helpers.describe("keymap output: tokens", function()
	helpers.it("answers zero for something that is no token list", function()
		local utils, world = Fixture.new()
		helpers.assert_eq(table.pack(utils.emit_tokens("a")), { 0, "", "", 0, n = 4 })
		helpers.assert_eq(#world.transactions, 0)
		helpers.assert_true(Fixture.logged(world, "error: ", "got string"))
	end)

	for key, echo in pairs({ ["return"] = "\r", tab = "\t", left = "" }) do
		helpers.it("presses the " .. key .. " key and reports its character", function()
			local utils, world = Fixture.new()
			local count, typed, logical, delay = utils.emit_tokens({ { kind = "key", value = key, pressed = true } })
			helpers.assert_eq({ count, typed, logical, delay }, { 1, echo, echo, 0 })
			helpers.assert_eq(world.output, { "<" .. key .. ">" })
			helpers.assert_true(Fixture.logged(world, "done: ", "1 token(s) emitted (1 char(s))"))
			helpers.assert_true(world.transactions[1].sealed)
		end)
	end

	for label, case in pairs({
		["a chord that breaks the line"] = { line_break = true, echo = "\r" },
		["a chord that does not"] = { echo = "" },
	}) do
		helpers.it("presses " .. label, function()
			local utils, world = Fixture.new()
			local count, typed, logical = utils.emit_tokens({
				{ kind = "chord", modifiers = { "cmd" }, value = "a", line_break = case.line_break },
			})
			helpers.assert_eq({ count, typed, logical }, { 1, case.echo, case.echo })
			helpers.assert_eq(world.output, { "cmd+<a>" })
		end)
	end

	helpers.it("types text and counts characters, not bytes", function()
		local utils, world = Fixture.new()
		local count, echo, logical = utils.emit_tokens({
			{ kind = "text", value = "été" },
			{ kind = "key", value = "tab" },
		})
		helpers.assert_eq({ count, echo, logical }, { 4, "été\t", "été\t" })
		helpers.assert_eq(world.output, { "été", "<tab>" })
		helpers.assert_true(Fixture.logged(world, "trace: ", "Emitting 2 token(s)"))
	end)

	helpers.it("ignores a token of an unknown kind", function()
		local utils, world = Fixture.new()
		helpers.assert_eq(utils.emit_tokens({ { kind = "other" } }), 0)
		helpers.assert_eq(world.output, {})
	end)

	for label, case in pairs({
		["a key"] = { token = { kind = "key", value = "tab" }, message = "synthetic key token" },
		["a chord"] = { token = { kind = "chord", modifiers = {}, value = "a" }, message = "synthetic chord token" },
		["a text"] = { token = { kind = "text", value = "a" }, message = "synthetic token text" },
		["a line break"] = {
			token = Fixture.paste("a", { { kind = "chord", value = "return" } }), borrowed = true,
			message = "synthetic line break",
		},
	}) do
		helpers.it("raises and cancels its transaction when " .. label .. " is refused", function()
			local utils, world = Fixture.new()
			world.refuse.stroke, world.refuse.strokes = "false", "false"
			if case.borrowed then world.borrowers.register("search", function() return true end) end
			local ok, err = pcall(utils.emit_tokens, { case.token })
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, case.message)
			helpers.assert_eq(err:match("^[^\n]-:%d+: [^\n]-:%d+: "), nil, "the error is raised once")
			helpers.assert_true(world.transactions[1].cancelled)
		end)
	end
end)

helpers.describe("keymap output: tokens, continued", function()
	for label, mode in pairs({ refused = "false", ["raising"] = "throw" }) do
		helpers.it("raises and cancels when the transaction seal is " .. label, function()
			local utils, world = Fixture.new()
			world.refuse["seal:keymap.tokens"] = mode
			if mode == "throw" then
				world.refuse["seal:keymap.tokens"] = nil
				world.synthetic.seal = function() error("seal exploded") end
			end
			local ok, err = pcall(utils.emit_tokens, { { kind = "key", value = "tab" } })
			helpers.assert_eq(ok, false)
			if mode == "throw" then
				helpers.assert_contains(err, "seal exploded")
			else
				helpers.assert_eq(err, "standalone token transaction could not be sealed")
			end
			helpers.assert_true(world.transactions[1].cancelled)
		end)
	end
end)
