--- _shared/tests/lua/layouts/manager/manager_bridge_catalogue_contract.lua

--- ==============================================================================
--- MODULE: Layout Manager Catalogue Contract
--- DESCRIPTION:
--- The catalogue half of layouts/engine/manager_bridge.lua: the state the page
--- renders, the messages it may send about a layout, and what the host reloads
--- once an operation ends.
---
--- FEATURES & RATIONALE:
--- 1. Every operation is followed step by step: asked, state pushed while it
---    runs, then the reload and the result. A missing step leaves a row busy or
---    an emulation on the old file.
--- ==============================================================================

local M = {}

local World = require("tests.lua.layouts.manager.manager_bridge_world")

local function Bridge() return require("layouts.engine.manager_bridge") end

--- Registers the page state and the two public predicates.
--- @param helpers table The driver's test helpers.
local function register_state(helpers)
	helpers.describe("layout manager page state (shared contract)", function()
		helpers.it("gives the page every field of the snapshot and the last result", function()
			local snapshot = { platform = "macos", index = { layouts = {} }, source = "cache", error = "offline",
				installed = { a = {} }, provided = { "b" }, builtin = { "c" }, active = "a", busy = "install",
				record_error = "corrupt", capabilities = { add_source = { scope = "none" } } }
			helpers.assert_eq(Bridge().page_state(snapshot, { ok = true }), {
				platform = "macos", shortcut_menu_path = "shortcuts/menu.lua", index = { layouts = {} }, source = "cache",
				error = "offline", installed = { a = {} }, provided = { "b" }, builtin = { "c" }, active = "a",
				busy = "install", result = { ok = true }, record_error = "corrupt",
				capabilities = { add_source = { scope = "none" } } })
		end)

		helpers.it("gives the page empty lists for what the registry does not know yet", function()
			helpers.assert_eq(Bridge().page_state({ platform = "linux" }, nil), { platform = "linux",
				shortcut_menu_path = "shortcuts/menu.lua", installed = {}, provided = {}, builtin = {}, active = "" })
		end)

		helpers.it("covers a layout only as the host declares it", function()
			local covers = Bridge().capability_covers
			local cases = {
				{ nil, false }, { "all", false }, { { scope = "all" }, true }, { { scope = "none", ids = { "ergol" } }, false },
				{ { scope = "listed", ids = { "bepo", "ergol" } }, true }, { { scope = "listed", ids = { "bepo" } }, false },
				{ { scope = "listed" }, false },
			}
			for index = 1, #cases do
				helpers.assert_eq(covers(cases[index][1], "ergol"), cases[index][2], "case " .. index)
			end
		end)

		helpers.it("finds a layout's extension in the catalogue or in its installed record", function()
			local carries = Bridge().carries_extension
			local with, without = { id = "a", extension = {} }, { id = "a" }
			helpers.assert_eq(carries({ index = { layouts = { with } }, installed = {} }, "a"), true)
			helpers.assert_eq(carries({ index = { layouts = { without } }, installed = { a = with } }, "a"), true)
			helpers.assert_eq(carries({ index = { layouts = { without } }, installed = { a = without } }, "a"), false)
			helpers.assert_eq(carries({ index = { layouts = { with } } }, "b"), false, "another layout's extension is not its own")
			helpers.assert_eq(carries({ index = { layouts = "damaged" } }, "a"), false)
			helpers.assert_eq(carries({}, "a"), false)
		end)
	end)
end

