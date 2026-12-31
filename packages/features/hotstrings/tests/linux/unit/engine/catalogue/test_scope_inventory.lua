--- tests/unit/hotstrings/engine/catalogue/test_scope_inventory.lua

--- ==============================================================================
--- MODULE: Hotstrings Scope Inventory and Planning (Linux)
--- DESCRIPTION:
--- What the scope owns and plans from the loaded catalogue: the identities it
--- writes, the order and the delay base of the override rows, and the sources it
--- refuses to plan from.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.scope_world")
local Codec = require("core.text.engine.toml_codec")

local BASE_KEY = require("settings.engine.keys").KEY.HOTSTRINGS_EXPANSION_DELAY

--- One bundled section per group, each with a manifest recommendation.
local RECOMMENDED = {
	autocorrection = "brands_consumer", distances_reduction = "qu", french_autocorrection = "circumflex",
	french_distancesreduction = "suffixes_a", french_magickey = "abbreviations_everyday",
	magic_key = "text_expansion_brands", rolls = "hc", sfbs_reduction = "comma",
}

local function recommended_catalogue(w)
	w.categories, w.bundled = {}, {}
	for id, section in pairs(RECOMMENDED) do
		w.categories[id], w.bundled[id] = { sections = { [section] = {} } }, true
	end
end

local function raises(options_of, message)
	local ok, raised = pcall(options_of)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(raised):find(message, 1, true) ~= nil, tostring(raised))
end

local function committed(scope, mode)
	local ok, detail = scope.apply(mode)
	helpers.assert_eq(ok, true, tostring(detail))
end

local function refused(scope, mode, fragment)
	local ok, detail = scope.apply(mode)
	helpers.assert_eq(ok, false)
	helpers.assert_true(tostring(detail):find(fragment, 1, true) ~= nil, tostring(detail))
	return detail
end

helpers.describe("hotstrings scope: owners", function()
	helpers.it("requires its path and backup suffix", function()
		World.run(function(w)
			local message = "hotstrings scope requires its path and backup suffix"
			for _, options in ipairs({ { path = "/nowhere" }, { backup_suffix = ".bak" }, {} }) do
				raises(function() w.Scope.new(options) end, message)
			end
			raises(function() w.Scope.new(nil) end, message)
		end)
	end)

	for _, missing in ipairs({ "config", "preferences", "repeat_key", "word_reset", "magic_key",
		"preview_settings", "terminators" }) do
		helpers.it("refuses to build without the " .. missing .. " owner", function()
			World.run(function(w)
				raises(function() w.new({ [missing] = false }) end, "hotstrings scope owners are incomplete")
			end)
		end)
	end
end)

helpers.describe("hotstrings scope: catalogue identities", function()
	helpers.it("enables every addressable identity and none that no canonical path can name", function()
		World.run(function(w)
			w.categories = {
				rolls = { sections = { hc = {}, ["dot.ted"] = {}, [".lead"] = {} } },
				mutated = { sections = { mutated = {} } },
				["a.b"] = { sections = {} },
				[".hidden"] = { sections = {} },
			}
			committed(w.new(), "recommended")
			local hotstrings = Codec.decode(w.disk[w.config_path]).hotstrings
			helpers.assert_eq(hotstrings.groups.rolls, true)
			helpers.assert_eq(hotstrings.groups.mutated, true)
			helpers.assert_eq(hotstrings.modules.mutated.mutated, true)
			helpers.assert_nil(hotstrings.groups.a, "a dotted category is not split into tables")
			helpers.assert_nil(hotstrings.groups["a.b"])
			helpers.assert_nil(hotstrings.groups[""])
			helpers.assert_nil(hotstrings.groups[".hidden"])
			helpers.assert_eq(hotstrings.modules.rolls.hc, true)
			helpers.assert_nil(hotstrings.modules.rolls.dot, "a dotted section is not split into tables")
			helpers.assert_nil(hotstrings.modules.rolls["dot.ted"])
			helpers.assert_nil(hotstrings.modules.rolls[""])
		end)
	end)
end)

