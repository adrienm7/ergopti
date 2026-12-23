--- core/ui/engine/window_opener.lua

--- ==============================================================================
--- MODULE: Window Opener (macOS)
--- DESCRIPTION:
--- An action that opens one window. The window is named, not required: what its
--- own rows run reaches the menu and the actions again, which would close an
--- import cycle.
--- ==============================================================================

--- @param module_name string The window module, whose open() takes no argument here.
--- @return function
return function(module_name)
	return function() return require(module_name).open() end
end
