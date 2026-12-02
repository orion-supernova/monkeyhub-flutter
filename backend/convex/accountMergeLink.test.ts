import { convexTest } from "convex-test";
import { afterEach, beforeEach, describe, expect, test, vi } from "vitest";
import { api, internal } from "./_generated/api";
import type { Id } from "./_generated/dataModel";
import { OFFER_TTL_MS } from "./accountMergeLink";
import { drainDeletions, shrinkTuning } from "./deletionTestUtils";
import schema from "./schema";
import { mintSession, resolveSession } from "./sessionCore";
import { SOCIAL_ONLY_PASSWORD_SENTINEL } from "./socialAuth";

/**
 * The in-app merge: linking a sign-in that belongs to another account offers a
 * merge, and confirming it keeps whichever account the person picked.
 * `attachIdentity` is driven directly (the action only verifies tokens first).
 */

type T = ReturnType<typeof convexTest>;

let restore: () => void;
beforeEach(() => {
  vi.useFakeTimers();
  vi.spyOn(console, "warn").mockImplementation(() => {});
  vi.spyOn(console, "log").mockImplementation(() => {});
  restore = shrinkTuning();
});
afterEach(() => {
  restore();
  vi.restoreAllMocks();
  vi.useRealTimers();
});

const ins = (t: T, table: any, doc: any): Promise<any> => t.run((ctx) => ctx.db.insert(table, doc));
const all = (t: T, table: any): Promise<any[]> => t.run((ctx) => ctx.db.query(table).collect());
const get = (t: T, id: any): Promise<any> => t.run((ctx) => ctx.db.get(id));

/** Two accounts of one person: `current` signs in with Apple, `other` with Google. */
async function setup(t: T, otherExtra: Record<string, any> = {}) {
  const current = (await ins(t, "users", {
    username: "ecki",
    name: "ecki",
    passwordHash: SOCIAL_ONLY_PASSWORD_SENTINEL,
    createdAt: 200,
  })) as Id<"users">;
  const other = (await ins(t, "users", {
    username: "ecgi",
    name: "Ezgi",
    passwordHash: SOCIAL_ONLY_PASSWORD_SENTINEL,
    createdAt: 100,
    ...otherExtra,
  })) as Id<"users">;
  const friend = (await ins(t, "users", { username: "pal", passwordHash: "x", createdAt: 1 })) as Id<"users">;
  await ins(t, "socialIdentities", { provider: "apple", subject: "A1", userId: current, createdAt: 1, lastUsedAt: 1 });
  await ins(t, "socialIdentities", { provider: "google", subject: "G1", userId: other, createdAt: 1, lastUsedAt: 1 });
  await ins(t, "friendships", { userId: other, friendId: friend, status: "accepted", createdAt: 1 });
  await ins(t, "userRoomCounts", { userId: other, count: 3 });
  const token = await t.run((ctx) => mintSession(ctx, current, "dev-1"));
  return { current, other, friend, token };
}

/** Links Google G1 to `current`, proved with its Apple A1. */
const link = (t: T, current: Id<"users">, extra: Record<string, any> = {}) =>
  t.mutation(internal.socialAuth.attachIdentity, {
    userId: current,
    proofProvider: "apple",
    proofSubject: "A1",
    provider: "google",
    subject: "G1",
    offerMerge: true,
    ...extra,
  });

describe("link offers a merge", () => {
  test("a sign-in owned by another account answers with both accounts", async () => {
    const t = convexTest(schema);
    const { current, other } = await setup(t);
    const offer: any = await link(t, current);
    expect(offer.status).toBe("mergeOffer");
    expect(offer.provider).toBe("google");
    expect(offer.current).toMatchObject({ userId: current, username: "ecki", chats: 0, friends: 0 });
    expect(offer.other).toMatchObject({ userId: other, username: "ecgi", name: "Ezgi", chats: 3, friends: 1, createdAt: 100 });
    expect(offer.expiresAt - Date.now()).toBe(OFFER_TTL_MS);
    // Nothing linked yet, one offer stored.
    expect((await all(t, "socialIdentities")).find((r) => r.subject === "G1").userId).toBe(other);
    expect(await all(t, "mergeOffers")).toHaveLength(1);

    // Asking again replaces it rather than stacking.
    await link(t, current);
    expect(await all(t, "mergeOffers")).toHaveLength(1);
  });

  test("older builds (no offerMerge) still get the error", async () => {
    const t = convexTest(schema);
    const { current } = await setup(t);
    await expect(link(t, current, { offerMerge: undefined })).rejects.toThrow("SOCIAL_LINKED_TO_OTHER_ACCOUNT");
    expect(await all(t, "mergeOffers")).toHaveLength(0);
  });

  test("the proof must be one of THIS account's sign-ins", async () => {
    const t = convexTest(schema);
    const { current } = await setup(t);
    await expect(link(t, current, { proofProvider: "google", proofSubject: "G1" })).rejects.toThrow(
      "SOCIAL_PROOF_MISMATCH",
    );
    await expect(link(t, current, { proofProvider: undefined, proofSubject: undefined })).rejects.toThrow(
      "WRONG_PASSWORD",
    );
    // The sentinel is not a password anyone can send.
    await expect(
      link(t, current, { proofProvider: undefined, proofSubject: undefined, passwordHash: SOCIAL_ONLY_PASSWORD_SENTINEL }),
    ).resolves.toMatchObject({ status: "mergeOffer" });
  });

  test("a password-less account can now link a free provider with a proof", async () => {
    const t = convexTest(schema);
    const { current } = await setup(t);
    await expect(link(t, current, { subject: "G-new" })).resolves.toBeNull();
    const rows = await all(t, "socialIdentities");
    expect(rows.find((r) => r.subject === "G-new").userId).toBe(current);
  });

  test("accounts that cannot merge keep the plain error", async () => {
    const t = convexTest(schema);
    const { current } = await setup(t, { suspendedAt: 5 });
    await expect(link(t, current)).rejects.toThrow("SOCIAL_LINKED_TO_OTHER_ACCOUNT");
    expect(await all(t, "mergeOffers")).toHaveLength(0);
  });
});

