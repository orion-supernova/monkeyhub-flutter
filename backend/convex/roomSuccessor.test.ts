import { convexTest } from "convex-test";
import { describe, expect, test } from "vitest";
import { api } from "./_generated/api";
import schema from "./schema";

/** `roomAdmin.successor` must name exactly who leaving then makes owner. */

async function signUp(t: ReturnType<typeof convexTest>, username: string) {
  const who = await t.mutation(api.auth.signup, {
    username,
    name: username,
    passwordHash: `hash-${username}`,
    recoveryKeyHash: `recovery-${username}`,
    deviceId: `device-${username}`,
  });
  return { sessionToken: who.token, userId: who.userId as any };
}

async function setup() {
  const t = convexTest(schema, (import.meta as any).glob("./**/*.*s"));
  const owner = await signUp(t, "owner");
  const first = await signUp(t, "first");
  const second = await signUp(t, "second");
  const roomId = await t.mutation(api.rooms.create, {
    ...owner,
    name: "heirs",
    isPrivate: false,
  });
  for (const who of [first, second]) {
    await t.mutation(api.rooms.join, { ...who, roomId } as any);
  }
  const roleOf = async (who: { userId: any }) =>
    t.run(async (ctx) =>
      (
        await ctx.db
          .query("roomMembers")
          .withIndex("by_room_user", (q) =>
            q.eq("roomId", roomId).eq("userId", who.userId),
          )
          .first()
      )?.role,
    );
  return { t, owner, first, second, roomId, roleOf };
}

describe("room successor", () => {
  test("longest-standing member, and leaving agrees", async () => {
    const { t, owner, first, roomId, roleOf } = await setup();
    expect(await t.query(api.roomAdmin.successor, { ...owner, roomId })).toBe(first.userId);
    await t.mutation(api.rooms.leave, { ...owner, roomId });
    expect(await roleOf(first)).toBe("owner");
  });

  test("an admin comes before an older member", async () => {
    const { t, owner, second, roomId, roleOf } = await setup();
    await t.mutation(api.roomAdmin.setAdmin, {
      ...owner,
      roomId,
      targetUserId: second.userId,
      makeAdmin: true,
    });
    expect(await t.query(api.roomAdmin.successor, { ...owner, roomId })).toBe(second.userId);
    await t.mutation(api.rooms.leave, { ...owner, roomId });
    expect(await roleOf(second)).toBe("owner");
  });

  test("null for a non-owner and for an owner alone", async () => {
    const { t, owner, first, second, roomId } = await setup();
    expect(await t.query(api.roomAdmin.successor, { ...first, roomId })).toBeNull();
    await t.mutation(api.rooms.leave, { ...first, roomId });
    await t.mutation(api.rooms.leave, { ...second, roomId });
    expect(await t.query(api.roomAdmin.successor, { ...owner, roomId })).toBeNull();
  });
});
