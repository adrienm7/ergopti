--- tests/unit/hotstrings/engine/matcher/policy/test_insertion_documents.lua

--- ==============================================================================
--- MODULE: Insertion Policy Documents and Plans (shared)
--- DESCRIPTION:
--- Which policy documents are refused and how the refusal reads, which rule an
--- application identity gets, and the steps of the edge cases of a plan.
--- ==============================================================================

local helpers = require("tests.helpers")
local Policy = require("hotstrings.engine.matcher.insertion_policy")

local ABOVE = { windows = 40, macos = 40, linux = 40 }

--- A valid document, each test breaking one field of it.
local function document(change)
	local doc = {
		key_delay_ms = 12, pre_paste_ms = 30,
		default = { paste_above = ABOVE, typed_break = "shift_enter", line_breaks = "paste" },
		hosts = { { id = "chat", linux = { "chat" }, windows = { "chat" }, macos = {} } },
	}
	if change then change(doc) end
	return doc
end

--- The refusal of a document built for Linux.
local function refusal(change)
	local ok, err = pcall(Policy.new, document(change), "linux")
	helpers.assert_eq(ok, false)
	return tostring(err)
end

local function says(err, message)
	helpers.assert_contains(err, message)
end

local function described(steps)
	local out = {}
	for _, step in ipairs(steps) do
		out[#out + 1] = step.line_break and ("<" .. step.line_break .. ">")
			or step.text and (step.route .. ":" .. step.text:gsub("\n", "\\n")) or ("key:" .. step.key)
	end
	return table.concat(out, " | ")
end

helpers.describe("shared.insertion_policy: a broken document is refused by name", function()
	helpers.it("needs a paste threshold of zero or more on the platform", function()
		says(refusal(function(doc) doc.default.paste_above = { windows = 40 } end),
			"insertion policy: nil lacks its linux paste_above")
		says(refusal(function(doc) doc.hosts[1].paste_above = { linux = -1 } end),
			"insertion policy: chat lacks its linux paste_above")
		local zero = Policy.new(document(function(doc) doc.default.paste_above = { linux = 0 } end), "linux")
		helpers.assert_eq(zero.rule("other").paste_above, 0)
	end)

	helpers.it("needs a known chord and a known way for line breaks", function()
		says(refusal(function(doc) doc.default.typed_break = "meta_enter" end),
			"insertion policy: unknown typed_break meta_enter")
		says(refusal(function(doc) doc.default.line_breaks = "hard" end),
			"insertion policy: unknown line_breaks hard")
	end)

	helpers.it("needs both delays, one millisecond at least", function()
		for _, name in ipairs({ "key_delay_ms", "pre_paste_ms" }) do
			for _, value in ipairs({ 0, "12" }) do
				says(refusal(function(doc) doc[name] = value end), "insertion policy: " .. name .. " is missing")
			end
			helpers.assert_not_nil(Policy.new(document(function(doc) doc[name] = 1 end), "linux"))
		end
	end)

	helpers.it("needs each host's id and identities, each declared once", function()
		says(refusal(function(doc) doc.hosts[1].id = nil end),
			"insertion policy: a host lacks its id or its linux identities")
		says(refusal(function(doc) doc.hosts[1].linux = "chat" end),
			"insertion policy: a host lacks its id or its linux identities")
		says(refusal(function(doc) doc.hosts[1].linux = { "chat", "Chat" } end),
			"insertion policy: Chat is declared twice")
	end)

	helpers.it("reads no rule for a host absent from the platform", function()
		local doc = document(function(d) d.hosts[2] = { id = "mac_only", linux = {}, paste_above = { macos = 1 } } end)
		helpers.assert_eq(Policy.new(doc, "linux").rule("chat").id, "chat")
	end)

	helpers.it("knows three platforms only", function()
		local ok, err = pcall(Policy.new, document(), "beos")
		helpers.assert_eq(ok, false)
		says(tostring(err), "insertion policy: unknown platform beos")
	end)
end)

helpers.describe("shared.insertion_policy: the rule of an application", function()
	helpers.it("names the default rule, which waits for nothing", function()
		local rule = Policy.new(document(), "linux").rule("unknown")
		helpers.assert_eq(rule.id, "default")
		helpers.assert_eq(rule.key_delay_ms, 0)
		helpers.assert_eq(rule.pre_paste_ms, 0)
	end)

	helpers.it("reads an app_id's last component on Linux only", function()
		helpers.assert_eq(Policy.new(document(), "linux").rule("org.example.chat").id, "chat")
		helpers.assert_eq(Policy.new(document(), "windows").rule("org.example.chat").id, "default")
		helpers.assert_eq(Policy.new(document(), "windows").rule("chat._1a2b").id, "default")
	end)

	helpers.it("keeps the whole identity ahead of its last component", function()
		local doc = document(function(d) d.hosts[2] = { id = "exact_app", linux = { "org.example.chat" } } end)
		helpers.assert_eq(Policy.new(doc, "linux").rule("org.example.chat").id, "exact_app")
	end)

	helpers.it("builds the shipped policy once for each platform", function()
		helpers.assert_true(Policy.shipped("linux") == Policy.shipped("linux"))
		helpers.assert_true(Policy.shipped("linux") ~= Policy.shipped("macos"))
	end)

	helpers.it("maps each chord name to the modifier held with Enter", function()
		helpers.assert_eq(Policy.BREAK_MODIFIERS.enter, false)
		helpers.assert_eq(Policy.BREAK_MODIFIERS.ctrl_enter, "ctrl")
	end)
end)

helpers.describe("shared.insertion_policy: the steps of a plan", function()
	local paste = Policy.new(document(), "linux").rule("chat")

	helpers.it("types each line and presses Enter without an installed policy", function()
		helpers.assert_eq(Policy.PLAIN_RULE.id, "plain")
		helpers.assert_eq(Policy.PLAIN_RULE.key_delay_ms, 0)
		helpers.assert_eq(Policy.PLAIN_RULE.pre_paste_ms, 0)
		helpers.assert_eq(described(Policy.plan(Policy.PLAIN_RULE, { { text = "a\nb" } })),
			"type:a | <enter> | type:b")
	end)

	helpers.it("adds nothing after a text that ends without a break", function()
		helpers.assert_eq(described(Policy.plan(paste, { { text = "ab" } })), "type:ab")
	end)

	helpers.it("reads a line-break part as a break between its neighbours", function()
		local steps = Policy.plan(paste, { { text = "a" }, { line_break = true }, { text = "b" } })
		helpers.assert_eq(described(steps), "paste:a\\nb")
	end)

	helpers.it("reads a Windows or an old Mac line end as one line break", function()
		for _, break_ in ipairs({ "\r\n", "\r" }) do
			helpers.assert_eq(described(Policy.plan(paste, { { text = "a" .. break_ .. "b" } })), "paste:a\\nb")
		end
	end)

	helpers.it("refuses a part that is nothing, and a plan without parts", function()
		local ok, err = pcall(Policy.plan, paste, { {} })
		helpers.assert_eq(ok, false)
		says(tostring(err), "insertion policy: a part is a text, a line break or a key")
		for _, call in ipairs({ { paste, nil }, { nil, {} } }) do
			local done, why = pcall(Policy.plan, call[1], call[2])
			helpers.assert_eq(done, false)
			says(tostring(why), "insertion policy: plan needs a rule and parts")
		end
	end)

	helpers.it("keeps a selection's last line feed a line break, never Enter", function()
		local soft = Policy.new(document(function(d) d.default.line_breaks = "soft" end), "linux").rule("x")
		for _, rule in ipairs({ paste, soft }) do
			helpers.assert_eq(described(Policy.plan_text(rule, "ab\n")), "paste:ab\\n")
		end
	end)
end)
