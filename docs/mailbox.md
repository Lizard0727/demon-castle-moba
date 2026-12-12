# 信箱 (Mailbox) and update compensation

Code: `src/meta/mailbox.gd` (class `Mailbox`, pure logic on a `ProfileStore`), `src/meta/screens/mailbox_screen.gd`
(`MetaMailboxScreen`), `src/meta/screens/mail_hero_picker.gd` (`MailHeroPicker`), main-menu button in `main_menu.gd`,
flow glue in `meta_flow.gd` (`open_mailbox`, `_on_remote_mails`, `Mailbox.on_launch`), remote fetch in `src/core/updater.gd`
(`mails_received`). Data: `assets/data/mail_config.json`. Test: `tests/integration/mail_test.gd`. Screenshots:
`production/qa/evidence/mail/` (`*_touch.png` = `--touch` layout). Idea taken from the 信箱 of GraffiBots
(`public/economy.js` `E.MAILS` / `claimMail` / `delMail`: list left, reading pane right, claim-all, delete only claimed
mails), rebuilt for this game's profile store.

## Player flow
Main menu top bar -> **信箱** (red badge = mails that are unread or still hold an unclaimed attachment, `9+` max) ->
`MetaMailboxScreen`. Left: list (newest first) with title, sender, date, unread dot, attachment icon (礼盒 = unclaimed,
对勾 = claimed). Right: body, expiry, attachment chips, **领取附件**, **删除**. Header: **全部领取**, **全部已读**,
**清理已读**, **返回**. Opening a mail marks it read.

Rules: delete only works on read mails that have no unclaimed attachment (button disabled otherwise);
全部领取 claims every mail that needs no choice in one atomic save and leaves 英雄任选箱 for the picker;
expired mails vanish (and cannot be claimed); the mailbox holds `max_mails` (60) mails, finished mails make room.

Closing: Esc / Android back closes **one layer per press**: success dialog -> confirm dialog -> hero picker -> the
mailbox screen (back to the main menu), same as the in-match overlay rule in `docs/mobile.md` (each overlay consumes the key in
`_input`; `MetaFlow._unhandled_input` only reaches the screen when nothing above it took it). Every button is a 48+ unit
target in touch mode (`MetaButton` + `TouchMode.ensure_target`).

## Storage (profile)
`ProfileStore.data` gains `last_seen_build` (int, -1 = never) and `mailbox: {mails: [...], delivered: [ids]}`.
Old saves load unchanged (defaults fill in). `delivered` remembers every id ever delivered (cap `delivered_cap` 1000), so a
deleted mail can never come back. Mail: `{id, title, body, sender, time, expires (0 = never), read, claimed, source
("system"|"remote"), rewards, picked, granted, claimed_at}`.

**Atomic save.** `ProfileStore.save()` now writes `profile.json.tmp`, then renames it over `profile.json`. A kill mid-write keeps
the old save; if the platform cannot rename over an existing file and the app dies in between, `load_profile()` reads the
complete `.tmp`. A half-written `.tmp` is ignored while the main file is valid. `claim()` snapshots the profile, applies all
grants + `claimed = true` in memory, saves once; when the write fails it restores the snapshot and returns `save_failed`
(nothing granted). Claim is idempotent: a claimed mail returns `already_claimed` and grants nothing.

## Rewards
| type | fields | note |
|---|---|---|
| `gold` | `amount` | 旧印 |
| `essence` | `amount` | 精粹 |
| `xp` | `amount` | account xp |
| `hero_pick_box` | `count` (default `pick_box.default_count` 3, max `pick_box.max_count` 5) | 英雄任选箱, one per mail |

### hero_pick_box (三个英雄任选箱)
Claiming opens `MailHeroPicker`: every hero of the whole roster (`MetaData.hero_ids()`, incl. the ext rosters) that the
player does not own (`!ProfileStore.owns()`, so free-rotation heroes are excluded) as a card grid. The player must choose
exactly `need` heroes (counter 已选 k / N, 确认选择 stays disabled otherwise), then a confirm dialog, then
`Mailbox.claim(profile, id, picks)` appends them to `data["heroes"]` (permanent ownership, same list `buy_hero` uses).
关闭 / 取消 / Esc leave the box unclaimed. `claim` validates the picks against the profile at claim time (exactly N, no
duplicates, none already owned), so a stale picker cannot double grant.

Fewer than N missing heroes: `need = min(count, missing)`; the remaining names are paid as `fallback_count * amount_per_hero`
of `pick_box.fallback.currency` (`gold` 旧印 / `essence` 精粹; `amount_per_hero` 0 = `meta_config.json` `default_price`,
1350). With nothing missing no picker opens and the whole box is currency. The picker and the detail view say so before
the claim.

