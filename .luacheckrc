std = "lua51"
max_line_length = 120
exclude_files = { ".luarocks", ".cache", ".venv", "dist" }
files["spec"] = { std = "+busted" }

ignore = {
  "212/self", -- unused self in widget scripts and module callbacks
}

-- Globals the addons set. Each addon's own names start with its folder name.
globals = {
  -- OneForAll_TargetFinder
  "BINDING_HEADER_ONEFORALLTARGETFINDER",
  "BINDING_NAME_ONEFORALLTARGETFINDER_FIND_HOVER",
  "OneForAllTargetFinder_FindHover",
  "OneForAllTargetFinderDB",
  "SLASH_ONEFORALLTARGETFINDER1",
  "SLASH_ONEFORALLTARGETFINDER2",
  "SLASH_ONEFORALLTARGETFINDER3",
  -- Shared
  "SlashCmdList",
  "StaticPopupDialogs",
}

read_globals = {
  -- WoW API
  "ACCEPT",
  "C_ChatInfo",
  "C_FriendList",
  "C_Map",
  "DECLINE",
  "IsInGroup",
  "IsInRaid",
  "StaticPopup_Hide",
  "StaticPopup_Show",
  "UnitIsUnit",
  "C_Minimap",
  "CreateVector2D",
  "GetCVar",
  "GetPlayerFacing",
  "LibQuestieDB",
  "MenuUtil",
  "UnitClass",
  "UnitFactionGroup",
  "UnitIsTapDenied",
  "SetRaidTarget",
  "GetRaidTargetIndex",
  "UnitPosition",
  "ToggleWorldMap",
  "C_Texture",
  "hooksecurefunc",
  "WorldMapFrame",
  "C_QuestLog",
  "C_Timer",
  "CreateFrame",
  "CreateMacro",
  "Enum",
  "EditMacro",
  "GetMacroIndexByName",
  "InCombatLockdown",
  "IsLoggedIn",
  "IsShiftKeyDown",
  "issecretvalue",
  "PickupMacro",
  "time",
  "TargetFrame",
  "TooltipDataProcessor",
  "UIParent",
  "UnitExists",
  "UnitIsPlayer",
  "UnitName",
  "UnitPlayerControlled",
  "GameTooltip",
  "GetCursorPosition",
  "Menu",
  "Minimap",
  "UISpecialFrames",
  "GetActionInfo",
  "GetBindingKey",
  "GetBindingText",
  "KeyBindingFrame",
  "KeyBindingFrame_LoadUI",
  "ShowUIPanel",
  -- Other addons
  "OneForAll_API", -- OneForAll's public API (its API.md)
  "CrazyJackUtilsDB", -- read once, to bring a player's find list over
  "ItemDB", -- QuestieDB
  "NpcDB",
  "QuestDB",
  -- FrameXML
  "InterfaceOptions_AddCategory",
  "InterfaceOptionsFrame_OpenToCategory",
  "Settings",
}
