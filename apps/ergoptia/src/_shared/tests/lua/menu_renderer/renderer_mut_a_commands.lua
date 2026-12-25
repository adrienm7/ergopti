--- _shared/tests/lua/menu_renderer/renderer_mut_a_commands.lua

--- ==============================================================================
--- MODULE: Renderer Command Contract
--- DESCRIPTION:
--- The second half of the choice contract: commands, checkboxes and the late
--- caption reader.
--- ==============================================================================

local Fixture = require("tests.lua.menu_renderer.renderer_mut_a_fixture")

local NONE, answers, with = Fixture.NONE, Fixture.answers, Fixture.with

local M = {}

--- The helpers of the driver running the contract, set by register().
local h

local Shared = require("tests.lua.menu_renderer.renderer_mut_a_choice_fixture")
local item = Shared.item
local check = Shared.check
local build = Shared.build

local command = { type = "command", id = "go", i18n = "Go" }

local function cases_declared_commands_and_checks_2()
	h.it("refuses a caption it cannot read without any reader", function()
		for _, item in ipairs({ with(command, { caption_getters = { "a" } }), with(check, { caption_getters = { "a" } }),
			with(command, { caption_format = "numbered", caption_getter = "a" }),
			with(check, { i18n = NONE, caption_source = "native", caption_getter = "a", unavailable = "hide" }) }) do
			local renderer, lines = Fixture.bind({ menu = { item } }, { texts = { Go = "Go {1}" } })
			local method = item.type == "check" and renderer.check_row or renderer.command_row
			h.assert_nil(method("menu", "go", { go = print }))
			h.assert_eq(lines, {})
		end
	end)

	h.it("greys a row that is not ready and checks again when it runs", function()
		for _, item in ipairs({ command, check }) do
			local state = { ready = false }
			local row, lines, calls = build(with(item, { disabled_when = { "ready" } }),
				{ getters = { ready = function() return state.ready end, on = answers(true) } })
			h.assert_eq(row.disabled, true)
			h.assert_nil(row.tooltip)
			h.assert_eq(row.action("x"), false)
			h.assert_eq(calls, {})
			state.ready = true
			h.assert_eq({ row.action("x") }, { "ran", "x" })
			h.assert_eq(calls, { { "x" } })
			h.assert_eq(lines, {})
		end
	end)

	h.it("names the reason of a greyed row and leaves it nothing to run", function()
		local texts = { Go = "Aller", why = "Off: turn it on" }
		for _, item in ipairs({ command, check }) do
			local gated = with(item, { disabled_when = { "ready" }, disabled_reason_key = "why" })
			local row, lines = build(gated, { texts = texts, getters = { ready = answers(false), on = answers(true) } })
			h.assert_eq(row, { label = "Aller — Off", disabled = true, tooltip = "Off: turn it on" })
			h.assert_eq(lines, {})
			local live = build(gated, { texts = texts, getters = { ready = answers(true), on = answers(true) } })
			h.assert_eq(live.label, "Aller")
			h.assert_nil(live.tooltip)
			h.assert_eq(build(with(gated, { disabled_reason_key = 5 }),
				{ texts = texts, getters = { ready = answers(false), on = answers(true) } }).label, "Aller")
		end
	end)

	h.it("keeps a decorated caption on a greyed row", function()
		local gated = with(command, { disabled_when = { "ready" }, disabled_reason_key = "why" })
		local getters = { ready = answers(false), a = answers("v") }
		local texts = { why = "Off: x", Go = "Aller", one = "Go %s" }
		local function label(changes) return build(with(gated, changes), { texts = texts, getters = getters }).label end
		h.assert_eq(label({ label_prefix = "> " }), "> Aller — Off")
		h.assert_eq(label({ caption_getters = { "a" }, i18n = "one" }), "Go v — Off")
		h.assert_eq(label({ caption_layout = "prefix", caption_joiner = ": ", caption_getter = "a" }), "Aller: v — Off")
	end)

	h.it("names the first declared case that applies", function()
		local item = with(command, { disabled_when = { "ready" }, disabled_reason_key = "last",
			disabled_reasons = { { when = "one", reason_key = "first" }, { when = "two", reason_key = "second" } } })
		local function label(one, two)
			local row, lines = build(item, { getters = { ready = answers(false), one = answers(one), two = answers(two) } })
			h.assert_eq(lines, {})
			return row.label
		end
		h.assert_eq(label(true, true), "Go — first")
		h.assert_eq(label(false, true), "Go — second")
		h.assert_eq(label(false, false), "Go — last")
		h.assert_eq(label("yes", 1), "Go — last", "only true applies")
	end)
