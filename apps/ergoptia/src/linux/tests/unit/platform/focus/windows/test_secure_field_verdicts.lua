--- tests/unit/platform/focus/windows/test_secure_field_verdicts.lua

--- ==============================================================================
--- MODULE: Password Field Verdict Tests
--- DESCRIPTION:
--- Every way a verdict on the focused field is published or refused, what the
--- log says while text is withheld, and which controls are a browser's address
--- bar.
--- ==============================================================================

local helpers = require("tests.helpers")
local Session = require("tests.support.platform.focus_windows.session")

local TAG = "platform.focus.secure_field_detector"
local PASSWORD, TEXT = 40, 61

--- Opens a private detector.
--- @param focus table|nil The accessibility reader.
--- @return table detector, table lines
local function open(focus)
	local logger, lines = Session.logger()
	return Session.load(TAG, { ["core.logger.engine.shim"] = logger, ["platform.focus.atspi_focus"] = focus or {} }), lines
end

helpers.describe("password field: a reading of the focused field", function()
	helpers.it("comes from the accessibility bus unless a case replaces it", function()
		local detector = open({ get_role = function() return TEXT, true end })
		helpers.assert_eq({ detector.refresh() }, { true, "insecure" })
		detector._set_probe_for_test(function() return PASSWORD, true end)
		helpers.assert_eq({ detector.refresh() }, { true, "secure" })
		for _, nothing in ipairs({ false, "probe" }) do
			detector._set_probe_for_test(nothing or nil)
			helpers.assert_eq({ detector.refresh() }, { true, "insecure" })
		end
	end)

	helpers.it("is unknown without a conclusive role, whatever it was before", function()
		local answer = {}
		local detector = open({ get_role = function()
			if answer.raise then error("bus lost", 0) end
			return answer.role, answer.conclusive
		end })
		for name, refused in pairs({ ["not conclusive"] = { role = TEXT, conclusive = false }, ["said otherwise"] = { role = TEXT, conclusive = "yes" },
			["no role"] = { conclusive = true }, ["raised"] = { raise = true } }) do
			answer = { role = TEXT, conclusive = true }
			detector.refresh()
			answer = refused
			helpers.assert_eq({ detector.refresh() }, { false, "unknown" }, name)
			helpers.assert_eq({ detector.getVerdict(), detector.isSecureField() }, { "unknown", true }, name)
		end
	end)

	helpers.it("belongs to the focus it was asked for", function()
		local detector, lines
		local moved = false
		detector, lines = open({ get_role = function()
			if moved then detector.invalidateFocus() end
			return TEXT, true
		end })
		helpers.assert_eq(detector.currentEpoch(), 0)
		helpers.assert_eq({ detector.refresh(0) }, { true, "insecure" })
		helpers.assert_eq({ detector.invalidateFocus(), detector.currentEpoch() }, { 1, 1 })
		helpers.assert_eq({ detector.refresh("1") }, { true, "insecure" })
		helpers.assert_eq({ detector.refresh(0) }, { false, "insecure" }, "an old answer leaves the current verdict")
		moved = true
		helpers.assert_eq({ detector.refresh() }, { false, "unknown" }, "the focus moved during the reading")
		helpers.assert_eq(Session.written(lines), { "debug " .. TAG, "debug " .. TAG })
	end)
end)

helpers.describe("password field: what the log says", function()
	helpers.it("warns once with the cause, traces the rest, and says when text resumes", function()
		local raise, conclusive = false, false
		local detector, lines = open({ get_role = function()
			if raise then error("bus lost", 0) end
			return TEXT, conclusive
		end })
		detector.refresh()
		detector.refresh()
		conclusive = true
		detector.refresh()
		detector.refresh()
		raise = true
		detector.refresh()
		detector.refresh()
		helpers.assert_eq(Session.written(lines),
			{ "warn " .. TAG, "debug " .. TAG, "info " .. TAG, "warn " .. TAG, "debug " .. TAG })
		for index, cause in pairs({ [1] = "inconclusive", [2] = "inconclusive", [3] = "insecure", [4] = "bus lost", [5] = "bus lost" }) do
			helpers.assert_contains(lines[index].text, cause)
		end
	end)
end)

