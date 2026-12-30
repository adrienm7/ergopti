--- tests/unit/hotstrings/engine/catalogue/test_extension_folder_removed.lua

--- ==============================================================================
--- MODULE: A Personal File Beside A Removed Extension (Linux)
--- DESCRIPTION:
--- An extension supplies the category a personal file is named after, and that
--- personal file is a second name of another one, so it owns no switch. Once the
--- extension's folder is deleted by hand, without a reload, the switches of the
--- user's other files must still work: nothing about those files changed.
--- ==============================================================================

local helpers = require("tests.helpers")
local World = require("tests.support.hotstrings.config_a_world")
local PersonalFiles = require("hotstrings.engine.catalogue.personal_files")

local LOADER = "hotstrings.engine.loader"
local CONFIG = "hotstrings.engine.catalogue.config"
local MANIFEST = '[extension.hotstring_bindings.words]\ncategory = "foo"\nfeature_section = "hotstrings.foo"\n'
	.. 'source = "common"\n'

--- One section holding one rule.
local function rule(trigger)
	return '[[near]]\n"' .. trigger .. '" = { output = "b" }\n'
end

helpers.describe("the switch of a personal file after an extension's folder was deleted", function()
	helpers.it("still works, without a reload", function()
		World.run(function(w)
			package.loaded[LOADER], package.loaded[CONFIG] = nil, nil
			w.config = require(CONFIG)
			World.put(w, "config.toml", "[hotstrings.groups]\nmagickey = true\n")
			World.put(w, "ext/alpha/manifest.toml", MANIFEST)
			World.put(w, "ext/alpha/hotstrings/words.toml", rule("zzalpha"))
			local foo = World.put(w, "hotstrings/foo.toml", rule("zzfoo"))
			assert(require("luv").fs_link(foo, w.hot .. "/bar.toml"))
			World.put(w, "hotstrings/good.toml", rule("zzgood"))
			w.roots = { w.dir .. "/ext" }
			helpers.assert_true(w.config.init(w.engine, w.hot, w.on_change))
			helpers.assert_eq(select(2, w.config.load_all(nil, true)), true)

			for _, file in ipairs({ "hotstrings/words.toml", "manifest.toml", "hotstrings", "" }) do
				assert(os.remove(w.dir .. "/ext/alpha/" .. file))
			end
			local good = PersonalFiles.describe({ "good.toml" }).id
			local before = w.config.is_group_enabled(good)
			helpers.assert_eq(w.config.toggle_group(good), true, "the switch is saved")
			helpers.assert_eq(w.config.is_group_enabled(good), not before)
			helpers.assert_eq(World.logged(w, "error", "personal source binding is unavailable or stale"), 0)
		end)
	end)
end)
