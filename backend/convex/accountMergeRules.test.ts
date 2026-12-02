import { describe, expect, test } from "vitest";
import {
  COMBINES,
  CUSTOM_MERGE_STEPS,
  ROOM_WALK_INDEX,
  WALK_STEPS,
  indexFields,
  parseDm,
  renamedDm,
  rewritePatch,
  walkPaths,
} from "./accountMergeCore";
import { MERGE_RULES, STRING_ID_FIELDS, STRING_ID_PATTERN } from "./accountMergeRules";
import schema from "./schema";
import { refKey, schemaRefs } from "./schemaRefs";

/**
 * The guard for account merges: every `v.id("users")` and `v.id("rooms")` in
 * the schema has a merge rule, every rule is still in the schema and names
 * real indexes, and every string field that looks like an id is classified.
 * Pure, no convex-test. A new table that points at a user fails here until
 * someone writes how it merges (accountMergeRules.ts).
 */

const refs = schemaRefs(schema as any).filter((r) => r.target === "users" || r.target === "rooms");
const refMap = new Map(refs.map((r) => [refKey(r), r]));

describe("merge rules cover the schema", () => {
  test("every user and room reference has a rule", () => {
    const missing = refs.map(refKey).filter((k) => !(k in MERGE_RULES));
    expect(
      missing,
      "These references have no merge rule. Add each to MERGE_RULES in " +
        "accountMergeRules.ts (repoint / unique / drop / walk / custom / ignore):\n" +
        missing.map((k) => `  ${k}`).join("\n"),
    ).toEqual([]);
  });

  test("every rule is still a reference in the schema", () => {
    const stale = Object.keys(MERGE_RULES).filter((k) => !refMap.has(k));
    expect(stale).toEqual([]);
  });

  test("index rules range by their own path; twins and combines exist", () => {
    const bad: string[] = [];
    for (const [key, rule] of Object.entries(MERGE_RULES)) {
      const ref = refMap.get(key);
      if (!ref) continue;
      if (rule.rule === "repoint" || rule.rule === "unique" || rule.rule === "drop") {
        if (ref.array || ref.path.includes(".")) bad.push(`${key}: not a top-level field, needs a walk`);
        try {
          const fields = indexFields(ref.table, rule.index);
          if (fields[0] !== ref.path) bad.push(`${key}: ${rule.index} starts with ${fields[0]}`);
        } catch {
          bad.push(`${key}: no index ${rule.index}`);
        }
      }
      if (rule.rule === "unique") {
        try {
          const fields = indexFields(ref.table, rule.twin);
          if (!fields.includes(ref.path)) bad.push(`${key}: twin ${rule.twin} lacks ${ref.path}`);
        } catch {
          bad.push(`${key}: no twin index ${rule.twin}`);
        }
        if (!COMBINES[rule.resolve]) bad.push(`${key}: no combine ${rule.resolve}`);
      }
      if (rule.rule !== "drop" && rule.rule !== "walk" && rule.rule !== "custom" && rule.rule !== "ignore") {
        for (const p of rule.pair ?? []) {
          if (!refMap.has(`${ref.table}.${p}`)) bad.push(`${key}: pair ${p} is no user field`);
        }
      }
      if (rule.rule === "walk" && !WALK_STEPS.has(rule.walk)) bad.push(`${key}: no walk ${rule.walk}`);
      if (rule.rule === "custom" && !CUSTOM_MERGE_STEPS.has(rule.step)) bad.push(`${key}: no step ${rule.step}`);
    }
    expect(bad).toEqual([]);
  });

  test("every table the rooms walk names has a room index", () => {
    const bad: string[] = [];
    for (const [key, rule] of Object.entries(MERGE_RULES)) {
      if (rule.rule !== "walk" || rule.walk !== "rooms") continue;
      const table = refMap.get(key)!.table;
      // The room row itself and a match's moves are walked through their parents.
      if (table === "rooms" || table === "matchMoves") continue;
      const index = ROOM_WALK_INDEX[table];
      if (!index) bad.push(`${key}: ${table} is not in ROOM_WALK_INDEX`);
      else if (indexFields(table, index)[0] !== "roomId") bad.push(`${table}.${index} is not by room`);
    }
    for (const table of Object.keys(ROOM_WALK_INDEX)) {
      if (walkPaths(table, "rooms").length === 0) bad.push(`${table}: walked but has no walk paths`);
    }
    expect(bad).toEqual([]);
  });

  test("every string field named like an id is classified", () => {
    const found: string[] = [];
    for (const [table, def] of Object.entries<any>((schema as any).tables)) {
      const walk = (n: any, path: string) => {
        if (!n) return;
        const last = path.split(".").pop()!.replace("[]", "");
        if (n.type === "string" && STRING_ID_PATTERN.test(last)) found.push(`${table}.${path}`);
        if (n.type === "object") {
          for (const [k, f] of Object.entries<any>(n.value)) walk(f.fieldType, path ? `${path}.${k}` : k);
        }
        if (n.type === "array") walk(n.value, `${path}[]`);
        if (n.type === "union") for (const branch of n.value) walk(branch, path);
      };
      walk(def.validator.json, "");
    }
    const unlisted = [...new Set(found)].filter((k) => !(k in STRING_ID_FIELDS));
    expect(
      unlisted,
      "These string fields look like ids. Classify each in STRING_ID_FIELDS " +
        "(accountMergeRules.ts); if it holds a user or room id, a merge step must move it.",
    ).toEqual([]);
    const gone = Object.keys(STRING_ID_FIELDS).filter(
      (k) => k !== "rooms.name" && !found.includes(k),
    );
    expect(gone).toEqual([]);
  });
});

describe("merge helpers", () => {
  test("DM keys", () => {
    expect(parseDm("dm:self:a")).toEqual({ kind: "self", a: "a" });
    expect(parseDm("dm:secret:a:b")).toMatchObject({ kind: "secret", a: "a", b: "b" });
    expect(parseDm("dm:a:b")).toMatchObject({ kind: "regular", legacy: true });
    expect(parseDm("lolo")).toBeNull();
    expect(renamedDm("dm:regular:s:x", "s", "z")).toBe("dm:regular:x:z");
    expect(renamedDm("dm:regular:a:s", "s", "b")).toBe("dm:regular:a:b");
    expect(renamedDm("dm:s:x", "s", "a")).toBe("dm:regular:a:x");
    expect(renamedDm("dm:regular:s:z", "s", "z")).toBe("dm:self:z");
    expect(renamedDm("dm:self:s", "s", "z")).toBe("dm:self:z");
    expect(renamedDm("dm:self:q", "s", "z")).toBeNull();
    expect(renamedDm("dm:regular:p:q", "s", "z")).toBeNull();
  });

  test("rewritePatch reaches arrays and nested objects, dedupes id lists", () => {
    const row = {
      _id: "r",
      seats: [{ userId: "s" }, { userId: "o" }],
      watchers: ["s", "z"],
      replyToPreview: { senderId: "s", text: "hi" },
      choices: [{ respondents: [{ userId: "s" }] }],
      other: "s",
    };
    const patch = rewritePatch(
      row,
      ["seats[].userId", "watchers[]", "replyToPreview.senderId", "choices[].respondents[].userId"],
      "s",
      "z",
    );
    expect(patch).toEqual({
      seats: [{ userId: "z" }, { userId: "o" }],
      watchers: ["z"],
      replyToPreview: { senderId: "z", text: "hi" },
      choices: [{ respondents: [{ userId: "z" }] }],
    });
    expect(rewritePatch(row, ["missing.path"], "s", "z")).toBeNull();
  });
});
