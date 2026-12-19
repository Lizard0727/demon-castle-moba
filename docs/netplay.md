# Online play (peer-to-peer + optional relay)

One player hosts, others join either by **room code** (connection ladder, below) or by direct `IP:port` (advanced fallback).
The host is authoritative; transport is ENet (UDP) for direct paths and a WebSocket relay (`tools/relay`) as the last resort.
Root-cause analysis of the old room-code failures and NAT-lab results: `docs/netplay-diagnosis.md`.

**Reliability, honestly:** without a relay, players who are both behind symmetric NAT / carrier-grade NAT or behind a
UDP-blocking firewall cannot connect (no P2P technique can do it). With `relay_url` set, everything that can open a
`wss://` connection connects; direct UDP is still preferred whenever it works.

## Room-code mode: the connection ladder (`src/net/room_link.gd`)

Host (`NetSession.host_room`): binds UDP, asks STUN (`room.stun_servers`, 4 public servers; the relay can answer STUN
too) for its public mapping, tries UPnP-IGD + NAT-PMP (`port_mapper.gd`, detects double NAT / CGNAT), registers the room
on the relay (`relay_url`) **and** on the public PeerJS server (`dcm-<CODE>`), then runs a `HybridPeer`: the ENet server
plus relay members presented to Godot as one MultiplayerPeer. While waiting it sends a STUN keepalive every
`keepalive_secs` so its NAT mapping does not expire.

Client (`NetSession.join_room`), in parallel where possible:

1. Gather candidates: LAN addresses, global IPv6, STUN public mapping (+ port delta for symmetric NATs).
2. Send an offer over the relay socket and PeerJS (either suffices); the host answers with its candidates (LAN, IPv6,
   UPnP/NAT-PMP mapping, STUN public) and starts punching every client candidate (and predicted ports).
3. ICE-style check on the raw UDP socket: the client sprays probes at every host candidate; the first host punch that
   arrives picks the path (also discovers peer-reflexive ports). After `probe_timeout` without a punch: one blind ENet
   attempt at the best candidate.
4. ENet handshake (`enet_handshake_secs`). Success = direct (局域网 / IPv6 / UPnP / UDP 打洞).
5. Fallback: on any hard failure, or at `relay_fallback_secs` (8 s), the client joins the room as a relay member over the
   already-open WebSocket. Lab measurement: 7.0-7.9 s from pressing join to the lobby when direct is impossible.

"房间不存在" is only reported after `no_room_grace` (3 s) of repeated offers. Rooms may have a password (hash checked by
host and relay). Settings: `assets/data/net_config.json` -> `room` (timeouts, STUN list, `relay_url`, `upnp`, `natpmp`).
Players can also enter a relay URL in game (联机对战 -> 中继服务器), stored in `user://net_user.json`
(`NetConfig.set_user_relay_url`), which wins over the json.

`relay_url` empty: the ladder stops after step 4 and the failure message names the missing relay; the 联机对战 screen
explains how to deploy `tools/relay` (Fly.io / Render / VPS / next to an existing server: `tools/relay/README.md`).

## 连接诊断 (diagnostics)

`NetSession.diag` (`src/net/net_diag.gd`) records every phase with a timestamp (`+1.02s check 收到房主的打洞包 …`) and
facts: room code, final method, failure reason, NAT type, public / local address, IPv6, port mapping, signaling
channels, relay, peer NAT, RTT. The 连接诊断 button on the 联机对战 and 联机房间 screens opens `NetDiagPanel`
(live view, advice, 复制诊断信息 copies the plain-text report). The report contains IP addresses, nothing else personal.
Set `DCM_NET_LOG=1` to also print the log to stdout.

## Friends, presence and invites (`src/net/presence_client.gd`, `friend_store.gd`, `src/meta/screens/friends_panel.gd`)

* Each install has a 6-char **friend code** and a random 48-hex token (`user://friends.json`); the relay stores only the
  token's SHA-256 to bind the code to the install. Only the display name, status, room code and friend-code list are sent.
* 好友 (main menu, 联机对战) / 邀请好友 (联机房间): add by code -> the other side sees a request (同意 / 拒绝); friendship
  is mutual. Status is shown only between mutual friends: 大厅 (menu), 组队 (in an online room, with 加入), 对战, 离线.
* Invite: in the lobby, 邀请 sends the room code (+ password) to an online friend, who gets the `InvitePopup`
  ("XX 邀请你加入房间", 加入 / 拒绝, auto-decline after 30 s; auto-declined during a match). 加入 leaves any session and
  joins the room by code; the inviter is told about a decline.
