--- tests/unit/ai/engine/bridge/test_bridge_refresh_rows.lua

--- ==============================================================================
--- MODULE: The rows of a hotstring preview
--- DESCRIPTION:
--- Turns the expander's ledger into what the tooltip draws: one row per action,
--- the winner alone lit, each with the tint of its category, the key that
--- validates it and its remaining lifetime. Also what the log may say of them.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.ai.bridge_refresh_fixture")

local action, ledger = Fixture.action, Fixture.ledger
-- Longer than any row lives: what the tooltip is given when no row sets a limit.
local NO_ROW_TIMEOUT_SEC = 86400

--- Types one buffer over a ledger, lets the preview draw, then runs the checks.
local function drawn(resolution, options, checks)
	local fields = { resolution = resolution }
	for name, value in pairs(options or {}) do fields[name] = value end
	Fixture.with(fields, function(world)
		world.type("word")
		world.tick()
		checks(world, world.draws[1] and world.draws[1].rows)
	end)
end

--- One field of every row, in drawing order.
local function column(rows, field)
	local values = {}
	for index, row in ipairs(rows) do values[index] = row[field] end
	return values
end


helpers.describe("preview rows: what a row carries", function()
	helpers.it("draws a star winner as a lit row that lasts until the text changes", function()
		drawn(ledger({ action("star", "hello", { personal_source = { id = "file:perso" } }) }), nil, function(world, rows)
			helpers.assert_eq(#world.draws, 1)
			helpers.assert_eq(world.draws[1].enabled, true)
			helpers.assert_eq(rows, { {
				text = "hello", personal_source_id = "file:perso", tint = { key = "hotstring_star" },
				trigger_label = "★", glyph = "glyph:hotstring_star", glyph_name_key = "name:hotstring_star",
				dimmed = false, duration = 0,
			} })
			helpers.assert_eq(world.timeouts, { 0, 0 })
		end)
	end)

	helpers.it("gives a timed automatic winner its deadline, its lease and its expiry", function()
		local mapping = { section = "fixture" }
		drawn(ledger({ action("literal_auto", "hello", mapping, { remaining_delay = 0.5 }) }), nil, function(world, rows)
			local row = rows[1]
			helpers.assert_eq(row.duration, 0.5)
			helpers.assert_eq(row.expires_at, 100.5)
			helpers.assert_eq(row.expire_at, 100.5)
			helpers.assert_true(row.lease_token == mapping)
			helpers.assert_type(row.on_expire, "function")
			helpers.assert_eq(world.timeouts, { 0.5, 0.5 })
			helpers.assert_eq(world.bridge.owns_visible_magic_action(mapping, "word"), true)
		end)
	end)

	helpers.it("leases an automatic winner without deadline and never expires it", function()
		local mapping = {}
		drawn(ledger({ action("literal_auto", "hello", mapping) }), nil, function(_, rows)
			helpers.assert_eq(rows[1].duration, 0)
			helpers.assert_nil(rows[1].expires_at)
			helpers.assert_true(rows[1].lease_token == mapping)
			helpers.assert_nil(rows[1].on_expire)
			helpers.assert_nil(rows[1].personal_source_id, "only a personal file is named as a source")
		end)
	end)
end)


helpers.describe("preview rows: several at once", function()
	helpers.it("dims a timed alternative and leases nothing to it", function()
		local star = action("star", "winner")
		drawn(ledger({ star, action("literal_auto", "other", {}, { remaining_delay = 0.5 }) }, star), nil,
			function(world, rows)
				helpers.assert_eq(column(rows, "text"), { "other", "winner" })
				helpers.assert_eq(column(rows, "dimmed"), { true, false })
				helpers.assert_eq(rows[1].duration, 0.5)
				helpers.assert_nil(rows[1].lease_token)
				helpers.assert_nil(rows[1].on_expire)
				helpers.assert_eq(world.timeouts, { 0, 0 }, "the shortest lifetime sizes the surface")
			end)
	end)

	helpers.it("sizes the surface by its shortest row wherever that row stands", function()
		for _, delays in ipairs({ { 0.5, 0.25 }, { 0.25, 0.5 } }) do
			drawn(ledger({ action("literal_auto", "a", {}, { remaining_delay = delays[1] }),
				action("literal_auto", "b", {}, { remaining_delay = delays[2] }) }), nil, function(world, rows)
				helpers.assert_eq(column(rows, "duration"), delays)
				helpers.assert_eq(world.timeouts, { 0.25, 0.25 })
			end)
		end
	end)

	helpers.it("shows the plain text and not the token grammar", function()
		drawn(ledger({ action("star", "plain", {}, { eff_repl = "pl{U+0061}in" }) }), nil, function(_, rows)
			helpers.assert_eq(rows[1].text, "plain")
		end)
	end)

	helpers.it("draws the kinds in a fixed order and keeps the ledger's order inside one", function()
		local star = action("star", "s1")
		drawn(ledger({ star, action("literal_auto", "l1"), action("autocorrect", "a1"), action("star", "s2"),
			action("autocorrect", "a2") }, star), nil, function(_, rows)
			helpers.assert_eq(column(rows, "text"), { "a1", "a2", "l1", "s1", "s2" })
			helpers.assert_eq(column(rows, "dimmed"), { true, true, true, false, true })
		end)
	end)
end)


helpers.describe("preview rows: category and magic key", function()
	helpers.it("tints and marks each row by its category", function()
		for _, case in ipairs({
			{ kind = "star", group = "rolls", key = "hotstring_star" },
			{ kind = "autocorrect", group = "rolls", key = "hotstring_autocorrect" },
			{ kind = "literal_auto", key = "hotstring_autocorrect" },
			{ kind = "star", group = "personal", key = "hotstring_personal" },
			{ kind = "autocorrect", group = "custom", key = "hotstring_personal" },
		}) do
			drawn(ledger({ action(case.kind, "text", { group = case.group }) }), nil, function(_, rows)
				helpers.assert_eq(rows[1].tint, { key = case.key })
				helpers.assert_eq(rows[1].glyph, "glyph:" .. case.key)
				helpers.assert_eq(rows[1].glyph_name_key, "name:" .. case.key)
			end)
		end
		drawn(nil, { state = { preview_providers = { function() return "text" end } } }, function(_, rows)
			helpers.assert_eq(rows[1].tint, { key = "hotstring_personal" })
			helpers.assert_eq(rows[1].trigger_label, "★")
			helpers.assert_eq(rows[1].dimmed, false)
			helpers.assert_nil(rows[1].lease_token, "a provider that names no action is leased none")
		end)
	end)

	helpers.it("names the configured magic key, and the default one while none is resolved", function()
		for _, case in ipairs({ { key = "ù", label = "★ (ù)" }, { key = "", label = "★" }, { label = "★" } }) do
			Fixture.with({ resolution = ledger({ action("star", "text") }) }, function(world)
				world.state.magic_key = case.key
				world.type("word")
				world.tick()
				helpers.assert_eq(world.rows()[1].trigger_label, case.label)
			end)
		end
	end)
end)


local star, auto = action("star", "star"), action("autocorrect", "auto")

helpers.describe("preview rows: what the user switched off", function()
	helpers.it("draws nothing once the winner is hidden, whatever else could be shown", function()
		for _, case in ipairs({ { winner = star, off = "preview_star_enabled" },
			{ winner = auto, off = "preview_autocorrect_enabled" } }) do
			drawn(ledger({ star, auto }, case.winner), { keymap = { [case.off] = false } }, function(world)
				helpers.assert_eq(#world.draws, 0)
				helpers.assert_eq(#world.timers, 0)
				helpers.assert_eq(world.timeouts, { NO_ROW_TIMEOUT_SEC })
				helpers.assert_eq(world.count("reset"), 1, "nothing was armed, so nothing is undone")
			end)
		end
	end)

	helpers.it("drops only the hidden category of a visible winner", function()
		for _, case in ipairs({ { winner = star, off = "preview_autocorrect_enabled", text = "star" },
			{ winner = auto, off = "preview_star_enabled", text = "auto" } }) do
			drawn(ledger({ star, auto }, case.winner), { keymap = { [case.off] = false } }, function(_, rows)
				helpers.assert_eq(column(rows, "text"), { case.text })
			end)
		end
	end)
end)


helpers.describe("preview rows: the section settings", function()
	helpers.it("asks the section of each row once and hides the one that refuses", function()
		local winner = action("star", "kept", { group = "rolls", section = "one" })
		local asked = {}
		drawn(ledger({ winner, action("star", "hidden", { group = "rolls", section = "two" }),
			action("star", "ungrouped", { section = "three" }) }, winner), {
			section_config = function(group, section)
				asked[#asked + 1] = tostring(group) .. "/" .. tostring(section)
				return { show_tooltip = section == "one" }
			end,
		}, function(_, rows)
			helpers.assert_eq(column(rows, "text"), { "kept", "ungrouped" })
			helpers.assert_eq(asked, { "rolls/one", "rolls/two" })
		end)
	end)

	helpers.it("reads no section for a category that is off, nor for a provider", function()
		local asked = 0
		local function count() asked = asked + 1; return { show_tooltip = true } end
		drawn(ledger({ action("star", "off", { group = "rolls", section = "one" }) }),
			{ keymap = { preview_star_enabled = false }, section_config = count },
			function(world) helpers.assert_eq(#world.draws, 0) end)
		drawn(nil, { state = { preview_providers = { function() return "text" end } }, section_config = count },
			function(world) helpers.assert_eq(#world.draws, 1) end)
		helpers.assert_eq(asked, 0)
	end)

	helpers.it("hides every row when the winner's section refuses", function()
		local winner = action("star", "winner", { group = "rolls", section = "one" })
		drawn(ledger({ winner, action("star", "other") }, winner), { section_config = { show_tooltip = false } },
			function(world) helpers.assert_eq(#world.draws, 0) end)
	end)

	helpers.it("keeps a row whose section says nothing or cannot be read", function()
		for _, config in ipairs({ {}, { show_tooltip = true }, function() error("unreadable") end,
			function() return nil end }) do
			drawn(ledger({ action("star", "kept", { group = "rolls", section = "one" }) }), { section_config = config },
				function(_, rows) helpers.assert_eq(column(rows, "text"), { "kept" }) end)
		end
	end)
end)


helpers.describe("preview rows: secrets", function()
	helpers.it("masks a declared secret on screen and withholds its record", function()
		drawn(ledger({ action("star", "FR7612345678901234567890189",
			{ field = "iban", is_private = true, star_base = "iban" }) }), nil, function(world, rows)
			local text = rows[1].text
			helpers.assert_eq(text:sub(1, 2), "FR")
			helpers.assert_eq(text:sub(-4), "0189")
			helpers.assert_nil(text:find("345678", 1, true))
			helpers.assert_eq(world.logged("debug", "matched"),
				{ "Hotstring preview: private mapping matched (content withheld) [star]." })
			helpers.assert_eq(world.logged("debug", "iban"), {})
		end)
	end)

	helpers.it("withholds the whole value when the classification cannot be reached", function()
		local name = "hotstrings.engine.catalogue.personal_info_fields"
		-- `true` is what require() answers for a module that returns nothing.
		for _, module in ipairs({ true, {}, { for_preview = "text" }, "not a module", function() error("unreadable") end }) do
			Fixture.with({ resolution = ledger({ action("star", "FR761234", { field = "iban", is_private = true }),
				action("star", "ordinary") }) }, function(world)
				if type(module) == "function" then
					package.loaded[name], package.preload[name] = nil, module
				else
					package.loaded[name] = module
				end
				local ok, failure = pcall(function() world.type("word"); world.tick() end)
				package.preload[name] = nil
				helpers.assert_true(ok, tostring(failure))
				helpers.assert_eq(column(world.rows(), "text"), { "••••••••", "ordinary" })
				helpers.assert_eq(world.logged("error", ""),
					{ "Field classification unavailable — withholding a personal-info preview." })
			end)
		end
	end)

	helpers.it("logs an ordinary row by the trigger the user knows", function()
		local star = action("star", "hello", { star_base = "hel" })
		drawn(ledger({ star, action("star", "bare"), action("autocorrect", "fixed", { star_base = "unused" }),
			action("literal_auto", "auto", {}, { typed = "au" }) }, star), nil, function(world)
			helpers.assert_eq(world.logged("debug", "→"), {
				"Hotstring 'typed' → 'fixed' [autocorrect].", "Hotstring 'au' → 'auto' [literal_auto].",
				"Hotstring 'hel' → 'hello' [star].", "Hotstring 'typed' → 'bare' [star].",
			})
		end)
	end)
end)

return true
