--- tests/unit/gestures/engine/actions/system/test_finder_actions.lua

--- ==============================================================================
--- MODULE: Actions On What Finder Shows
--- DESCRIPTION:
--- Runs the actions on the Finder selection and the Finder folder of a modeled
--- Mac and reads the files back: each selected file is changed and no other, a
--- new text file never replaces one, Terminal opens where the user is, and a
--- selection or a folder that cannot be read changes nothing and says so.
--- ==============================================================================

local helpers = require("tests.helpers")
local Mac = require("tests.support.gestures.mac_host")

local PARENT = "shortcut_bindings"
local DESKTOP = "/Users/ana/Desktop/"
local QUARANTINE = "com.apple.quarantine"

--- The two actions on selected files.
local ON_FILES = {
	{ name = "remove_quarantine_selection", label = "Remove the quarantine",
		done = "Remove the quarantine from %d item(s)", changed = function(file) return file[QUARANTINE] == nil end },
	{ name = "make_executable_selection", label = "Make executable",
		done = "Make %d item(s) executable", changed = function(file) return file.executable == true end },
}

--- Three quarantined files, the first ones selected.
local function files_with(selected)
	local names = { "/Users/ana/run me.sh", '/Users/ana/a "b"\\c.pkg', "/Users/ana/other.txt" }
	local state = { files = {}, selection = {} }
	for index, path in ipairs(names) do
		state.files[path] = { [QUARANTINE] = "0081" }
		if index <= selected then state.selection[index] = path end
	end
	return state, names
end