Ranked: the ≥ 4 owned heroes rule (`docs/ranked.md`, `ProfileStore.ranked_gate()` = `Ranked.gate(owned_ids().size())`)
counts box heroes automatically because they live in `data["heroes"]`; `mail_test` shows the gate opening (2 -> 5 owned).

## Update compensation (`update_compensation` in mail_config.json)
`MetaFlow._ready` calls `Mailbox.on_launch(profile)` once (version/build from `assets/data/version.json`):
- **First-ever install** (no save file, `ProfileStore.fresh_install`): only the `welcome` mail (id `welcome`, no attachment, can be
  disabled with `welcome.enabled`). `last_seen_build` is set to the current build; no compensation.
- **Build > `last_seen_build`**: one system mail per release, id `update-<version>-<build>`. `releases` lists the builds with
  custom `rewards`, `title`, `body`, `template`, `expire_days`, `version` (`"enabled": false` skips that release); a build with
  no entry uses `default` (3-hero box). If several builds were skipped, every configured release in between is delivered
  plus the current one. Saves from before the mailbox (no `last_seen_build`) count as "previous build = current - 1": they
  get only the current release's mail.
- Dedup: the id goes into `delivered`; running `on_launch` again, deleting the mail and relaunching, or rolling `last_seen_build`
  back never delivers it twice. `last_seen_build` only moves forward.
- To ship a release with compensation: bump `build` in `assets/data/version.json`, optionally add a `releases` entry
  (e.g. `{"build": 3, "version": "0.8.0", "rewards": [{"type":"hero_pick_box","count":3},{"type":"gold","amount":500}],
  "expire_days": 180}`). Templates (`templates.update`) support `{version}` and `{build}`.

## Remote mails (announcements / rewards without a new build)
The update manifest (`docs/updates.md`) may carry an optional `mails` array. `Updater` parses it on every successful manifest
download (even when there is no newer build) and emits `mails_received`; `MetaFlow` runs `Mailbox.merge_remote`, shows a toast
on the main menu and the badge updates. The fetch rides the normal update check (at launch and every 30 min on returning
to the menu, desktop / Android runs only, never headless or `--no-update-check`). Offline / timeout / 404 / bad JSON: silent.

Mail schema (same as stored mails; only these keys are read): `id` (required, `[A-Za-z0-9_.:-]`, <= 64), `title` (required,
<= 40 chars), `body` (<= 1000), `sender` (<= 20, default 系统), `time` (default now), `expires` (unix seconds or
`"YYYY-MM-DD"` / `"YYYY-MM-DDTHH:MM:SS"` UTC) or `expire_days`, `min_build` / `max_build` (inclusive; outside the range the mail is
skipped silently), `rewards: [{type, amount|count}]`.

Safety (`mail_config.json` -> `remote`, enforced in `Mailbox.sanitize`, which also runs for shipped mails):
- Data only. Mails are text + numbers; nothing in them is evaluated or loaded. Unknown keys are dropped.
- Reward whitelist `allowed_rewards`: a type must be present with `"enabled": true`, otherwise the **whole mail is rejected**
  (`hero_pick_box` needs its own flag; set it to `false` to forbid hero grants from the network). Amounts above `max_amount` /
  counts above `max_count` are clamped; attachments beyond `max_attachments` (3) are dropped; one pick box per mail;
  at most `max_per_fetch` (20) mails per fetch; `remote.enabled: false` turns the feature off.
- Remote mails always expire (`default_expire_days` 60, at most `max_expire_days` 180). Duplicates, expired mails and
  ids delivered before are skipped. A full mailbox with nothing deletable refuses remote mail.

Sending: write `mails.json` (example `tools/examples/mails.example.json`), then
`python3 tools/make_version_json.py --notes notes.txt --mails mails.json` and publish `version.json` as usual. The tool rejects
bad ids, duplicates and non-whitelisted reward types up front. To send mail only, run it without bumping `build`: players on that
build get the mails and no update dialog. Mails stay in the manifest until you remove them; delivery is deduplicated per player.

## Tuning knobs (`assets/data/mail_config.json`)
`max_mails`, `title_max`, `body_max`, `max_attachments`, `delivered_cap`, `pick_box.{default_count,max_count,fallback}`,
`templates`, `update_compensation.{enabled,default,releases}`, `welcome`, `remote.*`.

## Known limits
- Mail times use the device clock (a player can change it to stretch expiry); there is no server side.
- `delivered` keeps the newest 1000 ids; an id older than that could be delivered again if it is still in a manifest.
- Verified on desktop (headless + xvfb screenshots, mouse as touch). Real-device finger scrolling of the list is not verified:
  rows use `MOUSE_FILTER_PASS` so drags reach the ScrollContainer.
