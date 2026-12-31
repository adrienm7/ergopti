--- common/tests/lua/core_text/text_modules/repo_paths_tree_contract.lua

--- ==============================================================================
--- MODULE: Repository Paths Tree Contract
--- DESCRIPTION:
--- Pins the generated core/text/_generated/repo_paths.lua to the two manifests its
--- consumers name folders and products by, and the refusals of
--- core/text/engine/repo_root.lua that repo_root_contract.lua leaves open: a
--- layout whose trees are not siblings, and the exact paths and messages.
--- ==============================================================================

local M = {}

local ROOT_MODULE = "core.text.engine.repo_root"
local PATHS_MODULE = "core.text._generated.repo_paths"

local TREES = { "ergoptia.windows", "ergoptia.macos", "ergoptia.linux" }
local LINUX_TREE = "ergoptia.linux"

--- Loads a private repo_root over the given path ids, then restores the cache.
--- @param ids table Path ids the module sees.
--- @return boolean ok
--- @return any module_or_failure
local function load_root(ids)
	local saved_root, saved_paths = package.loaded[ROOT_MODULE], package.loaded[PATHS_MODULE]
	package.loaded[ROOT_MODULE], package.loaded[PATHS_MODULE] = nil, { ids = ids }
	local ok, result = pcall(require, ROOT_MODULE)
	package.loaded[ROOT_MODULE], package.loaded[PATHS_MODULE] = saved_root, saved_paths
	return ok, result
end

--- A layout whose four trees are siblings below parent.
--- @param parent string Folder holding the trees, with its trailing slash.
--- @return table ids
local function siblings(parent)
	local ids = { ["ergoptia.shared"] = parent .. "common" }
	for _, tree in ipairs(TREES) do ids[tree] = parent .. tree:match("%.(%a+)$") end
	return ids
end

--- Asserts the exact refusal of a call.
--- @param helpers table Driver test API.
--- @param call function
--- @param message string Text the failure ends with.
local function refused(helpers, call, message)
	local ok, failure = pcall(call)
	helpers.assert_eq(ok, false, message)
	helpers.assert_eq(tostring(failure):sub(-#message), message)
end

--- Registers the generated table against its manifests.
--- @param helpers table Driver test API.
local function register_data(helpers)
	local RepoRoot = require(ROOT_MODULE)
	local RepoPaths = require(PATHS_MODULE)
	local Json = require("core.text.engine.json")
	local driver = helpers.driver_root():gsub("[/\\]$", "")

	--- Decodes a manifest of the checkout.
	--- @param relative string Repository-relative path.
	--- @return table manifest
	local function manifest(relative)
		local file = assert(io.open(driver .. "/" .. RepoRoot.from_tree(relative), "rb"))
		local text = assert(file:read("*a"))
		assert(file:close())
		return assert(Json.decode(text))
	end

	helpers.describe("repository paths tree: generated data", function()
		helpers.it("(repo-paths-tree) every id names the folder the paths manifest defines", function()
			helpers.assert_eq(RepoPaths.manifest_rel, "manifest/paths.json")
			local source = manifest(RepoPaths.manifest_rel)
			local raw = {}
			for _, group in ipairs({ source.roots, source.anchors }) do
				for id, value in pairs(group) do raw[id] = value end
			end
			local function resolve(value)
				return (value:gsub("{([%w_.]+)}", function(id) return resolve(raw[id]) end))
			end
			local expected = {}
			for id, value in pairs(raw) do expected[id] = resolve(value) end
			helpers.assert_eq(RepoPaths.ids, expected)
		end)

		helpers.it("(repo-paths-tree) every product name is the current one of the products manifest", function()
			local source = manifest("manifest/products.json")
			local expected = { reverse_dns = source.reverse_dns.current }
			for id, product in pairs(source.products) do
				for field, value in pairs(product.current) do expected[id .. "." .. field] = value end
			end
			helpers.assert_eq(RepoPaths.products, expected)
		end)
	end)
end

--- Registers the layout refusals and the exact paths.
--- @param helpers table Driver test API.
local function register_root(helpers)
	local RepoRoot = require(ROOT_MODULE)

	helpers.describe("repository paths tree: paths from a tree", function()
		helpers.it("(repo-paths-tree) a tree outside the shared tree's folder is refused at load", function()
			for _, tree in ipairs(TREES) do
				local ids = siblings("a/src/")
				ids[tree] = "a/other/" .. tree
				local ok, failure = load_root(ids)
				helpers.assert_eq(ok, false, tree)
				helpers.assert_contains(tostring(failure), tree .. " is not beside the shared tree")
			end
			local ok, failure = load_root(siblings(""))
			helpers.assert_eq(ok, false, "trees without a parent folder")
			helpers.assert_contains(tostring(failure), "the shared tree has no parent folder")
		end)

		helpers.it("(repo-paths-tree) the way up has one step per folder of the shared tree", function()
			helpers.assert_eq(RepoRoot.UP, "../../../..")
			local ok, shallow = load_root(siblings("src/"))
			helpers.assert_eq(ok, true, tostring(shallow))
			helpers.assert_eq(shallow.UP, "../..")
			helpers.assert_eq(shallow.from_tree("x"), "../../x")
		end)

		helpers.it("(repo-paths-tree) paths from a tree are spelled exactly", function()
			helpers.assert_eq(RepoRoot.from_tree("a/b.txt"), "../../../../a/b.txt")
			helpers.assert_eq(RepoRoot.id_from_tree("tools"), "../../../../tools")
			helpers.assert_eq(RepoRoot.id_from_tree("tools", "control/x.sh"), "../../../../tools/control/x.sh")
			for _, value in ipairs({ "", 5, false, {} }) do
				refused(helpers, function() RepoRoot.from_tree(value) end, "a repository-relative path is required")
			end
			refused(helpers, function() RepoRoot.from_tree(nil) end, "a repository-relative path is required")
			refused(helpers, function() RepoRoot.id_from_tree("no.such.id") end, "unknown manifest path id: no.such.id")
			refused(helpers, function() RepoRoot.id_from_tree(nil) end, "unknown manifest path id: nil")
		end)

		helpers.it("(repo-paths-tree) the root above a folder keeps everything before the tree", function()
			local paths = require(PATHS_MODULE).ids
			local below, other = paths[LINUX_TREE], paths["ergoptia.macos"]
			helpers.assert_eq(RepoRoot.above("/a b/clone/" .. below .. "///", LINUX_TREE), "/a b/clone")
			helpers.assert_eq(RepoRoot.above("/" .. below, LINUX_TREE), "")
			for _, folder in ipairs({
				below,
				"/clonex" .. below,
				"/clone/" .. below .. "/tests",
				"/clone/" .. other,
			}) do
				refused(helpers, function() RepoRoot.above(folder, LINUX_TREE) end, folder .. " is not " .. LINUX_TREE)
			end
			refused(helpers, function() RepoRoot.above("/clone", "no.such.id") end, "unknown manifest path id: no.such.id")
		end)
	end)
end

--- Registers the cases in a driver suite.
--- @param helpers table Driver test API.
function M.register(helpers)
	register_data(helpers)
	register_root(helpers)
end

return M
