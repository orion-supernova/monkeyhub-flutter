/**
 * Account merge, staff side (docs/design/account-merge.md).
 *
 *   npx convex run accountMerge:preview '{"source":"ecgi","survivor":"ecki"}'
 *   npx convex run accountMerge:staffMerge '{"source":"ecgi","survivor":"ecki"}'
 *   npx convex run deletions:summary
 *
 * `preview` writes nothing: per rule, how many rows name the source and how
 * many of those collide with a survivor row; the DM renames and folds; the
 * survivor fields that would be filled; and a refusal, if any. `staffMerge`
 * starts the job (`accountMergeCore.startUserMerge`) and returns its id.
 */
import { v } from "convex/values";
import { MERGE_RULES } from "./accountMergeRules";
import {
  MERGE_REFS,
  dropUserCounters,
  filledFields,
  indexFields,
  mergeRefusal,
  renamedDm,
  startUserMerge,
} from "./accountMergeCore";
import { internalQuery } from "./_generated/server";
import { Budget } from "./deletionCore";
import { internalMutation } from "./dbHooks";

async function byHandle(ctx: any, username: string) {
  const user = await ctx.db
    .query("users")
    .withIndex("by_username", (q: any) => q.eq("username", username))
    .first();
  if (!user) throw new Error(`USER_NOT_FOUND ${username}`);
  return user;
}

/** Rows counted per rule before the preview says "1000+". */
const PREVIEW_CAP = 1000;

export const preview = internalQuery({
  args: { source: v.string(), survivor: v.string() },
  handler: async (ctx, { source, survivor }) => {
    const from = await byHandle(ctx, source);
    const to = await byHandle(ctx, survivor);
    const rules: Record<string, { rows: number | string; conflicts?: number }> = {};
    for (const [key, rule] of Object.entries(MERGE_RULES)) {
      const ref = MERGE_REFS.get(key);
      if (!ref || ref.target !== "users") continue;
      if (rule.rule !== "repoint" && rule.rule !== "unique" && rule.rule !== "drop") continue;
      const rows: any[] = await ctx.db
        .query(ref.table as any)
        .withIndex(rule.index as any, (q: any) => q.eq(ref.path, from._id))
        .take(PREVIEW_CAP + 1);
      if (rows.length === 0) continue;
      let conflicts = 0;
      if (rule.rule === "unique") {
        const fields = indexFields(ref.table, rule.twin);
        for (const row of rows.slice(0, 200)) {
          const twin = await ctx.db
            .query(ref.table as any)
            .withIndex(rule.twin as any, (q: any) => {
              let r = q;
              for (const f of fields) r = r.eq(f, f === ref.path ? to._id : row[f]);
              return r;
            })
            .first();
          if (twin) conflicts++;
        }
      }
      rules[`${rule.rule} ${key}`] = {
        rows: rows.length > PREVIEW_CAP ? `${PREVIEW_CAP}+` : rows.length,
        ...(conflicts > 0 ? { conflicts } : {}),
      };
    }

    const memberships = await ctx.db
      .query("roomMembers")
      .withIndex("by_user", (q: any) => q.eq("userId", from._id))
      .take(PREVIEW_CAP);
    const dms: { room: string; now: string; becomes: string; collidesWith?: string }[] = [];
    for (const m of memberships) {
      const room = await ctx.db.get(m.roomId);
      if (!room) continue;
      const target = renamedDm(room.name, from._id, to._id);
      if (!target) continue;
      const existing = await ctx.db
        .query("rooms")
        .withIndex("by_name", (q: any) => q.eq("name", target))
        .first();
      dms.push({
        room: room._id,
        now: room.name,
        becomes: target,
        ...(existing && existing._id !== room._id ? { collidesWith: existing._id } : {}),
      });
    }

    const identities = await ctx.db
      .query("socialIdentities")
      .withIndex("by_user", (q: any) => q.eq("userId", from._id))
      .take(20);
    return {
      source: { id: from._id, username: from.username },
      survivor: { id: to._id, username: to.username },
      refusal: mergeRefusal(from, to),
      fillsSurvivor: Object.keys(filledFields(from, to)),
      takesAvatar: !!from.avatarStorageId && !to.avatarStorageId,
      identitiesMoving: identities.map((i: any) => i.provider),
      roomsInScope: memberships.length,
      dms,
      rules,
    };
  },
});

export const staffMerge = internalMutation({
  args: { source: v.string(), survivor: v.string() },
  returns: v.id("deletions"),
  handler: async (ctx, { source, survivor }) => {
    const from = await byHandle(ctx, source);
    const to = await byHandle(ctx, survivor);
    return await startUserMerge(ctx, from._id, to._id, "staffMerge");
  },
});

/**
 * Repair for a merge that finished before the `counters` step existed (the
 * first production merge, 2026-12-02): deletes a gone account's throttle
 * windows and failed-login counters. Refuses a live account.
 *
 *   npx convex run accountMerge:dropCounters '{"userId":"<source id>"}'
 */
export const dropCounters = internalMutation({
  args: { userId: v.string() },
  returns: v.number(),
  handler: async (ctx, { userId }) => {
    const id = ctx.db.normalizeId("users", userId);
    if (id && (await ctx.db.get(id))) throw new Error("ACCOUNT_STILL_EXISTS");
    let dropped = 0;
    await dropUserCounters(ctx, userId, new Budget(), () => dropped++);
    return dropped;
  },
});