helpers.describe("password field: a role the focus watcher publishes", function()
	helpers.it("is accepted for the current focus", function()
		local detector = open()
		for _, case in ipairs({ { TEXT, nil, "insecure" }, { 0, nil, "insecure" }, { PASSWORD, nil, "secure" }, { PASSWORD, false, "secure" },
			{ TEXT, false, "insecure" }, { TEXT, true, "secure" } }) do
			helpers.assert_eq(detector.publishFocus(case[1], detector.invalidateFocus(), case[2]), true)
			helpers.assert_eq(detector.getVerdict(), case[3], "role " .. case[1] .. ", protected " .. tostring(case[2]))
			helpers.assert_eq(detector.isSecureField(), case[3] == "secure")
		end
	end)

	helpers.it("is refused for another focus, or when it is no role or no policy", function()
		local detector = open()
		local epoch = detector.invalidateFocus()
		for _, case in ipairs({ { TEXT, epoch - 1 }, { TEXT, nil }, { "61", epoch }, { -1, epoch }, { 1.5, epoch }, { TEXT, epoch, "no" } }) do
			helpers.assert_eq(detector.publishFocus(case[1], case[2], case[3]), false)
			helpers.assert_eq(detector.getVerdict(), "unknown", tostring(case[1]))
		end
	end)
end)

--- Whether this control of this application is an address bar.
local function is_bar(app, snapshot, conclusive)
	return open({ get_snapshot = function() return snapshot, conclusive ~= false end }).isUrlBar(app)
end

helpers.describe("address bar: which application and control", function()
	helpers.it("is looked for in every known browser, by any spelling of its identity", function()
		for _, app in ipairs({ "brave-browser", "com.brave.Browser", "com.google.Chrome", "com.microsoft.Edge", "com.opera.Opera",
			"com.vivaldi.Vivaldi", "chromium", "Chromium-browser", "Firefox", "google-chrome", "io.github.zen_browser.zen", "microsoft-edge",
			"Opera", "org.chromium.Chromium", "org.mozilla.firefox", "Vivaldi-stable", "zen", "firefox.desktop" }) do
			helpers.assert_eq(is_bar(app, { role = 76 }), true, app)
		end
		for _, app in ipairs({ "org.gnome.TextEditor", "", "firefox.desktop.old", "firefoxadesktop", false, 5 }) do
			helpers.assert_eq(is_bar(app or nil, { role = 76 }), false, tostring(app))
		end
	end)

	helpers.it("is assumed when the browser's control cannot be read", function()
		helpers.assert_eq(is_bar("firefox", { role = TEXT, name = "Email" }, false), true)
		helpers.assert_eq(is_bar("firefox", nil), true)
		helpers.assert_eq(is_bar("firefox", "control"), true)
	end)

	helpers.it("has the role of a text control", function()
		for _, role in ipairs({ 11, 61, 76, 77, 79 }) do
			helpers.assert_eq(is_bar("firefox", { role = role, name = "Address" }), true, "role " .. role)
		end
		for _, role in ipairs({ 40, 83, 95 }) do
			helpers.assert_eq(is_bar("firefox", { role = role, name = "Address" }), false, "role " .. role)
		end
		helpers.assert_eq(is_bar("firefox", { name = "Address" }), false, "no role")
		helpers.assert_eq({ is_bar("firefox", { role = 76 }), is_bar("firefox", { role = 77 }), is_bar("firefox", { role = 79 }) },
			{ true, true, false }, "an autocompletion and an edit bar need no name")
	end)
end)

helpers.describe("address bar: which name", function()
	helpers.it("is recognized in the control's name and attributes, in any case", function()
		for _, word in ipairs({ "Enter ADDRESS", "Location", "Omnibox", "urlbar-input", "URL bar", "the url-bar" }) do
			helpers.assert_eq(is_bar("firefox", { role = TEXT, name = word }), true, word)
			helpers.assert_eq(is_bar("firefox", { role = TEXT, attributes = { id = word } }), true, word .. " as a value")
			helpers.assert_eq(is_bar("firefox", { role = TEXT, attributes = { [word] = 1 } }), true, word .. " as a key")
		end
	end)

	helpers.it("is recognized by its name whatever its attributes say", function()
		helpers.assert_eq(is_bar("firefox", { role = TEXT, name = "Location", attributes = { id = "x", class = "y" } }), true)
	end)

	helpers.it("is not made of two separate words, nor of an ordinary one", function()
		helpers.assert_eq(is_bar("firefox", { role = TEXT, name = "Email", attributes = { id = "login" } }), false)
		helpers.assert_eq(is_bar("firefox", { role = TEXT, name = "add", attributes = { ress = "" } }), false)
		helpers.assert_eq(is_bar("firefox", { role = TEXT }), false, "a control without a name")
	end)
end)

helpers.describe("password applications", function()
	helpers.it("are known by their identity, and an absent one is ordinary", function()
		local detector = open()
		helpers.assert_eq({ detector.isSecureApp("Bitwarden"), detector.isSecureApp("firefox"), detector.isSecureApp("") }, { true, false, false })
		helpers.assert_eq(detector.isSecureApp(nil), false)
	end)
end)
