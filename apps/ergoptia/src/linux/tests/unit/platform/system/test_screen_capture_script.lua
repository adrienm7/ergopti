--- tests/unit/platform/system/test_screen_capture_script.lua

--- ==============================================================================
--- MODULE: The Capture Script In A Real Shell
--- DESCRIPTION:
--- The script is run with every combination of tools a desktop may lack: which
--- one draws, with which options, what a refusal becomes, and that the picture
--- left at the destination is either the tool's own or a complete resize of it.
--- ==============================================================================

local helpers = require("tests.helpers")
local Box = require("tests.support.platform.system_shell_box")
local Capture = require("platform.system.screen_capture")

local WAYLAND = { WAYLAND_DISPLAY = "wayland-0" }
local CANCELLED, NO_TOOL, NO_FILE = 3, 4, 5
local EDGE = "1568"

-- Stand-ins: each writes over nothing, so a file left there by another tool shows.
local LAST = "for file; do :; done; "
local DRAWS = LAST .. '[ ! -e "$file" ] || exit 9; printf png > "$file"'
local DRAWS_NOTHING, FAILS = "exit 0", "exit 1"
-- A whole PNG ends with its IEND chunk and that chunk's CRC.
local RESIZES = LAST .. [[printf 'small\111\105\116\104\256\102\140\202' > "$file"]]

--- A portal that answers one response code; code 0 comes with a picture.
local function portal(code)
	return {
		gdbus = 'case "$1" in monitor) sleep 0.1; printf "%s\\n" "/request/ergopti_$PPID: org.freedesktop.portal.Request.Response (uint32 '
			.. code .. ", {'uri': <'file://$BOX/shot.png'>})\"; exec sleep 5 ;; esac",
		gio = 'case "$1" in copy) printf portal > "$4" ;; esac',
	}
end

--- Joins the stand-ins of several tables.
local function with(...)
	local all = {}
	for _, programs in ipairs({ ... }) do
		for name, body in pairs(programs) do all[name] = body end
	end
	return all
end

