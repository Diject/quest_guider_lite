local async = require('openmw.async')
local ui = require('openmw.ui')
local util = require('openmw.util')
local core = require('openmw.core')
local input = require('openmw.input')
local I = require('openmw.interfaces')
local vfs = require('openmw.vfs')
local templates = require('openmw.interfaces').MWUI.templates
local customTemplates = require("scripts.quest_guider_lite.ui.templates")

local config = require("scripts.quest_guider_lite.configLib")
local commonData = require("scripts.quest_guider_lite.common")
local playerQuests = require("scripts.quest_guider_lite.playerQuests")
local tracking = require("scripts.quest_guider_lite.trackingLocal")
local localStorage = require("scripts.quest_guider_lite.storage.localStorage")
local menuHandler = require("scripts.quest_guider_lite.menuHandler")
local realTimer = require("scripts.quest_guider_lite.realTimer")
local dialogueTime = require("scripts.quest_guider_lite.dialogueTime")
local keysModule = require("scripts.quest_guider_lite.input.keys")
local contextMenus = require("scripts.quest_guider_lite.ui.contextMenus")

local cacheLib = require("scripts.quest_guider_lite.utils.cache")
local stringLib = require("scripts.quest_guider_lite.utils.string")
local timeLib = require("scripts.quest_guider_lite.timeLocal")
local tableLib = require("scripts.quest_guider_lite.utils.table")
local uiUtils = require("scripts.quest_guider_lite.ui.utils")
local log = require("scripts.quest_guider_lite.utils.log")

local hotkeyMenu = require("scripts.quest_guider_lite.ui.gamepad.hotkeyInfoMenu")
local button = require("scripts.quest_guider_lite.ui.button")
local scrollBox = require("scripts.quest_guider_lite.ui.scrollBox")
local interval = require("scripts.quest_guider_lite.ui.interval")
local checkBox = require("scripts.quest_guider_lite.ui.checkBox")
local contextMenu = require("scripts.quest_guider_lite.ui.contextMenu")
local headerParts = require("scripts.quest_guider_lite.ui.header.headerParts")
local borders = require("scripts.quest_guider_lite.ui.borders")

local questBox = require("scripts.quest_guider_lite.ui.customJournal.questBox")

local l10n = core.l10n(commonData.l10nKey)


---@class questGuider.ui.topicMenuMeta
local topicMenuMeta = {}
topicMenuMeta.__index = topicMenuMeta

topicMenuMeta.menu = nil


topicMenuMeta.getTopicList = function (self)
    return self.menu.layout.content[3].content[1].content[1].content[5]
end

topicMenuMeta.getSearchBar = function (self)
    return self.menu.layout.content[3].content[1].content[1].content[1]
end

topicMenuMeta.getTopicMain = function (self)
    return self.menu.layout.content[3].content[1]
end

topicMenuMeta.getTopicScrollBox = function (self)
    return self:getTopicMain().content[3]
end

topicMenuMeta.getTopicScrollBoxMeta = function (self)
    return self:getTopicMain().content[3].userData.scrollBoxMeta
end

topicMenuMeta.resetTopicListColors = function (self)
    local topicList = self:getTopicList()

    ---@type questGuider.ui.scrollBox
    local topicBoxMeta = topicList.userData.scrollBoxMeta
    local content = topicBoxMeta:getContent()

    for _, elem in ipairs(content) do
        elem.content[1].props.textShadow = false
    end
end

topicMenuMeta.setTextFilter = function (self, value)
    local searchBar = self:getSearchBar()
    self.textFilter = value or ""
    searchBar.content[1].content[1].props.text = self.textFilter
end

topicMenuMeta.setTopicListSelectedFlad = function (self, value)
    self:getTopicList().userData.selected = value
end

topicMenuMeta.getTopicListSelectedFladValue = function (self)
    return self:getTopicList().userData.selected
end

topicMenuMeta.resetTopicListSelection = function (self)
    self:resetTopicListColors()
    self:setTopicListSelectedFlad(nil)
end

topicMenuMeta.clearTopicInfo = function (self)
    local topicInfoSB = self:getTopicScrollBox()
    if not topicInfoSB then return end

    topicInfoSB.name = nil

    ---@type questGuider.ui.scrollBox
    local sBoxMeta = topicInfoSB.userData.scrollBoxMeta
    if not sBoxMeta then return end
    sBoxMeta:clearContent()
end


topicMenuMeta.addToHistory = function (self, topicId)
    if self.menuHistory[self.menuHistoryIndex] ~= topicId then
        if self.menuHistoryIndex ~= #self.menuHistory then
            for i = self.menuHistoryIndex + 1, #self.menuHistory do
                self.menuHistory[i] = nil
            end
        end

        table.insert(self.menuHistory, topicId)
        self.menuHistoryIndex = #self.menuHistory
    end
end


topicMenuMeta.jumpInHistory = function (self, value)
    local nextTopicId = self.menuHistory[self.menuHistoryIndex + value]
    if not nextTopicId then return end

    self.menuHistoryIndex = self.menuHistoryIndex + value
    self:setTextFilter()
    self:fillTopicsContent()
    self:selectTopic(nextTopicId)
