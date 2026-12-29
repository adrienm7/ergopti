--- tests/unit/gestures/engine/engine/test_running_screenshots.lua

--- ==============================================================================
--- MODULE: Screenshot Cascades Over Stand-In Tools
--- DESCRIPTION:
--- Runs each composed screenshot command in a real shell, the capture tools
--- replaced by scripts that record their call: the candidates are tried in
--- order until one produces a picture, the desktop portal's answer included, a
--- failed one leaves no file behind and the clipboard is written only with a
--- complete capture.
--- ==============================================================================

local helpers = require("tests.helpers")

local dir = debug.getinfo(1, "S").source:match("^@(.*)[/\\][^/\\]+$")
local World = dofile(dir .. "/../running_world.lua")

local TOOLS = { "grim", "slurp", "wl-copy", "gnome-screenshot", "spectacle", "maim", "xclip", "xdotool", "gdbus", "gio" }

-- A stand-in: logs its call, then succeeds only when listed in ./working. A
-- failing capture still writes half a picture, as a real tool may.
local STAND_IN = [==[#!/bin/sh
root=$(dirname "$0")
name=$(basename "$0")
printf '%s\n' "$name $*" | sed "s#$root/pictures/[^ ]*#FILE#g" >> "$root/calls"
case $name in
	slurp) echo "1,2 3x4"; exit 0 ;;
	xdotool) echo 77; exit 0 ;;
	wl-copy|xclip) cat > "$root/clipboard"; exit 0 ;;
	gio) [ "$1" = copy ] && printf 'by gdbus' > "$4"; exit 0 ;;
	gdbus)
		# The desktop portal: the answer to a request shows on the bus monitor.
		if [ "$1" = monitor ]; then
			turns=0
			while [ $turns -lt 100 ] && [ ! -f "$root/response" ]; do sleep 0.05; turns=$((turns + 1)); done
			cat "$root/response" 2>/dev/null
			exit 0
		fi
		grep -qx gdbus "$root/working" || exit 1
		token=$(printf '%s' "$*" | sed -n 's/.*<"\(ergopti_[0-9]*\)">.*/\1/p')
		printf "/%s: org.freedesktop.portal.Request.Response (uint32 0, {'uri': <'file:///shot.png'>})\n" \
			"$token" > "$root/response.tmp"
		mv "$root/response.tmp" "$root/response"
		exit 0 ;;
