# Account merge

Two accounts, one person. Merge moves everything one account (the **source**)
owns or is named in onto the other (the **survivor**), then deletes the source
row. Owner of how merging behaves; engine rules live in
`docs/backend/backend-handbook.html` (R16: whole-history work is batched).

First use: 2026-12-02, `@ecgi` (Google, since 2026-09-30) into `@ecki` (Apple,
2026-12-01). She signed in with Apple on a new device and got a fresh account.

## Guarantees

The merge is only correct if nothing is left pointing at the source. Three
mechanisms make that hold for fields that do not exist yet:

1. **Every `v.id("users")` and `v.id("rooms")` has a merge rule.**
   `MERGE_RULES` (`accountMergeRules.ts`) is keyed like `REFERENCE_RULES`
   (`"<table>.<path>"`). `accountMergeRules.test.ts` walks the schema with
   `schemaRefs` and fails on a reference with no rule, a rule for a path that is
   gone, or a rule whose index does not exist. Adding a table that points at a
   user breaks CI until someone decides how it merges.
2. **Ids hidden in strings are registered.** `schemaRefs` cannot see an id
   inside a string: DM room names (`dm:regular:<a>:<b>`, `dm:secret:…`, legacy
   `dm:<a>:<b>`, `dm:self:<id>`), `fileRefs.holderId`, `reports.targetId`,
   `deletions.targetId`, and throttle keys (`rateBuckets.key` =
   `presence:<userId>`, `authAttempts.key` = `login:<userId>`).
   `STRING_ID_FIELDS` lists every string field whose name ends in `Id`/`Ids`
   or is a key or hash (`key`, `*Key`, `hash`, `*Hash`) with a verdict (`user`
   / `room` / `userKeyed` / `notAnId` / `secret` / `history`), and the same test
   fails on an unlisted one. The key/hash half was added after the first
   production merge (2026-12-02) left two `rateBuckets` rows the `Id$` pattern
   could not see; the `counters` step now deletes them, and
   `accountMerge:dropCounters` repaired that merge.
3. **Verify before delete.** The last step re-probes every rule's range for the
   source id (and, for room folds, the absorbed room id). Anything found sends
   the plan back to the start (rows written by other people while the job ran);
   still dirty after `MAX_MERGE_PASSES` passes, the job ends `failed` naming the
   field, staff are alerted (`deletions.alertFailed`) and the source row is NOT
   deleted. The source row is deleted only on a clean probe.

**The one limit.** A `walk` field (below) has no index, so it is found, and
verified, only inside the source's rooms: rooms it is a member of plus rooms its
messages are in. A room the source left without ever posting, where someone
@-mentioned it, keeps the old id in that mention, and it renders as a deleted
account, exactly as after an account deletion (`history` rule). Closing that
would need an index per such field on `messages`, which R13 rejects.

## Rules

For a user merge, each reference gets one of:

