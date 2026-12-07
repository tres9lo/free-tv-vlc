--[[
  Free TV - VLC services discovery

  Downloads the complete iptv-org channel list when the "Free TV" service is
  opened in VLC's Internet panel and lists every channel, grouped by category.

  Channels are fetched fresh each time the service starts; nothing is cached.

  By tres9lo - https://github.com/tres9lo
  Source: https://iptv-org.github.io/iptv/
--]]

local INDEX_URL = "https://iptv-org.github.io/iptv/index.m3u"
local MAX_BYTES = 32 * 1024 * 1024
local MAX_CHANNELS = 30000

function descriptor()
    return {
        title = "Free TV",
        capabilities = {},
        url = "https://iptv-org.github.io/",
        artwork = "free-tv-icon.png",
    }
end

-- VLC's Lua stream reader handles plain HTTP but not TLS (reads return nil
-- on https URLs), so TLS goes through curl when the sandbox allows it.
local function download_http(url)
    local stream, err = vlc.stream(url)
    if not stream then
        return nil, err or "cannot open stream"
    end

    local chunks, total = {}, 0
    while true do
        local line = stream:readline()
        if not line then
            break
        end
        total = total + #line + 1
        if total > MAX_BYTES then
            return nil, "channel list is larger than expected"
        end
        chunks[#chunks + 1] = line
    end
    if total == 0 then
        return nil, "empty response"
    end
    return table.concat(chunks, "\n")
end

local function download_curl(url)
    if type(io) ~= "table" or type(io.popen) ~= "function" then
        return nil, "no shell access"
    end

    local pipe = io.popen(string.format("curl -fsSL --max-time 120 %q", url))
    if not pipe then
        return nil, "could not start curl"
    end

    local body = pipe:read("*a")
    local _, reason, code = pipe:close()
    if reason == "exit" and code ~= 0 then
        return nil, "curl exited with status " .. tostring(code)
    end
    if not body or #body == 0 then
        return nil, "empty response"
    end
    if #body > MAX_BYTES then
        return nil, "channel list is larger than expected"
    end
    return body
end

local function download(url)
    if url:sub(1, 6) == "https:" then
        local body, err = download_curl(url)
        if body then
            return body
        end
        vlc.msg.warn("Free TV: curl failed (" .. tostring(err) .. "), retrying over VLC stream")
    end
    return download_http(url)
end

-- Many channels carry several groups ("Entertainment;Family;General");
-- the first one keeps the panel to a readable number of categories.
local function primary_group(group)
    local first = group:match("^%s*([^;]+)")
    return first or group
end

-- #EXTINF:-1 tvg-id="x" tvg-logo="y" group-title="News",Channel Name
local DEAD_URL_RE = {
    "^srt://",
    "^rtmp://",
}

local function dead_url(url)
    if not url or url == "" then
        return true
    end
    for _, pat in ipairs(DEAD_URL_RE) do
        if url:match(pat) then
            return true
        end
    end
    return false
end

local function parse(text)
    local channels = {}
    local pending = nil
    local seen = {}

    for line in text:gmatch("[^\r\n]+") do
        if line:sub(1, 7) == "#EXTINF" then
            local logo = line:match('tvg%-logo="([^"]*)"') or ""
            local group = line:match('group%-title="([^"]*)"') or "Undefined"
            local name = line:match(",([^,]*)$") or ""
            if name ~= "" then
                pending = { name = name, group = primary_group(group), logo = logo }
            end
        elseif line:sub(1, 1) ~= "#" and pending and line ~= "" then
            pending.url = line
            if not seen[pending.url] and not dead_url(pending.url) then
                seen[pending.url] = true
                channels[#channels + 1] = pending
            end
            pending = nil
            if #channels >= MAX_CHANNELS then
                break
            end
        end
    end

    return channels
end

function main()
    local started = os.clock()
    vlc.msg.info("Free TV: fetching " .. INDEX_URL)

    local text, err = download(INDEX_URL)
    if not text then
        vlc.msg.err("Free TV: download failed: " .. tostring(err))
        vlc.sd.add_item({ title = "Free TV - could not load channel list", path = "" })
        return
    end

    local channels = parse(text)
    vlc.msg.info(string.format("Free TV: parsed %d channels", #channels))
    if #channels == 0 then
        vlc.msg.err("Free TV: no channels parsed")
        return
    end

    -- One node per category, created on first use and reused afterwards.
    local nodes = {}
    local order = {}
    local added = 0

    for _, ch in ipairs(channels) do
        local node = nodes[ch.group]
        if not node then
            node = vlc.sd.add_node({ title = ch.group })
            nodes[ch.group] = node
            order[#order + 1] = ch.group
        end
        node:add_subitem({
            path = ch.url,
            title = ch.name,
            arturl = ch.logo,
        })
        added = added + 1
    end

    vlc.msg.info(string.format(
        "Free TV: added %d channels in %d categories in %.1fs",
        added, #order, os.clock() - started
    ))
end
