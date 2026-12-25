--- tests/unit/apps/test_cloner_core_mutation.lua

--- ==============================================================================
--- MODULE: Linux App Cloner Core Boundary Tests
--- DESCRIPTION:
--- Pins apps/cloner_core.lua with whole expected values: the shared family
--- catalogue, Desktop Entry parsing and quoting, the exact launcher and desktop
--- texts of a plan, and the writer's success and undo paths on a real folder.
--- ==============================================================================

local helpers = require("tests.helpers")
local Core = require("apps.cloner_core")
local Json = require("core.text.engine.json")
local quote = require("core.text.engine.utils_core").shell_quote
local APP_FOLDER = require("core.fs.engine.app_dirs").linux.folder_name
local CATALOGUE = Core.load_families()
local Files = require("tests.support.apps.cloner_files")
local write, read, with_dir = Files.write, Files.read, Files.with_dir





-- ===========================
-- ===========================
-- ======= 1/ Fixtures =======
-- ===========================
-- ===========================

local function plan_for(exec, overrides)
	local request = {
		source = { Exec = exec, Name = "Source", Icon = "source-icon" }, source_path = "/apps/s.desktop",
		name = "Work", open_item = "", catalogue = CATALOGUE, data_home = "/d", home = "/h",
		taken = function() return false end,
	}
	for key, value in pairs(overrides or {}) do request[key] = value end
	return Core.plan(request)
end

local ROOT = "/d/" .. APP_FOLDER .. "/app_cloner/work"

local function launcher(lines)
	local all = { "#!/bin/sh", "# Ergopti App Cloner launcher, generated for one clone; edit through App Cloner.",
		"# Source: /apps/s.desktop" }
	for _, line in ipairs(lines) do all[#all + 1] = line end
	return table.concat(all, "\n") .. "\n"
end





-- ==================================
-- ==================================
-- ======= 2/ Shared families =======
-- ==================================
-- ==================================

local function register_catalogue_loading()
	helpers.it("loads the shared catalogue whole by default and from an explicit path", function()
		local path = require("core.fs.engine.paths").shared("apps/data/app_cloner/families.json")
		helpers.assert_eq(Core.load_families(), Json.decode(read(path)))
		with_dir(function(dir)
			write(dir .. "/c.json", '{"families":{"a":{}},"detection_order":["a"],"extra":7}')
			helpers.assert_eq(Core.load_families(dir .. "/c.json"),
				{ families = { a = {} }, detection_order = { "a" }, extra = 7 })
		end)
	end)

	helpers.it("refuses a missing or malformed catalogue in words", function()
		with_dir(function(dir)
			local ok, err = pcall(Core.load_families, dir .. "/none.json")
			helpers.assert_eq(ok, false)
			helpers.assert_contains(err, "cannot read " .. dir .. "/none.json")
			for _, text in ipairs({ "[1]", '"text"', '{"detection_order":[]}', '{"families":{}}',
				'{"families":3,"detection_order":[]}', '{"families":{},"detection_order":"a"}' }) do
				write(dir .. "/c.json", text)
				local loaded, failure = pcall(Core.load_families, dir .. "/c.json")
				helpers.assert_eq(loaded, false, text)
				helpers.assert_contains(failure, "the shared App Cloner families are malformed", text)
			end
		end)
	end)

	helpers.it("says the shared tree is unavailable when it has no path", function()
		local previous = package.loaded["core.fs.engine.paths"]
		package.loaded["core.fs.engine.paths"] = { shared = function() return nil end }
		local ok, err = pcall(Core.load_families)
		package.loaded["core.fs.engine.paths"] = previous
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "the shared App Cloner families are unavailable")
	end)
end

local custom = {
	detection_order = { "first", "second", "bare" },
	families = {
		first = { executables = { "shared", "x/" }, markers = { "m/one" } },
		second = { executables = { "shared", "only-second" }, markers = { "m/two", "m/one" } },
		bare = {},
	},
}

