--- tests/unit/hotstrings/ui/test_submenu_delays.lua

--- ==============================================================================
--- MODULE: Hotstrings Submenu Delay and Magic Key Test (Linux driver)
--- DESCRIPTION:
--- The expansion-delay rows and the magic-key rows: the values shown in
--- milliseconds, what a typed answer writes in seconds, what is refused, and
--- how a failed write is reported.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.submenu_world")
local Owners = require("tests.support.hotstrings.submenu_owners")

local find, at = World.find, World.at

local FAILURE = { "dialog.bulk_toggle.save_failed", "common.error_title" }
local DEFAULTED = "menu.settings.default_indicator"
local CAPTIONS = { "menu.hotstrings.tooltip_default", "menu.hotstrings.delay_magic_key",
	"menu.hotstrings.delay_autocorrection", "menu.hotstrings.tooltip_ai_acceptance" }

--- The delay submenu's rows, or nil when it is not drawn.
local function delays(world)
	local row = find(at(world.rows(), "menu.hotstrings.params").menu, "menu.hotstrings.delays_colors")
	return row and row.menu
end

--- One delay row by its caption index.
local function delay_row(world, index) return at(delays(world), CAPTIONS[index]) end

--- Clicks a delay row and answers its prompt.
local function answer(world, index, text)
	delay_row(world, index).fn()
	return world.prompts[#world.prompts].answer(text)
end

--- Each category delay row's category.
local CATEGORIES = { [2] = "magickey", [3] = "autocorrection", [4] = "llm_prediction" }





-- ================================
-- ================================
-- ======= 1/ What is shown =======
-- ================================
-- ================================

helpers.describe("hotstring delay rows (linux)", function()
	helpers.it("shows each delay in milliseconds and marks an inherited one", function()
		World.run(function(world)
			world.resolve = function(category)
				if category == "magickey" then return { delay = "0.0005", has_override = true } end
				if category == "autocorrection" then return { delay = 0, has_override = false } end
				return { delay = 9, has_override = false }
			end
			world.base_delay = 0.7504
		end, function(world)
			local rows = delays(world)
			helpers.assert_nil(at(world.rows(), "menu.hotstrings.params", "menu.hotstrings.delays_colors").disabled)
			helpers.assert_eq(World.titles(rows), { "menu.hotstrings.config_item", "-",
				CAPTIONS[1] .. ": 750 ms" .. DEFAULTED, CAPTIONS[2] .. ": 1 ms",
				CAPTIONS[3] .. ": menu.hotstrings.infinite" .. DEFAULTED, "-", CAPTIONS[4] .. ": 4000 ms" .. DEFAULTED })
		end)
	end)

	helpers.it("shows the user's own delays without the default mark", function()
		World.run(function(world)
			world.base_override = true
			world.base_delay = 0.0004
			world.resolve = function() return { delay = 2, has_override = true } end
		end, function(world)
			helpers.assert_eq(delay_row(world, 1).title, CAPTIONS[1] .. ": menu.hotstrings.infinite")
			helpers.assert_eq(delay_row(world, 4).title, CAPTIONS[4] .. ": 2000 ms")
		end)
	end)

	helpers.it("marks the base delay inherited when nothing says it is overridden", function()
		World.run(function(world) world.config.has_base_delay_override = nil end, function(world)
			helpers.assert_eq(delay_row(world, 1).title, CAPTIONS[1] .. ": 750 ms" .. DEFAULTED)
		end)
	end)

	helpers.it("grays a delay that has no value and says so", function()
		for _, strip in ipairs({ function(world) world.config.get_base_delay = nil end,
			function(world) world.base_delay = "0.5" end }) do
			World.run(strip, function(world)
				local row = delay_row(world, 1)
				helpers.assert_eq(row.title, CAPTIONS[1] .. ": menu.hotstrings.missing_value")
				helpers.assert_eq(row.disabled, true)
				helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"),
					"hotstrings_config exposes no base delay — the row cannot show a value.")
			end)
		end
		for _, resolve in ipairs({ function() error("unreadable", 0) end, function() return "text" end,
			function() return {} end, function() return { delay = "soon" } end }) do
			World.run(function(world) world.resolve = resolve end, function(world)
				local row = delay_row(world, 2)
				helpers.assert_eq(row.title, CAPTIONS[2] .. ": menu.hotstrings.missing_value")
				helpers.assert_eq(row.disabled, true)
				helpers.assert_contains(table.concat(World.logged(world, "error"), "\n"),
					"No resolvable delay for category 'magickey' — its row shows no value.")
			end)
		end
	end)
end)