describe("confirming", () => {
  test("keep this account: the other merges in, its sign-in moves at once", async () => {
    const t = convexTest(schema);
    const { current, other, friend, token } = await setup(t);
    const offer: any = await link(t, current);
    const res = await t.mutation(api.accountMergeLink.confirmLinkMerge as any, {
      sessionToken: token,
      userId: current,
      offerId: offer.offerId,
      keep: "current",
      deviceId: "dev-1",
    });
    expect(res).toEqual({ status: "merging" });
    // Before the job runs: Google already signs in here, the offer is spent.
    expect((await all(t, "socialIdentities")).every((r) => r.userId === current)).toBe(true);
    expect(await all(t, "mergeOffers")).toHaveLength(0);

    await drainDeletions(t, vi.runAllTimers);
    expect(await get(t, other)).toBeNull();
    const kept = await get(t, current);
    expect(kept).toMatchObject({ username: "ecki", name: "Ezgi", createdAt: 100 });
    const f = (await all(t, "friendships"))[0];
    expect([f.userId, f.friendId].sort()).toEqual([current, friend].sort());
    const job = (await all(t, "deletions")).find((j) => j.kind === "mergeUser");
    expect(job).toMatchObject({ state: "done", reason: "linkMerge" });
    // This device is still signed in.
    await t.run(async (ctx) => {
      expect((await resolveSession(ctx, token)).userId).toBe(current);
    });
  });

  test("keep the other account: this one merges into it and the device switches", async () => {
    const t = convexTest(schema);
    const { current, other, token } = await setup(t);
    const offer: any = await link(t, current);
    const res: any = await t.mutation(api.accountMergeLink.confirmLinkMerge as any, {
      sessionToken: token,
      userId: current,
      offerId: offer.offerId,
      keep: "other",
      deviceId: "dev-1",
    });
    expect(res).toMatchObject({ status: "switched", userId: other, username: "ecgi", name: "Ezgi", accountType: "adult" });
    await t.run(async (ctx) => {
      expect((await resolveSession(ctx, res.token)).userId).toBe(other);
      await expect(resolveSession(ctx, token)).rejects.toThrow();
    });
    // Apple now signs in to the kept account.
    expect((await all(t, "socialIdentities")).every((r) => r.userId === other)).toBe(true);

    await drainDeletions(t, vi.runAllTimers);
    expect(await get(t, current)).toBeNull();
    expect(await get(t, other)).toMatchObject({ username: "ecgi" });
  });

  test("an offer is single-use, private, and expires", async () => {
    const t = convexTest(schema);
    const { current, friend, token } = await setup(t);
    const offer: any = await link(t, current);
    const confirm = (sessionToken: string, offerId = offer.offerId) =>
      t.mutation(api.accountMergeLink.confirmLinkMerge as any, {
        sessionToken,
        userId: current,
        offerId,
        keep: "current",
        deviceId: "dev-1",
      });

    const stranger = await t.run((ctx) => mintSession(ctx, friend, "dev-2"));
    await expect(confirm(stranger)).rejects.toThrow("MERGE_OFFER_GONE");

    // Dismiss spends it.
    await t.mutation(api.accountMergeLink.dismissLinkMerge as any, { sessionToken: token, userId: current, offerId: offer.offerId });
    await expect(confirm(token)).rejects.toThrow("MERGE_OFFER_GONE");

    // Expiry: the scheduled job deletes it, and a late confirm is refused.
    const late: any = await link(t, current);
    vi.advanceTimersByTime(OFFER_TTL_MS + 1);
    await expect(confirm(token, late.offerId)).rejects.toThrow("MERGE_OFFER_GONE");
    await t.finishAllScheduledFunctions(vi.runAllTimers);
    expect(await all(t, "mergeOffers")).toHaveLength(0);
  });

  test("an account suspended after the offer is refused at confirm", async () => {
    const t = convexTest(schema);
    const { current, other, token } = await setup(t);
    const offer: any = await link(t, current);
    await t.run((ctx) => ctx.db.patch(other, { suspendedAt: 9 }));
    await expect(
      t.mutation(api.accountMergeLink.confirmLinkMerge as any, {
        sessionToken: token,
        userId: current,
        offerId: offer.offerId,
        keep: "current",
        deviceId: "dev-1",
      }),
    ).rejects.toThrow("MERGE_REFUSED");
    expect(await get(t, other)).not.toBeNull();
    expect(await get(t, current)).not.toBeNull();
  });
});
