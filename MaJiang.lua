--[[
    MaJiang Addon - Professional Layout Version
    功能：修复流局按钮消失、修复听牌提示渲染、上家手牌靠右/底对齐。
    层级：最高层级 (FULLSCREEN_DIALOG)
]]

local ADDON_NAME = "MaJiang"
local f = CreateFrame("Frame", "MahjongMainFrame", UIParent, "BackdropTemplate")

-- 1. 配置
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

-- 2. 状态
local deck, players, turn, lastDiscard = {}, {}, 0, nil
local gameState = "IDLE"
local revealWinnerHand = {}
-- 是否遮住 AI 手牌，设为 false 可直接显示 AI 的牌
local COVER_AI_HAND = true

-- 3. 核心工具与排序
local function SortHand(hand)
    local lastTile = nil
    if #hand % 3 == 2 then
        lastTile = table.remove(hand)
    end
    
    local priority = { W = 1, T = 2, S = 3, F = 4 }
    table.sort(hand, function(a, b)
        local valA, typeA = tonumber(a:sub(1, 1)), a:sub(2, 2)
        local valB, typeB = tonumber(b:sub(1, 1)), b:sub(2, 2)
        if typeA ~= typeB then return priority[typeA] < priority[typeB] end
        return valA < valB
    end)
    
    if lastTile then
        table.insert(hand, lastTile)
    end
end

local function PlayMahjongSound()
    PlaySoundFile("Interface\\AddOns\\MaJiang\\sound.ogg", "Master")
end

-- 4. 胡牌算法
local function CheckMeld(h)
    if #h == 0 then return true end
    local first = h[1]
    
    if h[2] == first and h[3] == first then
        local nh = {}
        for k=4, #h do table.insert(nh, h[k]) end
        if CheckMeld(nh) then return true end
    end
    
    local val = tonumber(first:sub(1,1))
    local cls = first:sub(2,2)
    if cls ~= 'F' then
        local idx2, idx3
        for k=2, #h do
            if not idx2 and h[k] == (val+1)..cls then idx2 = k
            elseif not idx3 and h[k] == (val+2)..cls then idx3 = k end
        end
        if idx2 and idx3 then
            local nh = {}
            for k=2, #h do
                if k ~= idx2 and k ~= idx3 then table.insert(nh, h[k]) end
            end
            if CheckMeld(nh) then return true end
        end
    end
    return false
end

local function IsSevenPairs(hand)
    if #hand ~= 14 then return false end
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

local function IsKokushi(hand)
    if #hand ~= 14 then return false end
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

local function IsWin(hand)
    if #hand == 0 then return false end
    if #hand % 3 ~= 2 then return false end
    if IsSevenPairs(hand) or IsKokushi(hand) then return true end
    
    local sorted = {unpack(hand)}
    table.sort(sorted)

    for i=1, #sorted-1 do
        if sorted[i] == sorted[i+1] then
            local nextHand = {}
            for j=1, #sorted do
                if j ~= i and j ~= i+1 then table.insert(nextHand, sorted[j]) end
            end
            SortHand(nextHand) 
            if CheckMeld(nextHand) then return true end
        end
    end
    return false
end

local function GetTingList(hand)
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
local function CanKong(hand)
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
local function CalculateSuitSetsTatsu(counts)
    local bestValue = 0
    local function dfs(i, value)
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

local function CalculateMaxSets(counts)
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
            c = c % 3
        end
        if c >= 2 then
            total = total + 1
        end
    end
    return total
end

local function GetShanten(hand)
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

local function GetTileKeepValue(card, hand)
    local counts = {}
    for _, c in ipairs(hand) do counts[c] = (counts[c] or 0) + 1 end
    local cls = card:sub(2, 2)
    local val = tonumber(card:sub(1, 1))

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

