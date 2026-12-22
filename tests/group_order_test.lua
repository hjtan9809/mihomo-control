#!/usr/bin/env lua5.4

local function plugin_root()
  local source = debug.getinfo(1, "S").source
  if source:sub(1, 1) == "@" then
    source = source:sub(2)
  end
  local dir = source:match("^(.*)/") or "."
  if dir:match("/tests$") or dir == "tests" then
    return dir .. "/.."
  end
  return dir
end

local function assert_eq(actual, expected, message)
  if actual ~= expected then
    error((message or "assert_eq") .. ": expected " .. tostring(expected) .. ", got " .. tostring(actual))
  end
end

local function assert_tables_eq(actual, expected, message)
  if #actual ~= #expected then
    error((message or "assert_tables_eq") .. ": length " .. tostring(#actual) .. " != " .. tostring(#expected))
  end
  for index, value in ipairs(expected) do
    if actual[index] ~= value then
      error((message or "assert_tables_eq") .. ": index " .. index .. " expected " .. tostring(value) .. ", got " .. tostring(actual[index]))
    end
  end
end

local logic = dofile(plugin_root() .. "/group_logic.luau")

local groups = {
  { name = "zeta" },
  { name = "alpha" },
  { name = "beta" },
}

logic.apply_group_order(groups, { "beta", "alpha" })
assert_tables_eq({ groups[1].name, groups[2].name, groups[3].name }, { "beta", "alpha", "zeta" }, "known order first")

logic.apply_group_order(groups, {})
assert_tables_eq({ groups[1].name, groups[2].name, groups[3].name }, { "alpha", "beta", "zeta" }, "unknown groups sort alphabetically")

local reordered, order = logic.reorder_groups({
  { name = "a" },
  { name = "b" },
  { name = "c" },
}, "c", 1)
assert(reordered ~= nil, "reorder_groups should succeed")
assert_tables_eq(order, { "c", "a", "b" }, "move to front")

reordered, order = logic.reorder_groups({
  { name = "a" },
  { name = "b" },
  { name = "c" },
}, "a", 4)
assert_tables_eq(order, { "b", "c", "a" }, "move to back")

assert(logic.reorder_groups({ { name = "a" } }, "missing", 1) == nil, "unknown group is rejected")
assert(logic.reorder_groups({ { name = "a" } }, "a", nil) == nil, "missing index is rejected")

assert_eq(logic.normalize_group_order({ "b", "", "a", "b", "a" })[1], "b", "dedupe keeps first occurrence")
assert_eq(#logic.normalize_group_order({ "b", "", "a", "b", "a" }), 2, "dedupe drops blanks and duplicates")

assert_eq(logic.clamp_interval(0), 1, "interval floor")
assert_eq(logic.clamp_interval(120), 60, "interval ceiling")
assert_eq(logic.clamp_interval(5), 5, "interval passthrough")

local traffic = { up = 1, down = 2, upTotal = 3, downTotal = 4 }
assert(logic.traffic_changed(traffic, { up = 1, down = 2, upTotal = 3, downTotal = 4 }) == false, "identical traffic is unchanged")
assert(logic.traffic_changed(traffic, { up = 9, down = 2, upTotal = 3, downTotal = 4 }) == true, "changed traffic is detected")

local sample_connections = {
  downloadTotal = 6694145524,
  uploadTotal = 123456,
  memory = 116858880,
  connections = {
    { id = "a", chains = { "DIRECT" } },
    { id = "b", chains = { "Proxy" } },
  },
}
local summary = logic.parse_connections_summary(sample_connections)
assert(summary ~= nil, "connections summary parses")
assert_eq(summary.count, 2, "connection count")
assert_eq(summary.downloadTotal, 6694145524, "download total")
assert_eq(summary.uploadTotal, 123456, "upload total")
assert_eq(summary.memory, 116858880, "memory")

local jq_summary = logic.parse_connections_summary({
  count = 105,
  downloadTotal = 7941293315,
  uploadTotal = 283438043,
  memory = 0,
})
assert(jq_summary ~= nil, "jq-shaped summary parses")
assert_eq(jq_summary.count, 105, "jq count field")

assert(logic.parse_connections_summary(nil) == nil, "nil is rejected")
assert(logic.parse_connections_summary("not a table") == nil, "non-table is rejected")

assert(
  logic.connections_body_needs_external_decode(string.rep("x", logic.CONNECTIONS_INLINE_DECODE_LIMIT)) == false,
  "at-limit connections body stays inline"
)
assert(
  logic.connections_body_needs_external_decode(string.rep("x", logic.CONNECTIONS_INLINE_DECODE_LIMIT + 1)) == true,
  "over-limit connections body uses jq"
)

local sample_proxies = {
  proxies = {
    ["Node A"] = {
      history = { { delay = 42 } },
    },
    ["Node B"] = {
      history = { { delay = 0 } },
    },
    Selector = {
      type = "Selector",
      now = "Node A",
      hidden = false,
      testUrl = "http://example.test/generate_204",
      all = { "Node A", "Node B" },
    },
  },
}
local built = logic.build_groups_from_proxies(sample_proxies.proxies, "http://fallback.test")
assert_eq(#built, 1, "one proxy group")
assert_eq(built[1].name, "Selector", "group name")
assert_eq(built[1].members[1].delay, 42, "member delay from history")
assert_eq(built[1].members[2].delay, 0, "failed probe delay is kept")

local slim = {
  delays = { ["Node A"] = 42, ["Node B"] = 0 },
  groups = {
    {
      name = "Selector",
      type = "Selector",
      now = "Node A",
      hidden = false,
      testUrl = "http://example.test/generate_204",
      members = { "Node A", "Node B" },
    },
  },
}
local from_slim = logic.build_groups_from_slim_proxies(slim, "http://fallback.test")
assert_eq(#from_slim, 1, "slim projection yields one group")
assert_eq(from_slim[1].members[1].delay, 42, "slim member delay")

assert(logic.proxies_body_needs_external_decode(string.rep("x", logic.PROXIES_INLINE_DECODE_LIMIT)) == false, "at-limit body stays inline")
assert(logic.proxies_body_needs_external_decode(string.rep("x", logic.PROXIES_INLINE_DECODE_LIMIT + 1)) == true, "over-limit body uses jq")

local server = logic.normalize_server({
  id = "home",
  name = "Home",
  host = "127.0.0.1",
  port = 9090,
  secret = "token",
})
assert(server ~= nil, "server normalizes")
assert_eq(server.port, 9090, "server port")

local public = logic.public_server_view(server)
assert(public.secret == nil, "public view hides secret")
assert(public.hasSecret == true, "public view notes secret")

local store = logic.normalize_servers_store({
  activeId = "home",
  servers = { server },
  groupOrders = { home = { "A", "B" } },
})
assert_eq(store.activeId, "home", "store active id")
assert_eq(#store.servers, 1, "store keeps servers")
assert_eq(store.groupOrders.home[1], "A", "store keeps group order")

local updated = logic.upsert_server(store.servers, {
  id = "home",
  name = "Home Lab",
  host = "10.0.0.2",
  port = 9090,
})
assert_eq(updated[1].name, "Home Lab", "upsert replaces server")

local reduced = logic.delete_server(updated, "home")
assert_eq(#reduced, 0, "delete removes server")

-- Subscription-Userinfo header parsing (quota display).
local header_dump = "HTTP/2 200 \r\nserver: caddy\r\nSubscription-Userinfo: upload=455727941; download=6174315083; total=1073741824000; expire=1798675200\r\n\r\n"

local header = logic.find_subscription_userinfo(header_dump)
assert_eq(header, "upload=455727941; download=6174315083; total=1073741824000; expire=1798675200", "userinfo header extracted")

local info = logic.parse_subscription_userinfo(header)
assert_eq(info.upload, 455727941, "upload parsed")
assert_eq(info.download, 6174315083, "download parsed")
assert_eq(info.total, 1073741824000, "total parsed")
assert_eq(info.expire, 1798675200, "expire parsed")

local summary = logic.summarize_subscription(info)
assert_eq(summary.used, 455727941 + 6174315083, "used is upload + download")
assert_eq(summary.total, 1073741824000, "total kept")

-- Panels that answer with human units and spacing.
local human = logic.parse_subscription_userinfo("upload=1.5 GB; download=512 MB; total=100.00GB; expire=0")
assert_eq(human.upload, math.floor(1.5 * 1024 ^ 3), "human unit upload")
assert_eq(human.download, 512 * 1024 ^ 2, "human unit download")
assert_eq(human.total, 100 * 1024 ^ 3, "human unit total")

-- Redirects repeat the header block; the last one wins.
local redirected = "Subscription-Userinfo: upload=1; download=2; total=3; expire=0\r\n\r\nSubscription-Userinfo: upload=10; download=20; total=30; expire=0\r\n"
assert_eq(logic.find_subscription_userinfo(redirected), "upload=10; download=20; total=30; expire=0", "last header block wins")

assert(logic.find_subscription_userinfo("HTTP/2 204\r\n\r\n") == nil, "missing header returns nil")
assert(logic.parse_subscription_userinfo(nil) == nil, "nil header value")
assert(logic.parse_subscription_userinfo("foo=1") == nil, "unknown keys are ignored")
local rest, global = logic.split_global_group({
  { name = "GLOBAL", type = "Selector", now = "node-a", members = { { name = "node-a" } } },
  { name = "Proxy", type = "Selector" },
  { name = "Auto", type = "URLTest" },
})
assert_eq(#rest, 2, "GLOBAL removed from the group list")
assert_eq(rest[1].name, "Proxy", "other groups kept in order")
assert_eq(global ~= nil and global.now, "node-a", "global selector keeps its members")

local no_global, missing = logic.split_global_group({ { name = "Proxy" } })
assert_eq(#no_global, 1, "groups kept when GLOBAL is absent")
assert(missing == nil, "no global selector without a GLOBAL group")

assert_eq(logic.clamp_quota_minutes(5), 5, "quota minutes pass through")
assert_eq(logic.clamp_quota_minutes(0), 1, "quota minutes floor at 1")
assert_eq(logic.clamp_quota_minutes(121), 120, "quota minutes cap at 120")
assert_eq(logic.clamp_quota_minutes(nil), 5, "quota minutes default at 5")
assert_eq(logic.clamp_quota_minutes("7.9"), 7, "quota minutes truncate strings")

assert_eq(logic.parse_byte_count("12"), 12, "plain byte count")
assert_eq(logic.parse_byte_count("0"), 0, "zero byte count")
assert(logic.parse_byte_count("abc") == nil, "garbage byte count")

print("mihomo-control group_logic tests: ok")
