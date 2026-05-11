--[[
    MaJiang Addon - Turtle WoW 1.12 compatible version
    功能：单机麻将小游戏，支持吃、碰、杠、胡、听牌提示。
    兼容：避免 Lua 5.1 语法和新版客户端 API。
]]

local ADDON_NAME = "MaJiang"

local getn = table.getn

local SetFrameSize


SetFrameSize = function(frame, width, height)
    if frame.SetSize then
        frame:SetSize(width, height)
    else
        frame:SetWidth(width)
        frame:SetHeight(height)
    end
end

local PlayAddonSound


PlayAddonSound = function(path)
    PlaySoundFile(path)
end

local SetTextScale

SetTextScale = function(fontString, scale)
    if fontString and fontString.SetScale then
        fontString:SetScale(scale)
    end
end

local DelayFrame = CreateFrame("Frame")
local DelayTasks = {}
DelayFrame:Hide()
DelayFrame:SetScript("OnUpdate", function()
    local now = GetTime()
    for i = getn(DelayTasks), 1, -1 do
        local task = DelayTasks[i]
        if now >= task.time then
            table.remove(DelayTasks, i)
            task.func()
        end
    end
    if getn(DelayTasks) == 0 then
        DelayFrame:Hide()
    end
end)

local After


After = function(seconds, func)
    table.insert(DelayTasks, { time = GetTime() + seconds, func = func })
    DelayFrame:Show()
end

local f = CreateFrame("Frame", "MahjongMainFrame", UIParent)


-- 牌面文字与颜色
local TYPE_NAMES = { W = "万", T = "筒", S = "条", F = "" }
local WIND_MAP = { "东", "南", "西", "北", "中", "发", "白" }
local CARD_COLORS = {
    W = "|cffff3333", -- 万
    T = "|cff3399ff", -- 筒
    S = "|cff2e8b57", -- 条
    F = "|cffffffff", -- 风
}

local WIND_COLORS = {
    [5] = "|cffff3333", -- 中
    [6] = "|cff2e8b57", -- 发
    [1] = "|cff000000", -- 东
    [2] = "|cff000000", -- 南
    [3] = "|cff000000", -- 西
    [4] = "|cff000000", -- 北
}


-- 游戏状态
local deck, players, turn, lastDiscard, lastDiscardSeat = {}, {}, 0, nil, nil
local gameState = "IDLE"
local revealWinnerHand = {}
local ShowActions, ClearActions, EvaluateTurn, DrawTile, ShowStartButton, HideStartButton
local CheckRobKong
local PerformAddedKong
local roleNames = {"我", "下家", "对家", "上家"}
local actionText = { Hu = "胡", Kong = "杠", Pong = "碰", Chow = "吃" }

local COVER_AI_HAND = true


-- 手牌排序：万、筒、条、字牌
local SortHand

SortHand = function(hand)
    local lastTile = nil
    if math.mod(getn(hand), 3) == 2 then
        lastTile = table.remove(hand)
    end

    local priority = { W = 1, T = 2, S = 3, F = 4 }
    table.sort(hand, function(a, b)
        local valA, typeA = tonumber(string.sub(a, 1, 1)), string.sub(a, 2, 2)
        local valB, typeB = tonumber(string.sub(b, 1, 1)), string.sub(b, 2, 2)
        if typeA ~= typeB then return priority[typeA] < priority[typeB] end
        return valA < valB
    end)

    if lastTile then
        table.insert(hand, lastTile)
    end
end

local PlayMahjongSound


PlayMahjongSound = function()
    PlayAddonSound("Interface\\AddOns\\MaJiang\\sound.ogg")
end


local CheckMeld

CheckMeld = function(h)
    if getn(h) == 0 then return true end
    local first = h[1]

    if h[2] == first and h[3] == first then
        local nh = {}
        for k=4, getn(h) do table.insert(nh, h[k]) end
        if CheckMeld(nh) then return true end
    end

    local val = tonumber(string.sub(first, 1,1))
    local cls = string.sub(first, 2,2)
    if cls ~= 'F' then
        local idx2, idx3
        for k=2, getn(h) do
            if not idx2 and h[k] == (val+1)..cls then idx2 = k
            elseif not idx3 and h[k] == (val+2)..cls then idx3 = k end
        end
        if idx2 and idx3 then
            local nh = {}
            for k=2, getn(h) do
                if k ~= idx2 and k ~= idx3 then table.insert(nh, h[k]) end
            end
            if CheckMeld(nh) then return true end
        end
    end
    return false
end

local IsSevenPairs


IsSevenPairs = function(hand)
    if getn(hand) ~= 14 then return false end
    local counts = {}
    for _, card in ipairs(hand) do
        counts[card] = (counts[card] or 0) + 1
        if counts[card] > 4 then return false end
    end
    local pairCount = 0
    for _, count in pairs(counts) do
        if count == 2 or count == 4 then
            pairCount = pairCount + (count / 2)
        else
            return false
        end
    end
    return pairCount == 7
end

local IsKokushi


IsKokushi = function(hand)
    if getn(hand) ~= 14 then return false end
    local terminals = {
        ["1W"] = true, ["9W"] = true,
        ["1T"] = true, ["9T"] = true,
        ["1S"] = true, ["9S"] = true,
        ["1F"] = true, ["2F"] = true, ["3F"] = true,
        ["4F"] = true, ["5F"] = true, ["6F"] = true,
        ["7F"] = true,
    }
    local counts = {}
    for _, card in ipairs(hand) do
        if not terminals[card] then return false end
        counts[card] = (counts[card] or 0) + 1
        if counts[card] > 2 then return false end
    end
    local duplicate = false
    for tile, _ in pairs(terminals) do
        if not counts[tile] or counts[tile] < 1 then
            return false
        end
        if counts[tile] == 2 then
            if duplicate then return false end
            duplicate = true
        end
    end
    return duplicate
end

local IsWin


