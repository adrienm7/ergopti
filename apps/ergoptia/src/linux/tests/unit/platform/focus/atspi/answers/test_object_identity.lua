--- tests/unit/platform/focus/atspi/answers/test_object_identity.lua

--- ==============================================================================
--- MODULE: Native Object Identity and Name Tests
--- DESCRIPTION:
--- A field is only ever designated by its unique bus name and its object path,
--- copied after the library confirmed the type of what is read. A name is copied
--- and its memory given back; a failed read is told apart from an empty name.
--- ==============================================================================

local helpers = require("tests.helpers")
local Library = require("tests.support.platform.atspi_answers_library")
local Native = require("tests.support.platform.atspi_answers_native")

local IDENTITY, NAME = "platform.focus.atspi_native_identity", "platform.focus.atspi.object_name"

--- Captures the identity of one node, nil included.
local function capture(node)
	local identity
	Native.with(Library.new(), function() identity = require(IDENTITY).capture(node) end)
	return identity
end

helpers.describe("native object identity", function()
	helpers.it("copies the unique bus name and the path of an accessible", function()
		helpers.assert_eq(capture(Library.node({ bus = ":1.7", path = "/org/a11y/7" })),
			{ native_bus_name = ":1.7", native_object_path = "/org/a11y/7" })
		helpers.assert_eq(capture(Library.node({ bus = ":12.345", path = "/" })),
			{ native_bus_name = ":12.345", native_object_path = "/" })
	end)

	helpers.it("answers nothing for an object it cannot designate exactly", function()
		helpers.assert_nil(capture(nil), "no object")
		local cases = {
			{ "another type of object", { kind = "text" } },
			{ "no application", { app = false } },
			{ "no path", { path = false } },
			{ "an application of another type", { app = { kind = "text", bus_name = ":1.7" } } },
			{ "an application without a bus name", { app = { kind = "application" } } },
			{ "a well-known name", { bus = "org.a11y.Bus" } },
			{ "a name with something before", { bus = "x:1.7" } },
			{ "a name with something after", { bus = ":1.7x" } },
			{ "half a unique name", { bus = ":1" } },
			{ "a relative path", { path = "node/7" } },
			{ "an empty path", { path = "" } },
		}
		for _, case in ipairs(cases) do
			local node = Library.node(case[2])
			-- The C fields hold NULL, which reads as nil.
			if node.app == false then node.app = nil end
			if case[2].path == false then node.path = nil end
			helpers.assert_nil(capture(node), case[1])
		end
	end)
end)

--- Reads the name of one node, whose reference the caller holds.
local function read(node, fault)
	local native, name = Library.new(node), nil
	native.faults.atspi_accessible_get_name = fault
	Native.with(native, function()
		name = require(NAME).read(native.lend(node))
		native.give_back(node)
	end)
	return name
end

helpers.describe("native object name", function()
	helpers.it("copies a name, and tells no name from a failed read", function()
		helpers.assert_eq(read(Library.node({ name = "Inbox — Mail" })), "Inbox — Mail")
		helpers.assert_eq(read(Library.node({ name = "" })), "")
		helpers.assert_eq(read(Library.node({})), "", "an object without a name")
		helpers.assert_nil(read(Library.node({ name = "Inbox" }), {}), "the application gave an error")
	end)
end)

helpers.describe("native readers without their libraries", function()
	--- What the two modules offer once one library cannot be opened.
	local function offered(missing)
		local native, offers = missing and Library.new() or nil, nil
		if native and missing ~= "declarations" then native.libraries[missing] = nil end
		if missing == "declarations" then native.ffi.cdef = function() error("attempt to redefine") end end
		Native.with(native, function()
			offers = { capture = require(IDENTITY).capture, read = require(NAME).read }
		end)
		return { capture = offers.capture ~= nil, read = offers.read ~= nil }
	end

	helpers.it("load all the same, and offer nothing they could not do", function()
		helpers.assert_eq(offered("libdbus-1.so.3"), { capture = true, read = true }, "a library they do not use")
		helpers.assert_eq(offered(nil), { capture = false, read = false }, "no ffi")
		helpers.assert_eq(offered("declarations"), { capture = false, read = false }, "refused declarations")
		helpers.assert_eq(offered("libatspi.so.0"), { capture = false, read = false })
		helpers.assert_eq(offered("libgobject-2.0.so.0"), { capture = false, read = true })
		helpers.assert_eq(offered("libglib-2.0.so.0"), { capture = true, read = false })
	end)
end)
