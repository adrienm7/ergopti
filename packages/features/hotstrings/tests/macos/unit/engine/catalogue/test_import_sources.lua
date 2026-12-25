--- tests/unit/hotstrings/engine/catalogue/test_import_sources.lua

--- The shared detection of installed import sources on this driver, and the
--- driver's own ports: the payload of its pages names what a real folder holds.
local helpers = require("tests.helpers")

helpers.describe("hotstrings.engine.catalogue.import_sources", function()
	require("tests.lua.hotstrings.editor.import_detection_contract")(helpers, "macos")

	helpers.it("(import-detection) tests existence and lists names, never opening a file of the user's", function()
		local home = "/Users/ana"
		local autocorrect = home .. "/Library/Application Support/LibreOffice/4/user/autocorr"
		local present = { [home .. "/.config/karabiner/karabiner.json"] = true, [autocorrect] = true }
		local listed, read = {}, {}
		local original = os.getenv
		helpers.with_stub_scope({
			"hs", "core.fs.adapters.file_system", "core.fs.engine.dir", "hotstrings.engine.catalogue.import_sources",
		}, function()
			package.loaded["core.fs.adapters.file_system"] = {
				exists = function(path) return present[path] == true end,
				read = function(path)
					read[#read + 1] = path
					local handle = assert(io.open(path, "rb"))
					local text = handle:read("*a")
					handle:close()
					return text
				end,
			}
			-- The real wrapper over a faithful hs.fs.dir, which hands its iterator a state.
			helpers.load_with_stubs("core.fs.engine.dir", { fs = { dir = function(path)
				listed[#listed + 1] = path
				local names, state, index = { ".", "..", "acor_fr-FR.dat" }, {}, 0
				return function(received)
					assert(received == state, "hs.fs.dir needs its own state")
					index = index + 1
					return names[index]
				end, state
			end } })
			os.getenv = function(name) return name == "HOME" and home or nil end
			local ok, found = pcall(function() return require("hotstrings.engine.catalogue.import_sources").detected() end)
			os.getenv = original
			if not ok then error(found, 0) end
			helpers.assert_eq(found, {
				{ id = "autocorrect", path = autocorrect },
				{ id = "karabiner", path = home .. "/.config/karabiner/karabiner.json" },
			})
			helpers.assert_eq(listed, { autocorrect })
			helpers.assert_eq(#read, 1, "only the shipped catalogue is read")
			assert(read[1]:find("hotstrings/data/import_sources.json", 1, true), "only the shipped catalogue is read")
		end)
	end)

	helpers.it("(import-detection) reaches the editor's page, which the import row opens on its dialog", function()
		require("tests.support.hotstrings.editor_fixture").with_editor(function(editor, state)
			helpers.assert_true(editor.open("import"))
			state.callbacks[#state.callbacks]({ body = { action = "ready" } })
			helpers.assert_eq(state.encoded.open_mode, "import")
			helpers.assert_eq(state.encoded.import_detected[1].id, "espanso")
		end)
	end)
end)
