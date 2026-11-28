-- Ring buffer of recent game events that the AI agent can poll with get_events.

Bridge = Bridge or {}

local MAX_EVENTS <const> = 300
local events = {}
local nextId = 1

---@param eventType string
---@param data table
function Bridge.PushEvent(eventType, data)
    data = data or {}
    data.id = nextId
    data.type = eventType
    data.time = os.time()

    events[#events + 1] = data
    nextId = nextId + 1

    if #events > MAX_EVENTS then
        table.remove(events, 1)
    end
end

---@param sinceId? number return only events with id > sinceId
---@param limit? number
function Bridge.GetEvents(sinceId, limit)
    sinceId = tonumber(sinceId) or 0
    limit = math.min(tonumber(limit) or 50, MAX_EVENTS)

    local result = {}

    for i = 1, #events do
        if events[i].id > sinceId then
            result[#result + 1] = events[i]
        end
    end

    -- keep the newest `limit` entries
    if #result > limit then
        result = { table.unpack(result, #result - limit + 1, #result) }
    end

    return { events = result, lastId = nextId - 1 }
end

-- character name (esx_identity) first, the FiveM account name only before the character is loaded
local function playerName(src)
    local x = ESX and ESX.GetPlayerFromId and ESX.GetPlayerFromId(src)
    local n = x and x.getName and x.getName()
    if type(n) == "string" and n ~= "" then return n end
    return GetPlayerName(src) or ("#%s"):format(src)
end

AddEventHandler("esx:playerLoaded", function(src, xPlayer)
    Bridge.PushEvent("player_loaded", { player = src, name = xPlayer.getName(), identifier = xPlayer.identifier })
end)

AddEventHandler("esx:playerDropped", function(src, reason)
    Bridge.PushEvent("player_dropped", { player = src, name = playerName(src), reason = reason })
end)

AddEventHandler("chatMessage", function(src, author, message)
    Bridge.PushEvent("chat", { player = src, name = author, message = message })
end)

RegisterNetEvent("esx:onPlayerDeath", function(data)
    local src = source
    data = type(data) == "table" and data or {}
    Bridge.PushEvent("player_death", {
        player = src,
        name = playerName(src),
        killedByPlayer = data.killedByPlayer == true,
        killerServerId = tonumber(data.killerServerId),
    })
end)

AddEventHandler("esx:addAccountMoney", function(src, account, amount, reason)
    Bridge.PushEvent("money_add", { player = src, account = account, amount = amount, reason = reason })
end)

AddEventHandler("esx:removeAccountMoney", function(src, account, amount, reason)
    Bridge.PushEvent("money_remove", { player = src, account = account, amount = amount, reason = reason })
end)

AddEventHandler("esx:setAccountMoney", function(src, account, amount, reason)
    Bridge.PushEvent("money_set", { player = src, account = account, amount = amount, reason = reason })
end)

AddEventHandler("esx:onAddInventoryItem", function(src, item, count)
    Bridge.PushEvent("item_add", { player = src, item = item, newCount = count })
end)

AddEventHandler("esx:onRemoveInventoryItem", function(src, item, count)
    Bridge.PushEvent("item_remove", { player = src, item = item, newCount = count })
end)

AddEventHandler("esx:setJob", function(src, job, lastJob)
    Bridge.PushEvent("job_change", {
        player = src,
        job = job and job.name,
        grade = job and job.grade,
        lastJob = lastJob and lastJob.name,
    })
end)