* Without a relay: the list is local only (no status, no real-time invites); 复制邀请 copies a text with the room code
  and friend code for any chat app. Panels close with Esc / Android back / 关闭; buttons are >= 44 px tall.
* The lobby's 好友 column shows my friend code (我的好友码) and an 邀请 button on every online friend who is not in a
  match; the 好友 panel has 邀请组队 too. Invites now read "XX 邀请你组队" (接受 / 拒绝).

## 组队 (party: friends queue 匹配 / 排位 together) — `NetSession.party`, `MetaFlow` "组队" section

Like the big 5v5 clients: add a friend, click 邀请, the friend clicks 接受, the leader starts 匹配 or 排位 and the
whole party plays on the same team. It reuses the room-code room + relay; the relay needs no new messages.

* **Create**: 邀请 on a friend (lobby column or 好友 panel) with no session open calls `NetSession.host_party()`
  (= `host_room` with `party = true`, no password). The invite (`p_inv` with the room code) is sent when the room code
  exists; later invites go straight out. The lobby shows the party box (队伍 n/5, 队长 / 队员, 离开) and stays on the
  home screen. Members can invite too (same room code).
* **Join**: 接受 on the popup (or 加入 on a friend shown 组队中) leaves any old session and joins by code, staying in the
  lobby. The host sends `party_h_state(party, info)` before `h_welcome`, so the client knows it is a party; a custom
  联机房间 invite still opens the room screen. Members send `party_c_info({ok, tier, text})` (ranked gate, tier).
