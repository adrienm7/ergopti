--- tests/unit/hotstrings/engine/template/test_template_provider_answers.lua

--- ==============================================================================
--- MODULE: Template Provider Answers (macOS)
--- DESCRIPTION:
--- The value or the reason every provider answers over a fake desktop, for each
--- way the desktop can fail: the selection fallback, the browser address by
--- application and AppleScript error, the frontmost application, the identity
--- fields, the personal information and the personal file.
--- ==============================================================================

local helpers = require("tests.helpers")
local Fixture = require("tests.support.template_fixture")

local LIMITS = { file_max_bytes = 10 }

--- Fetches once over a fake desktop and returns every call of `done`.
local function fetch(overrides, name, argument)
	package.loaded["hotstrings.engine.template.providers"] = nil
	local Providers = require("hotstrings.engine.template.providers")
	local answers = {}
	local returned = Providers.new(Fixture.fake_desktop(overrides), LIMITS).fetch(name, argument,
		function(value, reason) answers[#answers + 1] = { value = value, reason = reason } end)
	return answers, returned, Providers
end

local function expect(overrides, name, value, reason, argument)
	local answers = fetch(overrides, name, argument)
	helpers.assert_eq(#answers, 1, name .. " answers exactly once")
	helpers.assert_eq(answers[1].value, value, name)
	helpers.assert_eq(answers[1].reason, reason, name)
end

local function front(value)
	return { frontmost = function() return value end }
end

helpers.describe("macOS template provider answers (template-provider-answers)", function()
	helpers.it("answers the clipboard text, and refuses a borrowed clipboard (template-provider-answers)", function()
		expect({ clipboard_text = function() return "abc" end }, "clipboard", "abc")
		expect({ clipboard_holder = function() return "other" end,
			clipboard_text = function() error("must not be read") end }, "clipboard", nil, "unavailable")
	end)

	helpers.it("reads the selection directly, else copies it (template-provider-answers)", function()
		expect({ selection_ax = function() return "direct" end,
			selection_copy = function() error("no copy when the selection is readable") end }, "selection", "direct")
		expect({ selection_ax = function() return "" end }, "selection", "Selected text")
		expect({ selection_copy = function(done) done(nil) return true end }, "selection", "")
		expect({ selection_copy = function() return false end }, "selection", nil, "unavailable")
		local answers = fetch({ selection_copy = function() return true end }, "selection")
		helpers.assert_eq(#answers, 0, "a copy in flight answers later")
	end)

	helpers.it("asks each scripted browser for the tab its scripting names (template-provider-answers)", function()
		local tabs = {
			["com.apple.Safari"] = "current tab", ["com.apple.SafariTechnologyPreview"] = "current tab",
			["com.google.Chrome"] = "active tab", ["com.google.Chrome.beta"] = "active tab",
			["com.google.Chrome.canary"] = "active tab", ["com.microsoft.edgemac"] = "active tab",
			["com.brave.Browser"] = "active tab", ["com.vivaldi.Vivaldi"] = "active tab",
			["company.thebrowser.Browser"] = "active tab",
		}
		for bundle, tab in pairs(tabs) do
			local script
			local stop = function() end
			local answers, returned = fetch({
				frontmost = function() return { bundle_id = bundle } end,
				run_osascript = function(text, done) script = text; done(true, "http://a.b/c"); return stop end,
			}, "url")
			helpers.assert_eq(script,
				'tell application id "' .. bundle .. '" to return URL of ' .. tab .. " of front window", bundle)
			helpers.assert_eq(answers[1].value, "http://a.b/c")
			helpers.assert_eq(returned, stop, "the pending script can be stopped")
		end
	end)

	helpers.it("takes only an address from the browser's answer (template-provider-answers)", function()
		local function scripted(ok, out, err)
			return { run_osascript = function(_, done) done(ok, out, err) end }
		end
		expect(scripted(true, "about:blank"), "url", "about:blank")
		expect(scripted(true, "chrome-extension+a.b:x"), "url", "chrome-extension+a.b:x")
		for _, text in ipairs({ "", "no address", "http:", "1http://x", "http://a b", "see http://x" }) do
			expect(scripted(true, text), "url", nil, "no_browser_url")
		end
		expect(scripted(true, nil), "url", nil, "no_browser_url")
	end)

	helpers.it("names the reason of each AppleScript status (template-provider-answers)", function()
		local reasons = { ["-1743"] = "permission_missing", ["-1744"] = "permission_missing",
			["-1728"] = "no_browser_url", ["-1719"] = "no_browser_url", ["-1708"] = "not_supported",
			["-600"] = "unavailable", ["1743"] = "unavailable" }
		for code, reason in pairs(reasons) do
			expect({ run_osascript = function(_, done) done(false, "", "error: x (" .. code .. ")  \n") end },
				"url", nil, reason)
		end
		expect({ run_osascript = function(_, done) done(false, "", "(-1743) then more") end }, "url", nil, "unavailable")
		expect({ run_osascript = function(_, done) done(false, "http://a.b/", nil) end }, "url", nil, "unavailable")
	end)

	helpers.it("reads Firefox through Accessibility, and no other application (template-provider-answers)", function()
		for _, bundle in ipairs({ "org.mozilla.firefox", "org.mozilla.firefoxdeveloperedition", "org.mozilla.nightly" }) do
			local walker
			local answers, _, Providers = fetch({ frontmost = function() return { bundle_id = bundle } end,
				address_bar = function(find) walker = find return "https://ff.example/" end,
				run_osascript = function() error("Firefox is not scripted") end }, "url")
			helpers.assert_eq(answers[1].value, "https://ff.example/", bundle)
			helpers.assert_eq(walker, Providers.find_address)
			expect(front({ bundle_id = bundle }), "url", nil, "no_browser_url")
		end
		expect({ frontmost = function() return { bundle_id = "com.apple.Notes" } end,
			address_bar = function() return "https://x.y/" end }, "url", nil, "no_browser_url")
	end)
end)

helpers.describe("macOS template provider answers, part 2 (template-provider-answers)", function()
	helpers.it("is unavailable without an identifiable front application (template-provider-answers)", function()
		expect(front(nil), "url", nil, "unavailable")
		expect(front({ name = "X" }), "url", nil, "unavailable")
		expect(front(nil), "title", nil, "unavailable")
		expect(front(nil), "app", nil, "unavailable")
		expect(front({ bundle_id = "x" }), "app", nil, "unavailable")
	end)

	helpers.it("asks for the window title only when the title is wanted (template-provider-answers)", function()
		local asked
		local desktop = { frontmost = function(with_title) asked = with_title return { name = "App", title = "T",
			bundle_id = "com.google.Chrome" } end }
		expect(desktop, "title", "T")
		helpers.assert_eq(asked, true)
		expect(desktop, "app", "App")
		helpers.assert_eq(asked, false)
		fetch(desktop, "url")
		helpers.assert_eq(asked, false)
		expect(front({ name = "App" }), "title", "")
	end)

	helpers.it("answers each identity field, and refuses an empty or missing one (template-provider-answers)", function()
		local fields = { user = "user", host = "host", locale = "locale", lang = "lang" }
		local expected = { user = "bob", host = "mac-1", locale = "pt-BR", lang = "pt" }
		local raw = { user = "bob", host = "mac-1", locale = "pt_BR", lang = "pt" }
		for name, field in pairs(fields) do
			expect({ [field] = function() return raw[name] end }, name, expected[name])
			expect({ [field] = function() return "" end }, name, nil, "unavailable")
			expect({ [field] = function() return nil end }, name, nil, "unavailable")
		end
	end)

	helpers.it("types the battery as a whole percentage (template-provider-answers)", function()
		local cases = { { 0, "0" }, { 41.4, "41" }, { 41.5, "42" }, { 100, "100" } }
		for _, case in ipairs(cases) do
			expect({ battery_percent = function() return case[1] end }, "battery", case[2])
		end
		expect({ battery_percent = function() return nil end }, "battery", nil, "unavailable")
		expect({ battery_percent = function() return "50" end }, "battery", nil, "unavailable")
		expect({}, "clipboard_history", nil, "not_supported", "1")
	end)

	helpers.it("passes a personal field and its reason through (template-provider-answers)", function()
		expect({}, "pi", "Ada", nil, "first_name")
		expect({}, "pi", nil, "not_found", "city")
		expect({ personal_info = function() return nil end }, "pi", nil, "unavailable", "city")
		expect({ personal_info = function() return "" end }, "pi", "", nil, "city")
	end)

	helpers.it("resolves the file inside the resolved folder and reads at most the limit (template-provider-answers)", function()
		local asked, read = {}, nil
		expect({
			personal_folder = function() return "/link" end,
			real_path = function(path) asked[#asked + 1] = path return (path:gsub("^/link", "/real")) end,
			read_file = function(path, max) read = path .. " " .. max return "é", "ok" end,
		}, "file", "é", nil, "sub/a.txt")
		helpers.assert_eq(table.concat(asked, ","), "/link,/real/sub/a.txt")
		helpers.assert_eq(read, "/real/sub/a.txt 10")
		expect({ real_path = function() return nil end }, "file", nil, "not_found", "a")
		expect({ read_file = function() return "partial", "error" end }, "file", nil, "unavailable", "a")
		expect({ read_file = function() return "", "ok" end }, "file", "", nil, "a")
	end)

	helpers.it("a path is inside a folder only below it (template-provider-answers)", function()
		local _, _, Providers = fetch({}, "user")
		helpers.assert_eq(Providers.is_inside("/a/b", "/a/b/c"), true)
		helpers.assert_eq(Providers.is_inside("/a/b", "/a/b"), false)
		helpers.assert_eq(Providers.is_inside("/a/b", "/a/bc"), false)
		helpers.assert_eq(Providers.is_inside("/a/b", "/x/a/b/c"), false)
	end)
end)

helpers.describe("macOS template provider answers, part 3 (template-provider-answers)", function()
	helpers.it("an unknown provider cannot be fetched (template-provider-answers)", function()
		local ok, err = pcall(fetch, {}, "weather")
		helpers.assert_eq(ok, false)
		helpers.assert_true(tostring(err):find("no macOS provider is named weather", 1, true) ~= nil, tostring(err))
		local _, _, Providers = fetch({}, "user")
		local providers = Providers.new(Fixture.fake_desktop(), LIMITS)
		local known, why = pcall(providers.is_deferred, "weather")
		helpers.assert_eq(known, false)
		helpers.assert_true(tostring(why):find("no macOS provider is named weather", 1, true) ~= nil)
	end)
end)

helpers.describe("macOS template address walk (template-address-walk)", function()
	local function walk(root)
		package.loaded["hotstrings.engine.template.providers"] = nil
		local Providers = require("hotstrings.engine.template.providers")
		local visited = {}
		local found = Providers.find_address(root, {
			role = function(node) visited[#visited + 1] = node.name return node.role end,
			value = function(node) return node.value end,
			children = function(node) return node.kids end,
		})
		return found, visited, Providers
	end
	local function node(name, role, value, kids) return { name = name, role = role, value = value, kids = kids } end

	helpers.it("answers the first text field holding an address, breadth first (template-address-walk)", function()
		local root = node("root", "AXWindow", nil, {
			node("a", "AXGroup", nil, { node("deep", "AXTextField", "https://deep/") }),
			node("b", "AXTextField", "search words"),
			node("c", "AXStaticText", "https://label/"),
			node("d", "AXTextField", "https://first/"),
			node("e", "AXTextField", "https://second/"),
		})
		local found, visited = walk(root)
		helpers.assert_eq(found, "https://first/")
		helpers.assert_eq(table.concat(visited, ","), "root,a,b,c,d")
		helpers.assert_eq(walk(node("x", "AXTextField", "ftp://x")), "ftp://x")
		helpers.assert_eq(walk(node("x", "AXTextField", nil)), nil)
	end)

	helpers.it("visits exactly the node bound (template-address-walk)", function()
		local _, _, Providers = walk(node("r", "AXGroup"))
		local function tree(position)
			local kids = {}
			for index = 1, position - 1 do kids[index] = node("k" .. index, "AXGroup") end
			kids[position - 1] = node("hit", "AXTextField", "https://edge/")
			return node("root", "AXGroup", nil, kids)
		end
		helpers.assert_eq(walk(tree(Providers.AX_WALK_MAX_NODES)), "https://edge/")
		helpers.assert_eq(walk(tree(Providers.AX_WALK_MAX_NODES + 1)), nil)
	end)

	helpers.it("descends exactly to the depth bound (template-address-walk)", function()
		local _, _, Providers = walk(node("r", "AXGroup"))
		local function at_depth(depth)
			local leaf = node("hit", "AXTextField", "https://deep/")
			for _ = 1, depth do leaf = node("g", "AXGroup", nil, { leaf }) end
			return leaf
		end
		helpers.assert_eq(walk(at_depth(Providers.AX_WALK_MAX_DEPTH)), "https://deep/")
		helpers.assert_eq(walk(at_depth(Providers.AX_WALK_MAX_DEPTH + 1)), nil)
	end)
end)

helpers.describe("macOS template address walk: the bound reached (template-address-walk)", function()
	helpers.it("keeps the page seen before the node bound (template-address-walk)", function()
		package.loaded["hotstrings.engine.template.providers"] = nil
		local Providers = require("hotstrings.engine.template.providers")
		local kids = { { role = "AXWebArea", url = "https://page.example/" } }
		for index = 2, Providers.AX_WALK_MAX_NODES do kids[index] = { role = "AXGroup" } end
		helpers.assert_eq(Providers.find_address({ role = "AXWindow", kids = kids }, {
			role = function(node) return node.role end,
			url = function(node) return node.url end,
			value = function() return nil end,
			children = function(node) return node.kids end,
		}), "https://page.example/")
	end)
end)
