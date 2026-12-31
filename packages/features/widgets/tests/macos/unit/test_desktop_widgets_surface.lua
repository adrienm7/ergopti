--- tests/unit/widgets/test_desktop_widgets_surface.lua

--- The canvases of the desktop widgets: what each shape becomes, the level and the
--- mouse of a widget, its drag and its resize, and the end of its canvas.
local helpers = require("tests.helpers")
local Contract = require("tests.lua.widgets.widget_surface_contract")
local spec_of, shape_of = Contract.spec_of, Contract.shape_of

-- What the stand-in measures: each letter is this share of its size, a line this one.
local LETTER = 0.5
local RISE, FALL = 0.8, 0.2

--- @return table surface, table world
local function surface()
	local world = { canvases = {}, mouse = { x = 0, y = 0 }, buttons = {}, keys = {}, menus = {}, later = {} }
	local hs = {
		drawing = { getTextDrawingSize = function(text, style) return { w = #text * style.size * LETTER, h = style.size } end },
		styledtext = { fontInfo = function(font)
			return { ascender = font.size * RISE, descender = -font.size * FALL, leading = 0 }
		end },
		mouse = { absolutePosition = function() return { x = world.mouse.x, y = world.mouse.y } end },
		screen = {},
		eventtap = { checkMouseButtons = function() return world.buttons end, checkKeyboardModifiers = function() return world.keys end },
		menubar = { new = function(is_in_bar)
			local item = { is_in_bar = is_in_bar }
			function item:setMenu(rows) self.rows = rows end
			function item:popupMenu(at) self.at = at end
			function item:delete() self.is_deleted = true end
			world.menus[#world.menus + 1] = item
			return item
		end },
		canvas = { windowLevels = { floating = 3, desktopIcon = -20 } },
	}
	function hs.canvas.new(frame)
		local canvas = { at = frame, is_shown = false }
		for name, field in pairs({ behavior = "spaces", mouseCallback = "callback", frame = "at", level = "height",
			replaceElements = "elements" }) do
			canvas[name] = function(self, value) self[field] = value return self end
		end
		function canvas:canvasMouseEvents(...) self.events = { ... } end
		function canvas:topLeft(at) self.moved = at end
		function canvas:show() self.is_shown = true end
		function canvas:delete() self.is_deleted = true end
		world.canvases[#world.canvases + 1] = canvas
		return canvas
	end
	world.hs = hs
	local module
	helpers.with_fresh_modules({ "widgets.adapters.widget_surface", "core.events.timer_scheduler" }, function()
		local before = _G.hs
		package.loaded["core.events.timer_scheduler"] = { after = function(_, run) world.later[#world.later + 1] = run end }
		_G.hs = hs
		local is_loaded, loaded = pcall(require, "widgets.adapters.widget_surface")
		_G.hs = before
		if not is_loaded then error(loaded, 0) end
		module = loaded
	end)
	return module, world
end

local function paints()
	helpers.it("paints only the ground translucent, so no text loses its contrast", function()
		local module = surface()
		local elements = module.elements(spec_of({ shape_of("box", { color = "ground" }), shape_of("box") }))
		helpers.assert_eq(elements[1].fillColor.alpha, 0.8)
		helpers.assert_eq(elements[1].fillColor.hex, "#102030")
		helpers.assert_eq(elements[2].fillColor.alpha, 1)
		helpers.assert_eq(elements[2].frame.w, 100)
		helpers.assert_eq(elements[2].roundedRectRadii.xRadius, 10)
	end)

	helpers.it("draws a ring from the top, clockwise, inside its box", function()
		local module = surface()
		local ring = module.elements(spec_of({ shape_of("ring", { h = 1000, turn = -90, sweep = 90 }) }))[1]
		local first, last = ring.coordinates[1], ring.coordinates[#ring.coordinates]
		helpers.assert_true(math.abs(first.x - 50) < 0.001 and math.abs(first.y - 5) < 0.001, "it starts at the top")
		helpers.assert_true(math.abs(last.x - 95) < 0.001 and math.abs(last.y - 50) < 0.001, "it turns to the right")
		helpers.assert_eq(ring.strokeWidth, 10)
	end)

	helpers.it("makes a text smaller rather than cutting it, and puts it on its line", function()
		local module = surface()
		local fits = module.elements(spec_of({ shape_of("text", { text = "12", foot = 300, align = "end" }) }))[1]
		helpers.assert_eq(fits.textSize, 10)
		helpers.assert_eq(fits.frame.x, 90)
		helpers.assert_eq(fits.frame.y, 22)
		local long = module.elements(spec_of({ shape_of("text", { text = ("a"):rep(40), foot = 300 }) }))[1]
		helpers.assert_eq(long.textSize, 5)
	end)

	helpers.it("makes a note smaller until its lines and its longest word fit, down to its least size", function()
		local module = surface()
		Contract.note(helpers, function(shape) return module.elements(spec_of({ shape }))[1].textSize end, 0.1)
	end)
end

local function stands()
	helpers.it("lies on the desktop or above the windows, and lets the mouse through once locked", function()
		local module, world = surface()
		module.show(1, spec_of({}))
		local canvas = world.canvases[1]
		helpers.assert_eq(canvas.height, -19)
		helpers.assert_eq(canvas.is_shown, true)
		helpers.assert_eq(canvas.events[1], true)
		module.show(1, spec_of({}, { above = true, locked = true }))
		helpers.assert_eq(#world.canvases, 1, "a widget keeps its canvas")
		helpers.assert_eq(canvas.height, 3)
		for i = 1, 4 do helpers.assert_eq(canvas.events[i], false) end
	end)

	helpers.it("follows the mouse: moved, dropped, resized by its corner", function()
		local module, world = surface()
		local function tell(message, x, y)
			local canvas = world.canvases[1]
			canvas.callback(canvas, message, nil, x or 5, y or 5)
		end
		Contract.drag(helpers, module, {
			down = function(x, y)
				world.mouse = { x = 0, y = 0 }
				tell("mouseDown", x, y)
			end,
			move = function(dx, dy)
				world.mouse = { x = dx, y = dy }
				tell("mouseMove")
			end,
			up = function() tell("mouseUp") end,
			moved_to = function() return world.canvases[1].moved.x end,
		})
	end)

	helpers.it("opens a menu on a right click, or a click with Control, once the click is over", function()
		for _, held in ipairs({ { buttons = { right = true }, keys = {} }, { buttons = { left = true }, keys = { ctrl = true } } }) do
			local module, world = surface()
			local function tell(message, x, y)
				local before = _G.hs
				_G.hs = world.hs
				world.canvases[1].callback(world.canvases[1], message, nil, x, y)
				_G.hs = before
			end
			world.buttons, world.keys = held.buttons, held.keys
			Contract.menu(helpers, module, {
				right = function(x, y)
					world.mouse = { x = 105, y = 55 }
					tell("mouseDown", x, y)
					helpers.assert_eq(#world.menus, 0)
					local before = _G.hs
					_G.hs = world.hs
					world.later[1]()
					_G.hs = before
				end,
				move = function(dx, dy) tell("mouseMove", dx, dy) end,
				titles = function()
					local titles = {}
					for i, row in ipairs(world.menus[1].rows) do titles[i] = row.title end
					return titles
				end,
				choose = function(i) world.menus[1].rows[i].fn() end,
			})
			helpers.assert_eq(world.menus[1].is_in_bar, false)
			helpers.assert_eq(world.menus[1].at.x, 105)
			helpers.assert_eq(world.menus[1].is_deleted, true)
		end
	end)
end

local function ends()
	helpers.it("ends with its widget: a late event of its canvas does nothing", function()
		local module, world = surface()
		local told = 0
		module.listen({ dropped = function() told = told + 1 end, moving = function() told = told + 1 end })
		module.show(1, spec_of({}))
		local canvas = world.canvases[1]
		canvas.callback(canvas, "mouseDown", nil, 5, 5)
		module.close(1)
		module.close(1)
		helpers.assert_eq(canvas.is_deleted, true)
		canvas.callback(canvas, "mouseUp", nil, 5, 5)
		helpers.assert_eq(told, 0)
	end)

	helpers.it("lists the main screen first, in whole points", function()
		local module, world = surface()
		local function screen(name, x)
			return { frame = function() return { x = x, y = 24.5, w = 1000.5, h = 700 } end,
				getUUID = function() return nil end, name = function() return name end }
		end
		local left, main = screen("left", -1000), screen("main", 0)
		world.hs.screen.primaryScreen = function() return main end
		world.hs.screen.allScreens = function() return { left, main } end
		local screens = module.screens()
		helpers.assert_eq(screens[1].name .. "," .. screens[2].name, "main,left")
		helpers.assert_eq(screens[1].area.y .. "," .. screens[1].area.w, "25,1000")
		world.hs.screen.allScreens = function() return nil end
		helpers.assert_eq(#module.screens(), 0)
	end)
end

helpers.describe("the canvases of the desktop widgets", function()
	paints()
	stands()
	ends()
end)
