--- tests/unit/keyboard/engine/enable_transaction/test_keyboards_editor_facade.lua

--- ==============================================================================
--- MODULE: Keyboards Editor Through The Remap Facade
--- DESCRIPTION:
--- A change of one keyboard's keys goes through the facade's own transaction and
--- the real writer: the file keeps its other settings, and a refused change
--- writes nothing.
--- ==============================================================================

local helpers = require("tests.helpers")
package.loaded["tests.support.keyboard.engine.enable_transaction.bulk_owner_fixture"] = nil
local with_fixture = require("tests.support.keyboard.engine.enable_transaction.bulk_owner_fixture").with_fixture

local FILE = '[_meta]\nschema_version = 1\n\n[karabiner]\nintegration_enabled = true\n\n[tap_hold.keys.left_shift]\ntap_action = "copy"\n'

helpers.describe("the keyboards editor through the remap facade (keyboards-editor-facade)", function()
	helpers.it("saves an edit of one keyboard beside the general keys, and nothing when it is refused", function()
		local lfs = require("lfs")
		local directory = helpers.temp_dir() .. "/mac-keyboards-editor-" .. tostring(os.time())
		assert(lfs.mkdir(directory))
		local path = directory .. "/tap_hold.toml"
		local file = assert(io.open(path, "wb")); assert(file:write(FILE)); assert(file:close())
		local function content()
			local saved = assert(io.open(path, "rb")); local text = saved:read("*a"); saved:close()
			return text
		end
		local called, detail = xpcall(function()
			with_fixture(function(fixture)
				local remap = fixture.load_enabled_remap({ real_user_config_path = path, initially_enabled = false,
					real_user_config_writes = true })
				local paths = package.loaded["settings.engine.paths"]
				paths.get = function() return path end
				paths.get_config_dir = function() return directory end
				helpers.assert_eq(remap.edit_keyboards(function(document)
					document.keyboards = { built_in = { keys = { KeyA = { hold_layer = "nav" } } } }
				end), true)
				local saved = content()
				helpers.assert_true(saved:find("[keyboards.built_in.keys.KeyA]", 1, true) ~= nil, saved)
				helpers.assert_true(saved:find("[tap_hold.keys.left_shift]", 1, true) ~= nil, saved)
				helpers.assert_eq(remap.edit_keyboards(function() error("refused") end), false)
				helpers.assert_eq(content(), saved)
			end)
		end, debug.traceback)
		local guard = require("core.fs.adapters.write_lock_path").for_canonical(path, os.getenv("HOME"))
		if guard then os.remove(guard) end
		for entry in lfs.dir(directory) do if entry ~= "." and entry ~= ".." then os.remove(directory .. "/" .. entry) end end
		assert(lfs.rmdir(directory))
		if not called then error(detail, 0) end
	end)
end)
