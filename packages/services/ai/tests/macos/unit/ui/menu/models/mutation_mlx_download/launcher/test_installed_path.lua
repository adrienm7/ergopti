--- tests/unit/ai/ui/menu/models/mutation_mlx_download/launcher/test_installed_path.lua

--- ==============================================================================
--- MODULE: MLX Download Installed Path
--- DESCRIPTION:
--- Loads the downloader from unusual folders. The Python script must import the
--- native transport from beside the module, whatever the folder name holds, and
--- a folder it cannot write as text refuses the download before any file.
--- ==============================================================================

local helpers = require("tests.helpers")
local world_support = require("tests.support.ai.models_mutation.downloads.mlx_download_world")
local run = world_support.run
local eq = helpers.assert_eq

--- Downloads from one installed path and returns the folder the script imports.
--- @param path string
--- @return string|nil folder Python literal, or nil when the download was refused.
--- @return table journal
local function imported_folder(path)
	local folder, journal
	run({ installed_path = path }, function(world)
		eq(world.pull() == true, world.files[world_support.PY] ~= nil)
		journal = world.take()
		folder = (world.files[world_support.PY] or ""):match("sys%.path%.insert%(0, ([^\n]*)%)\n")
	end)
	return folder, journal
end

helpers.describe("MLX download installed path", function()
	helpers.it("imports the transport from the folder it is installed in", function()
		for path, folder in pairs({
			["/opt/driver/ai/ui/menu/models/manager.lua"] = '"/opt/driver/core/network/adapters"',
			["/a b/@ü~/ai/ui/menu/models/m~x.lua"] = '"/a b/@ü~/core/network/adapters"',
			['/say "hi"\\now/ai/ui/menu/models/m.lua'] = '"/say \\"hi\\"\\\\now/core/network/adapters"',
			["/ai/ui/menu/models/ai/ui/menu/models/m.lua"] = '"/ai/ui/menu/models/core/network/adapters"',
			["/ai/ui/menu/models/m.lua"] = '"/core/network/adapters"',
		}) do
			eq((imported_folder(path)), folder, path)
		end
	end)

	helpers.it("refuses a folder that is no text, or not the driver's layout", function()
		for _, path in ipairs({
			"/opt/\255\254/ai/ui/menu/models/m.lua",
			"/opt/ai~ui/menu/models/m.lua", "/opt/ai/ui~menu/models/m.lua", "/opt/ai/ui/menu~models/m.lua",
			"/opt/ai/ui/menu/models~m.lua", "/opt~ai/ui/menu/models/m.lua", "/opt/ai/ui/menu/models/sub/m.lua",
			"/opt/ai/ui/menu/models/", "manager.lua",
		}) do
			local folder, journal = imported_folder(path)
			eq(folder, nil, path)
			eq(table.concat(journal, "\n"), "log error: The MLX model download cannot start: "
				.. "MLX native network directory quotation refused.\nicon reset\ncancelled network_policy_missing", path)
		end
	end)
end)