IsWin = function(hand)
    if getn(hand) == 0 then return false end
    if math.mod(getn(hand), 3) ~= 2 then return false end
    if IsSevenPairs(hand) or IsKokushi(hand) then return true end

    local sorted = {unpack(hand)}
    table.sort(sorted)

    for i=1, getn(sorted)-1 do
        if sorted[i] == sorted[i+1] then
            local nextHand = {}
            for j=1, getn(sorted) do
                if j ~= i and j ~= i+1 then table.insert(nextHand, sorted[j]) end
            end
            SortHand(nextHand)
            if CheckMeld(nextHand) then return true end
        end
    end
    return false
end

local GetTingList


GetTingList = function(hand)
    local ting = {}
    local allTiles = {}
    for _, t in ipairs({'W', 'T', 'S'}) do for i=1,9 do table.insert(allTiles, i..t) end end
    for i=1,7 do table.insert(allTiles, i.."F") end

    for _, testTile in ipairs(allTiles) do
        local tempHand = {unpack(hand)}
        table.insert(tempHand, testTile)
        if IsWin(tempHand) then
            table.insert(ting, testTile)
        end
    end
    return ting
end
local CanKong

CanKong = function(hand)
    local counts = {}
    for _, card in ipairs(hand) do
        counts[card] = (counts[card] or 0) + 1
    end
    for card, count in pairs(counts) do
        if count == 4 then
            return card
        end
    end
    return nil
end


local RemoveOneTile

RemoveOneTile = function(hand, card)
    for idx, value in ipairs(hand) do
        if value == card then
            table.remove(hand, idx)
            return true
        end
    end
    return false
end


local CanAddedKong

CanAddedKong = function(hand, melds)
    local handCounts = {}
    for _, card in ipairs(hand) do
        handCounts[card] = (handCounts[card] or 0) + 1
    end

    local idx = 1
    while idx <= getn(melds) do
        local card = melds[idx]
        if card and idx + 3 <= getn(melds) and melds[idx + 1] == card and melds[idx + 2] == card and melds[idx + 3] == card then
            idx = idx + 4
        elseif card and idx + 2 <= getn(melds) and melds[idx + 1] == card and melds[idx + 2] == card then
            if handCounts[card] and handCounts[card] > 0 then
                return card
            end
            idx = idx + 3
        else
            idx = idx + 3
        end
    end
    return nil
end


local UpgradePongToKong

UpgradePongToKong = function(melds, card)
    local idx = 1
    while idx <= getn(melds) do
        if idx + 3 <= getn(melds) and melds[idx] == melds[idx + 1] and melds[idx] == melds[idx + 2] and melds[idx] == melds[idx + 3] then
            idx = idx + 4
        elseif idx + 2 <= getn(melds) and melds[idx] == card and melds[idx + 1] == card and melds[idx + 2] == card then
            table.insert(melds, idx + 3, card)
            return true
        else
            idx = idx + 3
        end
    end
    return false
end
local CalculateSuitSetsTatsu

CalculateSuitSetsTatsu = function(counts)
    local bestValue = 0
    local dfs

    dfs = function(i, value)
        while i <= 9 and counts[i] == 0 do i = i + 1 end
        if i > 9 then
            if value > bestValue then bestValue = value end
            return
        end

        if counts[i] >= 3 then
            counts[i] = counts[i] - 3
            dfs(i, value + 2)
            counts[i] = counts[i] + 3
        end

        if i <= 7 and counts[i] > 0 and counts[i+1] > 0 and counts[i+2] > 0 then
            counts[i], counts[i+1], counts[i+2] = counts[i]-1, counts[i+1]-1, counts[i+2]-1
            dfs(i, value + 2)
            counts[i], counts[i+1], counts[i+2] = counts[i]+1, counts[i+1]+1, counts[i+2]+1
        end

        if counts[i] >= 2 then
            counts[i] = counts[i] - 2
            dfs(i, value + 1)
            counts[i] = counts[i] + 2
        end

        if i <= 8 and counts[i] > 0 and counts[i+1] > 0 then
            counts[i], counts[i+1] = counts[i]-1, counts[i+1]-1
            dfs(i, value + 1)
            counts[i], counts[i+1] = counts[i]+1, counts[i+1]+1
        end

        if i <= 7 and counts[i] > 0 and counts[i+2] > 0 then
            counts[i], counts[i+2] = counts[i]-1, counts[i+2]-1
            dfs(i, value + 1)
            counts[i], counts[i+2] = counts[i]+1, counts[i+2]+1
        end

        local c = counts[i]
        counts[i] = 0
        dfs(i + 1, value)
        counts[i] = c
    end
    dfs(1, 0)
    return bestValue
end

local CalculateMaxSets


CalculateMaxSets = function(counts)
    local total = 0
    for _, suit in ipairs({'W', 'T', 'S'}) do
        local suitCounts = {}
        for i = 1, 9 do suitCounts[i] = counts[i..suit] or 0 end
        total = total + CalculateSuitSetsTatsu(suitCounts)
    end
    for i = 1, 7 do
        local card = i..'F'
        local c = counts[card] or 0
        if c >= 3 then
            total = total + 2 * math.floor(c / 3)
            c = math.mod(c, 3)
        end
        if c >= 2 then
            total = total + 1
        end
    end
    return total
end

local GetShanten


GetShanten = function(hand)
    local counts = {}
    for _, card in ipairs(hand) do
        counts[card] = (counts[card] or 0) + 1
    end

    local minShanten = 8
    for card, count in pairs(counts) do
        if count >= 2 then
            counts[card] = count - 2
            local temp = {}
            for k, v in pairs(counts) do temp[k] = v end
            local val = 7 - CalculateMaxSets(temp)
            if val < minShanten then minShanten = val end
            counts[card] = count
        end
    end

    local temp = {}
    for k, v in pairs(counts) do temp[k] = v end
    local val = 8 - CalculateMaxSets(temp)
    if val < minShanten then minShanten = val end
    return minShanten
end

local GetTileKeepValue


