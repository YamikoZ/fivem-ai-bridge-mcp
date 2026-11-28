-- HTTP entry point: POST http://127.0.0.1:30120/ai_bridge/rpc
-- Body: { "action": "<name>", "params": { ... } }
-- Header: Authorization: Bearer <ai_bridge_token from secrets.cfg>

local TOKEN <const> = GetConvar("ai_bridge_token", "")
local MAX_BODY <const> = 64 * 1024

local function isLoopback(address)
    if type(address) ~= "string" then
        return false
    end

    local host = address:match("^%[(.-)%]") or address:match("^([^:]+):%d+$") or address

    return host == "127.0.0.1" or host == "::1" or host == "localhost"
end

local function constantTimeEquals(a, b)
    if type(a) ~= "string" or type(b) ~= "string" or #a ~= #b then
        return false
    end

    local diff = 0

    for i = 1, #a do
        diff = diff | (a:byte(i) ~ b:byte(i))
    end

    return diff == 0
end

local function respond(res, status, body)
    res.writeHead(status, { ["Content-Type"] = "application/json" })
    res.send(json.encode(body))
end

local function audit(action, params, ok, err)
    print(("[^5ai_bridge^7] %s %s%s"):format(
        ok and "^2OK^7" or "^1FAIL^7",
        action,
        err and (" - " .. tostring(err)) or ""
    ))
    Bridge.PushEvent("bridge_call", { action = action, ok = ok, error = err, params = params })
end

if TOKEN == "" or #TOKEN < 24 then
    print("[^1ai_bridge^7] ai_bridge_token is missing or shorter than 24 chars - the bridge is DISABLED. Set it in secrets.cfg.")
end

SetHttpHandler(function(req, res)
    if req.path ~= "/rpc" then
        return respond(res, 404, { ok = false, error = "not found" })
    end

    if TOKEN == "" or #TOKEN < 24 then
        return respond(res, 503, { ok = false, error = "bridge disabled: ai_bridge_token not configured" })
    end

    if not isLoopback(req.address) then
        return respond(res, 403, { ok = false, error = "only local connections are allowed" })
    end

    local auth = req.headers["Authorization"] or req.headers["authorization"] or ""
    local provided = auth:match("^Bearer%s+(.+)$")

    if not constantTimeEquals(provided, TOKEN) then
        return respond(res, 401, { ok = false, error = "invalid token" })
    end

    if req.method ~= "POST" then
        return respond(res, 405, { ok = false, error = "use POST" })
    end

    req.setDataHandler(function(body)
        if #body > MAX_BODY then
            return respond(res, 413, { ok = false, error = "body too large" })
        end

        local okDecode, payload = pcall(json.decode, body)

        if not okDecode or type(payload) ~= "table" or type(payload.action) ~= "string" then
            return respond(res, 400, { ok = false, error = "body must be JSON {action, params}" })
        end

        local action = payload.action
        local params = type(payload.params) == "table" and payload.params or {}
        local handler = Bridge.Actions[action]

        if not handler then
            local names = {}
            for name in pairs(Bridge.Actions) do names[#names + 1] = name end
            table.sort(names)
            return respond(res, 400, { ok = false, error = ("unknown action '%s'"):format(action), actions = names })
        end

        -- run in a thread so actions may Wait/Await
        CreateThread(function()
            local ok, result = pcall(handler, params)

            if ok then
                audit(action, params, true)
                return respond(res, 200, { ok = true, result = result })
            end

            local message = type(result) == "table" and result.bridgeError or tostring(result)
            audit(action, params, false, message)
            respond(res, type(result) == "table" and result.bridgeError and 400 or 500, { ok = false, error = message })
        end)
    end)
end)

print(("[^5ai_bridge^7] listening on /%s/rpc (local only)"):format(GetCurrentResourceName()))
