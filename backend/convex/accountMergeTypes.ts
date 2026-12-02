/**
 * Validators for the in-app merge offer (`accountMergeLink.ts`). A leaf module
 * on purpose: `socialAuth.ts` needs them at load time, and importing them from
 * `accountMergeLink.ts` closes an import cycle that leaves them undefined.
 */
import { v } from "convex/values";

export const accountCard = v.object({
  userId: v.id("users"),
  username: v.string(),
  name: v.string(),
  avatarStorageId: v.optional(v.string()),
  createdAt: v.number(),
  chats: v.number(),
  friends: v.number(),
});

export const mergeOfferValidator = v.object({
  status: v.literal("mergeOffer"),
  offerId: v.id("mergeOffers"),
  provider: v.string(),
  expiresAt: v.number(),
  current: accountCard,
  other: accountCard,
});