GetTileKeepValue = function(card, hand)
    local counts = {}
    for _, c in ipairs(hand) do counts[c] = (counts[c] or 0) + 1 end
    local cls = string.sub(card, 2, 2)
    local val = tonumber(string.sub(card, 1, 1))

    if cls == 'F' then
        local count = counts[card]
        if count == 1 then
            return 10
        elseif count == 2 then
            return 70
        else
            return 90
        end
    end

    local sameCount = counts[card]
    local left2 = (val > 2 and counts[(val-2)..cls] or 0) or 0
    local left1 = (val > 1 and counts[(val-1)..cls] or 0) or 0
    local right1 = (val < 9 and counts[(val+1)..cls] or 0) or 0
    local right2 = (val < 8 and counts[(val+2)..cls] or 0) or 0

    local score = 50
    if sameCount >= 2 then
        score = score + 30
    end
    if left1 > 0 then score = score + 10 end
    if right1 > 0 then score = score + 10 end
    if left2 > 0 then score = score + 5 end
    if right2 > 0 then score = score + 5 end

    if (val >= 3 and left2 > 0 and left1 > 0)
        or (val >= 2 and val <= 8 and left1 > 0 and right1 > 0)
        or (val <= 7 and right1 > 0 and right2 > 0) then
        score = score + 30
    end

    if val == 1 or val == 9 then
        score = score - 20
    elseif val == 2 or val == 8 then
        score = score - 10
    end

    return score
end

local ChooseAIDiscard


ChooseAIDiscard = function(hand)
    local bestDiscard, bestShanten, bestTing, bestValue = nil, 99, -1, 999
    for idx, card in ipairs(hand) do
        local tempHand = {unpack(hand)}
        table.remove(tempHand, idx)
        local shanten = GetShanten(tempHand)
        local keepValue = GetTileKeepValue(card, hand)
        local tingCount = getn(GetTingList(tempHand))
        if shanten < bestShanten
            or (shanten == bestShanten and tingCount > bestTing)
            or (shanten == bestShanten and tingCount == bestTing and keepValue < bestValue) then
            bestShanten = shanten
            bestTing = tingCount
            bestValue = keepValue
            bestDiscard = card
        end
    end
    return bestDiscard or hand[getn(hand)]
end

local CanChow


CanChow = function(hand, card)
    local val = tonumber(string.sub(card, 1, 1))
    local cls = string.sub(card, 2, 2)
    if not val or cls == 'F' then return nil end

    local counts = {}
    for _, t in ipairs(hand) do counts[t] = (counts[t] or 0) + 1 end
    local hasTile

    hasTile = function(tile)
        return counts[tile] and counts[tile] > 0
    end

    local candidates = {}
    if val >= 3 and hasTile((val-2)..cls) and hasTile((val-1)..cls) then
        return {(val-2)..cls, (val-1)..cls, card}
    end
    if val >= 2 and val <= 8 and hasTile((val-1)..cls) and hasTile((val+1)..cls) then
        return {(val-1)..cls, (val+1)..cls, card}
    end
    if val <= 7 and hasTile((val+1)..cls) and hasTile((val+2)..cls) then
        return {(val+1)..cls, (val+2)..cls, card}
    end
    return nil
end


local SetTileText

SetTileText = function(fontString, card, horizontal)
    if not card then fontString:SetText("") return end
    local val = tonumber(string.sub(card, 1, 1))
    local tileType = string.sub(card, 2, 2)

    if tileType == 'F' then
        if val == 7 then fontString:SetText("")
        else
            local color = WIND_COLORS[val] or "|cff000000"
            fontString:SetText(color .. WIND_MAP[val] .. "|r")
        end
    else
        local color = CARD_COLORS[tileType] or "|cffffffff"
        local suffix = TYPE_NAMES[tileType]
        if horizontal then
            fontString:SetText(string.format("%s%d%s|r", color, val, suffix))
        else
            fontString:SetText(string.format("%s%d\n%s|r", color, val, suffix))
        end
    end
end

local CreateTileUI


local UpdateTileUI

UpdateTileUI = function(b, sizeX, sizeY, card, isHidden, isHighlight, highlightColor, isHorizontal)
    SetFrameSize(b, sizeX, sizeY)
    b:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = isHighlight and 2 or 1,
    })

    if isHidden then
        b:SetBackdropColor(0.1, 0.4, 0.1, 1)
        b:SetBackdropBorderColor(0, 0, 0, 1)
        if b.tileText then b.tileText:Hide() end
    else
        b:SetBackdropColor(1, 1, 1, 1)
        b:SetBackdropBorderColor(unpack(isHighlight and (highlightColor or {1, 0.8, 0, 1}) or {0, 0, 0, 1}))
        if not b.tileText then
            b.tileText = b:CreateFontString(nil, "OVERLAY", sizeX > 25 and "GameFontNormal" or "GameFontNormalSmall")
            b.tileText:SetPoint("CENTER", 0, 0)
            if b.tileText.SetSpacing then b.tileText:SetSpacing(-1) end
        end
        b.tileText:Show()
        SetTileText(b.tileText, card, isHorizontal)
    end
    return b
end


CreateTileUI = function(parent, sizeX, sizeY, card, isHidden, isHighlight, highlightColor, isHorizontal)
    local b = CreateFrame("Frame", nil, parent)
    return UpdateTileUI(b, sizeX, sizeY, card, isHidden, isHighlight, highlightColor, isHorizontal)
end


local AcquireTileUI

AcquireTileUI = function(parent, poolName, index, sizeX, sizeY, card, isHidden, isHighlight, highlightColor, isHorizontal)
    parent.tilePools = parent.tilePools or {}
    parent.tilePools[poolName] = parent.tilePools[poolName] or {}
    local pool = parent.tilePools[poolName]
    if not pool[index] then
        pool[index] = CreateTileUI(parent, sizeX, sizeY, card, isHidden, isHighlight, highlightColor, isHorizontal)
    else
        UpdateTileUI(pool[index], sizeX, sizeY, card, isHidden, isHighlight, highlightColor, isHorizontal)
    end
    if pool[index].ClearAllPoints then pool[index]:ClearAllPoints() end
    pool[index]:Show()
    return pool[index]
end


