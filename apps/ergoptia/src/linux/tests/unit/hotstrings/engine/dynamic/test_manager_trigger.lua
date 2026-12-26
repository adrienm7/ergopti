--- tests/unit/hotstrings/engine/dynamic/test_manager_trigger.lua

--- ==============================================================================
--- MODULE: Dynamic Expansion On The Magic Key (Linux)
--- DESCRIPTION:
--- What typing the magic key erases and types for a registered rule, when it
--- refuses (delay, destination, output, application), what it logs, and who
--- gets the text no built-in rule owns.
--- ==============================================================================

local helpers = require("tests.helpers")
local Seams = require("tests.support.hotstrings.seams")
local World = require("tests.support.hotstrings.dynamic_manager_world")
local Codec = require("core.text.engine.toml_codec")
local LanguageSettings = require("hotstrings.engine.catalogue.language_settings")

--- Types the magic key after `buffer`.
--- @return boolean|nil fired
--- @return table|nil event
--- @return table lines Logged lines.
local function trigger(manager, world, buffer, options)
	options = options or {}
	local fired, event
	local lines = Seams.logs(function()
		local publication = World.destination()
		if options.publication ~= nil then publication = options.publication or nil end
		world.publication = publication
		fired, event = manager.on_trigger(buffer, options.key or "*", options.at_start ~= false, publication,
			World.in_time(world))
	end)
	return fired, event, lines
end

--- Destinations that no expansion may trust.
local function bad_destinations()
	local yes = function() return true end
	return { false, "x", setmetatable({ current = yes, cached = yes }, {}), { current = yes }, { cached = yes },
		{ current = true, cached = yes }, { current = yes, cached = true } }
end