end

local function cases_declared_commands_and_checks_3()
	h.it("refuses malformed reason cases and says which row", function()
		local good = { when = "one", reason_key = "first" }
		local getters = { ready = answers(false), one = answers(false), [5] = answers(false), word = "x" }
		local function refused(changes)
			local row, lines = build(with(command, with({ disabled_when = { "ready" }, disabled_reason_key = "last" }, changes)),
				{ getters = getters })
			h.assert_nil(row)
			h.assert_eq(#lines, 1)
			return lines[1]
		end
		local INVALID = "error|Invalid disabled reasons on 'menu.go' — row refused."
		h.assert_eq(refused({ disabled_reasons = "x" }), INVALID)
		h.assert_eq(refused({ disabled_reasons = {} }), INVALID)
		h.assert_eq(refused({ disabled_reasons = { good }, disabled_reason_key = "" }), INVALID)
		local function missing(name)
			return "error|No getter or reason for disabled reason '" .. name .. "' on 'menu.go' — row refused."
		end
		h.assert_eq(refused({ disabled_reasons = { good, 5 } }), missing("nil"))
		h.assert_eq(refused({ disabled_reasons = { { reason_key = "x" } } }), missing("nil"))
		h.assert_eq(refused({ disabled_reasons = { { when = 5, reason_key = "x" } } }), missing("5"))
		h.assert_eq(refused({ disabled_reasons = { { when = "one" } } }), missing("one"))
		h.assert_eq(refused({ disabled_reasons = { { when = "one", reason_key = "" } } }), missing("one"))
		h.assert_eq(refused({ disabled_reasons = { { when = "absent", reason_key = "x" } } }), missing("absent"))
		h.assert_eq(refused({ disabled_reasons = { { when = "word", reason_key = "x" } } }), missing("word"))
		local row, lines = build(with(command, { disabled_when = { "ready" }, disabled_reason_key = "last",
			disabled_reasons = { good } }), { getters = 5 })
		h.assert_nil(row)
		h.assert_eq(lines, { "error|No getter for disabled_when key 'ready' on item 'menu.go' — treating as disabled.",
			missing("one") })
	end)

	h.it("greys a command the driver cannot run now, with its reason", function()
		local asked = {}
		local function blocked(reason)
			return function(id) asked[#asked + 1] = id; return reason end
		end
		local texts = { Go = "Aller", missing = "No window: install one", one = "Go %s" }
		local row, lines = build(with(command, { command = "open" }),
			{ texts = texts, commands = { open = print }, command_unavailable = blocked("missing") })
		h.assert_eq(row, { label = "Aller — No window", disabled = true, tooltip = "No window: install one" })
		h.assert_eq(asked, { "open" })
		h.assert_eq(lines, {})
		h.assert_eq(build(with(command, { label_prefix = "> " }),
			{ texts = texts, command_unavailable = blocked("missing") }).label, "> Aller — No window")
		h.assert_eq(build(with(command, { i18n = "one", caption_getters = { "a" } }), { texts = texts,
			getters = { a = answers("v") }, command_unavailable = blocked("missing") }).label, "Go v — No window")
		h.assert_eq(build(command, { texts = texts, command_unavailable = blocked(nil) }).label, "Aller")
		h.assert_type(build(command, { command_unavailable = blocked(nil) }).action, "function")
	end)

	h.it("refuses a command whose availability cannot be read", function()
		local function refused(answer)
			local row, lines = build(with(command, { command = "open" }),
				{ commands = { open = print }, command_unavailable = answer })
			h.assert_nil(row)
			return lines
		end
		local function line(detail)
			return { "error|The availability of command 'open' (menu.go) could not be read (" .. detail
				.. ") — row refused." }
		end
		h.assert_eq(refused(function() error("gone", 0) end), line("gone"))
		h.assert_eq(refused(function() error() end), line("nil"))
		h.assert_eq(refused(answers("")), line(""))
		h.assert_eq(refused(answers(false)), line("false"))
		h.assert_eq(refused(answers(5)), line("5"))
	end)

	h.it("names no built-in group", function()
		local renderer, lines = Fixture.bind({})
		h.assert_nil(renderer.build_builtin_group("tools", {}))
		h.assert_eq(lines, { "warn|Unknown built-in group 'tools' — skipped." })
	end)
end

local function root_with(item, extra)
	local rows = { item }
	for _, row in ipairs(extra or {}) do rows[#rows + 1] = row end
	return { menu = rows }
end

local command = { type = "command", id = "go", i18n = "Go", disabled_when = { "ready" }, disabled_reason_key = "why",
	platforms = { "linux", "hs" }, unavailable = "hide", reason_key = "off" }

local function receiver(root, options)
	local renderer, lines, i18n = Fixture.bind(root, options)
	local receive, current = renderer.command_caption_receiver("menu", "go")
	h.assert_eq(lines, {})
	return receive, current, renderer, i18n
end

local function cases_the_late_command_caption()
	h.it("reads the caption at the time it is asked", function()
		local texts = { Go = "Aller" }
		local receive, current = receiver(root_with(command, { { type = "---" } }), { texts = texts })
		h.assert_eq(receive(), "Aller")
		h.assert_eq(current(), true)
		texts.Go = "Go!"
		h.assert_eq(receive(), "Go!")
		for _, text in ipairs({ "", "Go", 5, false }) do
			texts.Go = text
			h.assert_nil(receive(), tostring(text))
		end
	end)

	h.it("refuses a name that is not a pair of nonempty strings", function()
		local renderer = Fixture.bind({ menu = { command, with(command, { id = "" }), with(command, { id = 5 }) },
			[5] = { command }, [""] = { command } }, { texts = { Go = "Aller" } })
		for index, pair in ipairs({ { 5, "go" }, { "", "go" }, { nil, "go" }, { "menu", 5 }, { "menu", "" }, { "menu" },
			{ "menu", "absent" }, { "absent", "go" } }) do
			h.assert_nil((renderer.command_caption_receiver(pair[1], pair[2])), "pair " .. index)
		end
		local unreadable, lines = Fixture.bind(nil)
		for _, pair in ipairs({ { 5, "go" }, { "", "go" }, { nil, "go" }, { "menu", 5 }, { "menu", "" }, { "menu" } }) do
			h.assert_nil((unreadable.command_caption_receiver(pair[1], pair[2])))
		end
		h.assert_eq(lines, {}, "a malformed name reads no manifest")
	end)

	h.it("refuses a manifest that is not plain and dense", function()
		local function owned(value) return setmetatable(value, {}) end
		local go = function(changes) return with(command, changes) end
		local bad = {
			owned({ menu = { command } }), { menu = 5 }, { menu = "text" }, { menu = owned({ command }) },
			{ menu = {} }, { menu = { command, owned({}) } }, { menu = { command, "text" } }, { menu = { command, 5 } },
			{ menu = { command, x = {} } }, { menu = { [1] = command, [3] = {} } },
			{ menu = { [0] = {}, [1] = command, [3] = {} } }, { menu = { [1] = command, [1.5] = {}, [3] = {} } },
			{ menu = { command, { platforms = "linux" } } }, { menu = { command, { platforms = { "linux", 5 } } } },
			{ menu = { command, { platforms = { "linux", x = "hs" } } } },
			{ menu = { command, { platforms = { [1] = "linux", [3] = "hs" } } } },
			{ menu = { command, { platforms = { [0] = "ahk", [1] = "linux", [3] = "hs" } } } },
			{ menu = { command, { platforms = { [1] = "linux", [1.5] = "ahk", [3] = "hs" } } } },
			{ menu = { command, command } }, { menu = { go({ platforms = { "ahk" } }) } },
			{ menu = { go({ type = "check" }) } }, { menu = { go({ i18n = NONE }) } }, { menu = { go({ i18n = "" }) } },
			{ menu = { go({ i18n = 5 }) } }, { menu = { go({ label_prefix = "x" }) } }, { menu = { go({ command = "x" }) } },
		}
		for index, root in ipairs(bad) do
			local receive = receiver(root, { texts = { Go = "Aller", [""] = "Empty", [5] = "Five" } })
			h.assert_nil(receive, "manifest " .. index)
		end
		local renderer = Fixture.bind(nil)
		h.assert_nil((renderer.command_caption_receiver("menu", "go")))
		h.assert_type(receiver({ menu = { command, { platforms = {} } } }, { texts = { Go = "Aller" } }), "function")
	end)

	h.it("refuses a renderer or a catalogue it cannot hold on to", function()
		local texts = { Go = "Aller" }
		local renderer, _, i18n = Fixture.bind(root_with(command), { texts = texts })
		local receive = renderer.command_caption_receiver
		setmetatable(renderer, {})
		h.assert_nil((receive("menu", "go")))
		setmetatable(renderer, nil)
		setmetatable(i18n, {})
		h.assert_nil((receive("menu", "go")))
		setmetatable(i18n, nil)
		i18n.get = nil
		h.assert_nil((receive("menu", "go")))
		i18n.get = Fixture.i18n(texts).get
		renderer.command_caption_receiver = nil
		h.assert_nil((receive("menu", "go")))
		renderer.command_caption_receiver = receive
		h.assert_type(receive("menu", "go"), "function")
	end)
end

local function cases_the_late_command_caption_2()
	h.it("goes silent once any owner it captured changed", function()
		local function after(change)
			local root = root_with(with(command, { platforms = { "linux", "hs" } }), { { type = "---" } })
			local receive, current, renderer, i18n = receiver(root, { texts = { Go = "Aller" } })
			h.assert_eq(receive(), "Aller")
			change(root, renderer, i18n)
			return receive(), current()
		end
		local changes = {
			function(_, renderer) setmetatable(renderer, {}) end,
			function(_, renderer) renderer.command_caption_receiver = print end,
			function(_, _, i18n) setmetatable(i18n, {}) end,
			function(_, _, i18n) i18n.get = function() return "Other" end end,
			function(_, renderer) renderer.invalidate_cache() end,
			function(root) setmetatable(root, {}) end,
			function(root) root.menu = { root.menu[1], root.menu[2] } end,
			function(root) root.menu[1].i18n = "Other" end,
			function(root) root.menu[1].extra = true end,
			function(root) root.menu[1].reason_key = nil end,
			function(root) root.menu[1].platforms[2] = "ahk" end,
			function(root) root.menu[1].platforms = { "linux", "hs" } end,
			function(root) root.menu[2].id = "x" end,
			function(root) root.menu[3] = { type = "---" } end,
			function(root) root.menu[2] = nil end,
			function(root) setmetatable(root.menu[1], {}) end,
			function(root) setmetatable(root.menu[1].platforms, {}) end,
		}
		for index, change in ipairs(changes) do
			local caption, current = after(change)
			h.assert_nil(caption, "change " .. index)
			h.assert_eq(current, false, "change " .. index)
		end
	end)

	h.it("asks no translation once it went silent", function()
		local asked, root = 0, root_with(with(command))
		local i18n = Fixture.i18n()
		i18n.get = function() asked = asked + 1; return "Aller" end
		local receive = receiver(root, { i18n = i18n })
		h.assert_eq(receive(), "Aller")
		root.menu[1].id = "moved"
		h.assert_nil(receive())
		h.assert_eq(asked, 1)
	end)

	h.it("follows a declaration that refers to itself", function()
		local states = { "ready" }
		states.again = states
		local root = root_with(with(command, { disabled_when = states }), { { list = states } })
		local receive, current = receiver(root, { texts = { Go = "Aller" } })
		h.assert_eq(receive(), "Aller")
		states[1] = "other"
		h.assert_eq(current(), false)
		h.assert_nil(receive())
	end)

	h.it("goes silent when the translation itself changes an owner", function()
		local root = root_with(with(command))
		local i18n = Fixture.i18n()
		i18n.get = function() root.menu[1].id = "moved"; return "Aller" end
		local receive = receiver(root, { i18n = i18n })
		h.assert_nil(receive())
	end)
end

--- @param helpers table The driver's test helpers.
function M.register(helpers)
	h = helpers
	h.describe("renderer choices: declared commands and checks", cases_declared_commands_and_checks_2)
	h.describe("renderer choices: declared commands and checks", cases_declared_commands_and_checks_3)
	h.describe("renderer choices: the late command caption", cases_the_late_command_caption)
	h.describe("renderer choices: the late command caption", cases_the_late_command_caption_2)
end

return M