end


topicMenuMeta.selectTopic = function (self, topicId, force)
    local params = self.params

    localStorage.data.lastSelectedTopic = topicId

    local topic = topicId and playerQuests.getTopicData(topicId)
    if topic == nil then
        self:resetTopicListSelection()
        self:clearTopicInfo()
        return
    end

    ---@type questGuider.ui.scrollBox
    local topicListSBMeta = self:getTopicList().userData.scrollBoxMeta
    local qListContent = topicListSBMeta:getContent()

    local qMainLay = self:getTopicMain()

    local succ, selectedLayout = pcall(function() return qListContent[topicId] end)
    if not succ or not selectedLayout then
        if force and self.textFilter ~= "" then
            self:setTextFilter()
            self:fillTopicsContent()
            self:selectTopic(topicId)
            return
        end
        self:clearTopicInfo()
        self:setTopicListSelectedFlad(nil)
        return
    end

    if (selectedLayout.userData.heightInList or 0) < topicListSBMeta:getScrollPosition()
            or (selectedLayout.userData.heightInList or 0) > (topicListSBMeta:getScrollPosition() + topicListSBMeta:getSize().y) then
        topicListSBMeta:setScrollPosition((selectedLayout.userData.heightInList or 0) - topicListSBMeta:getSize().y / 2)
    end

    local function applyTextShadow()
        selectedLayout.content[1].props.textShadow = true
        selectedLayout.content[1].props.textShadowColor = config.data.ui.shadowColor
    end

    if self:getTopicScrollBox() and self:getTopicScrollBox().name == topicId then
        applyTextShadow()
        return
    end

    local headerSize = util.vector2(self.questInfoPanelSize.x - params.fontSize * 0.5 - 6, (params.fontSize or 18) * 2.5)


    local endIndex = #topic.entries
    local nestedTopics = {}

    local topicData = self.topicData
    local topicList = self.topicList
    local topicIdByLowerName = self.topicIdByLowerName

    local contextMenuDialogues = {}

    local loadedAll = false
    local function updateTopicText(topicInfoContent, loadMore)
        if loadMore and loadedAll then return end

        ---@type questGuider.ui.scrollBox
        local topicSBMeta = self:getTopicScrollBox().userData.scrollBoxMeta
        local mainFlex = topicSBMeta:getMainFlex()

        if not topicInfoContent then
            topicInfoContent = topicSBMeta:getContent()
        end

        local success, pcallRes = pcall(function ()
            return topicInfoContent[3]
        end)
        if not success or not pcallRes then return end

        local headerElem = topicInfoContent[1]
        local btnElem = topicInfoContent[3].content[1]
        local textElem = topicInfoContent[4].content[2]
        local buttonFlex = topicInfoContent[2]

        headerElem.props.text = uiUtils.colorize(topic.name, self.textFilter,
            "#"..config.data.ui.selectionColor:asHex(), "#"..config.data.ui.defaultColor:asHex())

        local actorNames = {}

        -- local textLinks = {}

        local newText = ""

        mainFlex.userData = mainFlex.userData or {}

        if loadMore then
            newText = "\n"

            endIndex = util.clamp(endIndex, 0, #topic.entries)
            local startIndex = math.max(1, endIndex - config.data.journal.maxTopicEntriesInTopicMenu + 1)

            if startIndex == 1 then
                btnElem.props.visible = false
                loadedAll = true
            else
                btnElem.props.visible = true
            end

            for i = startIndex, endIndex do
                local entry = topic.entries[i]
                if entry then

                    local entryText = stringLib.removeSpecialCharactersFromJournalText(entry.text) or ""

                    local topicPoss = config.data.journal.fuzzyTopicMatching and stringLib.findPhrases(entryText, topicList) or
                        stringLib.findPhrasesExact(entryText, topicList)

                    local linkColor = "#"..config.data.ui.linkColor:asHex()
                    local defaultColor = "#"..config.data.ui.defaultColor:asHex()
                    entryText = uiUtils.colorizeFromPhrasePositions(entryText, topicPoss, linkColor, defaultColor)

                    for id, _ in pairs(topicPoss) do
                        local tId = topicIdByLowerName[id]
                        if not nestedTopics[id] and tId and topicData[tId] then
                            nestedTopics[id] = topicData[tId]
                        end
                    end

                    table.insert(actorNames, entry.actor)
                    newText = string.format("%s\t\t____ID_%s____: \"%s\"\n\n",
                        newText,
                        tostring(#actorNames),
                        entryText
                    )

                    for diaId, _ in pairs(topicPoss) do
                        local dt = topicIdByLowerName[diaId] and topicData[topicIdByLowerName[diaId]] or nil
                        if dt then
                            contextMenuDialogues[dt.name or ""] = dt.id
                        end
                    end

                end
            end

            endIndex = util.clamp(endIndex - config.data.journal.maxTopicEntriesInTopicMenu, 0, #topic.entries)
        end

        local newTextHeight = uiUtils.getTextHeight(newText, params.fontSize, headerSize.x, config.data.journal.textHeightMulRecord, 1, true)
        newTextHeight = math.max(0, newTextHeight - 2 * params.fontSize)

        local oldSize = textElem.props.size
        local newTextElemSize = util.vector2(headerSize.x, oldSize.y + newTextHeight)

        textElem.props.size = newTextElemSize

        local textLen = stringLib.length(newText)

        buttonFlex.content = ui.content{}

        local buttonFlexYPos = 0

        if next(nestedTopics) then

            local nestedTopicsList = tableLib.values(nestedTopics)

            table.sort(nestedTopicsList, function (a, b)
                return a.id < b.id
            end)

            local buttonLineData = {}
            local function placeButtons()
                if not next(buttonLineData) then return end

                local currentStep = params.fontSize * 0.25
                local step = (newTextElemSize.x - currentStep * 2) / #buttonLineData

                for _, tp in ipairs(buttonLineData) do
                    local topicText = tp.name

                    buttonFlex.content:add(
                        button{
                            updateFunc = function ()
                                self:update()
                            end,
                            text = topicText,
                            textSize = params.fontSize,
                            anchor = util.vector2(0.5, 0),
                            position = util.vector2(currentStep + step / 2, buttonFlexYPos),
                            parentScrollBoxUserData = self:getTopicScrollBox().userData,
                            userData = {
                                topicId = tp.id
                            },
                            event = function (layout)
                                self:addToHistory(tp.id)
                                self:setTextFilter()
                                self:fillTopicsContent()
                                self:selectTopic(layout.userData.topicId)
                            end
                        }
                    )

                    currentStep = currentStep + step
                end

                buttonFlexYPos = buttonFlexYPos + params.fontSize * 1.5
            end

            local maxBtnWidt = 0
            local maxBlockWidth = newTextElemSize.x - params.fontSize * 0.5
            for _, tp in ipairs(nestedTopicsList) do
                local topicText = tp.name

                if topicText ~= topic.name then
                    local count = #buttonLineData
                    local textLen = stringLib.length(topicText)
                    local btnWidth = textLen * config.data.journal.textHeightMulRecord * params.fontSize
                    local maxWidth = math.max(maxBtnWidt, btnWidth)

                    if (count * maxWidth) + maxWidth < maxBlockWidth or count == 0 then
                        table.insert(buttonLineData, tp)
                    else
                        placeButtons()
                        buttonLineData = {}
                        table.insert(buttonLineData, tp)
                    end

                    maxBtnWidt = maxWidth
                end
            end

            placeButtons()
        end

        local function replace_ids(str, tbl)
            return (str:gsub("____ID_(%d+)____", function(idx)
                idx = tonumber(idx)
                return string.format("#%s%s#%s", config.data.ui.objectColor:asHex(), tbl[idx] or "", config.data.ui.defaultColor:asHex())
            end))
        end

        newText = replace_ids(newText, actorNames)

        buttonFlex.props.size = util.vector2(newTextElemSize.x, buttonFlexYPos)

        if self.textFilter ~= "" then
            newText = uiUtils.colorizeNested(newText, self.textFilter,
                "#"..config.data.ui.selectionColor:asHex(), "#"..config.data.ui.defaultColor:asHex())
        end

        local contextMenuData = contextMenus.getDialogueTextData(contextMenuDialogues)
        textElem.userData.contextMenuData = next(contextMenuData) and contextMenuData

        textElem.props.text = newText..textElem.props.text
    end


    local topicContent
    topicContent = ui.content{
        {
            type = ui.TYPE.Text,
            props = {
                text = nil,
                textColor = config.data.ui.defaultColor,
                autoSize = false,
                size = headerSize,
                textSize = (params.fontSize or 18) * 1.25,
                multiline = true,
                wordWrap = true,
                textAlignH = ui.ALIGNMENT.Center,
                textAlignV = ui.ALIGNMENT.Center,
            },
        },
        {
            type = ui.TYPE.Widget,
            props = {
            },
            content = ui.content{},
        },
        {
            type = ui.TYPE.Widget,
            props = {
                size = util.vector2(headerSize.x, params.fontSize * 2 + 8),
            },
            content = ui.content{
                button{
                    updateFunc = function ()
                        self:update()
                    end,
                    text = l10n("ellipsis"),
                    textSize = self.params.fontSize,
                    visible = false,
                    anchor = util.vector2(0.5, 1),
                    position = util.vector2(headerSize.x / 2, params.fontSize * 2 + 8),
                    event = function (layout)
                        updateTopicText(nil, true)
                        qMainLay.content[3].userData.scrollBoxMeta:calcContentHeight()
                    end
                },
            },
        },
        {
            type = ui.TYPE.Flex,
            props = {
                autoSize = true,
                horizontal = true,
            },
            content = ui.content{
                interval(params.fontSize * 0.25, 0),
                {
                    type = ui.TYPE.Text,
                    userData = {},
                    props = {
                        text = "",
                        textColor = config.data.ui.defaultColor,
                        autoSize = false,
                        size = util.vector2(headerSize.x, params.fontSize),
                        position = util.vector2(params.fontSize * 0.25, 0),
                        textSize = params.fontSize,
                        multiline = true,
                        wordWrap = true,
                        -- textAlignH = ui.ALIGNMENT.Center,
                    },
                    events = nil,
                },
            },
        },
    }


    qMainLay.content[3] = scrollBox{
        updateFunc = function ()
            self.menu:update()
        end,
        size = self.questInfoPanelSize,
        scrollAmount = self.params.size.y / 5,
        userData = {
            updateText = updateTopicText,
        },
        content = topicContent,
        contentHeight = 0,
        autoOptimize = true,
        hideScrollBtns = true,
        withoutBorders = true,
    }

    topicContent[4].content[2].events = contextMenus.getDialogueTextEvents(self:getTopicScrollBoxMeta())
    updateTopicText(topicContent, true)

    topicContent[3].content[1].userData.parentScrollBoxUserData = self:getTopicScrollBox().userData

    ---@type questGuider.ui.scrollBox
    local sb = qMainLay.content[3].userData.scrollBoxMeta
    sb:calcContentHeight()
    sb:updateContent()

    self:resetTopicListSelection()
    self:setTopicListSelectedFlad(topicId)
    applyTextShadow()

    self:update()
end


topicMenuMeta.update = function(self)
    self.menu:update()
end


---@param topicData questGuider.PlayerJournalTopic
---@param text string
---@return boolean
local function hasText(topicData, text)
    text = stringLib.utf8_lower(text)
    if topicData.id:find(text, 1, true) then
        return true
    end

    for _, dt in pairs(topicData.entries) do
        if stringLib.utf8_lower(dt.text):find(text, 1, true) then return true end
        if stringLib.utf8_lower(dt.actor):find(text, 1, true) then return true end
    end

    return false
end


function topicMenuMeta:fillTopicsContent()
    local params = self.params

    local qList = self:getTopicList()
    ---@type questGuider.ui.scrollBox
    local sBoxMeta = qList.userData.scrollBoxMeta
    sBoxMeta:clearContent()

    local content = sBoxMeta:getContent()

    local topicData = self.topicData

    local sortFunc
    if localStorage.data.alphabeticalCheckBox then
        sortFunc = function (a, b)
            return (stringLib.utf8_lower(a.id or "") < stringLib.utf8_lower(b.id or ""))
        end
    else
        sortFunc = function (a, b)
            local tmA = dialogueTime.getTimestamp(a.id)
            local tmB = dialogueTime.getTimestamp(b.id)
            if tmA ~= tmB then
                return tmA > tmB
            end
            return (stringLib.utf8_lower(a.id or "") < stringLib.utf8_lower(b.id or ""))
        end
    end

    ---@type questGuider.PlayerJournalTopic[]
    local sortedData = tableLib.values(topicData, sortFunc)

    local heightInList = 0
    for _, dt in ipairs(sortedData) do

        if self.textFilter == "" or hasText(dt, self.textFilter) then

            local topicName = dt.name or "???"

            local topicListSB = self:getTopicList()
            ---@type questGuider.ui.scrollBox
            local topicListSBMeta = topicListSB.userData.scrollBoxMeta

            local textColor = config.data.ui.defaultColor

            local contentData
            contentData = {
                type = ui.TYPE.Flex,
                props = {
                    autoSize = true,
                    -- size = util.vector2(sBoxMeta.innnerSize.x, self.params.fontSize),
                    horizontal = true,
                    propagateEvents = false,
                },
                name = dt.id,
                userData = {
                    height = params.fontSize or 18,
                    topicName = topicName,
                    topicData = dt,
                    heightInList = heightInList,
                },
                events = {
                    mousePress = async:callback(function(e, layout)
                        topicListSBMeta:mousePress(e)
                    end),

                    focusLoss = async:callback(function(e, layout)
                        topicListSBMeta:focusLoss(e)
                    end),

                    mouseMove = async:callback(function(e, layout)
                        topicListSBMeta:mouseMove(e)
                    end),

                    mouseRelease = async:callback(function(e, layout)
                        if e.button ~= 1 then return end

                        topicListSBMeta:mouseRelease(e)

                        if topicListSBMeta.lastMovedDistance < 30 then
                            self:addToHistory(dt.id)
                            self:fillTopicsContent()
                            self:selectTopic(dt.id, true)
                        end
                    end),
                },
                content = ui.content {
                    {
                        template = templates.textNormal,
                        type = ui.TYPE.Text,
                        props = {
                            text = uiUtils.colorize(topicName, self.textFilter, "#"..config.data.ui.selectionColor:asHex(), "#"..textColor:asHex()),
                            textSize = params.fontSize or 18,
                            textColor = textColor,
                            multiline = false,
                            wordWrap = false,
                            textAlignH = ui.ALIGNMENT.Start,
                        },
                    }
                }
            }

            content:add(contentData)

            heightInList = heightInList + params.fontSize

        end
    end

    local height = #content * (params.fontSize or 18)
    sBoxMeta:setContentHeight(height)
    sBoxMeta:updateContent()
    local scrollPos = sBoxMeta:getScrollPosition()
    local scrollElemHeight = sBoxMeta.params.size.y
    if scrollPos > height then
        sBoxMeta:setScrollPosition(math.max(0, height - scrollElemHeight))
    end
end


function topicMenuMeta:fillTopicData()
    local topicData = {}
    local topicListLower = {}
    local topicIdByLowerName = {}
    for _, topic in pairs(playerQuests.getTopicList() or {}) do
        topicData[topic.id or ""] = topic
        local id = stringLib.utf8_lower(topic.name or "")
        table.insert(topicListLower, id)
        topicIdByLowerName[id] = topic.id or ""
    end

    table.sort(topicListLower, function (a, b)
        local tmA = dialogueTime.getTimestamp(topicIdByLowerName[a] or "")
        local tmB = dialogueTime.getTimestamp(topicIdByLowerName[b] or "")
        if tmA ~= tmB then
            return tmA > tmB
        end
        return a < b
    end)

    ---@type table<string, any> topic by topic name
    self.topicData = topicData
    ---@type string[] sorted topic names by time
    self.topicList = topicListLower
    self.topicIdByLowerName = topicIdByLowerName
end


---@class questGuider.ui.topicMenu.params
---@field menuId string?
---@field size any
---@field sizeProportional any
---@field fontSize integer?
---@field relativePosition any?
---@field headerName string?
---@field onClose function?

---@param params questGuider.ui.topicMenu.params
local function create(params)

    params.fontSize = params.fontSize or 18

    ---@class questGuider.ui.topicMenuMeta
    local meta = setmetatable({}, topicMenuMeta)

    local function updateFunc()
        if not meta.menu then return end
        meta:update()
    end

    if not params.size then
        local scaledScreenSize = uiUtils.getScaledScreenSize()
        params.size = util.vector2(scaledScreenSize.x * params.sizeProportional.x, scaledScreenSize.y * params.sizeProportional.y)
    end

    if not params.menuId then
        params.menuId = params.headerName and params.headerName or commonData.topicsMenuId
    end

    meta.params = params

    function meta.close()
        if params.onClose then params.onClose() end
        cacheLib.clear("hasPhrase")
        hotkeyMenu.destroyTopicsInfo()
        if not meta.menu or not meta.menu.layout then return end
        meta.menu:destroy()
        menuHandler.unregisterMenu(params.menuId)
    end

    meta.textFilter = ""

    meta.menuHistory = {}
    meta.menuHistoryIndex = 0
    meta.showMoreBtnLayout = nil
    meta:fillTopicData()


    local leftPartWidth = math.floor(params.size.x * config.data.journal.listRelativeSize * 0.005) * 2
    local rightPartWidth = math.floor(params.size.x * (100 - config.data.journal.listRelativeSize) * 0.005) * 2
    params.size = util.vector2(leftPartWidth + rightPartWidth + 2, params.size.y)

    local topicInfoSize = util.vector2(rightPartWidth, params.size.y)
    meta.questInfoPanelSize = topicInfoSize
    local topicInfo = {
        type = ui.TYPE.Flex,
        props = {
            autoSize = false,
            horizontal = false,
            size = topicInfoSize,
        },
        userData = {
            size = topicInfoSize,
        },
        content = ui.content {

        }
    }

    local headerBacgroundLayout
    if config.data.ui.headerBackgroundAlpha > 0 then
        headerBacgroundLayout = {
            props = {
                relativeSize = util.vector2(1, 1),
                alpha = config.data.ui.headerBackgroundAlpha * 0.01
            },
            content = ui.content(headerParts.full),
        }
    else
        headerBacgroundLayout = {
            type = ui.TYPE.Image,
            props = {
                resource = ui.texture{ path = "white" },
                relativeSize = util.vector2(1, 1),
                color = config.data.ui.backgroundColor
            }
        }
    end

    local headerHeight = math.max(18, math.floor(params.fontSize * 0.6) * 2)
    local headerBigTextHeight = headerHeight - 4

    local mainHeader = {
        type = ui.TYPE.Widget,
        props = {
            size = util.vector2(params.size.x, headerHeight),
        },
        userData = {},
        events = {
            mousePress = async:callback(function(coord, layout)
                layout.userData.contentBackup = meta:getTopicScrollBox()
                meta:getTopicMain().content[3] = topicInfo

                layout.userData.doDrag = true
                local screenSize = uiUtils.getScaledScreenSize()
                layout.userData.lastMousePos = util.vector2(coord.position.x / screenSize.x, coord.position.y / screenSize.y)
            end),

            mouseRelease = async:callback(function(_, layout)
                local relativePos = meta.menu.layout.props.relativePosition
                config.setValue("journal.topic.position.x", math.max(0, math.min(100, relativePos.x * 100)))
                config.setValue("journal.topic.position.y", math.max(0, math.min(100, relativePos.y * 100)))
                layout.userData.lastMousePos = nil

                meta:getTopicMain().content[3] = layout.userData.contentBackup
                layout.userData.contentBackup = nil
                meta:update()
            end),

            mouseMove = async:callback(function(coord, layout)
                if not layout.userData.lastMousePos then return end

                local screenSize = uiUtils.getScaledScreenSize()
                local props = meta.menu.layout.props
                local relativePos = util.vector2(coord.position.x / screenSize.x, coord.position.y / screenSize.y)

                props.relativePosition = props.relativePosition - (layout.userData.lastMousePos - relativePos)
                meta:update()

                layout.userData.lastMousePos = relativePos
            end),
        },
        content = ui.content{
            headerBacgroundLayout,
            {
                type = ui.TYPE.Text,
                props = {
                    text = params.headerName and params.headerName or l10n("topics"),
                    textSize = headerBigTextHeight,
                    autoSize = true,
                    textColor = config.data.ui.defaultAltColor,
                    textShadow = true,
                    textShadowColor = config.data.ui.backgroundColor,
                    position = util.vector2(6, 2)
                },
            },
            {
                type = ui.TYPE.Text,
                props = {
                    text = l10n("close"),
                    textSize = headerBigTextHeight,
                    autoSize = true,
                    anchor = util.vector2(1, 1),
                    relativePosition = util.vector2(1, 1),
                    position = util.vector2(-4, -2),
                    textColor = config.data.ui.defaultAltColor,
                    textShadow = true,
                    textShadowColor = config.data.ui.backgroundColor,
                    propagateEvents = false,
                },
                userData = {},
                events = {
                    mouseRelease = async:callback(function(_, layout)
                        meta:close()
                    end),
                }
            },
        },
    }

    local mainHeaderContainer = {
        template = customTemplates.boxSolidThick,
        content = ui.content{
            mainHeader
        }
    }

    local topictListSize = util.vector2(leftPartWidth, params.size.y)
    local searchBar
    searchBar = {
        type = ui.TYPE.Widget,
        props = {
            size = util.vector2(topictListSize.x, params.fontSize + 10)
        },
        content = ui.content {
            {
                template = templates.box,
                props = {
                    position = util.vector2(2, (params.fontSize + 10) / 2),
                    anchor = util.vector2(0, 0.5),
                },
                content = ui.content {
                    {
                        template = templates.textEditLine,
                        props = {
                            autoSize = false,
                            textSize = params.fontSize,
                            size = util.vector2(params.size.x * 0.2, params.fontSize + 4),
                            textColor = config.data.ui.defaultColor,
                        },
                        events = {
                            textChanged = async:callback(function(text, layout)
                                meta.textFilter = text
                                searchBar.content[1].content[1].props.text = meta.textFilter
                                localStorage.data.topicMenuSearchText = meta.textFilter
                            end),
                            keyRelease = async:callback(function(e, layout)
                                if e.code == input.KEY.Enter then
                                    local selectedTopic = meta:getTopicListSelectedFladValue()
                                    meta:fillTopicsContent()
                                    meta:selectTopic(selectedTopic)
                                    searchBar.content[1].content[1].props.text = meta.textFilter

                                    -- local qBox = meta:getTopicScrollBox()
                                    -- if qBox and qBox.userData and qBox.userData.updateText then
                                    --     qBox.userData.updateText()
                                    -- end

                                    updateFunc()
                                end
                            end),
                            focusLoss = async:callback(function(layout)
                                searchBar.content[1].content[1].props.text = meta.textFilter
                            end),
                        },
                    },
                }
            },
            button{
                updateFunc = updateFunc,
                text = l10n("filter"),
                textSize = params.fontSize,
                useDefaultBtnTemplate = true,
                position = util.vector2(topictListSize.x - 2, (params.fontSize + 10) / 2),
                anchor = util.vector2(1, 0.5),
                event = function (layout)
                    local selectedTopic = meta:getTopicListSelectedFladValue()
                    meta:fillTopicsContent()
                    meta:selectTopic(selectedTopic)

                    -- local qBox = meta:getTopicScrollBox()
                    -- if qBox and qBox.userData and qBox.userData.updateText then
                    --     qBox.userData.updateText()
                    -- end
                end
            },
        }
    }

    meta.textFilter = localStorage.data.topicMenuSearchText or ""
    searchBar.content[1].content[1].props.text = meta.textFilter

    local alphabeticalCB = checkBox{
        updateFunc = function ()
            meta:update()
        end,
        checked = localStorage.data.alphabeticalCheckBox,
        text = l10n("alphabeticalSort"),
        anchor = util.vector2(0.5, 0.5),
        textSize = params.fontSize or 18,
        event = function (checked, layout)
            localStorage.data.alphabeticalCheckBox = checked
            meta:fillTopicsContent()
            local selectedTopic = meta:getTopicListSelectedFladValue()
            meta:selectTopic(selectedTopic)
        end
    }

    local checkBoxes = {
        type = ui.TYPE.Flex,
        props = {
            autoSize = false,
            size = util.vector2(topictListSize.x, params.fontSize + 4),
            horizontal = true,
            arrange = ui.ALIGNMENT.Center,
            align = ui.ALIGNMENT.Center,
        },
        content = ui.content {
            alphabeticalCB,
        }
    }

    local nextPrevBlock = {
        type = ui.TYPE.Widget,
        props = {
            size = util.vector2(topictListSize.x, params.fontSize + 6 + params.fontSize * 0.5)
        },
        content = ui.content {
            button{
                updateFunc = function ()
                    meta:update()
                end,
                text = l10n("previous"),
                textSize = params.fontSize,
                anchor = util.vector2(0.5, 0),
                position = util.vector2(topictListSize.x * 0.25, params.fontSize * 0.25),
                event = function (layout)
                    meta:jumpInHistory(-1)
                end
            },
            button{
                updateFunc = function ()
                    meta:update()
                end,
                text = l10n("next"),
                textSize = params.fontSize,
                anchor = util.vector2(0.5, 0),
                position = util.vector2(topictListSize.x * 0.75, params.fontSize * 0.25),
                event = function (layout)
                    meta:jumpInHistory(1)
                end
            }
        }
    }

    local topicsContent = ui.content{}

    local topicListBox = scrollBox{
        updateFunc = updateFunc,
        size = util.vector2(topictListSize.x, topictListSize.y - params.fontSize * 3.5 - 22),
        scrollAmount = params.size.y / 5,
        content = topicsContent,
        contentHeight = 0,
        autoOptimize = true,
        hideScrollBtns = true,
        withoutBorders = true,
    }

    local topicList = {
        type = ui.TYPE.Flex,
        props = {
            autoSize = false,
            horizontal = false,
            size = topictListSize
        },
        content = ui.content {
            searchBar,
            checkBoxes,
            nextPrevBlock,
            templates.horizontalLine,
            topicListBox,
        }
    }


    local bottomTextLayout = {
        template = {
            type = ui.TYPE.Container,
            content = ui.content{
                {
                    type = ui.TYPE.Image,
                    props = {
                        resource = uiUtils.whiteTexture,
                        color = config.data.ui.backgroundColor,
                        relativeSize = util.vector2(1, 1),
                        alpha = config.data.ui.backgroundAlpha ~= 100 and config.data.ui.backgroundAlpha * 0.01 or nil
                    },
                },
                {
                    external = { slot = true },
                    props = {
                        relativeSize = util.vector2(1, 1),
                    }
                }
            },
        },
        type = ui.TYPE.Container,
        content = ui.content{
            {
                type = ui.TYPE.TextEdit,
                props = {
                    text = "",
                    textColor = config.data.ui.defaultColor,
                    textSize = config.data.ui.fontSize * 0.8,
                    alpha = 0.7,
                    size = util.vector2(params.size.x + 2, 0),
                    multiline = true,
                    wordWrap = true,
                    textAlignH = ui.ALIGNMENT.Center,
                    textAlignV = ui.ALIGNMENT.Center,
                    readOnly = true,
                    autoSize = true,
                },
            }
        }
    }

    local bottomTextContainer = {
        template = customTemplates.journalEntryBackgroundContainer,
        props = {
            alpha = 0,
        },
        content = ui.content{
            bottomTextLayout,
        }
    }

    local mainWindow = {
        template = customTemplates.boxSolidThick,
        props = {

        },
        events = {
            focusLoss = async:callback(function(e, layout)
                meta.inFocus = false
            end),

            mouseMove = async:callback(function(e, layout)
                meta.inFocus = true
            end),
        },
        content = ui.content {
            {
                type = ui.TYPE.Flex,
                props = {
                    autoSize = true,
                    horizontal = true,
                },
                content = ui.content {
                    topicList,
                    {
                        type = ui.TYPE.Image,
                        props = {
                            resource = borders.textures[1],
                            size = util.vector2(2, topicInfoSize.y),
                        },
                    },
                    topicInfo
                }
            }
        }
    }

    local mainFlex = {
        type = ui.TYPE.Flex,
        layer = commonData.topicMenuLayer,
        props = {
            autoSize = true,
            horizontal = false,
            align = ui.ALIGNMENT.Center,
            relativePosition = params.relativePosition,
            alpha = 0,
        },
        userData = {

        },
        content = ui.content {
            mainHeaderContainer,
            {},
            mainWindow,
            {},
        }
    }


    local bottomTextTimer
    local function decreaseBottomTextAlpha(time)
        if not meta.menu or not meta.menu.layout then return end

        local alpha = bottomTextContainer.props.alpha
        bottomTextContainer.props.alpha = math.max(0, alpha - (alpha > 0.98 and 0.0006 / time or 0.02))

        if bottomTextContainer.props.alpha > 0 then
            bottomTextTimer = realTimer.newTimer(0.03, decreaseBottomTextAlpha, time)
        else
            mainFlex.content[5] = {}
            bottomTextTimer = nil
        end
        meta:update()
    end
    local function increaseBottomTextAlpha(time)
        if not meta.menu or not meta.menu.layout then return end

        local alpha = bottomTextContainer.props.alpha
        bottomTextContainer.props.alpha = math.min(1, alpha + 0.02)

        if bottomTextContainer.props.alpha < 1 then
            bottomTextTimer = realTimer.newTimer(0.03, increaseBottomTextAlpha, time)
        elseif time then
            decreaseBottomTextAlpha(time)
        end
        meta:update()
    end

    function meta:showInfoMessage(text, time)
        if not config.data.journal.bottomInfoText.enabled then return end

        if bottomTextTimer then
            bottomTextTimer()
            bottomTextTimer = nil
        end

        bottomTextLayout.content[1].props.text = text
        mainFlex.content[5] = bottomTextContainer
        bottomTextTimer = realTimer.newTimer(0.03, increaseBottomTextAlpha, time)
    end

    meta.menu = ui.create(mainFlex)

    local function alphaTimer()
        mainFlex.props.alpha = math.min(1, mainFlex.props.alpha + core.getRealFrameDuration() * 5)
        meta:update()
        if mainFlex.props.alpha ~= 1 then
            realTimer.newTimer(0, alphaTimer)
        end
    end
    realTimer.newTimer(0, alphaTimer)

    meta:fillTopicsContent()

    -- local keyInfo = keysModule.getTopicsMenuHotkeyInfoStr()
    -- if keyInfo then
    --     meta:showInfoMessage(" "..keyInfo.." ", not keysModule.isGamepad and math.min(45, stringLib.length(keyInfo) * 0.4) or nil)
    -- end
    if config.data.journal.bottomInfoText.enabled then
        hotkeyMenu.createTopicsMenuHotkeyInfo()
    end

    local function onMouseWheelCallback(content, value)
        for _, dt in pairs(content) do
            if type(dt) == "table" then
                if dt.userData and dt.userData.onMouseWheel then
                    dt.userData.onMouseWheel(value)
                end

                if dt.content then
                    onMouseWheelCallback(dt.content, value)
                end

            end
        end
    end

    meta.onMouseWheel = function (self, vertical)
        local layout = meta.menu.layout
        onMouseWheelCallback(layout.content, vertical)
    end

    meta.onMouseClick = function (self, buttonId)
        ---@diagnostic disable-next-line: need-check-nil
        if not meta.inFocus and not topicListBox.userData.inFocus
                and (topicInfo.content[1] and not topicInfo.content[1].userData.inFocus) then
            return
        end
        if buttonId == 4 then
            self:jumpInHistory(-1)
        elseif buttonId == 5 then
            self:jumpInHistory(1)
        end
    end


    meta.selectNextPreviousInList = function (self, step)
        local topicList = self:getTopicList()
        local selected = self:getTopicListSelectedFladValue()

        local selectedIndex = nil
        local sBoxMeta = topicList.userData.scrollBoxMeta
        local content = topicList.userData.scrollBoxMeta:getContent()
        if #content == 0 then return end

        for i, elem in ipairs(content) do
            if elem.name == selected then
                selectedIndex = i
                break
            end
        end

        if not selectedIndex then selectedIndex = 0 end

        local nextIndex = selectedIndex + step
        if nextIndex > #content then return end
        if nextIndex < 1 then return end

        pcall(function()
            local nextSelected = content[nextIndex]
            if nextSelected and nextSelected.name then
                self:selectTopic(nextSelected.name)
                self:addToHistory(nextSelected.name)

                local scrollPos = sBoxMeta:getScrollPosition()
                local scrollHeight = sBoxMeta.params.size.y
                local elemHeight = (self.params.fontSize or 18)
                local height = (nextIndex - 1) * elemHeight
                if scrollPos > height then
                    sBoxMeta:setScrollPosition(math.max(0, height))
                elseif scrollPos + scrollHeight < (height + 2 * elemHeight) then
                    sBoxMeta:setScrollPosition(height - scrollHeight + 2 * elemHeight)
                end
                self:update()
            end
        end)
    end

    meta.scrollInfo = function (self, value)
        local qInfoScrollBox = self:getTopicScrollBox()
        if not qInfoScrollBox then return end

        ---@type questGuider.ui.scrollBox
        local sBoxMeta = qInfoScrollBox.userData.scrollBoxMeta
        if not sBoxMeta then return end

        sBoxMeta:setScrollPosition(sBoxMeta:getScrollPosition() + value * (self.params.fontSize or 18) * 3, true)
    end


    meta.loadMoreEntries = function(self)
        local topicInfoScrollBox = self:getTopicScrollBox()
        if not topicInfoScrollBox then return end

        local updateTextFunc = topicInfoScrollBox.userData.updateText
        if not updateTextFunc then return end

        updateTextFunc(nil, true)
        meta:update()
    end


    meta.toggleAlphabeticalCheckbox = function (self)
        local cbMeta = alphabeticalCB.userData.meta
        if not cbMeta then return end

        cbMeta:setChecked(not cbMeta:getChecked())
        meta:update()
    end


    local lastTopicId = localStorage.data.lastSelectedTopic
    if lastTopicId then
        meta:selectTopic(lastTopicId, true)
        meta:addToHistory(lastTopicId)
    else
        meta:selectNextPreviousInList(1)
    end
    meta:update()


    return meta
end


return create