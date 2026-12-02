/**
 * Account merge, in-app side (docs/design/account-merge.md, "In app").
 *
 * Linking an Apple/Google sign-in that already belongs to ANOTHER MonkeyHub
 * account used to end at `SOCIAL_LINKED_TO_OTHER_ACCOUNT`. A client that asks
 * for it (`socialAuth.link` with `offerMerge`) now gets a merge OFFER instead:
 * both accounts side by side, and the choice of which to keep.
 *
 * Why an offer, and why it is safe:
 *  - Owning the OTHER account is proved by the provider token `link` just
 *    verified (the same proof that signs into it). Owning THIS account is
 *    proved by the session plus `link`'s own gate (password, or a fresh token
 *    from a provider already on this account).
 *  - The offer is bound to this account, lives OFFER_TTL_MS, and is spent by
 *    the first confirm or dismiss. Confirm re-checks every refusal, since
 *    either account may have changed in the meantime.
 *  - Keeping the other account hands this device a session for it: the same
 *    thing signing in with that provider token would have done.
 *
 * Cost (handbook budgets): an offer is 2 user reads + the two accounts' counts
 * (capped, see COUNT_CAP) + 1 insert + 1 scheduled expiry; confirm is one
 * `startUserMerge` (the staff path's bounded first transaction). No cron, no
 * index on a hot table, zero idle cost.
 */
import { v, type Infer } from "convex/values";
import { internal } from "./_generated/api";
import type { Doc, Id } from "./_generated/dataModel";
import type { MutationCtx } from "./_generated/server";
import { mergeRefusal, startUserMerge } from "./accountMergeCore";
import { accountCard, mergeOfferValidator } from "./accountMergeTypes";
import { getLiveUser } from "./deletionCore";
import { internalMutation } from "./dbHooks";
import { mutation } from "./functions";
import { markOnline } from "./presenceCore";
import { consume } from "./rateLimit";
import { mintSession } from "./sessionCore";

/** How long the sheet may stay open before the offer must be asked for again. */
export const OFFER_TTL_MS = 10 * 60 * 1000;

/** Offers one account may be made per hour (each one is a verified sign-in). */
export const MAX_OFFERS_PER_HOUR = 10;

/** The offer was spent, dismissed, expired or is not yours. */
export const ERR_OFFER_GONE = "MERGE_OFFER_GONE";

/** Friends and chats counted per account before the card says "200+". */
export const COUNT_CAP = 200;

export type MergeOffer = Infer<typeof mergeOfferValidator>;

/** What the sheet shows for one account: who it is and what is in it. */
async function cardFor(ctx: MutationCtx, user: Doc<"users">): Promise<Infer<typeof accountCard>> {
  const chats = await ctx.db
    .query("userRoomCounts")
    .withIndex("by_user", (q) => q.eq("userId", user._id))
    .first();
  // Friendships are one row per pair, found from either end.
  let friends = 0;
  for (const index of ["by_user", "by_friend"] as const) {
    const rows = await ctx.db
      .query("friendships")
      .withIndex(index, (q: any) => q.eq(index === "by_user" ? "userId" : "friendId", user._id))
      .take(COUNT_CAP + 1);
    friends += rows.filter((r) => r.status === "accepted").length;
  }
  return {
    userId: user._id,
    username: user.username,
    name: user.name ?? user.username,
    ...(user.avatarStorageId ? { avatarStorageId: user.avatarStorageId } : {}),
    createdAt: user.createdAt ?? user._creationTime,
    chats: Math.min(chats?.count ?? 0, COUNT_CAP + 1),
    friends: Math.min(friends, COUNT_CAP + 1),
  };
}

/**
 * Records an offer for `user` to merge with `other`, replacing any earlier
 * one, or returns null when the two cannot merge (child, suspended, staff,
 * already going away): the caller then refuses the link as before.
 */