local function ChooseAIDiscard(hand)
    local bestDiscard, bestShanten, bestTing, bestValue = nil, 99, -1, 999
    for idx, card in ipairs(hand) do
        local tempHand = {unpack(hand)}
        table.remove(tempHand, idx)
        local shanten = GetShanten(tempHand)
        local keepValue = GetTileKeepValue(card, hand)
        local tingCount = #GetTingList(tempHand)
        if shanten < bestShanten
            or (shanten == bestShanten and tingCount > bestTing)
            or (shanten == bestShanten and tingCount == bestTing and keepValue < bestValue) then
            bestShanten = shanten
            bestTing = tingCount
            bestValue = keepValue
            bestDiscard = card
        end
    end
    return bestDiscard or hand[#hand]
end

local function CanChow(hand, card)
    local val = tonumber(card:sub(1, 1))
    local cls = card:sub(2, 2)
    if not val or cls == 'F' then return nil end

    local counts = {}
    for _, t in ipairs(hand) do counts[t] = (counts[t] or 0) + 1 end
    local function hasTile(tile)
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

-- 5. 牌面渲染逻辑
local function SetTileText(fontString, card, horizontal)
    if not card then fontString:SetText("") return end
    local val = tonumber(card:sub(1, 1))
    local tileType = card:sub(2, 2)
    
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

local function CreateTileUI(parent, sizeX, sizeY, card, isHidden, isHighlight, highlightColor, isHorizontal)
    local b = CreateFrame("Frame", nil, parent, "BackdropTemplate")
    b:SetSize(sizeX, sizeY)
    b:SetBackdrop({
        bgFile = "Interface\\ChatFrame\\ChatFrameBackground",
        edgeFile = "Interface\\Buttons\\WHITE8X8",
        edgeSize = isHighlight and 2 or 1,
    })
    
    if isHidden then
        b:SetBackdropColor(0.1, 0.4, 0.1, 1)
        b:SetBackdropBorderColor(0, 0, 0, 1)
    else
        b:SetBackdropColor(1, 1, 1, 1)
        b:SetBackdropBorderColor(unpack(isHighlight and (highlightColor or {1, 0.8, 0, 1}) or {0, 0, 0, 1}))
        local t = b:CreateFontString(nil, "OVERLAY", sizeX > 25 and "GameFontNormal" or "GameFontNormalSmall")
        t:SetPoint("CENTER", 0, 0)
        t:SetSpacing(-1)
        SetTileText(t, card, isHorizontal)
    end
    return b
end

-- 听牌提示悬浮窗
local function ShowTingTooltip(owner, tingList)
    if not f.TingTip then
        f.TingTip = CreateFrame("Frame", nil, f, "BackdropTemplate")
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
        f.TingTip.text:SetText("|cffffd100打出此张听牌:|r")
        
        f.TingTip.cont = CreateFrame("Frame", nil, f.TingTip)
        f.TingTip.cont:SetPoint("TOPLEFT", 10, -26)
        f.TingTip.cont:SetSize(1, 1)
    end
    
    local tip = f.TingTip
    tip:SetPoint("BOTTOMLEFT", owner, "TOPLEFT", 0, 15)
    
    -- 清理旧图标
    if tip.tiles then
        for _, tile in ipairs(tip.tiles) do tile:Hide() end
    end
    tip.tiles = tip.tiles or {}
    
    -- 创建或重用图标
    for idx, card in ipairs(tingList) do
        if not tip.tiles[idx] then
            tip.tiles[idx] = CreateTileUI(tip.cont, 22, 32, card, false)
        else
            tip.tiles[idx]:Show()
            local fs = tip.tiles[idx]:GetChildren() -- 获取内部生成的FontString
            for _, child in ipairs({tip.tiles[idx]:GetRegions()}) do
                if child.SetText then SetTileText(child, card) end
            end
        end
        tip.tiles[idx]:SetPoint("LEFT", (idx-1)*25, 0)
    end
    
    local width = math.max(120, #tingList * 25 + 20)
    tip:SetSize(width, 65)
    tip:Show()
end

-- 6. 界面交互
local function RefreshTable()
    f.StatusText:SetText(string.format("当前回合: %s", (players[turn] and players[turn].name or "待机")))
    
    if gameState == "FINISHED" then
        -- 按钮显示在 EvaluateTurn 或 DrawTile 中触发
    elseif #deck > 0 then
        f.WallText:SetText(string.format("|cffffd100牌墙剩余|r\n%d", #deck))
        f.WallText:SetTextColor(1, 0.82, 0, 1)
        f.WallText:SetScale(1)
    else
        f.WallText:SetText("|cffff0000流  局|r")
        f.WallText:SetScale(2)
        f.StartBtn:Show() -- 流局时直接显示按钮
    end

    for i = 1, 4 do
        local p = players[i]
        local handCont = f.PlayerAreas[i].hand
        local discCont = f.PlayerAreas[i].discards
        local meldCont = f.PlayerAreas[i].melds
        
        for _, child in ipairs({meldCont:GetChildren()}) do child:Hide() end
        local meldsGroups = {}
        if #p.melds > 0 then
            local j = 1
            while j <= #p.melds do
                local card = p.melds[j]
                if j+3 <= #p.melds and p.melds[j+1] == card and p.melds[j+2] == card and p.melds[j+3] == card then
                    table.insert(meldsGroups, {card, card, card, card}); j = j + 4
                else
                    table.insert(meldsGroups, {p.melds[j], p.melds[j+1], p.melds[j+2]}); j = j + 3
                end
            end
        end

        for gIdx, group in ipairs(meldsGroups) do
            for iIdx, card in ipairs(group) do
                local sizeW, sizeH = 26, 38
                local tile = CreateTileUI(meldCont, sizeW, sizeH, card, false)
                if i == 1 then
                    local groupOffset = (gIdx - 1) * (sizeW * 3 + 10)
                    tile:SetPoint("BOTTOMLEFT", groupOffset + (iIdx-1)*(sizeW+1), 0)
                elseif i == 2 then
                    local groupY = (gIdx - 1) * (sizeH + 8)
                    tile:SetPoint("TOPLEFT", (iIdx-1)*(sizeW+1), -groupY)
                elseif i == 3 then
                    local groupOffset = (gIdx - 1) * (sizeW * 3 + 10)
                    tile:SetPoint("TOPRIGHT", -(groupOffset + (iIdx-1)*(sizeW+1)), 0)
                elseif i == 4 then
                    local groupY = (gIdx - 1) * (sizeH + 8)
                    tile:SetPoint("BOTTOMLEFT", (iIdx-1)*(sizeW+1), groupY)
                end
            end
        end

        for _, child in ipairs({handCont:GetChildren()}) do child:Hide() end
        local handSize = #p.hand
        local player1TingMap = {}
        if i == 1 and turn == 1 and handSize % 3 == 2 then
            for idx, card in ipairs(p.hand) do
                local tempHand = {unpack(p.hand)}; table.remove(tempHand, idx); SortHand(tempHand)
                local list = GetTingList(tempHand)
                if #list > 0 then player1TingMap[idx] = list end
            end
        end

        for idx, card in ipairs(p.hand) do
            local isLastDraw = (idx == handSize and handSize % 3 == 2)
            if i == 1 then
                local hitbox = CreateFrame("Button", nil, handCont)
                hitbox:SetSize(35, 55)
                local baseX = (idx - 1) * 38 + (isLastDraw and 15 or 0)
                hitbox:SetPoint("BOTTOMLEFT", baseX, 0)
                local visual = CreateFrame("Frame", nil, hitbox, "BackdropTemplate")
                visual:SetSize(35, 55); visual:SetPoint("BOTTOMLEFT", 0, 0)
                visual:SetBackdrop({bgFile="Interface\\ChatFrame\\ChatFrameBackground", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=isLastDraw and 2 or 1})
                visual:SetBackdropColor(1,1,1,1); visual:SetBackdropBorderColor(unpack(isLastDraw and {1,0.8,0,1} or {0,0,0,1}))
                local txt = visual:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge")
                txt:SetPoint("CENTER", 0, 0); txt:SetSpacing(-1); SetTileText(txt, card)
                
                if player1TingMap[idx] then
                    local tingBox = CreateFrame("Frame", nil, visual, "BackdropTemplate")
                    tingBox:SetSize(18, 18); tingBox:SetPoint("TOPRIGHT", 2, 2)
                    tingBox:SetBackdrop({bgFile="Interface\\ChatFrame\\ChatFrameBackground", edgeFile="Interface\\Buttons\\WHITE8X8", edgeSize=1})
                    tingBox:SetBackdropColor(0,0,0,0.6); tingBox:SetBackdropBorderColor(0,1,0,1)
                    local tingIcon = tingBox:CreateFontString(nil, "OVERLAY", "GameFontNormalSmall")
                    tingIcon:SetPoint("CENTER", 0, 0); tingIcon:SetText("|cff00ff00听|r")
                end
                
                if gameState == "PLAYING" and turn == 1 and handSize % 3 == 2 then
                    hitbox:SetScript("OnEnter", function() 
                        visual:SetPoint("BOTTOMLEFT", 0, 12)
                        if player1TingMap[idx] then ShowTingTooltip(hitbox, player1TingMap[idx]) end 
                    end)
                    hitbox:SetScript("OnLeave", function() 
                        visual:SetPoint("BOTTOMLEFT", 0, 0)
                        if f.TingTip then f.TingTip:Hide() end 
                    end)
                    hitbox:SetScript("OnClick", function() 
                        ClearActions()
                        if f.TingTip then f.TingTip:Hide() end
                        local removed = table.remove(p.hand, idx); lastDiscard = removed; table.insert(p.discards, removed)
                        PlayMahjongSound()
                        SortHand(p.hand); gameState = "WAITING"; RefreshTable(); C_Timer.After(0.8, function() EvaluateTurn(1) end)
                    end)
                else visual:SetAlpha(0.7); hitbox:EnableMouse(false) end
            elseif i == 3 then
                local showCard = not COVER_AI_HAND or revealWinnerHand[i]
                local tile = CreateTileUI(handCont, 22, 32, showCard and card or nil, not showCard, isLastDraw)
                tile:SetPoint("TOPRIGHT", -((idx-1)*24 + (isLastDraw and 10 or 0)), 0)
            elseif i == 2 then
                -- 下家（右）：靠左对齐
                local showCard = not COVER_AI_HAND or revealWinnerHand[i]
                local tile = CreateTileUI(handCont, 32, 22, showCard and card or nil, not showCard, isLastDraw, nil, true)
                tile:SetPoint("BOTTOMLEFT", 0, ((idx-1)*24 + (isLastDraw and 10 or 0)))
            elseif i == 4 then
                -- 上家（左）：靠右对齐
                local showCard = not COVER_AI_HAND or revealWinnerHand[i]
                local tile = CreateTileUI(handCont, 32, 22, showCard and card or nil, not showCard, isLastDraw, nil, true)
                tile:SetPoint("TOPRIGHT", 0, -(idx-1)*24 + (isLastDraw and -10 or 0))
            end
        end

        for _, child in ipairs({discCont:GetChildren()}) do child:Hide() end
        for idx, card in ipairs(p.discards) do
            local row, col = math.floor((idx-1) / 6), (idx-1) % 6
            local isLatest = (idx == #p.discards and card == lastDiscard)
            local tile = CreateTileUI(discCont, 25, 38, card, false, isLatest, {1, 0.2, 0.2, 1})
            tile:SetPoint("TOPLEFT", col*27, -row*40)
        end
    end
end

-- 7. 动作逻辑
function ShowActions(actions, currentTurnSeat, isSelfDraw)
    if not f.ActionPanel then 
        f.ActionPanel = CreateFrame("Frame", nil, f)
        f.ActionPanel:SetSize(400, 50) 
    end
    f.ActionPanel:SetPoint("BOTTOM", 0, 160) 
    
    local ap = f.ActionPanel; for _, child in ipairs({ap:GetChildren()}) do child:Hide() end; ap:Show()
    PlaySoundFile("Interface\\AddOns\\MaJiang\\beep.ogg", "Master")
    local x, sortedNames = 0, {"胡", "杠", "碰", "吃"}
    for _, name in ipairs(sortedNames) do
        if actions[name] then
            local btn = CreateFrame("Button", nil, ap, "UIPanelButtonTemplate"); btn:SetSize(65, 35)
            btn:SetText(name == "胡" and "|cffff0000" .. name .. "|r" or name)
            btn:SetPoint("CENTER", x, 0); btn:SetScript("OnClick", function() ClearActions(); actions[name]() end)
            x = x + 75
        end
    end
    local pass = CreateFrame("Button", nil, ap, "UIPanelButtonTemplate"); pass:SetSize(65, 35); pass:SetText("|cffffd100过|r")
    pass:SetPoint("CENTER", x, 0); pass:SetScript("OnClick", function() ClearActions(); if not isSelfDraw then DrawTile((currentTurnSeat % 4) + 1) end end)
end

function ClearActions() if f.ActionPanel then f.ActionPanel:Hide() end end

-- 8. 游戏流程
function EvaluateTurn(fromSeat)
    local nextSeat = (fromSeat % 4) + 1
    local function getCount(seat, card) local c = 0; for _,h in ipairs(players[seat].hand) do if h == card then c = c + 1 end end return c end
    for s = 1, 4 do
        if s ~= fromSeat then
            local p = players[s]; local winHand = {unpack(p.hand)}; table.insert(winHand, lastDiscard)
            if IsWin(winHand) then
                gameState = "FINISHED"
                if s == 1 then
                    ShowActions({["胡"] = function()
                        f.WallText:SetText("|cffff0000胡  了 !|r")
                        f.WallText:SetScale(2)
                        RefreshTable()
                        C_Timer.After(1, function() f.StartBtn:Show() end)
                    end}, fromSeat, false)
                else
                    revealWinnerHand[s] = true
                    f.WallText:SetText("|cffff0000" .. p.name .. " 胡了!|r")
                    f.WallText:SetScale(2)
                    RefreshTable()
                    C_Timer.After(1, function() f.StartBtn:Show() end)
                end
                return
            end
            local count = getCount(s, lastDiscard)
            local chowTiles = (nextSeat == s) and CanChow(p.hand, lastDiscard)
            if s == 1 then
                local acts = {}
                if count == 3 then acts["杠"] = function() table.remove(players[fromSeat].discards); for j=1,3 do for k,v in ipairs(p.hand) do if v==lastDiscard then table.remove(p.hand, k) break end end end; for j=1,4 do table.insert(p.melds, lastDiscard) end; PlayMahjongSound(); DrawTile(1) end end
                if count >= 2 then
                    acts["碰"] = function() table.remove(players[fromSeat].discards); for j=1,2 do for k,v in ipairs(p.hand) do if v==lastDiscard then table.remove(p.hand, k) break end end end; for j=1,3 do table.insert(p.melds, lastDiscard) end; PlayMahjongSound(); turn=1; gameState="PLAYING"; SortHand(p.hand); RefreshTable() end
                end
                if chowTiles then
                    acts["吃"] = function()
                        table.remove(players[fromSeat].discards)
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
                local isGang = (count == 3); table.remove(players[fromSeat].discards); local rc = isGang and 3 or 2
                for j=1, rc do for k,v in ipairs(p.hand) do if v==lastDiscard then table.remove(p.hand, k) break end end end
                for j=1, (isGang and 4 or 3) do table.insert(p.melds, lastDiscard) end
                PlayMahjongSound()
                turn = s; gameState = "PLAYING"; SortHand(p.hand); RefreshTable()
                if isGang then DrawTile(s) else C_Timer.After(1.2, function() if gameState ~= "PLAYING" then return end; local disc = table.remove(p.hand, #p.hand); lastDiscard = disc; table.insert(p.discards, disc); PlayMahjongSound(); SortHand(p.hand); RefreshTable(); C_Timer.After(0.8, function() EvaluateTurn(s) end) end) end
                return
            end
        end
    end
    DrawTile(nextSeat)
end

function DrawTile(seat)
    if #deck == 0 then 
        gameState = "FINISHED"
        f.WallText:SetText("|cffff0000流  局|r")
        RefreshTable()
        f.StartBtn:Show() -- 核心修复：流局显示按钮
        return 
    end
    local tile = table.remove(deck, 1); table.insert(players[seat].hand, tile)
    turn = seat; gameState = "PLAYING"; RefreshTable()
    if seat == 1 then
        local actions = {}
        if IsWin(players[1].hand) then
            actions["胡"] = function()
                gameState = "FINISHED"
                f.WallText:SetText("|cffff0000自  摸 !|r")
                f.WallText:SetScale(2)
                RefreshTable()
                C_Timer.After(1, function() f.StartBtn:Show() end)
            end
        end
        local kongCard = CanKong(players[1].hand)
        if kongCard then
            actions["杠"] = function()
                for i = 1, 4 do
                    for j, v in ipairs(players[1].hand) do
                        if v == kongCard then
                            table.remove(players[1].hand, j)
                            break
                        end
                    end
                end
                for i = 1, 4 do
                    table.insert(players[1].melds, kongCard)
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
        C_Timer.After(1.2, function()
            if gameState ~= "PLAYING" then return end
            if IsWin(players[seat].hand) then
                gameState = "FINISHED"
                revealWinnerHand[seat] = true
                f.WallText:SetText("|cffff0000" .. players[seat].name .. " 自摸!|r")
                f.WallText:SetScale(2)
                RefreshTable()
                C_Timer.After(1, function() f.StartBtn:Show() end)
                return
            end
            local kongCard = CanKong(players[seat].hand)
            if kongCard then
                for i = 1, 4 do
                    for j, v in ipairs(players[seat].hand) do
                        if v == kongCard then
                            table.remove(players[seat].hand, j)
                            break
                        end
                    end
                end
                for i = 1, 4 do
                    table.insert(players[seat].melds, kongCard)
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
            table.insert(players[seat].discards, discardCard)
            PlayMahjongSound()
            SortHand(players[seat].hand)
            RefreshTable()
            C_Timer.After(0.8, function() EvaluateTurn(seat) end)
        end)
    end
end

-- 9. UI 布局
f:SetSize(950, 850); f:SetPoint("CENTER"); f:SetFrameStrata("FULLSCREEN_DIALOG")
f:SetBackdrop({bgFile="Interface\\DialogFrame\\UI-DialogBox-Background", edgeFile="Interface\\DialogFrame\\UI-DialogBox-Border", tile=true, tileSize=32, edgeSize=32, insets={left=8,right=8,top=8,bottom=8}})
f:EnableMouse(true); f:SetMovable(true); f:RegisterForDrag("LeftButton"); f:SetScript("OnDragStart", f.StartMoving); f:SetScript("OnDragStop", f.StopMovingOrSizing); f:Hide()
f.StatusText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalLarge"); f.StatusText:SetPoint("TOP", 0, -20)
f.WallText = f:CreateFontString(nil, "OVERLAY", "GameFontNormalHuge"); f.WallText:SetPoint("CENTER", 0, 0)

-- 关闭按钮
f.CloseBtn = CreateFrame("Button", nil, f, "UIPanelCloseButton")
f.CloseBtn:SetPoint("TOPRIGHT", -5, -5)
f.CloseBtn:SetScript("OnClick", function() f:Hide() end)

f.PlayerAreas = {}
local layouts = {
    [1] = {x=0, y=40, align="BOTTOM", w=550, h=80, dPos={"BOTTOMLEFT", 190, 160}, mPos={"BOTTOMLEFT", 460, 5}},
    [2] = {x=-40, y=40, align="RIGHT", w=100, h=400, dPos={"TOPRIGHT", -150, -120}, mPos={"TOPLEFT", 20, 50}},
    [3] = {x=0, y=-90, align="TOP", w=400, h=60, dPos={"TOPLEFT", 120, -130}, mPos={"TOPRIGHT", -410, -5}},
    [4] = {x=40, y=0, align="LEFT", w=100, h=400, dPos={"TOPLEFT", 150, -120}, mPos={"BOTTOMLEFT", 20, 50}}
}
local roleNames = {"我", "下家", "对家", "上家"}
for i=1,4 do
    local area = CreateFrame("Frame", nil, f)
    area:SetSize(layouts[i].w, layouts[i].h)
    area:SetPoint(layouts[i].align, layouts[i].x, layouts[i].y)
    local name = area:CreateFontString(nil, "OVERLAY", "GameFontNormal")
    name:SetPoint("CENTER", 0, (i==1 or i==3) and 40 or 60); name:SetText(roleNames[i])
    local disc = CreateFrame("Frame", nil, area); disc:SetSize(170, 150); disc:SetPoint(unpack(layouts[i].dPos)); area.discards = disc
    local hand = CreateFrame("Frame", nil, area); hand:SetSize(layouts[i].w, layouts[i].h); hand:SetPoint("CENTER"); area.hand = hand
    local melds = CreateFrame("Frame", nil, area); melds:SetSize(120, 300); melds:SetPoint(unpack(layouts[i].mPos)); area.melds = melds
    f.PlayerAreas[i] = area
end

f.StartBtn = CreateFrame("Button", nil, f, "UIPanelButtonTemplate"); f.StartBtn:SetSize(140, 40); f.StartBtn:SetPoint("CENTER", 0, -60); f.StartBtn:SetText("开始新游戏")
f.StartBtn:SetScript("OnClick", function()
    f.StartBtn:Hide(); f.WallText:SetScale(1); f.WallText:SetText(""); deck = {}
    for _, t in ipairs({'W', 'T', 'S'}) do for i=1,9 do for j=1,4 do table.insert(deck, i..t) end end end
    for i=1,7 do for j=1,4 do table.insert(deck, i.."F") end end
    for i=#deck, 2, -1 do local j=math.random(i); deck[i], deck[j] = deck[j], deck[i] end
    players = {}
    revealWinnerHand = {}
    for i=1,4 do
        players[i] = {name=roleNames[i], hand={}, discards={}, melds={}}
        for j=1,13 do table.insert(players[i].hand, table.remove(deck, 1)) end
        SortHand(players[i].hand)
    end
    DrawTile(1)
end)

SLASH_MAHJONG1 = "/mj"; SlashCmdList["MAHJONG"] = function() if f:IsShown() then f:Hide() else f:Show() end end