local function register_family_matching()
	helpers.it("matches the lower-cased base name without a trailing .exe, in detection order", function()
		for program, family in pairs({
			["shared"] = "first", ["/a/b/SHARED"] = "first", ["Only-Second.EXE"] = "second",
			["only-second.exe"] = "second", ["only-secondxexe"] = "native", ["only-second.exe.sh"] = "native",
			["/only-second/other"] = "native", ["x/"] = "first", ["y/"] = "native",
		}) do
			helpers.assert_eq(Core.family(custom, program), family, program)
		end
	end)

	helpers.it("asks for markers only after every executable list, in the same order", function()
		local asked = {}
		local function marker(wanted)
			return function(program, path)
				asked[#asked + 1] = program .. " " .. path
				return path == wanted
			end
		end
		helpers.assert_eq(Core.family(custom, "/opt/App", marker("m/two")), "second")
		helpers.assert_eq(asked, { "/opt/App m/one", "/opt/App m/two" })
		asked = {}
		helpers.assert_eq(Core.family(custom, "/opt/App", marker("m/one")), "first")
		helpers.assert_eq(asked, { "/opt/App m/one" })
		asked = {}
		helpers.assert_eq(Core.family(custom, "only-second", marker("m/one")), "second")
		helpers.assert_eq(asked, {}, "a named executable needs no probe")
		helpers.assert_eq(Core.family(custom, "/opt/App", function() return false end), "native")
	end)

	helpers.it("names the user folders only of a listed program of a family that has them", function()
		helpers.assert_eq(Core.user_folders(CATALOGUE, "vscode", "/usr/bin/CODIUM.exe"),
			{ settings = "VSCodium", extensions = ".vscode-oss" })
		helpers.assert_nil(Core.user_folders(CATALOGUE, "vscode", "/usr/bin/unknown"))
		helpers.assert_nil(Core.user_folders(CATALOGUE, "vscode", nil))
		helpers.assert_nil(Core.user_folders(CATALOGUE, "chromium", "code"))
		helpers.assert_nil(Core.user_folders(CATALOGUE, "nothing", "code"))
		local trailing = { families = { f = { user_folders = { ["a/"] = { settings = "S" } } } } }
		helpers.assert_eq(Core.user_folders(trailing, "f", "A/"), { settings = "S" })
	end)

	helpers.it("keeps the Linux arguments, fills their placeholders and the program's extensions folder", function()
		local catalogue = { families = { f = {
			arguments = {
				{ value = "--all={profile}:{window_class}" },
				{ value = "--win", platforms = { "windows" } },
				{ value = "--none", platforms = {} },
				{ value = "--both", platforms = { "windows", "linux" } },
				{ value = "--ext={home}", user_folder = "extensions" },
				{ value = "--other={home}", user_folder = "settings" },
			},
			user_folders = { tool = { extensions = ".tool" } },
		}, empty = {} } }
		local values = { profile = "/p%1", window_class = "w", home = "/h" }
		helpers.assert_eq(Core.family_arguments(catalogue, "f", values, "/bin/tool"),
			{ "--all=/p%1:w", "--both", "--extensions-dir=/h/.tool/extensions", "--other=/h" })
		helpers.assert_eq(Core.family_arguments(catalogue, "f", values, "/bin/else"),
			{ "--all=/p%1:w", "--both", "--ext=/h", "--other=/h" })
		helpers.assert_eq(Core.family_arguments(catalogue, "f", values),
			{ "--all=/p%1:w", "--both", "--ext=/h", "--other=/h" })
		helpers.assert_eq(Core.family_arguments(catalogue, "empty", values), {})
		helpers.assert_eq(Core.family_arguments(catalogue, "absent", values), {})
		local ok, err = pcall(Core.family_arguments, catalogue, "f", { profile = "p", home = "h" })
		helpers.assert_eq(ok, false)
		helpers.assert_contains(err, "no value for {window_class}")
	end)
end

helpers.describe("App Cloner core: family catalogue", function()
	register_catalogue_loading()
	register_family_matching()
end)





-- ==================================
-- ==================================
-- ======= 3/ Desktop entries =======
-- ==================================
-- ==================================

local function register_entry_parsing()
	helpers.it("reads only the unlocalised keys of the Desktop Entry group, first one winning", function()
		local text = table.concat({
			"Name=outside",
			"  [Desktop Entry]  ",
			"# Comment=no",
			"Name =  My App  ",
			"Name=Second",
			"Name[fr]=Mon appli",
			"X-Ergopti-Key=yes",
			"Empty=",
			"no separator",
			"Exec=a\\sb\\nc\\td\\re\\\\f\\qg",
			"[Desktop Action new]",
			"Icon=other",
			"[Desktop Entry]",
			"Terminal=false",
		}, "\r\n")
		helpers.assert_eq(Core.parse_desktop_entry(text), {
			Name = "My App", ["X-Ergopti-Key"] = "yes", Empty = "",
			Exec = "a b\nc\td\re\\f\\qg", Terminal = "false",
		})
		helpers.assert_eq(Core.parse_desktop_entry(""), {})
	end)

	helpers.it("splits Exec words as the specification quotes them", function()
		local cases = {
			{ "", {} },
			{ "   ", {} },
			{ "a", { "a" } },
			{ "  a \t  b  ", { "a", "b" } },
			{ 'a "" b', { "a", "", "b" } },
			{ 'a"b c"d', { "ab cd" } },
			{ '"a\tb"', { "a\tb" } },
			{ '"q\\"q" "b\\`b" "d\\$d" "s\\\\s"', { 'q"q', "b`b", "d$d", "s\\s" } },
			{ '"n\\nn"', { "n\\nn" } },
			{ "a\\b", { "a\\b" } },
			{ '"x\\\\"', { "x\\" } },
			{ "p %f %F %u %U %d %D %n %N %i %c %k %v %m q", { "p", "q" } },
			{ "%x %ff x%f %% a%%b %", { "%x", "%ff", "x%f", "%", "a%b", "%" } },
		}
		for _, case in ipairs(cases) do
			helpers.assert_eq(Core.exec_words(case[1]), case[2], case[1])
		end
		for _, broken in ipairs({ '"', 'a "b', '"a\\"', '"a\\' }) do
			helpers.assert_nil(Core.exec_words(broken), broken)
		end
	end)
end

local function register_entry_escaping()
	helpers.it("escapes an Exec word for both decoding layers", function()
		helpers.assert_eq(Core.desktop_exec_word(""), '""')
		helpers.assert_eq(Core.desktop_exec_word("a b~é"), '"a b~é"')
		helpers.assert_eq(Core.desktop_exec_word("\\"), '"\\\\\\\\"')
		helpers.assert_eq(Core.desktop_exec_word('"'), '"\\\\""')
		helpers.assert_eq(Core.desktop_exec_word("`"), '"\\\\`"')
		helpers.assert_eq(Core.desktop_exec_word("$"), '"\\\\$"')
		helpers.assert_eq(Core.desktop_exec_word("5%"), '"5%%"')
		for _, control in ipairs({ "\0", "\1", "\t", "\n", "\31", "\127" }) do
			local ok, err = pcall(Core.desktop_exec_word, "a" .. control)
			helpers.assert_eq(ok, false, string.byte(control))
			helpers.assert_contains(err, "a desktop Exec word cannot hold control characters")
		end
	end)

	helpers.it("escapes a string value and refuses the other control characters", function()
		helpers.assert_eq(Core.desktop_value("a\\b\nc\td é~"), "a\\\\b\\nc\\td é~")
		for _, byte in ipairs({ 0, 1, 8, 11, 13, 31, 127 }) do
			local ok, err = pcall(Core.desktop_value, "a" .. string.char(byte))
			helpers.assert_eq(ok, false, byte)
			helpers.assert_contains(err, "a desktop value cannot hold control characters")
		end
	end)

	helpers.it("slugs a name into a bounded file-safe identifier", function()
		helpers.assert_eq(Core.slug("  My  Work_App! 2 "), "my-work-app-2")
		helpers.assert_eq(Core.slug("Ab"), "ab")
		helpers.assert_eq(Core.slug(""), "clone")
		helpers.assert_eq(Core.slug("é!?"), "clone")
		helpers.assert_eq(Core.slug(string.rep("a", 48)), string.rep("a", 48))
		helpers.assert_eq(Core.slug(string.rep("b", 47) .. "cd"), string.rep("b", 47) .. "c")
	end)
end

helpers.describe("App Cloner core: desktop entries", function()
	register_entry_parsing()
	register_entry_escaping()
end)





-- ========================
-- ========================
-- ======= 4/ Plans =======
-- ========================
-- ========================

local function register_launcher_plans()
	helpers.it("refuses a source that declares no program", function()
		for _, exec in ipairs({ false, "", '"open', "%U %f" }) do
			local plan, reason = plan_for(exec or nil)
			helpers.assert_nil(plan)
			helpers.assert_eq(reason, "the source declares no program")
		end
	end)

	helpers.it("plans a whole Chromium clone", function()
		local plan = plan_for("/usr/bin/chromium --flag %U", { open_item = "HTTPS://a.example/%20" })
		helpers.assert_eq(plan, {
			id = "work", family = "chromium", profile = ROOT .. "/profile", folders = { ROOT .. "/profile" },
			links = {}, launcher_path = ROOT .. "/launch.sh",
			desktop_path = "/d/applications/ergopti-clone-work.desktop",
			launcher_text = launcher({ "exec '/usr/bin/chromium' '--flag' '--user-data-dir=" .. ROOT
				.. "/profile' '--class=ergopti-clone-work' '--app=HTTPS://a.example/%20' \"$@\"" }),
			desktop_text = table.concat({ "[Desktop Entry]", "Type=Application", "Name=Work",
				'Exec="/bin/sh" "' .. ROOT .. '/launch.sh" %U', "Terminal=false", "Icon=source-icon",
				"StartupWMClass=ergopti-clone-work", "X-Ergopti-Clone=true" }, "\n") .. "\n",
		})
	end)

	helpers.it("opens only an http or https address as a web app", function()
		local function last(exec, item)
			return plan_for(exec, { open_item = item }).launcher_text:match("'([^']*)' \"%$@\"\n$")
		end
		helpers.assert_eq(last("chromium", "http://a"), "--app=http://a")
		helpers.assert_eq(last("chromium", "ftp://a"), "ftp://a")
		helpers.assert_eq(last("chromium", "xhttps://a"), "xhttps://a")
		helpers.assert_eq(last("chromium", "/x/http://a"), "/x/http://a")
		helpers.assert_eq(last("firefox", "http://a"), "http://a", "Firefox has no web-app option")
		helpers.assert_eq(last("gnome-calculator", "http://a"), "http://a")
		helpers.assert_eq(last("chromium", nil), "--class=ergopti-clone-work")
		helpers.assert_eq(last("chromium", ""), "--class=ergopti-clone-work")
	end)

	helpers.it("shows a window class only for Chromium and Firefox, and picks the icon", function()
		local firefox = plan_for("firefox", { icon = "/i con\\.png" })
		helpers.assert_eq(firefox.desktop_text, table.concat({ "[Desktop Entry]", "Type=Application", "Name=Work",
			'Exec="/bin/sh" "' .. ROOT .. '/launch.sh" %U', "Terminal=false", "Icon=/i con\\\\.png",
			"StartupWMClass=ergopti-clone-work", "X-Ergopti-Clone=true" }, "\n") .. "\n")
		local slack = plan_for("slack", { source = { Exec = "slack", Icon = "" } })
		helpers.assert_eq(slack.family, "electron")
		helpers.assert_eq(slack.desktop_text, table.concat({ "[Desktop Entry]", "Type=Application", "Name=Work",
			'Exec="/bin/sh" "' .. ROOT .. '/launch.sh" %U', "Terminal=false", "X-Ergopti-Clone=true" }, "\n") .. "\n")
		local none = plan_for("slack", { source = { Exec = "slack" } })
		helpers.assert_eq(none.desktop_text, slack.desktop_text)
	end)

	helpers.it("links the shared settings of a VS Code clone, and Code's when the program is unlisted", function()
		local code = plan_for("codium")
		helpers.assert_eq(code.links, { { target = "/h/.config/VSCodium/User", link = ROOT .. "/profile/User" } })
		helpers.assert_eq(code.folders, { ROOT .. "/profile" })
		helpers.assert_nil(code.desktop_text:find("StartupWMClass", 1, true))
		local catalogue = { detection_order = { "v" }, profile_folder = "app_cloner",
			window_class_prefix = "c-", families = { v = { executables = { "v" }, share_user_settings = true } } }
		local plan = plan_for("v", { catalogue = catalogue })
		helpers.assert_eq(plan.links, { { target = "/h/.config/Code/User", link = ROOT .. "/profile/User" } })
		helpers.assert_eq(plan.launcher_text, launcher({ "exec 'v' \"$@\"" }))
		helpers.assert_eq(plan.desktop_path, "/d/applications/c-work.desktop")
	end)

	helpers.it("gives a native program its four XDG folders in order", function()
		local plan = plan_for("calc --x", { source_path = "/a\nb\rc.desktop", open_item = "f'g" })
		local profile = ROOT .. "/profile"
		helpers.assert_eq(plan.folders, { profile, profile .. "/config", profile .. "/data", profile .. "/cache",
			profile .. "/state" })
		helpers.assert_eq(plan.links, {})
		helpers.assert_eq(plan.launcher_text, table.concat({ "#!/bin/sh",
			"# Ergopti App Cloner launcher, generated for one clone; edit through App Cloner.",
			"# Source: /a b c.desktop",
			"export XDG_CONFIG_HOME='" .. profile .. "/config'",
			"export XDG_DATA_HOME='" .. profile .. "/data'",
			"export XDG_CACHE_HOME='" .. profile .. "/cache'",
			"export XDG_STATE_HOME='" .. profile .. "/state'",
			"exec 'calc' '--x' 'f'\\''g' \"$@\"" }, "\n") .. "\n")
		helpers.assert_contains(plan_for("calc", { source_path = false }).launcher_text, "\n# Source: ?\n")
	end)
end

local function register_identity_plans()
	helpers.it("marks only a clone of this application, named by its command or its wrapper", function()
		local own = { APP_FOLDER, "/usr/bin/" .. APP_FOLDER:upper(), APP_FOLDER .. "-9.AppImage",
			"ergopti-hotstrings", "/bin/bash /x/ergopti-hotstrings --tray", "/bin/bash /x/" .. APP_FOLDER }
		for _, exec in ipairs(own) do
			helpers.assert_contains(plan_for(exec).launcher_text,
				"\n# Source: /apps/s.desktop\nexport ERGOPTI_APP_CLONE='work'\n", exec)
		end
		local other = { APP_FOLDER .. "x", "x" .. APP_FOLDER, "ergopti-hotstrings-2", "ergopti",
			"/bin/bash /x/run.sh " .. APP_FOLDER, "/bin/bash", "/x/" .. APP_FOLDER .. "/", "/bin/bash --tray" }
		for _, exec in ipairs(other) do
			helpers.assert_nil(plan_for(exec).launcher_text:find("ERGOPTI_APP_CLONE", 1, true), exec)
		end
	end)

	helpers.it("numbers a taken name until a free identifier, in the id and in the menu name", function()
		local asked = {}
		local plan = plan_for("calc", { taken = function(id)
			asked[#asked + 1] = id
			return #asked < 3
		end })
		helpers.assert_eq(asked, { "work", "work-2", "work-3" })
		helpers.assert_eq(plan.id, "work-3")
		helpers.assert_eq(plan.profile, "/d/" .. APP_FOLDER .. "/app_cloner/work-3/profile")
		helpers.assert_eq(plan.desktop_path, "/d/applications/ergopti-clone-work-3.desktop")
		helpers.assert_contains(plan.desktop_text, "\nName=Work (3)\n")
	end)

	helpers.it("recognises an Electron program by its marker while planning", function()
		local plan = plan_for("/opt/x/y", { has_marker = function(program, marker)
			return program == "/opt/x/y" and marker == "resources/app"
		end })
		helpers.assert_eq(plan.family, "electron")
	end)
end

helpers.describe("App Cloner core: plans", function()
	register_launcher_plans()
	register_identity_plans()
end)
