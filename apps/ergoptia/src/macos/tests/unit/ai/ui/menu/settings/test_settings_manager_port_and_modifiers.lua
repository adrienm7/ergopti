--- tests/unit/ai/ui/menu/settings/test_settings_manager_port_and_modifiers.lua

--- ==============================================================================
--- MODULE: MLX Port And Modifier Pickers
--- DESCRIPTION:
--- Pins the local server port prompt and reset, their one-shot commit, and the
--- modifier picker rows the navigation and validation menus publish.
--- ==============================================================================

local helpers = require("tests.helpers")
local H = require("tests.support.ai.ui.settings_manager_harness")

local function mlx(log, set_result)
	return {
		get_port = function() return 9000 end,
		get_default_port = function() return 8081 end,
		get_port_bounds = function() return 1024, 65535 end,
		set_port = function(port)
			log[#log + 1] = port
			if set_result then return set_result() end
			return true
		end,
	}
end

local function port(options, body)
	local ports = {}
	options.mlx = options.mlx or mlx(ports, options.set_result)
	H.run(options, function(env) body(env, ports) end)
end

helpers.describe("MLX port prompt", function()
	helpers.it("asks with the current and default ports", function()
		port({ raw = "9001" }, function(env)
			helpers.assert_eq(env.manager.set_mlx_port(), true)
			local p = env.prompts[1]
			helpers.assert_eq(p.title, "TITLE MLX")
			helpers.assert_eq(p.message, "PORT MLX default 8081")
			helpers.assert_eq(p.default, "9000")
			helpers.assert_eq(p.ok, "button.ok")
			helpers.assert_eq(p.cancel, "common.cancel")
		end)
	end)

	helpers.it("accepts padded digits and both bounds, then redraws once", function()
		for _, case in ipairs({ { " 9001 ", 9001 }, { "1024", 1024 }, { "65535", 65535 }, { "   ", 8081 } }) do
			port({ raw = case[1] }, function(env, ports)
				helpers.assert_eq(env.manager.set_mlx_port(), true)
				helpers.assert_eq(ports[1], case[2], case[1])
				helpers.assert_eq(#ports, 1)
				helpers.assert_eq(table.concat(env.events, ","), "menu")
				helpers.assert_eq(env.labels[1], "MLX port menu refresh")
				helpers.assert_true(env.logged("info MLX server port set to " .. case[2] .. " via menu."))
			end)
		end
	end)

	helpers.it("rejects what is not a port in range, with feedback", function()
		for _, case in ipairs({ { "1023", "numeric_prompt.out_of_range" }, { "65536", "numeric_prompt.out_of_range" },
			{ "90a", "numeric_prompt.not_a_number" }, { "-9000", "numeric_prompt.not_a_number" },
			{ "9 000", "numeric_prompt.not_a_number" } }) do
			port({ raw = case[1] }, function(env, ports)
				helpers.assert_eq(env.manager.set_mlx_port(), false)
				helpers.assert_eq(#ports, 0)
				helpers.assert_eq(env.notes[1].title, "TITLE MLX")
				helpers.assert_eq(env.notes[1].body, case[2])
				helpers.assert_true(env.logged("warn set_mlx_port: invalid input '" .. case[1]
					.. "' (expected an integer 1024-65535)."))
			end)
		end
	end)

	helpers.it("does nothing when cancelled or the dialog fails", function()
		port({ raw = "9001", button = "common.cancel" }, function(env, ports)
			helpers.assert_eq(env.manager.set_mlx_port(), nil)
			env.behaviour.prompt = function() error("x") end
			helpers.assert_eq(env.manager.set_mlx_port(), nil)
			helpers.assert_eq(#ports, 0)
		end)
	end)

	helpers.it("warns without a usable server module", function()
		for _, module in ipairs({ {}, { set_port = "no" } }) do
			port({ raw = "9001", mlx = module }, function(env)
				helpers.assert_eq(env.manager.set_mlx_port(), nil)
				helpers.assert_eq(env.manager.reset_mlx_port(), nil)
				helpers.assert_eq(#env.prompts, 0)
				helpers.assert_true(env.logged("warn set_mlx_port: api_mlx unavailable — cannot change the port."))
			end)
		end
	end)
end)

helpers.describe("MLX port prompt, part 2", function()
	helpers.it("reports a refused port write or redraw and never writes twice", function()
		port({ raw = "9001", set_result = function() return false end }, function(env, ports)
			local commit
			helpers.assert_eq(env.manager.set_mlx_port(function(_, c) commit = c; return true end), true)
			helpers.assert_eq(commit(), false)
			helpers.assert_eq(commit(), false)
			helpers.assert_eq(#ports, 1)
			helpers.assert_eq(#env.events, 0, "no redraw without a write")
		end)
		port({ raw = "9001" }, function(env, ports)
			env.behaviour.menu = function() return false end
			local commit
			env.manager.set_mlx_port(function(_, c) commit = c; return true end)
			helpers.assert_eq(commit(), false)
			env.behaviour.menu = nil
			helpers.assert_eq(commit(), false, "the first settlement is the answer")
			helpers.assert_eq(#ports, 1)
		end)
	end)

	for _, case in ipairs({ { "set_mlx_port", 9001, "MLX port apply" }, { "reset_mlx_port", 8081, "MLX port reset apply" } }) do
		local method, expected = case[1], case[2]
		helpers.it(method .. " hands the port and commit to the stop owner", function()
			port({ raw = "9001" }, function(env, ports)
				local seen
				helpers.assert_eq(env.manager[method](function(p, c) seen = { p, c } end), true)
				helpers.assert_eq(seen[1], expected)
				helpers.assert_eq(#ports, 1, "a nil answer commits at once")
				helpers.assert_eq(seen[2](), true)
				helpers.assert_eq(#ports, 1)
				helpers.assert_eq(env.labels[1], case[3])
			end)
			port({ raw = "9001" }, function(env, ports)
				helpers.assert_eq(env.manager[method](function() return true end), true)
				helpers.assert_eq(#ports, 0, "true transfers the commit")
				helpers.assert_eq(env.manager[method](function() return false end), false)
				helpers.assert_eq(env.manager[method](function() error("x") end), false)
				helpers.assert_eq(#ports, 0)
				helpers.assert_eq(env.manager[method](function() return "later" end), true)
				helpers.assert_eq(#ports, 1)
			end)
		end)
	end
end)

helpers.describe("MLX port reset", function()
	helpers.it("publishes the default without a prompt", function()
		port({}, function(env, ports)
			helpers.assert_eq(env.manager.reset_mlx_port(), true)
			helpers.assert_eq(ports[1], 8081)
			helpers.assert_eq(#env.prompts, 0)
			helpers.assert_eq(env.labels[1], "MLX port reset menu refresh")
			helpers.assert_true(env.logged("info MLX server port reset to default 8081."))
		end)
	end)

	helpers.it("reports a refused write or redraw", function()
		port({ set_result = function() return false end }, function(env)
			helpers.assert_eq(env.manager.reset_mlx_port(), false)
			helpers.assert_eq(#env.events, 0)
		end)
		port({}, function(env)
			env.behaviour.menu = function() return false end
			helpers.assert_eq(env.manager.reset_mlx_port(), false)
		end)
	end)
end)

local CHORDS = { { "shift" }, { "cmd" }, { "alt" }, { "ctrl" }, { "shift", "cmd" }, { "shift", "alt" } }

local function titles()
	local KeyNames = require("platform.input.keycodes.key_names")
	local out = {}
	for i, chord in ipairs(CHORDS) do out[i] = KeyNames.modifiers_heading(chord, "macos", function(k) return k end) end
	return out
end

--- Runs one picker build over a recording transaction owner.
local function picker(method, options, body)
	H.run(options, function(env)
		local requests = {}
		env.manager.apply_setting_transaction = function(o) requests[#requests + 1] = o; return "done" end
		body(env, env.manager[method](), requests, titles())
	end)
end

local function checked_indexes(rows)
	local out = {}
	for i, row in ipairs(rows) do if row.checked ~= nil then out[#out + 1] = i .. "=" .. tostring(row.checked) end end
	return table.concat(out, ",")
end

helpers.describe("modifier pickers", function()
	for _, case in ipairs({
		{ "build_nav_modifier_menu", "llm_nav_modifiers", "set_llm_nav_modifiers" },
		{ "build_val_modifier_menu", "llm_val_modifiers", "set_llm_val_modifiers" },
	}) do
		local method, key, setter = case[1], case[2], case[3]
		helpers.it(method .. " offers the disabled, none and six chord rows that publish their sets", function()
			picker(method, { storage = { [key] = { "shift", "alt" } } }, function(env, rows, requests, expected)
				helpers.assert_eq(#rows, 8)
				helpers.assert_eq(rows[1].title, "menu.settings.disabled")
				helpers.assert_eq(rows[2].title, "menu.settings.no_modifier")
				for i = 1, 6 do helpers.assert_eq(rows[i + 2].title, expected[i]) end
				helpers.assert_eq(checked_indexes(rows), "8=true")
				for i, row in ipairs(rows) do
					helpers.assert_true(row.disabled ~= true, "row " .. i)
					helpers.assert_eq(row.fn(), "done")
				end
				local values = { "none", "" }
				for _, chord in ipairs(CHORDS) do values[#values + 1] = table.concat(chord, "+") end
				for i, request in ipairs(requests) do
					helpers.assert_eq(table.concat(request.value, "+"), values[i])
					helpers.assert_eq(request.key, key)
					helpers.assert_eq(request.runtime_fn, setter)
					helpers.assert_eq(request.publish_setting, true)
				end
				helpers.assert_eq(#requests, 8)
				helpers.assert_eq(#env.logs, 0, "a valid array is not diagnosed")
			end)
		end)

		helpers.it(method .. " checks the disabled or the no-modifier row for those sets", function()
			picker(method, { storage = { [key] = { "none" } } }, function(_, rows)
				helpers.assert_eq(checked_indexes(rows), "1=true")
			end)
			picker(method, { storage = { [key] = {} } }, function(_, rows)
				helpers.assert_eq(checked_indexes(rows), "2=true")
			end)
		end)
	end

	helpers.it("uses each menu's own shared default when nothing is stored, silently", function()
		picker("build_nav_modifier_menu", {}, function(env, rows)
			helpers.assert_eq(checked_indexes(rows), "5=true")
			helpers.assert_eq(#env.logs, 0)
		end)
		picker("build_val_modifier_menu", {}, function(env, rows)
			helpers.assert_eq(checked_indexes(rows), "2=true")
			helpers.assert_eq(#env.logs, 0)
		end)
	end)

	helpers.it("diagnoses a corrupt stored value and uses the default", function()
		for name, stored in pairs({
			text = "cmd", number_value = { "cmd", 2 }, named = { a = "cmd" }, sparse = { [1] = "cmd", [3] = "alt" },
			fraction = { [1.5] = "cmd" }, zero = { [0] = "cmd" }, mixed = { "cmd", extra = "alt" },
		}) do
			picker("build_nav_modifier_menu", { storage = { llm_nav_modifiers = stored } }, function(env, rows)
				helpers.assert_eq(checked_indexes(rows), "5=true", name)
				helpers.assert_true(env.logged("warn Invalid modifier array for 'llm_nav_modifiers'; using the menu default."), name)
			end)
		end
	end)

	helpers.it("greys the fixed rows and drops the chord actions while paused", function()
		picker("build_val_modifier_menu",
			{ deps = { script_control = { is_paused = function() return true end } } }, function(env, rows)
			helpers.assert_eq(rows[1].disabled, true)
			helpers.assert_eq(rows[2].disabled, true)
			for i = 3, 8 do helpers.assert_eq(rows[i].fn, nil, "chord row " .. i .. " is inert") end
			helpers.assert_eq(env.labels[1], "Modifier menu pause-state read")
		end)
	end)
end)

helpers.describe("modifier pickers, part 2", function()
	helpers.it("publishes nothing without the declared frame, and drops false checks", function()
		H.run({ manifest_menu = { template_rows = function() return nil end } }, function(env)
			local rows = env.manager.build_nav_modifier_menu()
			helpers.assert_eq(next(rows), nil)
		end)
		local frames = {}
		H.run({ manifest_menu = {
			template_rows = function(name) frames[#frames + 1] = name; return { "row" } end,
			render_rows = function(_, name) frames[#frames + 1] = name; return { { checked = false }, { checked = true } } end,
		} }, function(env)
			local rows = env.manager.build_nav_modifier_menu()
			helpers.assert_eq(rows[1].checked, nil)
			helpers.assert_eq(rows[2].checked, true)
			helpers.assert_eq(table.concat(frames, ","), "llm_modifier_picker_frame,llm_modifier_picker_frame")
		end)
	end)
end)

helpers.describe("modifier array edges and reset settlement", function()
	helpers.it("refuses a non-integer or non-positive index even when the count matches the length", function()
		for _, extra in ipairs({ 1.5, 0, -1 }) do
			-- The hole is cut after the odd key lands, so the border stays at 3.
			local stored = { "cmd", "ctrl", "shift" }
			stored[extra] = "alt"
			stored[2] = nil
			helpers.assert_eq(#stored, 3)
			picker("build_nav_modifier_menu", { storage = { llm_nav_modifiers = stored } }, function(env, rows)
				helpers.assert_eq(checked_indexes(rows), "5=true", tostring(extra))
				helpers.assert_eq(#env.logs, 1)
			end)
		end
		picker("build_nav_modifier_menu", { storage = { llm_nav_modifiers = { "cmd", nil, "shift" } } }, function(env)
			helpers.assert_eq(#env.logs, 1)
		end)
	end)

	helpers.it("keeps a refused reset write refused on a repeated commit", function()
		port({ set_result = function() return false end }, function(env)
			local commit
			env.manager.reset_mlx_port(function(_, c) commit = c; return true end)
			helpers.assert_eq(commit(), false)
			helpers.assert_eq(commit(), false)
		end)
	end)
end)