helpers.describe("the files selected in Finder", function()
	for _, action in ipairs(ON_FILES) do
		for _, selected in ipairs({ 1, 2 }) do
			helpers.it(action.name .. " changes the " .. selected .. " selected and no other", function()
				local state, names = files_with(selected)
				Mac.run(function(System, mac)
					helpers.assert_eq(System[action.name](PARENT), true)
					mac.settle()
					for index, path in ipairs(names) do
						helpers.assert_eq(action.changed(mac.files[path]), index <= selected, path)
					end
					mac.says("success", action.done:format(selected))
					helpers.assert_eq(mac.asked, {
						{ label = action.label .. " (read the Finder selection)", parent = PARENT },
						{ label = action.done:format(selected), parent = PARENT },
					})
					helpers.assert_eq({ mac.notices, mac.lines("error") }, { {}, {} })
				end, state)
			end)
		end

		helpers.it(action.name .. " with nothing selected tells the user", function()
			Mac.run(function(System, mac)
				System[action.name](PARENT)
				mac.settle()
				helpers.assert_eq(mac.notices, { "system_actions.no_file_selected" })
				mac.says("info", action.label, "nothing is selected")
				helpers.assert_eq(#mac.asked, 1, "no command runs without a file")
				helpers.assert_eq(mac.lines("error"), {})
			end)
		end)

		helpers.it(action.name .. " changes nothing when the selection cannot be read", function()
			for _, case in ipairs({
				{ answer = { false, '{"/Users/ana/run me.sh"}', "denied" }, says = "selection could not be read" },
				{ answer = { true, "/Users/ana/run me.sh", "" }, says = "unreadable Finder selection (not_a_list)" },
				{ answer = { true, '{"run me.sh"}', "" }, says = "unreadable Finder selection (relative_path)" },
			}) do
				Mac.run(function(System, mac)
					mac.answers = { case.answer }
					System[action.name](PARENT)
					mac.settle()
					mac.says("error", action.label, case.says)
					helpers.assert_eq(#mac.asked, 1)
					helpers.assert_eq(mac.notices, {})
				end, (files_with(1)))
			end
		end)

		helpers.it(action.name .. " says when it cannot ask Finder", function()
			Mac.run(function(System) helpers.assert_eq(System[action.name](PARENT), false) end, { refuse_start = true })
		end)
	end
end)

--- The two actions on the folder Finder shows.
local ON_FOLDER = {
	{ name = "open_terminal_here", label = "Open a terminal here" },
	{ name = "new_text_file_here", label = "New text file here" },
}

helpers.describe("the folder Finder shows", function()
	helpers.it("open_terminal_here opens Terminal in it", function()
		for _, folder in ipairs({ DESKTOP, "/Volumes/USB", "/" }) do
			Mac.run(function(System, mac)
				helpers.assert_eq(System.open_terminal_here(PARENT), true)
				mac.settle()
				helpers.assert_eq(mac.opened, { "-a Terminal " .. folder:gsub("/*$", "") .. "/" })
				mac.says("success", "Open Terminal in the Finder folder")
				helpers.assert_eq(mac.asked[1], { label = "Open a terminal here (read the Finder folder)", parent = PARENT })
				helpers.assert_eq(mac.asked[2].parent, PARENT)
			end, { folder = folder })
		end
	end)

	helpers.it("new_text_file_here creates an empty file and shows it", function()
		Mac.run(function(System, mac)
			helpers.assert_eq(System.new_text_file_here(PARENT), true)
			mac.settle()
			local path = DESKTOP .. Mac.NEW_FILE_NAME .. ".txt"
			helpers.assert_eq(mac.files, { [path] = { content = "" } })
			helpers.assert_eq(mac.opened, { "-R " .. path })
			mac.says("info", path)
			mac.says("success", "Reveal the new text file")
			helpers.assert_eq(mac.asked[1], { label = "New text file here (read the Finder folder)", parent = PARENT })
			helpers.assert_eq(mac.asked[2].parent, PARENT)
			helpers.assert_eq(mac.lines("error"), {})
		end)
	end)

	for _, action in ipairs(ON_FOLDER) do
		helpers.it(action.name .. " without a readable folder does nothing and tells the user", function()
			for _, answer in ipairs({
				{ false, '{"/Users/ana/Desktop/"}', "denied" }, { true, "{}", "" }, { true, DESKTOP, "" },
				{ true, '{"/Users/ana/Desktop/", "/Users/ana/"}', "" },
			}) do
				Mac.run(function(System, mac)
					mac.answers = { answer }
					System[action.name](PARENT)
					mac.settle()
					mac.says("error", action.label, "folder could not be read")
					helpers.assert_eq(mac.notices, { "system_actions.no_folder" })
					helpers.assert_eq({ #mac.asked, mac.files }, { 1, {} })
				end)
			end
		end)

		helpers.it(action.name .. " says when it cannot ask Finder", function()
			Mac.run(function(System) helpers.assert_eq(System[action.name](PARENT), false) end, { refuse_start = true })
		end)
	end
end)

helpers.describe("the name of the new text file", function()
	--- A desktop where the first `count` names are taken.
	local function taken(count)
		local files = {}
		for index = 1, count do
			local name = index == 1 and Mac.NEW_FILE_NAME or Mac.NEW_FILE_NAME .. " " .. index
			files[DESKTOP .. name .. ".txt"] = { content = "kept" }
		end
		return files
	end

	helpers.it("is the first free one, and no file is replaced", function()
		for _, count in ipairs({ 1, 2, 99 }) do
			Mac.run(function(System, mac)
				System.new_text_file_here(PARENT)
				mac.settle()
				local path = DESKTOP .. Mac.NEW_FILE_NAME .. " " .. (count + 1) .. ".txt"
				helpers.assert_eq(mac.files[path], { content = "" })
				helpers.assert_eq(mac.opened, { "-R " .. path })
				helpers.assert_eq(mac.files[DESKTOP .. Mac.NEW_FILE_NAME .. ".txt"].content, "kept")
			end, { files = taken(count) })
		end
	end)

	helpers.it("a folder that holds a hundred of them gets no other", function()
		Mac.run(function(System, mac)
			System.new_text_file_here(PARENT)
			mac.settle()
			helpers.assert_eq(mac.tried, 100)
			mac.says("error", "All 100 new text files are taken", DESKTOP)
			helpers.assert_eq({ mac.opened, mac.lines("info") }, { {}, {} })
		end, { files = taken(100) })
	end)

	helpers.it("a folder that refuses files is told with its reason, and tried once", function()
		Mac.run(function(System, mac)
			System.new_text_file_here(PARENT)
			mac.settle()
			helpers.assert_eq(mac.tried, 1)
			mac.says("error", DESKTOP, "could not be created", "read-only disk")
			helpers.assert_eq({ mac.files, mac.opened, #mac.asked }, { {}, {}, 1 })
		end, { refuse_files = "read-only disk" })
	end)
end)