local HideTilePool

HideTilePool = function(parent, poolName, startIndex)
    if not parent.tilePools or not parent.tilePools[poolName] then return end
    for idx = startIndex, getn(parent.tilePools[poolName]) do
        parent.tilePools[poolName][idx]:Hide()
    end
end


local AcquireHandTile

AcquireHandTile = function(parent, index)
    parent.handTiles = parent.handTiles or {}
    if parent.handTiles[index] then return parent.handTiles[index] end

    local hitbox = CreateFrame("Button", nil, parent)
    local visual = CreateFrame("Frame", nil, hitbox)
    visual:SetPoint("BOTTOMLEFT", 0, 0)
    visual:SetBackdrop({bgFile="Interface\\ChatFrame\\ChatFrameBackground", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
    local txt = visual:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
    txt:SetPoint("CENTER", 0, 0)
    if txt.SetSpacing then txt:SetSpacing(-1) end

    local tingBox = CreateFrame("Frame", nil, visual)
    SetFrameSize(tingBox, 18, 18)
    tingBox:SetPoint("TOPRIGHT", 2, 2)
    tingBox:SetBackdrop({bgFile="Interface\\ChatFrame\\ChatFrameBackground", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
    tingBox:SetBackdropColor(0,0,0,0.6)
    tingBox:SetBackdropBorderColor(0,1,0,1)
    local tingIcon = tingBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
    tingIcon:SetPoint("CENTER", 0, 0)
    tingIcon:SetText("|cff00ff00听|r")
    tingBox:Hide()

    hitbox.visual = visual
    hitbox.tileText = txt
    hitbox.tingBox = tingBox
    parent.handTiles[index] = hitbox
    return hitbox
end


local HideHandTiles

HideHandTiles = function(parent, startIndex)
    if not parent.handTiles then return end
    for idx = startIndex, getn(parent.handTiles) do
        local tile = parent.handTiles[idx]
        tile:EnableMouse(false)
        tile:SetScript("OnEnter", nil)
        tile:SetScript("OnLeave", nil)
        tile:SetScript("OnClick", nil)
        tile:Hide()
    end
end


local ShowTingTooltip

ShowTingTooltip = function(owner, tingList)
    if not f.TingTip then
        f.TingTip = CreateFrame("Frame", nil, f)
        f.TingTip:SetBackdrop({
            bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
            edgeFile = "Interface\\Buttons\\WHITE8X8",
            edgeSize = 1,
        })
        f.TingTip:SetBackdropColor(0, 0, 0, 0.95)
        f.TingTip:SetBackdropBorderColor(0.5, 0.5, 0.5, 1)
        f.TingTip:SetFrameStrata("TOOLTIP")

        f.TingTip.text = f.TingTip:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
        f.TingTip.text:SetPoint("TOPLEFT", 10, 18)
        f.TingTip.text:SetText("|cffffd100听牌:|r")

        f.TingTip.cont = CreateFrame("Frame", nil, f.TingTip)
        f.TingTip.cont:SetPoint("TOPLEFT", 10, -26)
        SetFrameSize(f.TingTip.cont, 1, 1)
    end

    local tip = f.TingTip
    tip:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 15)


    if tip.tiles then
        for _, tile in ipairs(tip.tiles) do tile:Hide() end
    end
    tip.tiles = tip.tiles or {}


    for idx, card in ipairs(tingList) do
        if not tip.tiles[idx] then
            tip.tiles[idx] = CreateTileUI(tip.cont, 22, 32, card, false)
        else
            UpdateTileUI(tip.tiles[idx], 22, 32, card, false)
        end
        if tip.tiles[idx].ClearAllPoints then tip.tiles[idx]:ClearAllPoints() end
        tip.tiles[idx]:Show()
        tip.tiles[idx]:SetPoint("LEFT", (idx-1)*25, 0)
    end

    local width = math.max(120, getn(tingList) * 25 + 20)
    SetFrameSize(tip, width, 65)
    tip:Show()
end


local RefreshTable

RefreshTable = function()
    f.StatusText:SetText(string.format("当前回合: %s", (players[turn] and players[turn].name or "待机")))

    if gameState == "FINISHED" then

    elseif getn(deck) > 0 then
        f.WallText:SetText(string.format("|cffffd100牌墙剩余|r\n%d", getn(deck)))
        f.WallText:SetTextColor(1, 0.82, 0, 1)
        SetTextScale(f.WallText, 1)
    else
        f.WallText:SetText("|cffff0000流  局|r")
        SetTextScale(f.WallText, 2)
        ShowStartButton()
    end

    for i = 1, 4 do
        local p = players[i]
        local handCont = f.PlayerAreas[i].hand
        local discCont = f.PlayerAreas[i].discards
        local meldCont = f.PlayerAreas[i].melds

        local meldsGroups = {}
        if getn(p.melds) > 0 then
            local j = 1
            while j <= getn(p.melds) do
                local card = p.melds[j]
                if j+3 <= getn(p.melds) and p.melds[j+1] == card and p.melds[j+2] == card and p.melds[j+3] == card then
                    table.insert(meldsGroups, {card, card, card, card}); j = j + 4
                else
                    table.insert(meldsGroups, {p.melds[j], p.melds[j+1], p.melds[j+2]}); j = j + 3
                end
            end
        end

        local meldTileIndex = 1
        local meldGroupOffset = 0
        local meldGroupY = 0
        if i== 3 then
            meldGroupOffset = meldGroupOffset - 37
        end
        if (i == 1 or i == 3) and getn(meldsGroups) >= 3 then
            for shiftIdx = 1, getn(meldsGroups) - 2 do
                local firstGroupSize = getn(meldsGroups[shiftIdx])
                meldGroupOffset = meldGroupOffset - (firstGroupSize * (26 + 1) + 10)
            end
        end
        for gIdx, group in ipairs(meldsGroups) do
            local sizeW, sizeH = 26, 38
            for iIdx, card in ipairs(group) do
                local tile = AcquireTileUI(meldCont, "melds", meldTileIndex, sizeW, sizeH, card, false)
                if i == 1 then
                    tile:SetPoint("BOTTOMLEFT", meldGroupOffset + (iIdx-1)*(sizeW+1), 0)
                elseif i == 2 then
                    tile:SetPoint("TOPLEFT", (iIdx-1)*(sizeW+1), -meldGroupY)
                elseif i == 3 then
                    tile:SetPoint("TOPRIGHT", -(meldGroupOffset + (iIdx-1)*(sizeW+1)), 0)
                elseif i == 4 then
                    tile:SetPoint("BOTTOMLEFT", (iIdx-1)*(sizeW+1), meldGroupY)
                end
                meldTileIndex = meldTileIndex + 1
            end
            if i == 1 or i == 3 then
                meldGroupOffset = meldGroupOffset + getn(group) * (sizeW + 1) + 10
            else
                meldGroupY = meldGroupY + sizeH + 8
            end
        end
        HideTilePool(meldCont, "melds", meldTileIndex)

        local handSize = getn(p.hand)
        local player1TingMap = {}
        if i == 1 and turn == 1 and math.mod(handSize, 3) == 2 then
            for idx, card in ipairs(p.hand) do
                local tempHand = {unpack(p.hand)}; table.remove(tempHand, idx); SortHand(tempHand)
                local list = GetTingList(tempHand)
                if getn(list) > 0 then player1TingMap[idx] = list end
            end
        end

        for idx, card in ipairs(p.hand) do
            local tileIndex = idx
            local tileCard = card
            local tileTingList = player1TingMap[tileIndex]
            local isLastDraw = (tileIndex == handSize and math.mod(handSize, 3) == 2)
            if i == 1 then
                local hitbox = AcquireHandTile(handCont, tileIndex)
                SetFrameSize(hitbox, 35, 55)
                local baseX = (tileIndex - 1) * 38 + (isLastDraw and 15 or 0)
                if hitbox.ClearAllPoints then hitbox:ClearAllPoints() end
                hitbox:SetPoint("BOTTOMLEFT", baseX, 0)
                local visual = hitbox.visual
                SetFrameSize(visual, 35, 55)
                if visual.ClearAllPoints then visual:ClearAllPoints() end
                visual:SetPoint("BOTTOMLEFT", 0, 0)
                visual:SetBackdrop({bgFile="Interface\\ChatFrame\\ChatFrameBackground", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=isLastDraw and 2 or 1})
                visual:SetBackdropColor(1,1,1,1); visual:SetBackdropBorderColor(unpack(isLastDraw and {1,0.8,0,1} or {0,0,0,1}))
                visual:SetAlpha(1)
                SetTileText(hitbox.tileText, tileCard)
                hitbox:Show()

                if tileTingList then
                    hitbox.tingBox:Show()
                else
                    hitbox.tingBox:Hide()
                end

                hitbox:SetScript("OnEnter", nil)
                hitbox:SetScript("OnLeave", nil)
                hitbox:SetScript("OnClick", nil)
                if gameState == "PLAYING" and turn == 1 and math.mod(handSize, 3) == 2 then
                    hitbox:EnableMouse(true)
                    hitbox:SetScript("OnEnter", function()
                        visual:SetPoint("BOTTOMLEFT", 0, 12)
                        if tileTingList then ShowTingTooltip(hitbox, tileTingList) end
                    end)
                    hitbox:SetScript("OnLeave", function()
                        visual:SetPoint("BOTTOMLEFT", 0, 0)
                        if f.TingTip then f.TingTip:Hide() end
                    end)
                    hitbox:SetScript("OnClick", function()
                        ClearActions()
                        if f.TingTip then f.TingTip:Hide() end
                        local removed = table.remove(p.hand, tileIndex); lastDiscard = removed; lastDiscardSeat = 1; table.insert(p.discards, removed)
                        PlayMahjongSound()
                        SortHand(p.hand); gameState = "WAITING"; RefreshTable(); After(0.35, function() EvaluateTurn(1) end)
                    end)
                else visual:SetAlpha(0.7); hitbox:EnableMouse(false) end
            elseif i == 3 then
                local showCard = not COVER_AI_HAND or revealWinnerHand[i]
                local tile = AcquireTileUI(handCont, "aiHand", tileIndex, 22, 32, showCard and tileCard or nil, not showCard, isLastDraw)
                tile:SetPoint("TOPRIGHT", -((tileIndex-1)*24 + (isLastDraw and 10 or 0)), 0)
            elseif i == 2 then
                local showCard = not COVER_AI_HAND or revealWinnerHand[i]
                local tile = AcquireTileUI(handCont, "aiHand", tileIndex, 32, 22, showCard and tileCard or nil, not showCard, isLastDraw, nil, true)
                tile:SetPoint("BOTTOMLEFT", 0, ((tileIndex-1)*24 + (isLastDraw and 10 or 0)))
            elseif i == 4 then
                local showCard = not COVER_AI_HAND or revealWinnerHand[i]
                local tile = AcquireTileUI(handCont, "aiHand", tileIndex, 32, 22, showCard and tileCard or nil, not showCard, isLastDraw, nil, true)
                tile:SetPoint("TOPRIGHT", 0, -(tileIndex-1)*24 + (isLastDraw and -10 or 0))
            end
        end
        if i == 1 then
            HideHandTiles(handCont, handSize + 1)
        else
            HideTilePool(handCont, "aiHand", handSize + 1)
        end

        for idx, card in ipairs(p.discards) do
            local row, col = math.floor((idx-1) / 6), math.mod((idx-1), 6)
            local isLatest = (i == lastDiscardSeat and idx == getn(p.discards) and card == lastDiscard)
            local tile = AcquireTileUI(discCont, "discards", idx, 25, 38, card, false, isLatest, {1, 0.2, 0.2, 1})
            tile:SetPoint("TOPLEFT", col*27, -row*40)
        end
        HideTilePool(discCont, "discards", getn(p.discards) + 1)
    end
end


local EnsureActionButton

EnsureActionButton = function(panel, key)
    if not f.ActionButtons then f.ActionButtons = {} end
    if f.ActionButtons[key] then return f.ActionButtons[key] end

    local btn = CreateFrame("Button", nil, panel)
    SetFrameSize(btn, 65, 35)
    btn:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = 1,
    })
    btn:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
    btn:SetBackdropBorderColor(1, 0.82, 0, 1)
    btn.text = btn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    btn.text:SetPoint("CENTER", btn, "CENTER", 0, 0)
    btn:EnableMouse(false)
    if btn.SetAlpha then btn:SetAlpha(0) end
    btn:Hide()
    btn:SetScript("OnMouseDown", function()
        btn:SetBackdropColor(0.28, 0.22, 0.08, 1)
    end)
    btn:SetScript("OnMouseUp", function()
        if f.ActionBusy then return end
        f.ActionBusy = true
        local actionFunc = btn.actionFunc
        btn:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
        btn:EnableMouse(false)
        After(0.05, function()
            ClearActions()
            if actionFunc then actionFunc() end
            f.ActionBusy = false
        end)
    end)

    f.ActionButtons[key] = btn
    return btn
end


ShowActions = function(actions, currentTurnSeat, isSelfDraw, passFunc)
    if not f.ActionPanel then
        f.ActionPanel = CreateFrame("Frame", nil, f)
        SetFrameSize(f.ActionPanel, 400, 50)
    end
    f.ActionPanel:SetPoint("BOTTOM", 0, 160)

    local ap = f.ActionPanel
    ClearActions()
    f.ActionBusy = false
    if ap.SetAlpha then ap:SetAlpha(1) end
    ap:Show()
    PlayAddonSound("Interface\\AddOns\\MaJiang\\beep.ogg")
    local x, sortedNames = 0, {"Hu", "Kong", "Pong", "Chow"}
    for _, name in ipairs(sortedNames) do
        if actions[name] then
            local actionName = name
            local btn = EnsureActionButton(ap, actionName)
            if btn.ClearAllPoints then btn:ClearAllPoints() end
            btn:SetPoint("CENTER", ap, "CENTER", x, 0)
            btn:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
            local label = actionText[actionName] or actionName
            btn.text:SetText(actionName == "Hu" and "|cffff0000" .. label .. "|r" or label)
            btn.actionFunc = actions[actionName]
            if btn.SetAlpha then btn:SetAlpha(1) end
            btn:EnableMouse(true)
            btn:Show()
            x = x + 75
        end
    end
    local passSeat = currentTurnSeat
    local pass = EnsureActionButton(ap, "Pass")
    if pass.ClearAllPoints then pass:ClearAllPoints() end
    pass:SetPoint("CENTER", ap, "CENTER", x, 0)
    pass:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
    pass.text:SetText("|cffffd100过|r")
    pass.actionFunc = passFunc or function()
        if not isSelfDraw then DrawTile((math.mod(passSeat, 4)) + 1) end
    end
    if pass.SetAlpha then pass:SetAlpha(1) end
    pass:EnableMouse(true)
    pass:Show()
end

ClearActions = function()
    if not f.ActionPanel then return end
    if f.ActionButtons then
        for _, child in pairs(f.ActionButtons) do
            child.actionFunc = nil
            child:EnableMouse(false)
            if child.text then child.text:SetText("") end
            child:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
            if child.SetAlpha then child:SetAlpha(0) end
        end
    end
    if f.ActionPanel.SetAlpha then f.ActionPanel:SetAlpha(0) end
end


CheckRobKong = function(kongSeat, kongCard, passFunc)
    for s = 1, 4 do
        if s ~= kongSeat then
            local winHand = {unpack(players[s].hand)}
            table.insert(winHand, kongCard)
            if IsWin(winHand) then
                gameState = "FINISHED"
                lastDiscard = kongCard
                lastDiscardSeat = kongSeat
                if s == 1 then
                    ShowActions({["Hu"] = function()
                        f.WallText:SetText("|cffff0000抢杠胡 !|r")
                        SetTextScale(f.WallText, 2)
                        RefreshTable()
                        After(1, function() ShowStartButton() end)
                    end}, kongSeat, false, passFunc)
                else
                    revealWinnerHand[s] = true
                    f.WallText:SetText("|cffff0000" .. players[s].name .. " 抢杠胡!|r")
                    SetTextScale(f.WallText, 2)
                    RefreshTable()
                    After(1, function() ShowStartButton() end)
                end
                return true
            end
        end
    end
    return false
end


PerformAddedKong = function(seat, kongCard)
    if RemoveOneTile(players[seat].hand, kongCard) then
        if not UpgradePongToKong(players[seat].melds, kongCard) then
            table.insert(players[seat].melds, kongCard)
        end
    end
    PlayMahjongSound()
    DrawTile(seat)
end


EvaluateTurn = function(fromSeat)
    local nextSeat = (math.mod(fromSeat, 4)) + 1
    local getCount

    getCount = function(seat, card) local c = 0; for _,h in ipairs(players[seat].hand) do if h == card then c = c + 1 end end return c end
    for s = 1, 4 do
        if s ~= fromSeat then
            local p = players[s]; local winHand = {unpack(p.hand)}; table.insert(winHand, lastDiscard)
            if IsWin(winHand) then
                gameState = "FINISHED"
                if s == 1 then
                    ShowActions({["Hu"] = function()
                        f.WallText:SetText("|cffff0000胡  了 !|r")
                        SetTextScale(f.WallText, 2)
                        RefreshTable()
                        After(1, function() ShowStartButton() end)
                    end}, fromSeat, false)
                else
                    revealWinnerHand[s] = true
                    f.WallText:SetText("|cffff0000" .. p.name .. " 胡了!|r")
                    SetTextScale(f.WallText, 2)
                    RefreshTable()
                    After(1, function() ShowStartButton() end)
                end
                return
            end
            local count = getCount(s, lastDiscard)
            local chowTiles = (nextSeat == s) and CanChow(p.hand, lastDiscard)
            if s == 1 then
                local acts = {}
                if count == 3 then acts["Kong"] = function() table.remove(players[fromSeat].discards); lastDiscardSeat = nil; for j=1,3 do for k,v in ipairs(p.hand) do if v==lastDiscard then table.remove(p.hand, k) break end end end; for j=1,4 do table.insert(p.melds, lastDiscard) end; PlayMahjongSound(); DrawTile(1) end end
                if count >= 2 then
                    acts["Pong"] = function() table.remove(players[fromSeat].discards); lastDiscardSeat = nil; for j=1,2 do for k,v in ipairs(p.hand) do if v==lastDiscard then table.remove(p.hand, k) break end end end; for j=1,3 do table.insert(p.melds, lastDiscard) end; PlayMahjongSound(); turn=1; gameState="PLAYING"; SortHand(p.hand); RefreshTable() end
                end
                if chowTiles then
                    acts["Chow"] = function()
                        table.remove(players[fromSeat].discards)
                        lastDiscardSeat = nil
                        for _, tile in ipairs(chowTiles) do
                            if tile ~= lastDiscard then
                                for k,v in ipairs(p.hand) do if v == tile then table.remove(p.hand, k) break end end
                            end
                            table.insert(p.melds, tile)
                        end
                        PlayMahjongSound(); turn = 1; gameState = "PLAYING"; SortHand(p.hand); RefreshTable()
                    end
                end
                if count == 3 or count >= 2 or chowTiles then
                    ShowActions(acts, fromSeat, false); return
                end
            elseif count >= 2 then
                local isGang = (count == 3); table.remove(players[fromSeat].discards); lastDiscardSeat = nil; local rc = isGang and 3 or 2
                for j=1, rc do for k,v in ipairs(p.hand) do if v==lastDiscard then table.remove(p.hand, k) break end end end
                for j=1, (isGang and 4 or 3) do table.insert(p.melds, lastDiscard) end
                PlayMahjongSound()
                turn = s; gameState = "PLAYING"; SortHand(p.hand); RefreshTable()
                if isGang then DrawTile(s) else After(0.55, function() if gameState ~= "PLAYING" then return end; local disc = table.remove(p.hand, getn(p.hand)); lastDiscard = disc; lastDiscardSeat = s; table.insert(p.discards, disc); PlayMahjongSound(); SortHand(p.hand); RefreshTable(); After(0.35, function() EvaluateTurn(s) end) end) end
                return
            end
        end
    end
    DrawTile(nextSeat)
end

DrawTile = function(seat)
    if getn(deck) == 0 then
        gameState = "FINISHED"
        f.WallText:SetText("|cffff0000流  局|r")
        RefreshTable()
        ShowStartButton()
        return
    end
    local tile = table.remove(deck, 1); table.insert(players[seat].hand, tile)
    turn = seat; gameState = "PLAYING"; RefreshTable()
    if seat == 1 then
        local actions = {}
        if IsWin(players[1].hand) then
            actions["Hu"] = function()
                gameState = "FINISHED"
                f.WallText:SetText("|cffff0000自  摸 !|r")
                SetTextScale(f.WallText, 2)
                RefreshTable()
                After(1, function() ShowStartButton() end)
            end
        end
        local concealedKongCard = CanKong(players[1].hand)
        local addedKongCard = CanAddedKong(players[1].hand, players[1].melds)
        local kongCard = concealedKongCard or addedKongCard
        if kongCard then
            actions["Kong"] = function()
                if concealedKongCard then
                    for i = 1, 4 do
                        RemoveOneTile(players[1].hand, kongCard)
                    end
                    for i = 1, 4 do
                        table.insert(players[1].melds, kongCard)
                    end
                else
                    if CheckRobKong(1, kongCard) then return end
                    PerformAddedKong(1, kongCard)
                    return
                end
                PlayMahjongSound()
                DrawTile(1)
            end
        end
        if next(actions) then
            ShowActions(actions, seat, true)
            return
        end
    end
    if seat ~= 1 then
        After(0.55, function()
            if gameState ~= "PLAYING" then return end
            if IsWin(players[seat].hand) then
                gameState = "FINISHED"
                revealWinnerHand[seat] = true
                f.WallText:SetText("|cffff0000" .. players[seat].name .. " 自摸!|r")
                SetTextScale(f.WallText, 2)
                RefreshTable()
                After(1, function() ShowStartButton() end)
                return
            end
            local concealedKongCard = CanKong(players[seat].hand)
            local addedKongCard = CanAddedKong(players[seat].hand, players[seat].melds)
            local kongCard = concealedKongCard or addedKongCard
            if kongCard then
                if concealedKongCard then
                    for i = 1, 4 do
                        RemoveOneTile(players[seat].hand, kongCard)
                    end
                    for i = 1, 4 do
                        table.insert(players[seat].melds, kongCard)
                    end
                else
                    if CheckRobKong(seat, kongCard, function() PerformAddedKong(seat, kongCard) end) then return end
                    PerformAddedKong(seat, kongCard)
                    return
                end
                PlayMahjongSound()
                DrawTile(seat)
                return
            end
            local discardCard = ChooseAIDiscard(players[seat].hand)
            for k, v in ipairs(players[seat].hand) do
                if v == discardCard then
                    table.remove(players[seat].hand, k)
                    break
                end
            end
            lastDiscard = discardCard
            lastDiscardSeat = seat
            table.insert(players[seat].discards, discardCard)
            PlayMahjongSound()
            SortHand(players[seat].hand)
            RefreshTable()
            After(0.35, function() EvaluateTurn(seat) end)
        end)
    end
end


-- 主窗口
SetFrameSize(f, 950, 850); f:SetPoint("CENTER", UIParent, "CENTER", 0, 0); f:SetFrameStrata("DIALOG")
f:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border", tile=true, tileSize=32, edgeSize=32, insets={left=8,right=8,top=8,bottom=8}})
f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton"); f:SetScript("OnDragStart", function() if IsAltKeyDown() then f:StartMoving() end end); f:SetScript("OnDragStop", function() f:StopMovingOrSizing() end); f:Hide()
f.StatusText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); f.StatusText:SetPoint("TOP", 0, -20)
f.WallText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); f.WallText:SetPoint("CENTER", 0, 0)
-- 开始按钮：自绘按钮，避免旧客户端模板/OnClick 兼容问题
f.StartBtn = CreateFrame("Button", nil, f)
SetFrameSize(f.StartBtn, 118, 39)
f.StartBtn:SetPoint("CENTER", f, "CENTER", 0, -50)
f.StartBtn:SetBackdrop({
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
})
f.StartBtn:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
f.StartBtn:SetBackdropBorderColor(1, 0.82, 0, 1)
f.StartBtn.text = f.StartBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
f.StartBtn.text:SetPoint("CENTER", f.StartBtn, "CENTER", 0, 0)
f.StartBtn.text:SetText("开始新游戏")
f.StartBtn:SetFrameStrata("DIALOG")
f.StartBtn:SetFrameLevel(f:GetFrameLevel() + 20)
f.StartBtn:EnableMouse(true)
f.StartBtn:RegisterForClicks("LeftButtonUp")
ShowStartButton = function()
    f.StartBtn:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
    if f.StartBtn.SetAlpha then f.StartBtn:SetAlpha(1) end
    f.StartBtn:EnableMouse(true)
    f.StartBtn:Show()
