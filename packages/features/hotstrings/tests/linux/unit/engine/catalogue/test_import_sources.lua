--- tests/unit/hotstrings/engine/catalogue/test_import_sources.lua

--- The shared detection of installed import sources on this driver, and the
--- driver's own ports: the payload of its pages names what a real folder holds.
local helpers = require("tests.helpers")

helpers.describe("hotstrings.engine.catalogue.import_sources", function()
	require("tests.lua.hotstrings.editor.import_detection_contract")(helpers, "linux")

	helpers.it("(import-detection) names a real folder and a pattern's folder, and opens no file", function()
		local quote = require("core.text.engine.utils_core").shell_quote
		local home = os.tmpname()
		os.remove(home)
		local autocorrect = home .. "/.config/libreoffice/4/user/autocorr"
		assert(os.execute("mkdir -p " .. quote(home .. "/.config/espanso/match") .. " " .. quote(autocorrect)))
		-- Unreadable on purpose: an existence check never needs its content.
		assert(os.execute("touch " .. quote(autocorrect .. "/acor_fr-FR.dat")
			.. " && chmod 000 " .. quote(autocorrect .. "/acor_fr-FR.dat")))
		local original = os.getenv
		os.getenv = function(name)
			if name == "HOME" then return home end
			if name == "XDG_CONFIG_HOME" then return nil end
			return original(name)
		end
		local ok, found = pcall(helpers.load_module("hotstrings.engine.catalogue.import_sources").detected)
		os.getenv = original
		os.execute("rm -rf " .. quote(home))
		if not ok then error(found, 0) end
		local by_id = {}
		for _, entry in ipairs(found) do by_id[entry.id] = entry.path end
		helpers.assert_eq(by_id.espanso, home .. "/.config/espanso/match")
		helpers.assert_eq(by_id.autocorrect, autocorrect)
		helpers.assert_eq(by_id.kanata, nil)
	end)
end)