* **Seats**: all humans take team 0 slots 0-4 (`PARTY_MAX` 5); joins are refused while the party is queueing / picking.
* **Queue**: the leader's 5v5 匹配 / 排位赛 card (组队匹配 / 组队排位) calls `party_queue(mode, map)` -> phase `queue`
  on everyone (queue screen; members only watch, their button is 离开队伍). 排位 needs every member to pass the
  hero-count gate (`party_rank_blocker`). The leader's queue timer "finds" the match: `party_pick(levels, seed)` turns
  every free seat into an AI player with a player-like name (`BotNames`) and level (排位: `Ranked.ai_levels_for` of
  the party's best tier), phase `pick`.
* **Hero select**: `MetaNetLobbyScreen` in party mode (title 组队 · 5v5 匹配/排位赛 · 选择英雄, 我方 · 队伍 / 对手, no
  room code / slot buttons / map). Members pick + 准备, the leader 开始游戏 -> `host_start()` builds the MatchConfig
  with `mode` 5v5 or ranked, `party: true`, `bans` empty; phase `game`.
* **Ranked**: every member's client replaces `config.ranked` with its own rank snapshot, so each player's own stars
  move (`ProfileStore._apply_ranked`). No ban phase in party ranked.
* **After the match**: the result screen keeps the session; the leader's 返回大厅 / 再来一局 calls `party_reset()`
  (AI seats open, phase `idle`, humans unready) and everyone is back in the party in the lobby. Quitting mid-match
  leaves the party as before (leader quitting = party disbanded; members get "队伍已解散").
* **RPC names**: the new RPCs are named `party_*` so that they sort after every `c_*` / `h_*` RPC and the old method
  ids stay the same (an older client still gets the clean 版本不一致 message). `protocol_version` is 2.
* **Relay**: unchanged (`p_inv`, `p_inv_r`, `p_set` with status `party` + room code already exist), so the deployed
  Cloudflare Worker does not need an update.
* Test: `tests/integration/party_test.gd` (real relay `tools/relay/server.js` + PeerJS/STUN stub, Alice in a child
  process): friend add by code, popup -> 接受, party box, member queue / hero select, ranked config with both humans on
  team 0 and the member's own rank, leader leaves -> disbanded; Bob leads by one-click 邀请, 组队匹配, start, party kept
  after the result. Screenshots: `-- --shots=<dir>`.

## AI player names (`src/meta/bot_names.gd`, `assets/data/bot_names.json`)

AI usernames look like player names ("夜雨听风", "xiaoming_07", "Lunar丶", "KK233", "墨白Ace"): weighted patterns over word
pools (Chinese nicknames, pinyin, English handles, numbers, decorations). Deterministic per RNG seed, unique in a match,
a `blocked` list is re-rolled, width <= 11 (a CJK character counts 2) and <= 8 characters so the scoreboard, hero
select and kill feed keep their layout. `MatchBuilder.random_name` uses it (offline lobbies, practice, online rooms).
Test: `tests/integration/bot_names_test.gd`.

## Relay protocol (`tools/relay/server.js`, client `src/net/relay_peer.gd`)

One WebSocket. JSON text messages: `host {code, hk, pass, max}` -> `hosted`, `join {code, pass}` -> `joined {id}` /
`err {e: no_room|bad_pass|full|host_away}`, `peer {id, on}`, `leave`, `kick`, `sig {code|to, d}` (address exchange),
`ping`/`pong`, presence `p_hello`, `p_set`, `p_friends`, `p_req`, `p_acc`, `p_dec`, `p_rm`, `p_inv`, `p_inv_r`, `p_st`
(组队 uses these unchanged).
Binary frames: `[0]=0x01, [1..4]=peer id (BE; host->server: destination, 0 = all), [5]=channel, [6]=transfer mode,
[7..]=payload`; the server rewrites the id to the sender. A host whose socket drops can reclaim its room within
`HOST_GRACE_MS`. Per-IP connection limits, message / byte rate limits, unreliable frames dropped for congested receivers.

## Room-code mode: what is tested

* `tests/integration/net_code_test.gd`: room creation, code, wrong code, join, lobby sync, ping (localhost, PeerJS/STUN stub
  `tools/dev_signaling.gd`).
* `tests/integration/net_relay_test.gd`: against the real relay process: relay fallback when direct is blocked (< 8 s),
  the same through +100 ms latency (`latency_proxy.js`), signaling over the relay when PeerJS is down, STUN down,
  no relay (clear failure), wrong password, unknown room, friend requests / presence / invites.
* `tests/integration/friends_test.gd`: friends panel, request -> 同意, status, invite popup -> joins a real room, decline,
  lobby 邀请好友, 连接诊断 panels, no-relay texts. Screenshots: `production/qa/evidence/net/`.
* `tools/netlab/nat_lab.sh`: real Linux NAT routers (cone / symmetric / UDP-blocked / lossy) in network namespaces; results
  in `docs/netplay-diagnosis.md`.
* **Not tested:** the real public PeerJS server and STUN servers, real CGNAT / mobile networks, UPnP against a real
  router, IPv6, and a relay deployed on the internet (Fly / Render / VPS, TLS).

## Design choice: host-authoritative, thin replica

* Host runs the unchanged `Arena` (all AI, combat, economy) plus a `NetHost` child node (`src/net/net_host.gd`).
* Clients run `ClientArena` (`src/net/client_arena.gd`), a subclass of `Arena`: same world, camera, HUD contract and Unit visuals, but every Unit is a
  `puppet` (`Unit._process` only updates visuals and calls `arena.puppet_tick`). No AI, waves, neutrals, fountain logic or damage run on the client.
* Gameplay code on the host is untouched apart from small hooks: `Arena.net_tap` / `AudioFx.net_tap` (mirror vfx, sfx, popups, beams, spawns, anim),
  `Unit.remote_human` (hero driven by commands instead of HeroAI), `Unit.puppet` forwards cast/learn/recall/spell, `Arena._add_unit` assigns `net_id`
  (structures + heroes get identical ids on host and client because spawn order is deterministic; later units are announced by a `spawn` event).

## Wire protocol (all on `/root/NetSession`, `src/net/net_session.gd`)

* Lobby (reliable): `c_hello`, `h_welcome`, `h_roster`, `c_set_hero`, `c_set_ready`, `c_set_slot`, chat, `h_start(config)`; 组队: `party_h_state(party, info)`, `party_c_info(info)`.
  The host builds the MatchConfig (bots get heroes/levels/spells); each client gets its own copy with only its slot `is_player`.
* Snapshots, 15 Hz (`net_config.json`), unreliable-ordered, zstd: per unit `id, x, z, rot, hp, max_hp, flags` (+ `shield` when the shield flag is set)
  (dead/stun/slow/root/silence/stealth/fear/madness/frenzy/recall/shield) plus a globals dictionary (scores, neutral timers, buffs) and per-hero detail
  (level, gold, items, skill levels and cooldowns, statuses, stats). Layout is documented in `net_snapshot.gd`.
* Events (reliable batch before each snapshot): `spawn`, `ev` (game_event), `notice`, `px` (PixelFx), `svfx` (SkillVfx), `popup`, `beam`, `sfx`, `anim`.
* Client commands (reliable): `move, attack(id), stop, cast, spell, learn, buy, sell, recall, ping, chat, surrender, auto_learn`.
  Client move/attack are detected by diffing `player.move_target/attack_target`, so Arena's input code is reused unchanged.
* Batch D (`SkillExt`, docs/heroes_ext_d.md): hero detail key `pz` = `{m: meter, dg: disguised-as unit id}` (passive meter /
  form and disguise replicate; the client re-derives form range and the disguise look); client command `passive` (passive active
  key, e.g. 千面剧场 disguise; validated host-side by `SkillExt.activate_passive`); game event `illusion {victim, caster, secs}` —
  broadcast to all, but `SkillExt.on_event` applies it only on the client whose player slot is the victim (secs 0 clears). The
  illusion is cosmetic (overhead bars + HUD orb); the host-side hp is unchanged. Snapshots still send true hp to every client.
* Clients render positions `interp_delay` (0.12 s) behind the newest snapshot; jumps larger than `teleport_snap_dist` snap.

## Validation / anti-cheat (basic)

Token-bucket rate limit per peer, type/range checks on every field, points clamped to the map and cast distance, attack targets must be visible,
enemy and targetable, item ids looked up server-side, chat length/cooldown, bad commands counted and the peer kicked after `violations_before_kick`.
Surrender needs every human on the team to vote and 180 s elapsed. Limits: the host sends all units (map hack possible, fog of war is client-side),
the host can cheat freely, no encryption.

## Disconnects, pause, ping

A dropped human's hero is handed to AI (`disconnect_ai_level`) and announced; a dropped host ends the match for clients. Online never pauses
(the pause menu only overlays). `NetStatus` shows role, ping and "no data from host" warnings.

## Known limits

No client-side prediction (own hero lags RTT + 0.12 s); projectiles and ground zones are not mirrored (only their vfx/hit effects);
no reconnect; no mid-match join; hero pick is a simple grid in the lobby rather than the single-player draft screen; summoner spells default to flash+ignite.

## 手机端

触控模式下的操作（摇杆 / 技能拖动 / 小地图点按）最终仍设置 `player.move_target / attack_target`、调用 `cast_skill` 等，`ClientArena` 把它们转成同样的 move / attack / cast 指令，所以联机玩法与桌面一致（房间码 / IP 直连）。摇杆最多每 0.12 秒或方向变化 5 度重发一次移动指令。聊天框在软键盘弹出时会被抬高。详见 `docs/mobile.md`。

## Testing

`godot --headless --path . --script res://tests/integration/net_code_test.gd` tests room-code mode (above); `net_relay_test.gd` and `friends_test.gd` need `node`.
`godot --headless --path . --script res://tests/integration/net_test.gd` spawns a host and a client process on 127.0.0.1 and checks connection, lobby,
match start, movement, buy/move/learn/cast/attack/recall/chat, rejected malformed commands, kill events, disconnect -> AI.
Manual 2-player test: run the game twice, 联机对战 -> 创建房间 in one, 加入房间 `127.0.0.1` in the other, pick heroes, 准备, 开始游戏.
Screenshots: `xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tests/integration/net_test.gd -- --shots=<dir>`
(evidence in `production/qa/evidence/net/`).

## Party hero select (组队选人)

When a party's queue finds a match (`NetSession.party_pick`), the host creates a `PartyDraft` (src/net/party_draft.gd) and
ticks it in `_process`; members see `NetSession.draft_state` (sent by `party_h_draft`, masked per team by `DraftRules`).
Members act with `draft_action("select"|"lock", hero)` and `draft_set_spells([a, b])` (RPCs `c_draft_act`, `c_draft_spells`,
rate-limited). `set_my_hero` = select and `set_my_ready(true)` = lock while the draft runs. When the draft is done the host
calls `host_start()` itself (heroes, spells, bans and seat order come from the draft).
- 匹配: everyone picks at once, first to lock gets the hero inside a team (`draft.pick_secs` 30 s); when all 10 have locked,
  `draft.spell_secs` (15 s) to change summoner spells, also after locking; the opponents' heroes and spells stay hidden.
- 排位: MLBB style. Bans first (`Ranked.ban_count`, alternating, the first-pick team first; the k-th ban of a team goes to
  its k-th seat), then picks 1-2-2-2-2-1 (`Ranked.draft_plan`). Humans act on their own turns; AI seats and timed-out
  humans act by themselves. Spells can change until the own pick is locked; the opponents' spells stay hidden.
- A member who leaves during hero select becomes an AI seat (`PartyDraft.make_bot`). Tests: `draft_time_scale`.