esac
for last in "$@"; do :; done
working=no
grep -qx "$name" "$root/working" && working=yes
case $last in
	/*) if [ $working = yes ]; then printf 'by %s' "$name" > "$last"; else printf 'half' > "$last"; fi ;;
	*) case "$*" in
		*-c|*-ac|*-bnc|*-bnrc|*-wc|*-bnac) [ $working = yes ] && printf 'by %s' "$name" > "$root/clipboard" ;;
		*) [ $working = yes ] && printf 'by %s' "$name" ;;
	esac ;;
esac
[ $working = yes ]
]==]

--- Runs one shell line and returns its trimmed output.
local function sh(command)
	local pipe = assert(io.popen(command))
	local text = pipe:read("*a")
	pipe:close()
	return (text:gsub("%s+$", ""))
end

local function read(path)
	local file = io.open(path, "rb")
	if not file then return nil end
	local text = file:read("*a")
	file:close()
	return text
end

local function write(path, text)
	local file = assert(io.open(path, "wb"))
	file:write(text)
	file:close()
end

--- The command the manager composes for an action, the pictures under `root`.
local function composed(action, root)
	local command
	local real = os.getenv
	os.getenv = function(name)
		if name == "XDG_PICTURES_DIR" then return root .. "/pictures" end
		return real(name)
	end
	local ok, failure = pcall(World.run, {}, function(world)
		if action == "region" then
			command = world.M.region_screenshot_command("'" .. root .. "/pictures/step.png'")
		else
			world.M.execute_action(action)
			command = world.background[1].command
		end
	end)
	os.getenv = real
	if not ok then error(failure, 0) end
	return command
end

--- The command with every capture tool, the desktop portal's included,
--- replaced by its stand-in.
local function stand_ins(command, root)
	for _, tool in ipairs(TOOLS) do
		local pattern = "/[%w/_%.%-]-/bin/" .. tool:gsub("%-", "%%-") .. "([%s)\"'])"
		command = command:gsub(pattern, root .. "/" .. tool .. "%1")
	end
	return command
end

--- Runs a screenshot action over stand-ins of which `working` succeed.
--- @return table run { calls, files, clipboard, succeeded }
local function capture(action, working)
	local root = sh("mktemp -d")
	sh("mkdir " .. root .. "/pictures")
	for _, tool in ipairs(TOOLS) do write(root .. "/" .. tool, STAND_IN) end
	sh("chmod +x " .. root .. "/*")
	write(root .. "/working", table.concat(working, "\n") .. "\n")
	write(root .. "/clipboard", "previous")
	write(root .. "/command.sh", stand_ins(composed(action, root), root))
	local status = sh("WAYLAND_DISPLAY=stand-in /bin/sh " .. root .. "/command.sh >/dev/null 2>&1; echo $?")
	local run = { succeeded = status == "0", clipboard = read(root .. "/clipboard"), files = {}, calls = {} }
	for line in (read(root .. "/calls") or ""):gmatch("[^\n]+") do run.calls[#run.calls + 1] = line end
	for name in sh("ls -A " .. root .. "/pictures"):gmatch("[^\n]+") do
		run.files[#run.files + 1] = { name = name, text = read(root .. "/pictures/" .. name) }
	end
	sh("rm -rf " .. root)
	return run
end

--- The calls of a run that are captures, not their clipboard or geometry helpers.
local function captures(run)
	local list = {}
	for _, call in ipairs(run.calls) do
		if not call:match("^slurp") and not call:match("^wl%-copy") and not call:match("^xclip")
			and not call:match("^xdotool") and not call:match("^gio") and not call:match("^gdbus monitor") then list[#list + 1] = call end
	end
	return list
end

--- Checks that candidate `position` is the one that ran last and succeeded.
local function assert_answers(run, candidate, position)
	local tried = captures(run)
	helpers.assert_eq(#tried, position, candidate[1] .. " is candidate " .. position)
	if candidate[2] then helpers.assert_eq(tried[position], candidate[2]) end
	helpers.assert_true(run.succeeded, candidate[1])
end

local SAVES = {
	{ "screenshot_fullscreen_save", "full", {
		{ "grim", "grim FILE" }, { "gnome-screenshot", "gnome-screenshot -f FILE" },
		{ "spectacle", "spectacle -bno FILE" }, { "maim", "maim FILE" } } },
	{ "screenshot_region_save", "reg", {
		{ "grim", "grim -g 1,2 3x4 FILE" }, { "gnome-screenshot", "gnome-screenshot -af FILE" },
		{ "spectacle", "spectacle -bnro FILE" }, { "gdbus" }, { "maim", "maim -s FILE" } } },
	{ "screenshot_window_save", "win", {
		{ "gnome-screenshot", "gnome-screenshot -wf FILE" }, { "spectacle", "spectacle -bnao FILE" },
		{ "maim", "maim -i 77 FILE" } } },
}

local COPIES = {
	{ "screenshot_fullscreen_clipboard", {
		{ "grim" }, { "gnome-screenshot", "gnome-screenshot -c" }, { "spectacle", "spectacle -bnc" },
		{ "maim" } } },
	{ "screenshot_region_clipboard", {
		{ "grim" }, { "gnome-screenshot", "gnome-screenshot -ac" }, { "spectacle", "spectacle -bnrc" },
		{ "maim" } } },
	{ "screenshot_window_clipboard", {
		{ "gnome-screenshot", "gnome-screenshot -wc" }, { "spectacle", "spectacle -bnac" }, { "maim" } } },
}

helpers.describe("screenshots: saving a capture", function()
	for _, case in ipairs(SAVES) do
		helpers.it(case[1] .. " keeps the first picture a candidate produces, in order", function()
			for position, candidate in ipairs(case[3]) do
				local run = capture(case[1], { candidate[1] })
				assert_answers(run, candidate, position)
				helpers.assert_eq(#run.files, 1, candidate[1])
				helpers.assert_eq(run.files[1].text, "by " .. candidate[1])
				local name = run.files[1].name
				helpers.assert_true(name:match("^ergopti_" .. case[2]
					.. "_%d%d%d%d%-%d%d%-%d%d_%d%d%-%d%d%-%d%d%.%w+%.png$") ~= nil, name)
			end
		end)

		helpers.it(case[1] .. " leaves no file when every candidate fails", function()
			local run = capture(case[1], {})
			helpers.assert_eq(#captures(run), #case[3])
			helpers.assert_eq(run.succeeded, false)
			helpers.assert_eq(#run.files, 0)
		end)
	end

	helpers.it("draws a region into the file a workflow names", function()
		local run = capture("region", { "maim" })
		helpers.assert_true(run.succeeded)
		helpers.assert_eq(run.files, { { name = "step.png", text = "by maim" } })
	end)
end)

helpers.describe("screenshots: copying a capture", function()
	for _, case in ipairs(COPIES) do
		helpers.it(case[1] .. " fills the clipboard from the first working candidate", function()
			for position, candidate in ipairs(case[2]) do
				local run = capture(case[1], { candidate[1] })
				assert_answers(run, candidate, position)
				helpers.assert_eq(run.clipboard, "by " .. candidate[1])
			end
		end)

		helpers.it(case[1] .. " keeps the clipboard when every candidate fails", function()
			local run = capture(case[1], {})
			helpers.assert_eq(run.succeeded, false)
			helpers.assert_eq(run.clipboard, "previous", "half a picture is never copied")
		end)
	end

	helpers.it("hands each capture to the clipboard of its display server", function()
		for _, case in ipairs({ { "grim", "wl-copy --type image/png" },
			{ "maim", "xclip -selection clipboard -t image/png" } }) do
			local run = capture("screenshot_fullscreen_clipboard", { case[1] })
			helpers.assert_eq(run.calls[#run.calls], case[2])
		end
	end)
end)
