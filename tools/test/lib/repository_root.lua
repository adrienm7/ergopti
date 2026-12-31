--- tools/test/lib/repository_root.lua
--- The checkout a Lua probe of the tools lies in: the first folder above it that
--- holds the paths manifest. A probe runs outside any driver, before package.path
--- can name a module, so it loads this file by its place beside it.
local folder = debug.getinfo(1, "S").source:sub(2)
while true do
	folder = assert(folder:match("^(.*)/[^/]*$"), "no paths manifest above this file")
	local manifest = io.open(folder .. "/manifest/paths.json", "r")
	if manifest then
		manifest:close()
		return folder
	end
end