export async function offerMerge(
  ctx: MutationCtx,
  user: Doc<"users">,
  otherUserId: Id<"users">,
  provider: string,
): Promise<MergeOffer | null> {
  const other = await ctx.db.get(otherUserId);
  if (!other || mergeRefusal(other, user) !== null) return null;
  await consume(ctx, `mergeoffer:${user._id}`, MAX_OFFERS_PER_HOUR, 60 * 60 * 1000);

  const old = await ctx.db
    .query("mergeOffers")
    .withIndex("by_user", (q) => q.eq("userId", user._id))
    .take(10);
  for (const row of old) await ctx.db.delete(row._id);

  const now = Date.now();
  const expiresAt = now + OFFER_TTL_MS;
  const offerId = await ctx.db.insert("mergeOffers", {
    userId: user._id,
    otherUserId,
    provider,
    createdAt: now,
    expiresAt,
  });
  await ctx.scheduler.runAfter(OFFER_TTL_MS, internal.accountMergeLink.expireOffer, { offerId });
  return {
    status: "mergeOffer" as const,
    offerId,
    provider,
    expiresAt,
    current: await cardFor(ctx, user),
    other: await cardFor(ctx, other),
  };
}

/** The offer's own expiry, scheduled when it was made. */
export const expireOffer = internalMutation({
  args: { offerId: v.id("mergeOffers") },
  returns: v.null(),
  handler: async (ctx, { offerId }) => {
    const row = await ctx.db.get(offerId);
    if (row) await ctx.db.delete(offerId);
    return null;
  },
});

/** The caller's live offer, spent here whatever happens next. */
async function takeOffer(ctx: MutationCtx, userId: Id<"users">, offerId: Id<"mergeOffers">) {
  const offer = await ctx.db.get(offerId);
  if (!offer || offer.userId !== userId) throw new Error(ERR_OFFER_GONE);
  await ctx.db.delete(offerId);
  if (offer.expiresAt <= Date.now()) throw new Error(ERR_OFFER_GONE);
  return offer;
}

const switchedValidator = v.object({
  status: v.literal("switched"),
  userId: v.id("users"),
  username: v.string(),
  name: v.string(),
  accountType: v.string(),
  token: v.string(),
});

/**
 * Confirms an offer. `keep: "current"` merges the other account into this one
 * (this device stays signed in); `keep: "other"` merges this account into the
 * other, revokes this account's sessions (this device's included) and returns
 * a session for the other account, bound to this device.
 *
 * The heavy work runs as the `mergeUser` job; this transaction is the same
 * bounded start the staff path uses, so a refusal (an account suspended or
 * deleted since the offer) throws before anything is written.
 */
export const confirmLinkMerge = mutation({
  args: {
    userId: v.id("users"),
    offerId: v.id("mergeOffers"),
    keep: v.union(v.literal("current"), v.literal("other")),
    deviceId: v.string(),
    deviceSecret: v.optional(v.string()),
  },
  returns: v.union(v.object({ status: v.literal("merging") }), switchedValidator),
  handler: async (ctx, args) => {
    const offer = await takeOffer(ctx, args.userId, args.offerId);
    // Both still live: `startUserMerge` refuses the rest (child, staff, …).
    const other = await getLiveUser(ctx, offer.otherUserId);
    if (!other) throw new Error(ERR_OFFER_GONE);

    if (args.keep === "current") {
      await startUserMerge(ctx, offer.otherUserId, args.userId, "linkMerge");
      return { status: "merging" as const };
    }

    await startUserMerge(ctx, args.userId, offer.otherUserId, "linkMerge");
    const kept = await ctx.db.get(offer.otherUserId);
    if (!kept) throw new Error(ERR_OFFER_GONE);
    const token = await mintSession(ctx, kept._id, args.deviceId, args.deviceSecret);
    await markOnline(ctx, kept._id, { now: Date.now() });
    return {
      status: "switched" as const,
      userId: kept._id,
      username: kept.username,
      name: kept.name ?? kept.username,
      accountType: kept.accountType ?? "adult",
      token,
    };
  },
});

/** "Not now": the offer goes; nothing else changes. */
export const dismissLinkMerge = mutation({
  args: { userId: v.id("users"), offerId: v.id("mergeOffers") },
  returns: v.null(),
  handler: async (ctx, { userId, offerId }) => {
    const offer = await ctx.db.get(offerId);
    if (offer && offer.userId === userId) await ctx.db.delete(offerId);
    return null;
  },
});