end
HideStartButton = function()
    f.StartBtn:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
    f.StartBtn:EnableMouse(false)
    if f.StartBtn.SetAlpha then f.StartBtn:SetAlpha(0) else f.StartBtn:Hide() end
end
f.StartBtn:SetScript("OnMouseDown", function()
    f.StartBtn:SetBackdropColor(0.28, 0.22, 0.08, 1)
end)
f.StartBtn:SetScript("OnMouseUp", function()
    f.StartBtn:SetBackdropColor(0.12, 0.12, 0.12, 0.95)
    HideStartButton(); SetTextScale(f.WallText, 1); f.WallText:SetText(""); deck = {}
    for _, t in ipairs({'W', 'T', 'S'}) do for i=1,9 do for j=1,4 do table.insert(deck, i..t) end end end
    for i=1,7 do for j=1,4 do table.insert(deck, i.."F") end end
    for i=getn(deck), 2, -1 do local j=math.random(i); deck[i], deck[j] = deck[j], deck[i] end
    players = {}
    revealWinnerHand = {}
    lastDiscard = nil
    lastDiscardSeat = nil
    for i=1,4 do
        players[i] = {name=roleNames[i], hand={}, discards={}, melds={}}
        for j=1,13 do table.insert(players[i].hand, table.remove(deck, 1)) end
        SortHand(players[i].hand)
    end
    DrawTile(1)
end)