--- Registers what the controller refuses before any operation.
--- @param helpers table The driver's test helpers.
local function register_refusals(helpers)
	local function refused(world, message, why) World.assert_refused(helpers, world, message, why) end

	helpers.describe("layout manager refusals (shared contract)", function()
		helpers.it("takes nothing outside the allowlist", function()
			local world = World.new()
			refused(world, nil, "no message")
			refused(world, "refresh", "a bare text")
			refused(world, {}, "no action")
			refused(world, { action = 1 }, "an action that is not text")
			refused(world, { action = "run_script", id = "ergol" }, "a host collaborator is not a page action")
		end)

		helpers.it("takes only a registry id", function()
			local world = World.new()
			local ids = { 5, "", "Ergol", "1ergol", "er-gol", "ergol ", " ergol", "../ergol" }
			for _, id in ipairs(ids) do
				-- Installed under that very name: the id's form alone refuses it.
				world.snapshot.installed[id] = {}
				refused(world, { action = "select", id = id }, tostring(id))
			end
			refused(world, { action = "select" }, "no id")
			world.snapshot.installed.a_1 = {}
			helpers.assert_eq(world.send({ action = "select", id = "a_1" }), true)
		end)

		helpers.it("installs and updates only a listed layout, removes and selects only an installed one", function()
			local world = World.new()
			for _, action in ipairs({ "install", "update" }) do refused(world, { action = action, id = "gone" }, action) end
			for _, action in ipairs({ "uninstall", "select" }) do refused(world, { action = action, id = "addon" }, action) end
			world.snapshot.installed = nil
			refused(world, { action = "select", id = "ergol" }, "a snapshot without an installed list")
		end)

		helpers.it("keeps the host's own actions to the layouts it declares", function()
			local world = World.new()
			refused(world, { action = "install_system", id = "addon" }, "a layout outside the declaration")
			refused(world, { action = "install_system", id = "gone" }, "a layout the catalogue does not list")
			refused(world, { action = "add_source", id = "addon" }, "a layout that is not installed")
			world.snapshot.installed = nil
			refused(world, { action = "add_source", id = "ergol" }, "no installed list")
			world.snapshot.capabilities = nil
			refused(world, { action = "install_system", id = "ergol" }, "no declaration")
			local bare = World.new({ without = { "install_system" } })
			refused(bare, { action = "install_system", id = "ergol" }, "a registry without the operation")
		end)

		helpers.it("opens only the published https homepage", function()
			local world = World.new()
			local function opens(id, url)
				World.assert_taken(helpers, world, { action = "open_homepage", id = id }, { { "open_url", url } })
			end
			opens("ergol", "https://ergol.org/a")
			opens("gone", "https://gone.example")
			refused(world, { action = "open_homepage", id = "plain_http" }, "http")
			refused(world, { action = "open_homepage", id = "addon" }, "no homepage")
			refused(world, { action = "open_homepage", id = "unknown" }, "no such layout")
			world.snapshot.installed = nil
			refused(world, { action = "open_homepage", id = "gone" }, "no installed list")
			for _, homepage in ipairs({ "https://", "https://a b", "xhttps://a.org", 5 }) do
				world.snapshot.index.layouts[2].homepage = homepage
				refused(world, { action = "open_homepage", id = "ergol", url = "https://evil.example" }, tostring(homepage))
			end
		end)
	end)
end

