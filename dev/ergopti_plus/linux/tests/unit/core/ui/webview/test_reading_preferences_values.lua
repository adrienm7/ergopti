--- tests/unit/core/ui/webview/test_reading_preferences_values.lua

--- ==============================================================================
--- MODULE: Webview Reading Preferences Values (Linux)
--- DESCRIPTION:
--- Exact seed, style, push script and menu face over in-memory font folders,
--- every refusal message, the caches, and what each owner is built with.
--- ==============================================================================

local helpers = require("tests.helpers")
local Json = require("core.text.engine.json")
local Reading = require("core.ui.engine.webview.reading_preferences")

local folders = 0

--- An in-memory fonts folder that records what is read; a fresh path each time,
--- so no cached style or manifest of another case answers.
local function fonts(files)
	folders = folders + 1
	local dir = "/memory/fonts" .. folders
	local reads = {}
	return dir, function(path)
		reads[#reads + 1] = path
		return files[path:sub(#dir + 2)]
	end, reads
end

local CSS = "@font-face{src:url('a.woff2')}\n@font-face{src:url('b.woff2')}"
local function font_files(overrides)
	local files = { ["opendyslexic/font.css"] = CSS, ["opendyslexic/a.woff2"] = "abc", ["opendyslexic/b.woff2"] = "xy" }
	for key, value in pairs(overrides or {}) do files[key] = value or nil end
	return files
end
local INLINED = "@font-face{src:url('data:font/woff2;base64,YWJj')}\n@font-face{src:url('data:font/woff2;base64,eHk=')}"

helpers.describe("reading preference identity", function()
	helpers.it("declares the two preferences in seed order", function()
		helpers.assert_eq(Reading.PREFERENCES, {
			{ name = "font", path = "script.reading_font", command = "reading_font",
				module = "core.ui.engine.webview.reading_font" },
			{ name = "spacing", path = "script.reading_spacing", command = "reading_spacing",
				module = "core.ui.engine.webview.reading_spacing" },
		})
		helpers.assert_eq(Reading.FONT_FOLDERS, { hyperlegible = "atkinson-hyperlegible", dyslexic = "opendyslexic" })
	end)

	helpers.it("finds a preference by menu command or page name", function()
		helpers.assert_true(Reading.for_command("reading_font") == Reading.PREFERENCES[1])
		helpers.assert_true(Reading.for_command("reading_spacing") == Reading.PREFERENCES[2])
		helpers.assert_true(Reading.for_name("font") == Reading.PREFERENCES[1])
		helpers.assert_true(Reading.for_name("spacing") == Reading.PREFERENCES[2])
		for _, name in ipairs({ "reading_font", "", 1 }) do helpers.assert_nil(Reading.for_name(name)) end
		helpers.assert_nil(Reading.for_name(nil))
		local line = debug.getinfo(1, "l").currentline + 1
		local ok, err = pcall(function() local found = Reading.for_command("font"); return found end)
		helpers.assert_eq(ok, false)
		helpers.assert_true(err:find("test_reading_preferences_values.lua:" .. line
			.. ": no reading preference owns the menu command font", 1, true) ~= nil, err)
	end)

	local function reload(names, stubs, case)
		local saved = {}
		for _, name in ipairs(names) do saved[name] = package.loaded[name]; package.loaded[name] = nil end
		for name, double in pairs(stubs) do saved[name] = saved[name] or package.loaded[name]; package.loaded[name] = double end
		local ok, err = pcall(case)
		for _, name in ipairs(names) do package.loaded[name] = saved[name] end
		for name in pairs(stubs) do package.loaded[name] = saved[name] end
		if not ok then error(err, 0) end
	end

	helpers.it("builds each owner on its own feature and module name", function()
		local built = {}
		local modules = { "core.ui.engine.webview.reading_font", "core.ui.engine.webview.reading_spacing" }
		reload(modules, { ["settings.engine.scope.script_choice"] = { new = function(path, name, ports)
			local owner = { path = path }
			built[#built + 1] = { path = path, name = name, ports = ports }
			return owner
		end } }, function()
			helpers.assert_eq(require(modules[1]).path, "script.reading_font")
			helpers.assert_eq(require(modules[2]).path, "script.reading_spacing")
		end)
		helpers.assert_eq({ built[1].name, built[2].name }, modules)
		local ports = built[1].ports
		helpers.assert_true(ports.new_scope == require("settings.engine.scope.owner").new)
		helpers.assert_true(ports.find_entry == require("menu.engine.manifest_reader").find_entry_by_path)
		local storage, script_scope = {}, {}
		reload({}, { ["core.fs.adapters.storage"] = storage, ["settings.engine.scope.script_scope"] = script_scope }, function()
			helpers.assert_true(ports.storage() == storage)
			helpers.assert_true(ports.script_scope() == script_scope)
		end)
	end)

	helpers.it("reads each current choice from its own owner", function()
		reload({}, {
			["core.ui.engine.webview.reading_font"] = { get = function() return "chosen font" end },
			["core.ui.engine.webview.reading_spacing"] = { get = function() return "chosen spacing" end },
		}, function()
			helpers.assert_eq(Reading.current(), { font = "chosen font", spacing = "chosen spacing" })
		end)
	end)
end)

helpers.describe("reading preference seed", function()
	helpers.it("keys a page on both choices", function()
		helpers.assert_eq(Reading.cache_key({ font = "dyslexic", spacing = "wide" }), "font=dyslexic;spacing=wide")
		helpers.assert_eq(Reading.cache_key({}), "font=nil;spacing=nil")
	end)

	helpers.it("seeds text choices other than the default, angle brackets escaped", function()
		helpers.assert_eq(Reading.statement({ font = "default", spacing = "wide", other = "x" }),
			'window.__ergopti_reading={"spacing":"wide"};')
		helpers.assert_eq(Reading.statement({ font = true, spacing = 3 }), "window.__ergopti_reading={};")
		helpers.assert_eq(Reading.statement({}), "window.__ergopti_reading={};")
		helpers.assert_eq(Reading.statement({ font = "<a" }), 'window.__ergopti_reading={"font":"\\u003ca"};')
	end)
end)

helpers.describe("reading font style", function()
	helpers.it("is empty for the default font and reads nothing", function()
		local dir, read, reads = fonts(font_files())
		for _, preferences in ipairs({ { font = "default" }, {} }) do
			local style, err = Reading.font_style(preferences, dir, read)
			helpers.assert_eq(style, "")
			helpers.assert_nil(err)
		end
		helpers.assert_eq(#reads, 0)
	end)

	helpers.it("inlines every face and builds a folder's style once", function()
		local dir, read, reads = fonts(font_files())
		local style, err = Reading.font_style({ font = "dyslexic" }, dir, read)
		helpers.assert_eq(style, "<style>" .. INLINED .. "</style>")
		helpers.assert_nil(err)
		helpers.assert_eq(reads, { dir .. "/opendyslexic/font.css", dir .. "/opendyslexic/a.woff2",
			dir .. "/opendyslexic/b.woff2" })
		local again, again_err = Reading.font_style({ font = "dyslexic" }, dir, read)
		helpers.assert_eq(again, style)
		helpers.assert_nil(again_err)
		helpers.assert_eq(#reads, 3)
	end)

	helpers.it("names the folder of the chosen font", function()
		local dir, read = fonts({ ["atkinson-hyperlegible/font.css"] = "url('h.woff2')",
			["atkinson-hyperlegible/h.woff2"] = "abc" })
		helpers.assert_eq(Reading.font_style({ font = "hyperlegible" }, dir, read),
			"<style>url('data:font/woff2;base64,YWJj')</style>")
	end)

	local function refused(files, expected)
		local dir, read = fonts(files)
		local style, err = Reading.font_style({ font = "dyslexic" }, dir, read)
		helpers.assert_nil(style, expected)
		helpers.assert_eq(err, expected:gsub("$BASE", dir .. "/opendyslexic/"))
		-- A refusal is not cached: the next build reads again.
		local again = Reading.font_style({ font = "dyslexic" }, dir, read)
		helpers.assert_nil(again, expected)
	end

	helpers.it("names what is missing", function()
		for _, css in ipairs({ false, "", 3 }) do
			refused(font_files({ ["opendyslexic/font.css"] = css }), "cannot read $BASEfont.css")
		end
		for _, bytes in ipairs({ false, "", 3 }) do
			refused(font_files({ ["opendyslexic/b.woff2"] = bytes }), "cannot read $BASEb.woff2")
		end
		refused(font_files({ ["opendyslexic/a.woff2"] = false, ["opendyslexic/b.woff2"] = false }),
			"cannot read $BASEa.woff2")
		refused(font_files({ ["opendyslexic/font.css"] = "body{}" }), "$BASEfont.css names no font file")
		local style, err = Reading.font_style({ font = "comic" }, "/memory", function() return nil end)
		helpers.assert_nil(style)
		helpers.assert_eq(err, "unknown reading font comic")
	end)
end)

helpers.describe("reading preference pushes and head", function()
	helpers.it("pushes the seed and the bare stylesheet", function()
		local dir, read = fonts(font_files())
		local script, err = Reading.push_script({ font = "dyslexic", spacing = "default" }, dir, read)
		helpers.assert_eq(script, 'window.ErgoptiA11yPrefs&&window.ErgoptiA11yPrefs.receiveHost({"font":"dyslexic"},'
			.. Json.encode(INLINED) .. ");")
		helpers.assert_nil(err)
		helpers.assert_eq(Reading.push_script({}, dir, read),
			'window.ErgoptiA11yPrefs&&window.ErgoptiA11yPrefs.receiveHost({},"");')
	end)

	helpers.it("puts the seed script before the style after <head>", function()
		local dir, read = fonts(font_files())
		local html, err = Reading.head_fragment({ font = "dyslexic" }, dir, read)
		helpers.assert_eq(html, '<script>window.__ergopti_reading={"font":"dyslexic"};</script><style>' .. INLINED .. "</style>")
		helpers.assert_nil(err)
		helpers.assert_eq(Reading.head_fragment({}, dir, read), "<script>window.__ergopti_reading={};</script>")
	end)

	helpers.it("passes on why the font cannot be inlined", function()
		local dir, read = fonts({})
		for _, build in ipairs({ Reading.push_script, Reading.head_fragment }) do
			local out, err = build({ font = "dyslexic" }, dir, read)
			helpers.assert_nil(out)
			helpers.assert_eq(err, "cannot read " .. dir .. "/opendyslexic/font.css")
		end
	end)
end)

helpers.describe("reading menu face", function()
	local function face(overrides)
		local out = { file = "d/x.otf", family = "F", postscript = "P" }
		for key, value in pairs(overrides or {}) do out[key] = value or nil end
		return out
	end
	local function manifest(entry) return Json.encode({ faces = { dyslexic = entry } }) end
	local function files(entry, bytes)
		return { ["menu_faces.json"] = manifest(entry or face()), ["d/x.otf"] = bytes == nil and "font" or bytes or nil }
	end

	helpers.it("needs no face for the default font", function()
		local dir, read, reads = fonts(files())
		for _, font in ipairs({ "default" }) do
			local out, err = Reading.menu_face(font, dir, read)
			helpers.assert_nil(out)
			helpers.assert_nil(err)
		end
		local out, err = Reading.menu_face(nil, dir, read)
		helpers.assert_nil(out)
		helpers.assert_nil(err)
		helpers.assert_eq(#reads, 0)
	end)

	helpers.it("names the declared face, reading the manifest once", function()
		local dir, read, reads = fonts(files())
		for _ = 1, 2 do
			local out, err = Reading.menu_face("dyslexic", dir, read)
			helpers.assert_eq(out, { family = "F", postscript = "P", path = dir .. "/d/x.otf" })
			helpers.assert_nil(err)
		end
		helpers.assert_eq(reads, { dir .. "/menu_faces.json", dir .. "/d/x.otf", dir .. "/d/x.otf" })
	end)

	local function refused(content, expected, font)
		local dir, read = fonts(content)
		local out, err = Reading.menu_face(font or "dyslexic", dir, read)
		helpers.assert_nil(out, expected)
		helpers.assert_eq(err, (expected:gsub("$DIR", dir)))
	end

	helpers.it("names why no face can be drawn", function()
		refused(files(), "unknown reading font comic", "comic")
		refused({}, "cannot read $DIR/menu_faces.json")
		for _, raw in ipairs({ "", 3 }) do
			refused({ ["menu_faces.json"] = raw }, "cannot read $DIR/menu_faces.json")
		end
		for _, raw in ipairs({ "{", "3", '"faces"', "{}", '{"faces":3}' }) do
			refused({ ["menu_faces.json"] = raw }, "$DIR/menu_faces.json is not a face manifest")
		end
		local declares_none = "$DIR/menu_faces.json declares no face for dyslexic"
		refused({ ["menu_faces.json"] = '{"faces":{}}' }, declares_none)
		refused({ ["menu_faces.json"] = '{"faces":{"dyslexic":"F"}}' }, declares_none)
		for _, key in ipairs({ "file", "family", "postscript" }) do
			for _, value in ipairs({ false, 3 }) do
				refused(files(face({ [key] = value })), declares_none)
			end
		end
		for _, bytes in ipairs({ false, "", 3 }) do
			refused(files(nil, bytes), "cannot read $DIR/d/x.otf")
		end
	end)

	helpers.it("reads a refused manifest again", function()
		local content = { ["menu_faces.json"] = "{" }
		local dir, read = fonts(content)
		helpers.assert_nil((Reading.menu_face("dyslexic", dir, read)))
		content["menu_faces.json"], content["d/x.otf"] = manifest(face()), "font"
		helpers.assert_eq(Reading.menu_face("dyslexic", dir, read).family, "F")
	end)
end)