helpers.describe("hotstrings scope: configuration source", function()
	helpers.it("names the reason an unreadable configuration gives", function()
		World.run(function(w)
			w.read_error = "disk on fire"
			refused(w.new(), "clear", "hotstring configuration is unreadable: disk on fire")
		end)
	end)

	helpers.it("refuses a malformed configuration and leaves it as it was", function()
		World.run(function(w)
			w.disk[w.config_path] = "[[[ not toml"
			refused(w.new(), "clear", "hotstring configuration is malformed")
			helpers.assert_eq(w.disk[w.config_path], "[[[ not toml")
		end)
	end)

	helpers.it("treats an absent configuration as an empty one", function()
		World.run(function(w)
			committed(w.new(), "recommended")
			local bytes = w.disk[w.config_path]
			helpers.assert_eq(Codec.decode(bytes).hotstrings.groups.rolls, true)
			helpers.assert_nil(bytes:find("mutated", 1, true))
			local _, args = World.called(w, "Terminators.builtin_state_leaves")
			helpers.assert_eq(type(args[1]), "table", "the delimiters read an empty document")
		end)
	end)

	helpers.it("names the override file in its planning refusal", function()
		World.run(function(w)
			World.write(w.override_path, "[[[ not toml")
			local detail = refused(w.new(), "clear", "override file: ")
			helpers.assert_eq(detail:sub(1, 15), "override file: ")
			helpers.assert_true(#detail > 15 and detail ~= "override file: nil", detail)
			helpers.assert_nil(w.disk[w.config_path])
		end)
	end)
end)

helpers.describe("hotstrings scope: override rows", function()
	helpers.it("names the first category by id when the runtime inherits no delay", function()
		World.run(function(w)
			recommended_catalogue(w)
			w.inherited = false
			refused(w.new(), "recommended", "runtime inheritance is unavailable for autocorrection.brands_consumer")
		end)
	end)

	helpers.it("names the first by id of the categories without a delay", function()
		-- A table hands its keys in an order each process draws, and a wrong sort of
		-- four swaps the last two for half of the orders: every choice of four is tried.
		World.run(function(w)
			local ids = {}
			for id in pairs(RECOMMENDED) do ids[#ids + 1] = id end
			table.sort(ids)
			local function check(chosen)
				w.categories, w.bundled = {}, {}
				for _, id in ipairs(chosen) do
					w.categories[id], w.bundled[id] = { sections = { [RECOMMENDED[id]] = {} } }, true
				end
				w.on["Config.inherited_delay"] = function(id)
					w.inherited = id ~= chosen[3] and id ~= chosen[4] and 9
				end
				refused(w.new(), "recommended", "runtime inheritance is unavailable for "
					.. chosen[3] .. "." .. RECOMMENDED[chosen[3]])
			end
			for a = 1, #ids - 3 do
				for b = a + 1, #ids - 2 do
					for c = b + 1, #ids - 1 do
						for d = c + 1, #ids do check({ ids[a], ids[b], ids[c], ids[d] }) end
					end
				end
			end
		end)
	end)

	helpers.it("writes the recommended sections in the order of their category ids", function()
		World.run(function(w)
			recommended_catalogue(w)
			committed(w.new(), "recommended")
			local bytes, ids = World.read(w.override_path), {}
			for id in pairs(RECOMMENDED) do ids[#ids + 1] = id end
			table.sort(ids)
			local previous = 0
			for _, id in ipairs(ids) do
				local at = bytes:find("[" .. id .. "." .. RECOMMENDED[id] .. "]", 1, true)
				helpers.assert_true(at ~= nil and at > previous, "out of order: " .. id .. "\n" .. bytes)
				previous = at
			end
		end)
	end)

	helpers.it("measures a restored delay against the recommended base delay", function()
		local name = "menu.engine.manifest_reader"
		local real = require(name)
		-- The manifest declares both bases; they are told apart here.
		package.loaded[name] = setmetatable({
			recommended_for = function(path)
				if path == BASE_KEY then return 0.25 end
				return real.recommended_for(path)
			end,
		}, { __index = real })
		local ok, err = pcall(World.run, function(w)
			committed(w.new(), "recommended")
			local _, args = World.called(w, "Config.inherited_delay")
			helpers.assert_eq(args[3], 0.25)
			local written = Codec.decode(World.read(w.override_path))
			local recommended = real.recommended_for("hotstrings.rolls.hc.time_activation_seconds")
			helpers.assert_eq(written.rolls.hc.delay_offset,
				require("hotstrings.engine.delay_resolver").offset_for(recommended, 0.25))
		end)
		package.loaded[name] = real
		if not ok then error(err, 0) end
	end)
end)
