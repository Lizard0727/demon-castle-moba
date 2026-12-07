# Online play (peer-to-peer)

One player hosts, others join by direct `IP:port` (ENetMultiplayerPeer, UDP, default port 24680, up to 10 humans, empty slots are AI).
There is **no relay and no matchmaking**: it works on a LAN, through a router port-forward (UDP), or over a VPN such as Tailscale / ZeroTier.
It has only been tested on 127.0.0.1 (two processes). Behaviour on the real internet (NAT, jitter, packet loss) is untested.

## Design choice: host-authoritative, thin replica

* Host runs the unchanged `Arena` (all AI, combat, economy) plus a `NetHost` child node (`src/net/net_host.gd`).
* Clients run `ClientArena` (`src/net/client_arena.gd`), a subclass of `Arena`: same world, camera, HUD contract and Unit visuals, but every Unit is a
  `puppet` (`Unit._process` only updates visuals and calls `arena.puppet_tick`). No AI, waves, neutrals, fountain logic or damage run on the client.
* Gameplay code on the host is untouched apart from small hooks: `Arena.net_tap` / `AudioFx.net_tap` (mirror vfx, sfx, popups, beams, spawns, anim),
  `Unit.remote_human` (hero driven by commands instead of HeroAI), `Unit.puppet` forwards cast/learn/recall/spell, `Arena._add_unit` assigns `net_id`
  (structures + heroes get identical ids on host and client because spawn order is deterministic; later units are announced by a `spawn` event).

## Wire protocol (all on `/root/NetSession`, `src/net/net_session.gd`)

* Lobby (reliable): `c_hello`, `h_welcome`, `h_roster`, `c_set_hero`, `c_set_ready`, `c_set_slot`, chat, `h_start(config)`.
  The host builds the MatchConfig (bots get heroes/levels/spells); each client gets its own copy with only its slot `is_player`.
* Snapshots, 15 Hz (`net_config.json`), unreliable-ordered, zstd: per unit `id, x, z, rot, hp, max_hp, flags`
  (dead/stun/slow/root/silence/stealth/fear/madness/frenzy/recall/shield) plus a globals dictionary (scores, neutral timers, buffs) and per-hero detail
  (level, gold, items, skill levels and cooldowns, statuses, stats). Layout is documented in `net_snapshot.gd`.
* Events (reliable batch before each snapshot): `spawn`, `ev` (game_event), `notice`, `px` (PixelFx), `svfx` (SkillVfx), `popup`, `beam`, `sfx`, `anim`.
* Client commands (reliable): `move, attack(id), stop, cast, spell, learn, buy, sell, recall, ping, chat, surrender, auto_learn`.
  Client move/attack are detected by diffing `player.move_target/attack_target`, so Arena's input code is reused unchanged.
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

## Testing

`godot --headless --path . --script res://tests/integration/net_test.gd` spawns a host and a client process on 127.0.0.1 and checks connection, lobby,
match start, movement, buy/move/learn/cast/attack/recall/chat, rejected malformed commands, kill events, disconnect -> AI.
Manual 2-player test: run the game twice, 联机对战 -> 创建房间 in one, 加入房间 `127.0.0.1` in the other, pick heroes, 准备, 开始游戏.
Screenshots: `xvfb-run -a -s "-screen 0 1280x720x24" godot --rendering-driver opengl3 --path . --script res://tests/integration/net_test.gd -- --shots=<dir>`
(evidence in `production/qa/evidence/net/`).