--- Registers the operations from the request to the result.
--- @param helpers table The driver's test helpers.
local function register_operations(helpers)
	helpers.describe("layout manager operations (shared contract)", function()
		-- operation: what the registry runs; reload: what the host is told once it ends.
		local cases = {
			{ action = "install", id = "ergol", operation = "install", reload = "layout_changed" },
			{ action = "update", id = "ergol", operation = "install", reload = "layout_changed" },
			{ action = "install", id = "addon", operation = "install", reload = "reload_extensions" },
			{ action = "uninstall", id = "ergol", operation = "uninstall", reload = "layout_changed" },
			{ action = "uninstall", id = "gone", operation = "uninstall", reload = "reload_extensions" },
			{ action = "install_system", id = "ergol", operation = "install_system", reload = "layout_changed" },
			{ action = "select", id = "ergol", operation = "select" },
			{ action = "add_source", id = "ergol", operation = "add_source" },
		}
		for _, case in ipairs(cases) do
			helpers.it("follows " .. case.action .. " of " .. case.id .. " to its end", function()
				local world = World.new()
				world.returns.reload_extensions = true
				World.assert_taken(helpers, world, { action = case.action, id = case.id },
					{ { case.operation, case.id }, { "updateState" } })
				local ended = {}
				if case.reload then ended[1] = { case.reload, case.id } end
				ended[#ended + 1] = { "updateState", { id = case.id, action = case.action, ok = true } }
				World.assert_completed(helpers, world, case.operation, { true, {} }, ended)
				helpers.assert_eq(world.levels, {})
			end)
		end

		helpers.it("reports a failed operation without reloading anything", function()
			local world = World.new()
			world.send({ action = "install", id = "addon" })
			World.assert_completed(helpers, world, "install", { false, "network", 404 },
				{ { "updateState", { id = "addon", action = "install", ok = false, code = "network", detail = "404" } } })
			World.assert_completed(helpers, world, "install", { false, 7 },
				{ { "updateState", { id = "addon", action = "install", ok = false, code = "7" } } })
		end)

		helpers.it("says what macOS still asks of the user", function()
			local world = World.new()
			world.send({ action = "select", id = "ergol" })
			local warnings = {
				{ { consent = true, enabled = false }, "macos_consent" },
				{ { enabled = false, pending_activation = true }, "pending_logout" },
				{ { enabled = false }, "not_enabled" },
				{ { enabled = true, consent = false }, nil },
				{ "/a/path", nil },
			}
			for index = 1, #warnings do
				World.assert_completed(helpers, world, "select", { true, warnings[index][1] },
					{ { "updateState", { id = "ergol", action = "select", ok = true, warning = warnings[index][2] } } })
			end
		end)
	end)
end

--- Registers the hosts that cannot reload, or fail to.
--- @param helpers table The driver's test helpers.
local function register_reloads(helpers)
	--- The log levels of an install whose reload the host answers as given.
	local function levels_of(id, configure, options)
		local world = World.new(options)
		configure(world)
		world.send({ action = "install", id = id })
		World.assert_completed(helpers, world, "install", { true, {} }, world.expected)
		return world.levels
	end
	local function done(id) return { "updateState", { id = id, action = "install", ok = true } } end

	helpers.describe("layout manager reloads (shared contract)", function()
		helpers.it("shows the result and logs an error when the host's reload fails", function()
			local function throws() error("busy") end
			helpers.assert_eq(levels_of("ergol", function(world)
				world.returns.layout_changed = throws
				world.expected = { { "layout_changed", "ergol" }, done("ergol") }
			end), { "error" })
			for _, answer in ipairs({ throws, false, "started" }) do
				helpers.assert_eq(levels_of("addon", function(world)
					world.returns.reload_extensions = answer
					world.expected = { { "reload_extensions", "addon" }, done("addon") }
				end), { "error" }, "only true means the packs were reloaded")
			end
		end)

		helpers.it("lets a host without an emulation be, and logs a host that cannot load packs", function()
			local options = { without = { "layout_changed", "reload_extensions" } }
			helpers.assert_eq(levels_of("ergol", function(world) world.expected = { done("ergol") } end, options), {})
			helpers.assert_eq(levels_of("addon", function(world) world.expected = { done("addon") } end, options), { "error" })
		end)
	end)
end

--- Registers the window's own messages and its strings.
--- @param helpers table The driver's test helpers.
local function register_window(helpers)
	helpers.describe("layout manager window (shared contract)", function()
		helpers.it("refreshes the catalogue on demand, then shows it", function()
			local world = World.new()
			World.assert_taken(helpers, world, { action = "refresh" }, { { "refresh" } })
			World.assert_completed(helpers, world, "refresh", {}, { { "updateState" } })
			helpers.assert_eq(world.state.platform, "linux")
			World.assert_taken(helpers, world, { action = "close" }, { { "close" } })
		end)

		helpers.it("forgets the last result when the page opens again", function()
			local world = World.new()
			world.send({ action = "select", id = "ergol" })
			world.done.select(true)
			helpers.assert_eq(world.state.result.id, "ergol")
			world.take()
			world.send({ action = "ready" })
			local events = world.take()
			helpers.assert_eq({ #events, events[1][1], events[2] }, { 2, "initData", { "refresh" } })
			helpers.assert_nil(events[1][2].state.result)
			World.assert_completed(helpers, world, "refresh", {}, { { "updateState" } })
		end)

		helpers.it("translates the strings a page lists, and logs a list it cannot read", function()
			local errors, read_paths = {}, {}
			local logger = { error = function(tag) errors[#errors + 1] = tag end }
			local function strings(path, raw)
				local function read(asked) read_paths[#read_paths + 1] = asked; return raw end
				return Bridge().page_strings(path, read, function(key) return "<" .. key .. ">" end, logger, "tag")
			end
			helpers.assert_eq(strings("/p/strings.json", '{"keys":["a.b","c"]}'), { ["a.b"] = "<a.b>", c = "<c>" })
			helpers.assert_eq(read_paths, { "/p/strings.json" })
			helpers.assert_eq(errors, {})
			for _, raw in ipairs({ "{", "5", "{}", '{"keys":"a"}' }) do helpers.assert_eq(strings("/p", raw), {}) end
			helpers.assert_eq(strings("/p", nil), {})
			helpers.assert_eq(strings(nil, '{"keys":["a"]}'), {}, "a page without a list has nothing to read")
			helpers.assert_eq(errors, { "tag", "tag", "tag", "tag", "tag", "tag" })
			helpers.assert_eq(#read_paths, 6)
		end)
	end)
end

--- Registers the contract on a driver's test helpers.
--- @param helpers table The driver's test helpers (describe/it/assert_*).
function M.register(helpers)
	register_state(helpers)
	register_refusals(helpers)
	register_operations(helpers)
	register_reloads(helpers)
	register_window(helpers)
end

return M
