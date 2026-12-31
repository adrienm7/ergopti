--- tests/unit/platform/focus/atspi/test_focus.lua

--- ==============================================================================
--- MODULE: AT-SPI Focus Query Tests (Linux)
--- DESCRIPTION:
--- Exercises the real tree-walk decision through an ownership-compatible fake:
--- focused descendant discovery, ambiguity, backend failure, and release pairing.
--- ==============================================================================

local helpers = require("tests.helpers")





-- =========================================
-- =========================================
-- ======= 1/ Focused Role Traversal =======
-- =========================================
-- =========================================

helpers.describe("AT-SPI focus query", function()
	local previous_logger = package.loaded["core.logger.engine.shim"]
	package.loaded["core.logger.engine.shim"] = helpers.make_logger_stub()
	local AtspiFocus = helpers.load_module("platform.focus.atspi_focus")
	local ShellRunner = helpers.load_module("core.process.adapters.shell_runner")

	local function backend(root)
		local released = {}
		return {
			root = function() return root end,
			focused = function(node) return node.focused == true end,
			role = function(node) return node.role end,
			identity = function(node)
				return { name = node.name or "", attributes = node.attributes or {} }
			end,
			children = function(node) return node.children or {} end,
			release = function(node) released[#released + 1] = node.id end,
			released = released,
		}
	end

	helpers.it("returns the role of the focused nested accessible", function()
		local tree = {
			id = "desktop",
			children = {
				{ id = "app-a", children = { { id = "ordinary", role = 57 } } },
				{ id = "app-b", children = {
					{ id = "window", children = {
						{ id = "password", focused = true, role = 40 },
					} },
				} },
			},
		}
		local fake = backend(tree)
		AtspiFocus._set_backend_for_test(fake)
		local role, conclusive = AtspiFocus.get_role()
		helpers.assert_eq(conclusive, true, "one focused object is conclusive")
		helpers.assert_eq(role, 40, "the focused descendant's role must be returned")
		helpers.assert_eq(#fake.released, 6, "every owned node, including the root, must release")
	end)

	helpers.it("searches only the active window when the window manager names one", function()
		-- Measured on a real AT-SPI bus with openbox and two GTK windows: each
		-- application keeps FOCUSED on its last focused field, and only the
		-- frame carries ACTIVE. A desktop-wide search saw two focused fields,
		-- called it ambiguous, and blocked every expansion.
		local tree = {
			id = "desktop",
			children = {
				{ id = "editor", children = {
					{ id = "editor-frame", children = { { id = "editor-text", focused = true, role = 61 } } },
				} },
				{ id = "login", children = {
					{ id = "login-frame", active = true, children = {
						{ id = "login-password", focused = true, role = 40 },
					} },
				} },
			},
		}
		local fake = backend(tree)
		fake.active = function(node) return node.active == true end
		AtspiFocus._set_backend_for_test(fake)
		local role, conclusive = AtspiFocus.get_role()
		helpers.assert_eq(conclusive, true, "the active window holds exactly one focused field")
		helpers.assert_eq(role, 40, "and it is the active window's password field, not the editor's text")
		local counts = {}
		for _, id in ipairs(fake.released) do counts[id] = (counts[id] or 0) + 1 end
		for _, id in ipairs({ "desktop", "editor", "editor-frame", "login", "login-frame", "login-password" }) do
			helpers.assert_eq(counts[id], 1, id .. " must be released exactly once")
		end
		helpers.assert_nil(counts["editor-text"], "the inactive window's subtree is never walked")
	end)

	-- A real Chromium 159: a page draws a part of its toolbar and says it is focused
	-- beside the field of the site, so no field of Chrome had a verdict.
	helpers.it("tells the focused field from the page Chrome draws in its toolbar (chrome-toolbar-page-2026-12-31)", function()
		local function answer(...)
			local fake = backend({ id = "frame", children = { ... } })
			AtspiFocus._set_backend_for_test(fake)
			return { AtspiFocus.get_role() }
		end
		local function page(fields)
			local node = { id = "page", focused = true, role = 85, attributes = { tag = "#document" } }
			for key, value in pairs(fields or {}) do node[key] = value end
			return node
		end
		local text = { id = "field", focused = true, role = 79, attributes = { tag = "input" } }
		local password = { id = "password", focused = true, role = 40, attributes = { tag = "input" } }
		helpers.assert_eq(answer(page(), page({ children = { text } })), { 79, true })
		helpers.assert_eq(answer(page({ children = { password } }), page()), { 40, true })
		helpers.assert_eq(answer(page()), { 85, true }, "a page alone is what has the focus")
		helpers.assert_eq(answer(page(), page()), { nil, false }, "two pages say nothing")
		helpers.assert_eq(answer(page(), text, password), { nil, false }, "nor do two fields")
	end)

	-- A real Chromium 159 shows its window without a child until its attributes are asked.
	helpers.it("wakes the window that shows nothing, and no other (chrome-empty-window-2026-12-31)", function()
		local asked = {}
		local function answer(window)
			local desktop = { id = "desktop", children = { { id = "browser", children = { window } } } }
			local fake = backend(desktop)
			fake.active = function(node) return node.active == true end
			fake.identity = function(node)
				asked[#asked + 1] = node.id
				if node == window then node.children = { { id = "field", focused = true, role = 79 } } end
				return { name = "", attributes = {} }
			end
			AtspiFocus._set_backend_for_test(fake)
			return { AtspiFocus.get_role() }
		end
		local window = { id = "window", active = true }
		helpers.assert_eq(answer(window), { nil, false }, "nothing is known yet")
		helpers.assert_eq(answer(window), { 79, true }, "the next walk finds the field")
		helpers.assert_eq(asked, { "window", "field" })
		answer({ id = "window", active = true, children = { { id = "label", role = 29 } } })
		answer({ id = "window", active = false })
		helpers.assert_eq(#asked, 2, "neither a window with a child nor one in the background is asked")
	end)

	helpers.it("searches the whole desktop when no window is active", function()
		-- No window manager: nothing is ACTIVE, and two focused fields stay an
		-- ambiguity rather than a guess.
		local tree = { id = "desktop", children = {
			{ id = "a", children = { { id = "wa", children = { { id = "ta", focused = true, role = 61 } } } } },
			{ id = "b", children = { { id = "wb", children = { { id = "tb", focused = true, role = 61 } } } } },
		} }
		local fake = backend(tree)
		fake.active = function() return false end
		AtspiFocus._set_backend_for_test(fake)
		local role, conclusive = AtspiFocus.get_role()
		helpers.assert_nil(role)
		helpers.assert_eq(conclusive, false)
	end)

	helpers.it("(text-automation-window) names a focused window that no listed application owns", function()
		-- KDE Plasma Wayland field report, 2026-11-25: the focused window was on
		-- no application of the bus, and the watcher answered "unknown", the
		-- same word as a failed walk. "absent" lets the guard name it.
		local tree = { id = "desktop", children = {
			{ id = "editor", children = { { id = "editor-frame", children = { { id = "t", role = 61 } } } } },
		} }
		local fake = backend(tree)
		fake.active = function() return false end
		fake.clear_tree = function() end
		AtspiFocus._set_backend_for_test(fake)
		local snapshot, conclusive, _, absent = AtspiFocus._get_native_watch_snapshot()
		helpers.assert_nil(snapshot)
		helpers.assert_eq(conclusive, false)
		helpers.assert_eq(absent, true)
		-- Without a window manager one focused field found desktop-wide stays conclusive.
		tree.children[1].children[1].children[1].focused = true
		snapshot, conclusive, _, absent = AtspiFocus._get_native_watch_snapshot()
		helpers.assert_eq(conclusive, true)
		helpers.assert_eq(snapshot.role, 61)
		helpers.assert_eq(absent, nil)
		AtspiFocus._set_backend_for_test(nil)
	end)

	helpers.it("rejects no focus, duplicate focus, and traversal failure", function()
		local cases = {
			{ id = "none", children = { { id = "plain", role = 57 } } },
			{ id = "duplicate", children = {
				{ id = "a", focused = true, role = 40 },
				{ id = "b", focused = true, role = 57 },
			} },
		}
		for _, tree in ipairs(cases) do
			AtspiFocus._set_backend_for_test(backend(tree))
			local role, conclusive = AtspiFocus.get_role()
			helpers.assert_eq(role, nil, tree.id .. " must not invent a role")
			helpers.assert_eq(conclusive, false, tree.id .. " must remain inconclusive")
		end

		local broken = backend({ id = "root" })
		broken.children = function() return nil end
		AtspiFocus._set_backend_for_test(broken)
		local role, conclusive = AtspiFocus.get_role()
		helpers.assert_eq(role, nil, "a failed child query must not invent a role")
		helpers.assert_eq(conclusive, false, "partial traversal must remain inconclusive")
	end)

	local interpreter_cases = {
		{ arguments = { [-1] = "/synthetic/lua interpreter" }, executable = "/synthetic/lua interpreter" },
		{ arguments = { [-2] = "/synthetic/luajit", [-1] = "-joff" }, executable = "/synthetic/luajit" },
		{ arguments = { [-3] = "/synthetic/luajit", [-2] = "-joff", [-1] = "-O0" }, executable = "/synthetic/luajit" },
		{ arguments = { [-3] = "/synthetic/luajit", [-2] = "-e", [-1] = "jit.off()" }, executable = "/synthetic/luajit" },
		{ arguments = {}, executable = "luajit" },
		{ executable = "luajit" },
	}
	for number, case in ipairs(interpreter_cases) do
		helpers.it("linux-atspi-interpreter: launch metadata case " .. number, function()
			AtspiFocus._set_backend_for_test(nil)
			local original_arg, captured = arg, nil
			arg = case.arguments
			AtspiFocus._set_command_runner_for_test(function(command)
				captured = command
				return true, 'FOCUS:{"attributes":{},"name":"Password","role":40}'
			end)
			local ok, snapshot, conclusive = pcall(AtspiFocus.get_snapshot)
			arg = original_arg
			AtspiFocus._set_command_runner_for_test(nil)
			helpers.assert_true(ok, tostring(snapshot))
			helpers.assert_true(conclusive)
			helpers.assert_eq(snapshot.role, 40)
			helpers.assert_contains(captured, " " .. ShellRunner.quote(case.executable) .. " -e ",
				"the helper must execute the interpreter, not a preceding interpreter option")
		end)
	end

	helpers.it("bounds the native query and accepts only an explicit role record", function()
		AtspiFocus._set_backend_for_test(nil)
		local original_package_path = package.path
		package.path = package.path .. ";$(touch /tmp/ergopti-atspi-injection)'`id`"
		local quoted_package_path = ShellRunner.quote(package.path)
		local captured = nil
		AtspiFocus._set_command_runner_for_test(function(command)
			captured = command
			return false, "ROLE:40", "124"
		end)
		local role, conclusive = AtspiFocus.get_role()
		package.path = original_package_path
		helpers.assert_eq(role, nil, "timed-out output must never publish")
		helpers.assert_eq(conclusive, false, "timeout remains inconclusive")
		helpers.assert_true(captured:find("timeout -s KILL 1s", 1, true) ~= nil,
			"the native accessibility query must have a hard deadline")
		helpers.assert_contains(captured, "LUA_PATH=" .. quoted_package_path,
			"the inherited Lua search path must remain one inert shell word")

		AtspiFocus._set_command_runner_for_test(function()
			return true, 'diagnostic\nFOCUS:{"attributes":{},"name":"Password","role":40}', nil
		end)
		role, conclusive = AtspiFocus.get_role()
		helpers.assert_eq(conclusive, true, "a successful explicit role record is conclusive")
		helpers.assert_eq(role, 40, "the helper's exact numeric role must survive")
	end)

	helpers.it("returns focused identity fields without confusing another node", function()
		local tree = {
			id = "desktop",
			children = {
				{ id = "other", name = "Address and search bar", role = 79 },
				{
					id = "focused",
					focused = true,
					role = 79,
					name = "Search or enter address",
					attributes = { id = "urlbar-input" },
				},
			},
		}
		AtspiFocus._set_backend_for_test(backend(tree))
		local snapshot, conclusive = AtspiFocus.get_snapshot()
		helpers.assert_eq(conclusive, true)
		helpers.assert_eq(snapshot.role, 79)
		helpers.assert_eq(snapshot.name, "Search or enter address")
		helpers.assert_eq(snapshot.attributes.id, "urlbar-input")
	end)

	for _, foreign in ipairs({ false, true }) do
		helpers.it("ai-pass2-span reads only the original native field foreign=" .. tostring(foreign), function()
			local field = { id = "field", focused = true, role = 61, bus = ":1.8", path = "/field/A" }
			local frame = { id = "frame", active = true, children = { field } }
			local fake = backend({ id = "desktop", children = { { id = "app", children = { frame } } } })
			local reads = 0
			fake.active = function(node) return node.active == true end
			fake.retain = function(node) return node end
			fake.clear = function() end
			fake.identity = function(node) return { attributes = {}, native_bus_name = node.bus, native_object_path = node.path } end
			fake.selection = function() reads = reads + 1; return { first = 0, last = 6, text = "ORIGIN" } end
			AtspiFocus._set_backend_for_test(fake)
			local selected = AtspiFocus._get_native_selection_snapshot({ bus = ":1.8", path = foreign and "/field/B" or "/field/A", role = 61 })
			helpers.assert_eq(reads, foreign and 0 or 1, "foreign text must not be acquired even inside the child")
			helpers.assert_eq(selected ~= nil, not foreign)
		end)
	end

	helpers.it("native focus context closes process stream after read exception", function()
		local field = { id = "field", focused = true, role = 61, bus = ":1.20", path = "/owned/field" }
		local frame = { id = "frame", active = true, name = "Owned frame", bus = ":1.10", path = "/owned/frame", children = { field } }
		local fake = backend({ id = "desktop", children = { { id = "app", children = { frame } } } })
		fake.active = function(node) return node.active == true end
		fake.retain = function(node) return node end
		fake.process_id = function() return 123456 end
		fake.identity = function(node)
			return { name = node.name or "", attributes = {}, native_bus_name = node.bus, native_object_path = node.path }
		end
		AtspiFocus._set_backend_for_test(fake)
		local original, closes = io.open, 0
		io.open = function(path, mode)
			if path ~= "/proc/123456/comm" then return original(path, mode) end
			return { read = function() error("injected read error") end, close = function() closes = closes + 1; return true end }
		end
		local called, snapshot, conclusive = pcall(AtspiFocus._get_native_context_snapshot)
		io.open = original
		AtspiFocus._set_backend_for_test(nil)
		helpers.assert_true(called)
		helpers.assert_nil(snapshot); helpers.assert_eq(conclusive, false)
		helpers.assert_eq(closes, 1, "native process stream must always close")
	end)

	helpers.it("(focus-context-join) embedded cross-process fields retain their actual active frame ancestor", function()
		local tree = { id = "desktop", children = { { id = "app", children = {
			{ id = "frame", active = true, name = "Owned native frame", bus = ":1.10", path = "/owned/frame",
				children = { { id = "embedded", bus = ":1.20", children = {
					{ id = "field", focused = true, role = 61, bus = ":1.20", path = "/embedded/field" },
				} } } },
		} } } }
		local fake = backend(tree)
		fake.active = function(node) return node.active == true end
		fake.retain = function(node) return node end
		fake.process_id = function() return require("luv").os_getpid() end
		fake.identity = function(node)
			return { name = node.name or "", attributes = {}, native_bus_name = node.bus, native_object_path = node.path }
		end
		AtspiFocus._set_backend_for_test(fake)
		local snapshot, conclusive = AtspiFocus._get_native_context_snapshot()
		helpers.assert_true(conclusive)
		helpers.assert_eq(snapshot.native_bus_name, ":1.20")
		helpers.assert_eq(snapshot.native_object_path, "/embedded/field")
		helpers.assert_eq(snapshot.window_bus_name, ":1.10")
		helpers.assert_eq(snapshot.window_object_path, "/owned/frame")
		helpers.assert_eq(snapshot.window_title, "Owned native frame")
		helpers.assert_eq(snapshot.process_id, require("luv").os_getpid())
		helpers.assert_true(type(snapshot.app_id) == "string" and snapshot.app_id ~= "")
	end)

	for _, case in ipairs({ { "embedded LF", "owned\nother" }, { "leading LF", "\nowned" },
		{ "trailing LF", "owned\n" }, { "CR", "owned\r" }, { "boundary spaces", " owned " } }) do
		helpers.it("(focus-native-comm) preserves the exact native process name with " .. case[1], function()
			local name = case[2]
			local ffi = require("ffi")
			ffi.cdef("int prctl(int option, ...);")
			local file = assert(io.open("/proc/self/comm", "rb"))
			local original = assert(file:read("*a")):gsub("\n$", "")
			assert(file:close())
			local function rename(value)
				assert(ffi.C.prctl(15, ffi.cast("const char *", value), 0, 0, 0) == 0)
			end
			local called, detail = pcall(function()
				rename(name)
				local receipt = assert(io.open("/proc/self/comm", "rb"))
				local raw = assert(receipt:read("*a"))
				assert(receipt:close())
				helpers.assert_eq(raw, name .. "\n", "The actual kernel preserves the task name and appends one record delimiter")
				local field = { id = "field", focused = true, role = 61, bus = ":1.20", path = "/owned/field" }
				local frame = { id = "frame", active = true, name = "Owned frame", bus = ":1.10", path = "/owned/frame", children = { field } }
				local fake = backend({ id = "desktop", children = { { id = "app", children = { frame } } } })
				fake.active = function(node) return node.active == true end
				fake.retain = function(node) return node end
				fake.process_id = function() return require("luv").os_getpid() end
				fake.identity = function(node)
					return { name = node.name or "", attributes = {}, native_bus_name = node.bus, native_object_path = node.path }
				end
				AtspiFocus._set_backend_for_test(fake)
				local snapshot, conclusive = AtspiFocus._get_native_context_snapshot()
				helpers.assert_eq(conclusive, true, "The kernel process name is a valid context source")
				helpers.assert_eq(snapshot.app_id, name, "A native process name cannot become a different application's id")
			end)
			rename(original)
			AtspiFocus._set_backend_for_test(nil)
			if not called then error(detail, 0) end
		end)
	end

	for _, fault in ipairs({ "none", "cross process", "scope", "bus", "frame", "pid", "app", "title" }) do
		helpers.it("(focus-context-join) isolated context helper validates " .. fault, function()
			local snapshot = { role = 61, attributes = {}, active_scope = true,
				native_bus_name = ":1.8", native_object_path = "/owned/field",
				window_bus_name = ":1.8", window_object_path = "/owned/frame",
				process_id = 123, app_id = "owned-native", window_title = "Owned frame" }
			if fault == "scope" then snapshot.active_scope = false end
			if fault == "bus" then snapshot.native_bus_name = "display-label" end
			if fault == "frame" then snapshot.window_bus_name = "unscoped-frame-label" end
			if fault == "cross process" then snapshot.window_bus_name = ":1.9" end
			if fault == "pid" then snapshot.process_id = 0 end
			if fault == "app" then snapshot.app_id = "" end
			if fault == "title" then snapshot.window_title = nil end
			AtspiFocus._set_backend_for_test(nil)
			AtspiFocus._set_command_runner_for_test(function(command)
				helpers.assert_true(command:find("_get_native_context_snapshot", 1, true) ~= nil)
				return true, "FOCUS:" .. require("core.text.engine.json").encode(snapshot)
			end)
			local result, conclusive = AtspiFocus.get_context_snapshot()
			helpers.assert_eq(conclusive, fault == "none" or fault == "cross process")
			if fault == "none" or fault == "cross process" then helpers.assert_eq(result.app_id, "owned-native")
			else helpers.assert_eq(result, nil) end
		end)
	end

	AtspiFocus._set_backend_for_test(nil)
	AtspiFocus._set_command_runner_for_test(nil)
	package.loaded["core.logger.engine.shim"] = previous_logger
end)