helpers.describe("hotstring delay declarations (linux)", function()
	helpers.it("draws no delay menu without the whole caption declaration", function()
		local cases = {
			function(root) root.hotstrings_delay_captions = "text" end,
			function(root) root.hotstrings_delay_captions = nil end,
			function(root) root.hotstrings_delay_captions = setmetatable(root.hotstrings_delay_captions, {}) end,
			function(root) root.hotstrings_delay_captions.other = "x" end,
			function(root) root.hotstrings_delay_captions.default = 5 end,
			function(root) root.hotstrings_delay_captions.default = "" end,
			function(root) root.hotstrings_delay_captions.autocompletion = nil end,
		}
		for index, alter in ipairs(cases) do
			World.run(function(world) world.manifest = alter end, function(world)
				helpers.assert_nil(delays(world), "case " .. index)
				helpers.assert_true(find(at(world.rows(), "menu.hotstrings.params").menu,
					"menu.hotstrings.repeat_key_toggle") ~= nil)
				local errors = table.concat(World.logged(world, "error"), "\n")
				helpers.assert_nil(errors:find("raised", 1, true), errors)
				helpers.assert_nil(errors:find("Invalid native child provider", 1, true), errors)
			end)
		end
	end)

	helpers.it("draws no delay menu when its frame or parent is not declared", function()
		for _, key in ipairs({ "hotstrings_delays_frame", "hotstrings_delays_parent" }) do
			World.run(function(world) world.manifest = function(root) root[key] = {} end end, function(world)
				helpers.assert_nil(delays(world))
				local errors = table.concat(World.logged(world, "error"), "\n")
				helpers.assert_nil(errors:find("raised", 1, true), errors)
				helpers.assert_eq(#World.logged(world, "error"), 1, errors)
			end)
		end
	end)

	helpers.it("draws the delays without the settings row when that is not declared", function()
		World.run(function(world) world.manifest = function(root) root.hotstrings_delays_menu = {} end end, function(world)
			helpers.assert_nil(find(delays(world), "menu.hotstrings.config_item"))
			helpers.assert_true(find(delays(world), CAPTIONS[1]) ~= nil)
		end)
	end)

	helpers.it("opens the settings window, or says it cannot", function()
		World.run(nil, function(world)
			at(delays(world), "menu.hotstrings.config_item").fn()
			helpers.assert_eq(world.shown, { "hotstrings_config_window" })
			helpers.assert_eq(World.logged(world, "error"), {})
		end)
		for _, webview in ipairs({ false, "text", { show = "no" } }) do
			World.run(function(world) world.ctx.webview = webview or nil end, function(world)
				local row = at(delays(world), "menu.hotstrings.config_item")
				world.logs = {}
				row.fn()
				helpers.assert_eq(World.logged(world, "error"),
					{ "No webview manager in the menu context — cannot open the hotstrings settings." })
			end)
		end
	end)
end)





-- ===============================
-- ===============================
-- ======= 2/ Typed delays =======
-- ===============================
-- ===============================

helpers.describe("typing a hotstring delay (linux)", function()
	helpers.it("prompts with the current milliseconds and reports whether it opened", function()
		for opens, opened in pairs({ [true] = true, [false] = false, yes = false }) do
			World.run(function(world)
				world.opens = opens
				world.base_delay = 0.7506
				world.resolve = function() return { delay = 1.2496, has_override = true } end
			end, function(world)
				helpers.assert_eq(delay_row(world, 1).fn(), opened)
				helpers.assert_eq(delay_row(world, 2).fn(), opened)
				helpers.assert_eq({ world.prompts[1].title, world.prompts[1].text, world.prompts[1].initial },
					{ CAPTIONS[1], "menu.hotstrings.delay_prompt", "751" })
				helpers.assert_eq({ world.prompts[2].title, world.prompts[2].initial }, { CAPTIONS[2], "1250" })
			end)
		end
	end)

	helpers.it("writes the typed milliseconds as seconds and repaints", function()
		World.run(nil, function(world)
			helpers.assert_eq(answer(world, 1, "250"), true)
			helpers.assert_eq(Owners.calls(world, "set_base_delay"), { { 0.25 } })
			for index, category in pairs(CATEGORIES) do
				helpers.assert_eq(answer(world, index, "300"), true)
				local calls = Owners.calls(world, "set_override")
				helpers.assert_eq(calls[#calls], { category, nil, "delay", 0.3 })
			end
			helpers.assert_eq(world.changes, 4)
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("takes a blank answer as the default or the inherited delay", function()
		World.run(nil, function(world)
			answer(world, 1, "")
			local default = require("menu.engine.manifest_reader").default_for("hotstrings.expansion_delay")
			helpers.assert_eq(Owners.calls(world, "set_base_delay"), { { default } })
			answer(world, 3, "")
			helpers.assert_eq(Owners.calls(world, "clear_override"), { { "autocorrection", nil, "delay" } })
			helpers.assert_eq(Owners.calls(world, "set_override"), {})
		end)
	end)
end)

helpers.describe("refused hotstring delays (linux)", function()
	helpers.it("writes nothing for a cancel", function()
		World.run(nil, function(world)
			helpers.assert_nil(answer(world, 1, nil))
			helpers.assert_eq(Owners.calls(world, "set_base_delay"), {})
			helpers.assert_eq(world.errors, {})
		end)
	end)

	helpers.it("refuses a delay outside the accepted range in words", function()
		World.run(nil, function(world)
			helpers.assert_nil(answer(world, 1, "-5"))
			helpers.assert_eq(Owners.calls(world, "set_base_delay"), {})
			helpers.assert_eq(#world.errors, 1)
			helpers.assert_eq(world.errors[1][2], "dialog.value_check.title")
			helpers.assert_contains(world.errors[1][1], "dialog.value_check")
			local warning = World.logged(world, "warn")[1]
			helpers.assert_contains(warning, "Typed delay '-5' for hotstrings.expansion_delay refused")
		end)
	end)

	helpers.it("reports a delay owner that does not publish", function()
		local writers = { [1] = "set_base_delay", [2] = "set_override" }
		for index, writer in pairs(writers) do
			for _, refusal in ipairs({ false, "raise", "yes", "missing" }) do
				World.run(function(world)
					if refusal == "missing" then world.config[writer] = nil else world.answers[writer] = refusal end
				end, function(world)
					helpers.assert_eq(answer(world, index, "250"), false)
					helpers.assert_eq(world.errors, { FAILURE })
					helpers.assert_eq(World.logged(world, "error"), { "The hotstring delay owner refused publication." })
					helpers.assert_eq(world.changes, 0)
				end)
			end
		end
	end)

	helpers.it("publishes without a repaint listener", function()
		World.run(function(world) world.ctx.on_menu_changed = nil end, function(world)
			helpers.assert_eq(answer(world, 1, "250"), true)
		end)
	end)
end)