--- Runs the script.
--- @param mode string "region" or "full".
--- @param programs table
--- @param variables table|nil
--- @return table outcome { code, output, picture, calls (without the portal's own), left (files beside the picture) }
local function shoot(mode, programs, variables)
	local outcome = { calls = {} }
	Box.open(programs, function(box)
		outcome.code, outcome.output = box:run(Capture.SCRIPT, { box.out, EDGE, mode }, variables or {})
		outcome.picture = Box.read(box.out)
		outcome.left = Box.read(box.out .. ".scaled.png")
		for _, line in ipairs(box.calls()) do
			if not line:match("^g[id][ob]") then outcome.calls[#outcome.calls + 1] = line:gsub(box.out:gsub("%p", "%%%0"), "OUT") end
			if line:match("^gdbus call") then outcome.interactive = line:match('"interactive": <(%a+)>') end
		end
	end)
	return outcome
end

local function assert_captured(outcome, calls, picture, promise)
	helpers.assert_eq(outcome.code, 0, promise)
	helpers.assert_eq(outcome.picture, picture, promise)
	helpers.assert_eq(outcome.calls, calls, promise)
end

helpers.describe("capture script: a region under Wayland", function()
	local slurp = { slurp = "echo 'warning' >&2; printf '1,2 3x4'" }

	helpers.it("draws with slurp and captures its geometry with grim", function()
		local outcome = shoot("region", with(slurp, { grim = DRAWS, ["gnome-screenshot"] = DRAWS }), WAYLAND)
		assert_captured(outcome, { "slurp ", "grim -g 1,2 3x4 OUT" }, "png", "what slurp says beside the geometry is not kept as the picture")
		outcome = shoot("region", with(slurp, { grim = "exit 7", ["gnome-screenshot"] = DRAWS }), WAYLAND)
		helpers.assert_eq(outcome.code, 7, "a failed grim opens no second selector")
		helpers.assert_eq(#outcome.calls, 2)
	end)

	helpers.it("reads the whole of what a refused slurp says", function()
		for _, words in ipairs({ "printf 'selection cancelled' >&2", "printf 'warning\\nselection cancelled\\n' >&2",
			"printf 'Cancelled\\nbye\\n' >&2" }) do
			local outcome = shoot("region", { slurp = words .. "; exit 1", grim = DRAWS, ["gnome-screenshot"] = DRAWS }, WAYLAND)
			helpers.assert_eq(outcome.code, CANCELLED, words)
			helpers.assert_eq(outcome.calls, { "slurp " }, words)
			helpers.assert_nil(outcome.picture, "its words are not left where the picture goes")
		end
	end)

	helpers.it("passes to the next tool when the compositor refuses slurp", function()
		local broken = { slurp = "echo 'no layer shell' >&2; exit 1", grim = DRAWS }
		assert_captured(shoot("region", with(broken, { ["gnome-screenshot"] = DRAWS }), WAYLAND),
			{ "slurp ", "gnome-screenshot -a -f OUT" }, "png", "the next tool finds no file in its way")
		helpers.assert_eq(shoot("region", with(broken, { ["gnome-screenshot"] = DRAWS_NOTHING }), WAYLAND).code, NO_FILE,
			"slurp's words are never taken for a picture")
	end)

	helpers.it("needs both slurp and grim, and a Wayland session", function()
		for _, case in ipairs({ { { slurp = DRAWS }, WAYLAND }, { { grim = DRAWS }, WAYLAND }, { { slurp = DRAWS, grim = DRAWS }, {} } }) do
			assert_captured(shoot("region", with(case[1], { spectacle = DRAWS }), case[2]), { "spectacle -b -n -r -o OUT" }, "png")
		end
	end)

	helpers.it("asks the portal before maim, and only where it answers", function()
		local outcome = shoot("region", with(portal(0), { maim = DRAWS }), WAYLAND)
		assert_captured(outcome, {}, "portal", "the portal's picture")
		helpers.assert_eq(outcome.interactive, "true", "the desktop lets the user draw")
		helpers.assert_eq(shoot("region", with(portal(1), { maim = DRAWS }), WAYLAND).code, CANCELLED)
		assert_captured(shoot("region", with(portal(2), { maim = DRAWS }), WAYLAND), { "maim -s OUT" }, "png", "a refused portal")
		outcome = shoot("region", with(portal(0), { maim = DRAWS }))
		assert_captured(outcome, { "maim -s OUT" }, "png", "no portal under X11")
		helpers.assert_nil(outcome.interactive)
	end)
end)

helpers.describe("capture script: a region with one interactive tool", function()
	helpers.it("runs only the first tool there is, whatever it answers", function()
		local cases = {
			{ "gnome-screenshot", FAILS, 1 }, { "gnome-screenshot", DRAWS_NOTHING, NO_FILE },
			{ "spectacle", "exit 6", 6 }, { "spectacle", DRAWS_NOTHING, NO_FILE },
		}
		for _, case in ipairs(cases) do
			local outcome = shoot("region", with({ maim = DRAWS }, { [case[1]] = case[2] }))
			helpers.assert_eq(outcome.code, case[3], case[1])
			helpers.assert_eq(#outcome.calls, 1, "maim never opens after " .. case[1])
		end
	end)

	helpers.it("reads maim's cancellation in its words", function()
		assert_captured(shoot("region", { maim = DRAWS }), { "maim -s OUT" }, "png")
		helpers.assert_eq(shoot("region", { maim = "echo 'Selection was cancelled' >&2; exit 1" }).code, CANCELLED)
		helpers.assert_eq(shoot("region", { maim = "echo 'Failed to open X display' >&2; exit 5" }).code, 1)
		helpers.assert_eq(shoot("region", {}).code, NO_TOOL)
		local whole = shoot("region", { grim = DRAWS }, WAYLAND)
		helpers.assert_eq({ whole.code, whole.calls, whole.picture }, { NO_TOOL, {}, nil }, "the whole screen is not taken for a region")
	end)
end)

helpers.describe("capture script: the whole screen", function()
	helpers.it("tries each tool with its own options until one draws", function()
		local all = { grim = FAILS, spectacle = FAILS, ["gnome-screenshot"] = FAILS, maim = DRAWS }
		local order = { "grim OUT", "spectacle -b -n -m -o OUT", "gnome-screenshot -f OUT", "maim OUT" }
		assert_captured(shoot("full", all), order, "png", "the last one draws")
		for index, name in ipairs({ "grim", "spectacle", "gnome-screenshot" }) do
			local calls = {}
			for n = 1, index do calls[n] = order[n] end
			assert_captured(shoot("full", with(all, { [name] = DRAWS })), calls, "png", name .. " draws")
		end
	end)

	helpers.it("asks the portal for the screen without a selection", function()
		local outcome = shoot("full", with(portal(0), { maim = DRAWS }), WAYLAND)
		assert_captured(outcome, {}, "portal")
		helpers.assert_eq(outcome.interactive, "false")
		assert_captured(shoot("full", with(portal(2), { maim = DRAWS }), WAYLAND), { "maim OUT" }, "png")
	end)

	helpers.it("tells a failed tool from no tool at all", function()
		for name, programs in pairs({ grim = {}, spectacle = {}, ["gnome-screenshot"] = {}, maim = {} }) do
			programs[name] = FAILS
			helpers.assert_eq(shoot("full", programs).code, 1, name .. " is there and failed")
		end
		helpers.assert_eq(shoot("full", portal(2), WAYLAND).code, 1, "the portal is there and refused")
		helpers.assert_eq(shoot("full", {}).code, NO_TOOL)
		helpers.assert_eq(shoot("full", {}, { tried = "1" }).code, NO_TOOL, "whatever the session's variables hold")
		helpers.assert_eq(shoot("full", { grim = DRAWS_NOTHING }).code, NO_FILE)
	end)
end)

helpers.describe("capture script: the resize", function()
	local small = "small\73\69\78\68\174\66\96\130"

	helpers.it("shrinks to the longest edge with either ImageMagick name", function()
		local resize = " OUT -resize 1568x1568> OUT.scaled.png"
		for _, tool in ipairs({ "magick", "convert" }) do
			local outcome = shoot("full", { grim = DRAWS, [tool] = RESIZES })
			assert_captured(outcome, { "grim OUT", tool .. resize }, small, tool)
			helpers.assert_eq(outcome.output, "", tool .. ": a resized picture is not reported unscaled")
			helpers.assert_nil(outcome.left, "the resize took the picture's place")
		end
		local outcome = shoot("full", { grim = DRAWS, magick = RESIZES, convert = RESIZES })
		helpers.assert_eq(#outcome.calls, 2, "one resize")
	end)

	helpers.it("keeps the tool's own picture and says so without a whole resize", function()
		local broken = { FAILS, LAST .. 'printf part > "$file"; exit 1', LAST .. 'printf part > "$file"' }
		for _, tool in ipairs({ "magick", "convert" }) do
			for index, body in ipairs(broken) do
				local outcome = shoot("full", { grim = DRAWS, [tool] = body })
				helpers.assert_eq(outcome.code, 0, tool .. " " .. index)
				helpers.assert_eq(outcome.picture, "png", tool .. " " .. index)
				helpers.assert_eq(outcome.output, "ergopti-unscaled\n", tool .. " " .. index)
				helpers.assert_nil(outcome.left, "no partial copy of the screen is left")
			end
		end
		helpers.assert_eq(shoot("full", { grim = DRAWS }).output, "ergopti-unscaled\n", "no ImageMagick")
	end)
end)