| Rule | Meaning | Examples |
|---|---|---|
| `repoint` | Patch the field from source to survivor. Found by the rule's index. | `messages.userId`, `moments.userId`, `uploads.userId`, `socialIdentities.userId`, `callLog.userId` |
| `unique` | At most one row per survivor per key. If the survivor already has one, `resolve` decides: `keepSurvivor` (delete the source row), `keepNewer`, or `combine` (a function merges the two, e.g. best game record, union of expressions, folders appended). | `friendships`, `blocks`, `roomMembers`, `roomUserState`, `roomReceipts`, `roomAccess`, `gameRecords`, `gameResults`, `puzzleResults`, `lifelines`, `profiles` |
| `recompute` | Derived row: delete the source's, rebuild the survivor's from its rows after the moves. | `userRoomCounts`, `userBadgeCounts`, `uploadUsage` |
| `drop` | Device-bound or short-lived: delete. Sessions were already revoked by the start transaction (reason `deleted`, so the source's devices sign out with `SESSION_REVOKED`); the rule then removes the rows. | `sessions`, `userDevices`, `userPushState`, `presence`, `presenceBeats`, `typingIndicators`, `sendBuckets`, `callSignals`, `deviceEngagement` |
| `walk` | No index on the field (arrays, nested, history). Found by walking the source's rooms (`roomMembers.by_user` plus rooms its messages are in), then patched. | `messages.mentions[].userId`, `messages.replyToPreview.senderId`, `matches.seats[].userId`, `matchMoves.userId`, `vanishState.*`, `rooms.lastMessageSenderId`, `roomUserState.dmPeerId` |

**Between the two accounts.** Rows linking source and survivor (a friendship
between them, a block, a call log peer) are deleted, not re-pointed into a
self-reference. A DM between them folds into the survivor's Saved Messages.

**Rooms.**
- Both are members: the survivor's membership and per-member rows win; the
  source's go.
- A DM `source ↔ X` where the survivor has no DM with `X`: the room is renamed
  to the survivor's key. Same for `dm:self:<source>`.
- A DM `source ↔ X` where the survivor already has one with `X` (and two Saved
  Messages): the rooms **fold** (below).

**The user row.** The survivor keeps its handle, sign-in and password. Blanks
are filled from the source: avatar, birth year/month and age date, terms
acceptance, email, visibility keys it never set. Name: the source's when the
survivor's name is just its handle (the sign-up default). `createdAt` becomes
the earlier of the two ("member since"). The source's handle is freed.

## Bananas

One person, one set of freebies (user's call, 2026-12-02: prevent the double
gift). The `wallet` combine sums balances (bought and earned bananas always carry
over); when BOTH wallets received the launch gift (`launchGiftAt`), one
`LAUNCH_GIFT` is taken back, never below zero, logged in `bananaLedger` as
`mergeGiftClawback`. `firstPickUsed` / `firstPackUsed` stay set once either
account used them; owned unlocks are the union (taking back something already
played with is worse than the ≤90 bananas it is worth); `launchGiftAt` carries
over, so a post-launch survivor cannot claim the gift on the source's earlier
`createdAt`. The source's ledger rows move with it, so the ledger still sums to
the balance.

## Room fold

Two rooms become one (the **kept** room is the one with more messages; ties:
older). Every `v.id("rooms")` reference (34 today) has a fold rule in the same
`MERGE_RULES`, covered by the same test:

- `messages` move with their original `createdAt` and get fresh `seq` numbers
  above the kept room's `lastSeq`. The app orders and pages by `createdAt`
  (`by_room_time`), so the moved history interleaves by time; the kept room's
  existing seqs, cursors and every device's cache stay valid.
- Per-(room, user) rows (`roomMembers`, `roomUserState`, `roomReceipts`,
  `roomAccess`, `mentionInbox`, …): the kept room's row wins.
- `messageGaps` of the absorbed room are dropped; every member's `readSeq` is
  set to the new `lastSeq` (moved messages are history, not unread).
- `roomContentCounts` is rebuilt; the room preview (`lastMessage*`) becomes the
  newer of the two.
- The absorbed room row is deleted after its own verify probe is clean.

## Flows

**Staff (now):** `npx convex run accountMerge:preview
'{"source":"ecgi","survivor":"ecki"}'` writes nothing and prints, per rule, the
rows found and the collisions, the DM renames and folds, the survivor fields it
would fill and any refusal. `npx convex run accountMerge:staffMerge` with the
same args starts the job and returns its id; `deletions:summary` shows progress.

**In app (next):** Settings > Linked accounts > Link Google/Apple. Today a
sign-in that belongs to another account answers `SOCIAL_LINKED_TO_OTHER_ACCOUNT`.
Instead the server stores a **merge offer** (10 minutes, one per user: the
verified provider token is the proof she owns the other account) and the app
shows: "This Google account is already MonkeyHub @ecgi. Merge them?" with both
accounts (avatar, handle, member since) and a choice of which to keep. Confirm
starts the same job. If she keeps the other account, the reply carries a session
for it and the app switches. Refused for child accounts, staff accounts,
suspended accounts and a guardian whose child is the other account.

## Gates while the job runs

The start transaction (bounded, like `startUserDeletion`) fills the survivor's
blanks, sets `deletingAt` on the source and renames it to `merged:<id>` (every
reader already treats a tombstone as gone, so nobody can start a new DM, friend
request or mention to it, and the handle is free), revokes its sessions, hides
its profile and enqueues the job. Writes other people make to rows the
source is already in (a message in a shared room) are caught by the verify pass.

## Cost

One merge is rare (a few per day at millions of users). The job reuses the
deletion engine (`deletions` table, kinds `mergeUser` and `foldRoom`): same
runner, budgets (1,500 writes / 6,000 reads per transaction), retries,
poison-row skipping and staff alerts.

| | Reads | Writes | Re-runs caused | Idle cost |
|---|---|---|---|---|
| Start (staff or in-app) | ~120 (row, sessions, identities) | ~105 | the source's open subscriptions, once | 0 |
| Per moved row | 1 | 1 | subscriptions on that row (a moved message re-runs its room's open chat once) | 0 |
| `walk` per source room | messages of that room, in pages | 1 per hit | as above | 0 |
| Verify pass | 1 probe per rule (~150) plus the walks | 0 | none | 0 |
| Merge offer (in app) | 2 | 1 (replaced, deleted on use or expiry check) | none | 0 |

This merge: ~40 moved rows, 2 folds (DM with muratcankoc, Saved Messages).
A heavy account (100k messages) is about 70 transactions, minutes of background
work. No new crons, no new index on a hot table; `users.mergedInto` is not
indexed.

## Decisions

- **The survivor row keeps its `_id`.** Re-pointing to a fresh row would move
  both accounts' data; keeping one id moves only the source's.
- **Fold, don't keep two DMs** (user's call, 2026-12-02): one chat per person
  is what a single account would have had.
- **Append seqs, don't renumber.** Renumbering the kept room would invalidate
  every member's read cursor and every device's cached pages.
- **Rejected: scanning whole tables for unindexed fields.** Bounded but grows
  with every user's data; the source's rooms are where those fields can be.