helpers.describe("dynamic expansion on the magic key", function()
	helpers.it("types an @-tag over the tag and the key, privately", function()
		World.ready({}, function(manager, world)
			local fired, event, lines = trigger(manager, world, "see @p*")
			helpers.assert_eq(fired, true)
			helpers.assert_eq(event, { trigger = "@p*", replacement = "Ada", h_type = "dynamic",
				backspace_count = 3, is_private = true })
			helpers.assert_eq(#world.injected, 1)
			helpers.assert_eq({ world.injected[1][1], world.injected[1][2], world.injected[1][3], world.injected[1][4] },
				{ "inject", 3, "Ada", true })
			helpers.assert_eq(world.injected[1][5], nil)
			helpers.assert_true(world.injected[1][6] == world.publication)
			helpers.assert_eq(world.delays, { { "dynamichotstrings", "personal_info", 3 } })
			helpers.assert_eq(Seams.level(lines, "info"), { "Dynamic expansion: '@p' → 3 char(s) (content withheld)." })
		end)
	end)

	helpers.it("types a date, which is no secret, under its own family", function()
		World.ready({}, function(manager, world)
			local fired, event = trigger(manager, world, "td*")
			helpers.assert_eq(fired, true)
			helpers.assert_eq(event.replacement, os.date("%Y_%m_%d"))
			helpers.assert_eq({ event.backspace_count, event.is_private, world.injected[1][4] }, { 3, false, false })
			helpers.assert_eq(world.delays[1], { "dynamichotstrings", "date", 3 })
		end)
	end)

	helpers.it("counts characters, not bytes, under a multibyte magic key", function()
		World.with({}, function(manager, world)
			World.write(world.path, '[info]\ncity = "é"\n[letters]\n"é" = "city"\n')
			assert(manager.init({ trigger_char = "★", personal_info_path = world.path }))
			local fired, event = trigger(manager, world, "@é★", { key = "★" })
			helpers.assert_eq(fired, true)
			helpers.assert_eq(event.backspace_count, 3)
		end)
	end)

	helpers.it("needs the delay admission of the daemon", function()
		World.ready({}, function(manager)
			local fired
			local lines = Seams.logs(function() fired = manager.on_trigger("td*", "*", true, World.destination()) end)
			helpers.assert_eq(fired, false)
			helpers.assert_eq(Seams.level(lines, "error"),
				{ "Dynamic expansion refused: no expansion-delay admission (content withheld)." })
		end)
	end)

	helpers.it("waits for the magic key itself, at the end of a buffer that holds more", function()
		World.ready({ user_accepts = true, user_enabled = true, user_count = 1 }, function(manager, world)
			for _, case in ipairs({ { "tdx", "x" }, { "td*", "x" }, { "tdx", "*" }, { "*", "*" }, { "", "*" } }) do
				helpers.assert_eq((trigger(manager, world, case[1], { key = case[2] })), false, case[1] .. case[2])
			end
			helpers.assert_eq((trigger(manager, world, nil)), false)
			helpers.assert_eq(World.user_calls(world, "request"), {})
			helpers.assert_eq(world.injected, {})
		end)
	end)

	helpers.it("does nothing while the module is off", function()
		World.ready({ prefs = { [World.MASTER] = false }, user_accepts = true }, function(manager, world)
			helpers.assert_eq((trigger(manager, world, "td*")), false)
			helpers.assert_eq(World.user_calls(world, "request"), {})
		end)
	end)

	helpers.it("expands a date only at the start of a word", function()
		World.ready({}, function(manager, world)
			helpers.assert_eq((trigger(manager, world, "td*", { at_start = false })), false)
			helpers.assert_eq((trigger(manager, world, "xtd*")), false)
			helpers.assert_eq((trigger(manager, world, " td*", { at_start = false })), true)
		end)
	end)
end)

helpers.describe("dynamic expansion refusals", function()
	helpers.it("leaves a late magic key alone, without trying the user's rules", function()
		World.ready({ user_accepts = true }, function(manager, world)
			world.late = true
			local fired, event, lines = trigger(manager, world, "td*")
			helpers.assert_eq({ fired, event }, { false })
			helpers.assert_eq(Seams.level(lines, "debug")[#Seams.level(lines, "debug")],
				"Dynamic rule 'td' expired before the magic key (family=date, content withheld).")
			helpers.assert_eq(World.user_calls(world, "request"), {})
			helpers.assert_eq(world.injected, {})
		end)
	end)

	helpers.it("types nothing without a destination it can check", function()
		World.ready({}, function(manager, world)
			for index, destination in ipairs(bad_destinations()) do
				local fired, _, lines = trigger(manager, world, "td*", { publication = destination })
				helpers.assert_eq(fired, false, "case " .. index)
				helpers.assert_eq(Seams.level(lines, "warn"),
					{ "Dynamic single-field expansion refused: no retained text destination." }, "case " .. index)
			end
			helpers.assert_eq(world.injected, {})
		end)
	end)

	helpers.it("reports an output that did not commit, by length only", function()
		World.ready({}, function(manager, world)
			for _, delivery in ipairs({ { ok = false }, { ok = "yes" }, false, "done" }) do
				world.delivery = delivery
				local fired, event, lines = trigger(manager, world, "@p*")
				helpers.assert_eq({ fired, event }, { false })
				helpers.assert_eq(Seams.level(lines, "error"), {
					"Dynamic expansion output did not commit for '@p' (family=personal_info, 3-char content withheld)." })
			end
		end)
	end)

	helpers.it("says it dropped an expansion with no injector to type it", function()
		for _, double in ipairs({ false, {} }) do
			World.ready({ modules = { ["hotstrings.engine.injector"] = double } }, function(manager, world)
				local fired, _, lines = trigger(manager, world, "@p*")
				helpers.assert_eq(fired, false)
				helpers.assert_eq(Seams.level(lines, "warn"), {
					"Injector not available — expansion '@p' dropped (family=personal_info, 3-char content withheld)." })
			end)
		end
	end)

	helpers.it("refuses a stored value that is not valid text", function()
		World.with({}, function(manager, world)
			World.write(world.path, "x = 1\n")
			local decode = Codec.decode
			Codec.decode = function() return { info = { city = "\255\254" }, letters = { ["1"] = "city" } } end
			local ok, failure = pcall(manager.init, { trigger_char = "*", personal_info_path = world.path })
			Codec.decode = decode
			helpers.assert_true(ok, tostring(failure))
			local fired, _, lines = trigger(manager, world, "@1*")
			helpers.assert_eq(fired, false)
			helpers.assert_eq(Seams.level(lines, "error"), {
				"Dynamic rule output is invalid UTF-8 (2-byte resolved content withheld); expansion refused." })
			helpers.assert_eq(world.injected, {})
		end)
	end)
end)

helpers.describe("dynamic ownership, claims and preview", function()
	helpers.it("types only the user's own data where only their hotstrings run", function()
		World.ready({}, function(manager, world)
			local personal_only = LanguageSettings.personal_only
			LanguageSettings.personal_only = function() return true end
			local ok, failure = pcall(function()
				helpers.assert_eq((trigger(manager, world, "td*")), false)
				helpers.assert_eq(manager.claims("td*", true), false)
				helpers.assert_eq((trigger(manager, world, "@p*")), true)
				helpers.assert_eq(manager.claims("@p*", true), true)
			end)
			LanguageSettings.personal_only = personal_only
			if not ok then error(failure, 0) end
			helpers.assert_eq(#world.injected, 1)
		end)
	end)

	helpers.it("hands what no rule owns to the user's own rules", function()
		World.ready({}, function(manager, world)
			helpers.assert_eq({ trigger(manager, world, "zz*") }, { false, nil, {} })
			world.user_accepts = true
			local fired, event = trigger(manager, world, "zz*")
			helpers.assert_eq({ fired, event }, { true, { pending_user = true } })
			helpers.assert_eq(World.user_calls(world, "request"), { { "zz" }, { "zz" } })
		end)
	end)

	helpers.it("claims the magic key exactly when a rule owns the buffer", function()
		World.ready({}, function(manager)
			helpers.assert_eq(manager.claims("td*", true), true)
			helpers.assert_eq(manager.claims("td*", false), false)
			helpers.assert_eq(manager.claims("tdx", true), false)
			helpers.assert_eq(manager.claims("zz*", true), false)
			helpers.assert_eq(manager.claims("*", true), false)
			helpers.assert_eq(manager.claims(nil, true), false)
			helpers.assert_eq(manager.claims(7, true), false)
			manager.set_enabled(false)
			helpers.assert_eq(manager.claims("td*", true), false)
		end)
	end)

	helpers.it("previews the text the magic key would type", function()
		World.ready({}, function(manager)
			helpers.assert_eq(manager.preview("@P*", true), "ADA")
			helpers.assert_eq(manager.preview("td*", false), nil)
			helpers.assert_eq(manager.preview("td*", true), os.date("%Y_%m_%d"))
			helpers.assert_eq(manager.preview("tdx", true), nil)
			helpers.assert_eq(manager.preview("", true), nil)
			helpers.assert_eq(manager.preview(nil, true), nil)
			manager.set_enabled(false)
			helpers.assert_eq(manager.preview("td*", true), nil)
		end)
	end)

	helpers.it("has no preview without the shared rule engine", function()
		World.ready({}, function(manager)
			Seams.with_modules({ ["hotstrings.engine.dynamic.core"] = false }, function()
				helpers.assert_eq(manager.preview("td*", true), nil)
			end)
		end)
	end)
end)
