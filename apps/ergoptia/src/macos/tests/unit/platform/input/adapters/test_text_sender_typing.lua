--- tests/unit/platform/input/adapters/test_text_sender_typing.lua

--- ==============================================================================
--- MODULE: Text Sender Typing
--- DESCRIPTION:
--- Which path a text takes, what typed keys carry, what the caller learns, and the
--- application whose output must be paced.
--- ==============================================================================

local helpers = require("tests.helpers")
local Sender = require("tests.support.platform.input_adapters_sender")

local with_sender = Sender.with_sender

local THRESHOLD = 1000

helpers.describe("text sender: typed or pasted", function()
	local short, long = string.rep("a", THRESHOLD), string.rep("a", THRESHOLD + 1)
	for _, case in ipairs({
		{ short, nil, "typed", "a text at the threshold" },
		{ long, nil, "pasted", "a text past the threshold" },
		{ long, { mode = "auto" }, "pasted", "a long text in auto mode" },
		{ "", nil, "typed", "an empty text" },
		{ long, { mode = "direct" }, "typed", "a long text in direct mode" },
		{ "a", { mode = "clipboard" }, "pasted", "a short text in clipboard mode" },
		{ long, { mode = 5 }, "pasted", "a long text with a mode that is no name" },
		{ long, "direct", "pasted", "a long text with options that are no table" },
	}) do
		helpers.it("is " .. case[3] .. ": " .. case[4], function()
			with_sender(function(sender, world)
				helpers.assert_eq(sender.send(case[1], case[2]), true)
				local pasted = case[3] == "pasted"
				helpers.assert_eq(world.typed, pasted and {} or { case[1] })
				helpers.assert_eq(world.payloads, pasted and { case[1] } or {})
				helpers.assert_eq(world.reported, { case[1] }, "an accepted text is told to CapsWord")
				helpers.assert_eq(world.logger.count("error"), 0)
			end)
		end)
	end

	helpers.it("is typed while another family borrows the clipboard", function()
		with_sender(function(sender, world)
			world.borrowers.register("search", function() return true end)
			helpers.assert_eq(sender.send("text", { mode = "clipboard" }), true)
			helpers.assert_eq(world.typed, { "text" })
			helpers.assert_eq(world.content, Sender.ORIGINAL, "the other family's clipboard is left alone")
			helpers.assert_eq(world.logger.count("debug"), 1, "the change of path is traced")
			sender.send("text", { mode = "direct" })
			helpers.assert_eq(world.logger.count("debug"), 1, "a typed text asks for no clipboard")
			world.typed = {}
			world.hooks.type = function() return false end
			sender.send("text", { mode = "clipboard" })
			helpers.assert_eq(world.logger.count("error", "direct"), 1, "a refusal names the path really taken")
			world.borrowers.register("search", function() return false end)
			sender.send("text", { mode = "clipboard" })
			helpers.assert_eq(world.payloads, { "text" })
		end)
	end)

	helpers.it("refuses anything but a text, without telling the caller's callback", function()
		with_sender(function(sender, world)
			local calls = 0
			for _, value in ipairs({ 5, false, {} }) do
				helpers.assert_eq(sender.send(value, nil, function() calls = calls + 1 end), false)
			end
			helpers.assert_eq(sender.send(nil), false)
			helpers.assert_eq(world.logger.count("error"), 4)
			helpers.assert_eq({ calls, #world.typed, #world.reported }, { 0, 0, 0 })
		end)
	end)
end)

helpers.describe("text sender: the completion", function()
	helpers.it("runs before send returns, whether the text was accepted or not", function()
		with_sender(function(sender, world)
			local calls = {}
			local function completed(...) calls[#calls + 1] = select("#", ...) end
			sender.send("a", nil, completed)
			helpers.assert_eq(calls, { 0 }, "once, without argument")
			world.hooks.type = function() return false end
			helpers.assert_eq(sender.send("b", nil, completed), false)
			helpers.assert_eq(calls, { 0, 0 })
			local errors = world.logger.count("error")
			world.hooks.type = nil
			helpers.assert_eq(sender.send("c", nil, "callback"), true)
			helpers.assert_eq(world.logger.count("error"), errors, "a callback that is no function is ignored")
		end)
	end)

	for name, refusal in pairs({
		refuses = function() return false end, raises = function() error("typing raised") end,
	}) do
		helpers.it("reports a text the synthetic input " .. name, function()
			with_sender(function(sender, world)
				world.hooks.type = refusal
				helpers.assert_eq(sender.send("text"), false)
				helpers.assert_eq(world.logger.count("error", "direct"), 1, "the report names the path")
				helpers.assert_eq(world.reported, {}, "CapsWord hears of accepted texts alone")
			end)
		end)
	end
end)

helpers.describe("text sender: erases and keys", function()
	helpers.it("erases one character per Backspace, in order", function()
		with_sender(function(sender, world)
			helpers.assert_eq(sender.eraseChars(3), true)
			local backspace = { modifiers = {}, key = "delete", delay = 0 }
			helpers.assert_eq(world.keys, { backspace, backspace, backspace })
			helpers.assert_eq(world.logger.count("error"), 0)
			world.keys = {}
			sender.eraseChars(1, "0.5")
			helpers.assert_eq(world.keys[1].delay, 0.5, "a delay given as text is read")
			sender.eraseChars(1, {})
			helpers.assert_eq(world.keys[2].delay, 0, "anything else means none")
		end)
	end)

	helpers.it("has nothing to erase for a count under one or no count", function()
		with_sender(function(sender, world)
			for _, count in ipairs({ 0, -2, "3" }) do
				helpers.assert_eq(sender.eraseChars(count), true, tostring(count))
			end
			helpers.assert_eq(sender.eraseChars(nil), true)
			helpers.assert_eq(world.keys, {})
		end)
	end)

	helpers.it("stops at the first Backspace that is refused, and says so", function()
		for _, refusal in ipairs({ function() return false end, function() error("key raised") end }) do
			with_sender(function(sender, world)
				world.hooks.key = function(index) return index < 2 or refusal() end
				helpers.assert_eq(sender.eraseChars(5), false)
				helpers.assert_eq(#world.keys, 2)
				helpers.assert_eq(world.logger.count("error"), 1)
			end)
		end
	end)

	helpers.it("presses one key with its modifiers", function()
		with_sender(function(sender, world)
			helpers.assert_eq(sender.pressKey("return", { "shift" }), true)
			helpers.assert_eq(sender.pressKey("f1", "shift", "0.25"), true)
			helpers.assert_eq(sender.pressKey("escape"), true)
			helpers.assert_eq(world.keys, {
				{ modifiers = { "shift" }, key = "return", delay = 0 },
				{ modifiers = {}, key = "f1", delay = 0.25 },
				{ modifiers = {}, key = "escape", delay = 0 },
			})
			helpers.assert_eq(world.logger.count("error"), 0)
		end)
	end)

	helpers.it("reports a key that is refused", function()
		for _, refusal in ipairs({ function() return false end, function() error("key raised") end }) do
			with_sender(function(sender, world)
				world.hooks.key = refusal
				helpers.assert_eq(sender.pressKey("return"), false)
				helpers.assert_eq(world.logger.count("error", "return"), 1, "the report names the key")
			end)
		end
	end)
end)

--- An application of this identity.
local function application(bundle, name)
	return { bundleID = function() return bundle end, name = function() return name end }
end

helpers.describe("text sender: the application that receives typing", function()
	helpers.it("knows a terminal by its bundle id, else by its name", function()
		with_sender(function(sender)
			helpers.assert_eq(sender.isTerminalInputHost("com.example.terminal", "Anything"), true)
			helpers.assert_eq(sender.isTerminalInputHost("com.unknown.build", "Custom Terminal"), true)
			helpers.assert_eq(sender.isTerminalInputHost(nil, "Custom Terminal"), true)
			helpers.assert_eq(sender.isTerminalInputHost("com.example.plain", "Custom Terminal"), false,
				"a declared bundle id wins over the name")
			helpers.assert_eq(sender.isTerminalInputHost("com.unknown.build", "Notes"), false)
			helpers.assert_eq(sender.isTerminalInputHost(nil, nil), false)
			helpers.assert_eq(sender.insertionRule("com.example.slow", nil).id, "slow")
		end)
	end)

	helpers.it("answers no identity when macOS names no application", function()
		with_sender(function(sender, world)
			for _, workspace in ipairs({
				false, {}, { frontmostApplication = function() return nil end },
				{ frontmostApplication = function() error("workspace gone") end },
			}) do
				world.hs.application = workspace or nil
				helpers.assert_eq(table.pack(sender.focusedAppIdentity()), { n = 3 })
				helpers.assert_nil(sender.terminalInputTarget())
			end
		end)
	end)

	helpers.it("answers the parts of an identity that can be read", function()
		with_sender(function(sender, world)
			local function raises() error("app gone") end
			local app = application("com.example.plain", "Notes")
			world.hs.application = { frontmostApplication = function() return app end }
			local bundle, name, answered = sender.focusedAppIdentity()
			helpers.assert_eq({ bundle, name }, { "com.example.plain", "Notes" })
			helpers.assert_true(answered == app, "the application itself is given")
			app = { bundleID = raises, name = function() return "Notes" end }
			helpers.assert_eq({ (select(1, sender.focusedAppIdentity())) or "none", (select(2, sender.focusedAppIdentity())) },
				{ "none", "Notes" })
			app = { bundleID = function() return "com.example.plain" end, name = raises }
			helpers.assert_eq({ (select(1, sender.focusedAppIdentity())), (select(2, sender.focusedAppIdentity())) or "none" },
				{ "com.example.plain", "none" })
		end)
	end)

	helpers.it("paces a terminal's erases and a slow application's whole output", function()
		with_sender(function(sender, world)
			local app
			world.hs.application = { frontmostApplication = function() return app end }
			app = application("com.example.terminal", "Shell")
			local target, pace = sender.terminalInputTarget()
			helpers.assert_true(target == app)
			helpers.assert_nil(pace, "a terminal needs no pace of its own")
			app = application("com.example.slow", "Slow")
			target, pace = sender.terminalInputTarget()
			helpers.assert_true(target == app)
			helpers.assert_eq(pace, { key_delay_us = 3000, erase_settle_us = 40000 })
			app = application("com.example.plain", "Notes")
			helpers.assert_nil(sender.terminalInputTarget())
		end)
	end)
end)