-- 关闭按钮：自绘按钮，避免 UIPanelCloseButton 模板兼容问题
f.CloseBtn = CreateFrame("Button", nil, f)
SetFrameSize(f.CloseBtn, 24, 24)
f.CloseBtn:SetPoint("TOPRIGHT", f, "TOPRIGHT", -14, -14)
f.CloseBtn:SetBackdrop({
    bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
    edgeFile = "Interface\\Buttons\\WHITE8X8",
    edgeSize = 1,
})
f.CloseBtn:SetBackdropColor(0.18, 0.05, 0.05, 0.95)
f.CloseBtn:SetBackdropBorderColor(1, 0.2, 0.2, 1)
f.CloseBtn.text = f.CloseBtn:CreateFontString(nil, "OVERLAY", "GameFontNormal")
f.CloseBtn.text:SetPoint("CENTER", f.CloseBtn, "CENTER", 0, 0)
f.CloseBtn.text:SetText("X")
f.CloseBtn:EnableMouse(true)
f.CloseBtn:SetScript("OnMouseUp", function() f:Hide() end)

-- 玩家区域
f.PlayerAreas = {}
local layouts = {
    [1] = {x=0, y=40, align="BOTTOM", w=550, h=80, dPos={"BOTTOMLEFT", 190, 160}, mPos={"BOTTOMLEFT", 460, 5}},
    [2] = {x=-40, y=40, align="RIGHT", w=100, h=400, dPos={"TOPRIGHT", -150, -120}, mPos={"TOPLEFT", 20, 50}},
    [3] = {x=0, y=-90, align="TOP", w=400, h=60, dPos={"TOPLEFT", 120, -130}, mPos={"TOPRIGHT", -410, -5}},
    [4] = {x=40, y=0, align="LEFT", w=100, h=400, dPos={"TOPLEFT", 150, -120}, mPos={"BOTTOMLEFT", 20, 50}}
}
for i=1,4 do
    local area = CreateFrame("Frame", nil, f)
    SetFrameSize(area, layouts[i].w, layouts[i].h)
    area:SetPoint(layouts[i].align, f, layouts[i].align, layouts[i].x, layouts[i].y)
    local name = area:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    name:SetPoint("CENTER", area, "CENTER", 0, (i==1 or i==3) and 40 or 60)
    name:SetText(roleNames[i])
    local disc = CreateFrame("Frame", nil, area)
    SetFrameSize(disc, 170, 150)
    disc:SetPoint(layouts[i].dPos[1], area, layouts[i].dPos[1], layouts[i].dPos[2], layouts[i].dPos[3])
    area.discards = disc
    local hand = CreateFrame("Frame", nil, area)
    SetFrameSize(hand, layouts[i].w, layouts[i].h)
    hand:SetPoint("CENTER", area, "CENTER", 0, 0)
    area.hand = hand
    local melds = CreateFrame("Frame", nil, area)
    SetFrameSize(melds, 120, 300)
    melds:SetPoint(layouts[i].mPos[1], area, layouts[i].mPos[1], layouts[i].mPos[2], layouts[i].mPos[3])
    area.melds = melds
    f.PlayerAreas[i] = area
end

SLASH_MAHJONG1 = "/mj"
SLASH_MAHJONG2 = "/majiang"
SlashCmdList["MAHJONG"] = function()
    if f:IsShown() then
        f:Hide()
    else
        f:Show()
    end
end
