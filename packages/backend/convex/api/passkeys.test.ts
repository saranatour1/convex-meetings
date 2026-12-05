import { expect, test } from "vite-plus/test";
import { newSession, signIn, testBackend } from "../../tools/auth-test-setup";
import { createAuthenticator } from "../../tools/passkey-authenticator";
import { api } from "../_generated/api";

const page = { numItems: 10, cursor: null };

type Caller = Awaited<ReturnType<typeof signIn>>["asUser"];

const enroll = async (caller: Caller) => {
  const authenticator = await createAuthenticator();
  const started = await caller.mutation(api.api.passkeys.start, {});
  if (started.step !== "enroll") throw new Error("Expected an enrollment");
  const result = await caller.mutation(api.api.passkeys.finishEnroll, {
    response: await authenticator.register(started.options),
  });
  return { authenticator, result };
};

test("an unverified session can't use org or meeting functions", async () => {
  const t = testBackend();
  const alice = await signIn(t, "Alice", { passkeyVerified: false });
  await expect(alice.asUser.mutation(api.api.orgs.create, { name: "Acme" })).rejects.toThrow(
    "Passkey required",
  );
  await expect(alice.asUser.query(api.api.orgs.listMine, { paginationOpts: page })).rejects.toThrow(
    "Passkey required",
  );
  await expect(alice.asUser.query(api.api.inbox.unreadCount, {})).rejects.toThrow(
    "Passkey required",
  );
});

test("verification is per session, not per user", async () => {
  const t = testBackend();
  const verified = await signIn(t, "Alice");
  const orgId = await verified.asUser.mutation(api.api.orgs.create, { name: "Acme" });
  const other = await newSession(t, verified.userId, { passkeyVerified: false });
  await expect(other.query(api.api.members.list, { orgId, paginationOpts: page })).rejects.toThrow(
    "Passkey required",
  );
  expect(
    await verified.asUser.query(api.api.members.list, { orgId, paginationOpts: page }),
  ).toMatchObject({
    page: [{ userId: verified.userId }],
  });
});

test("a signed-out caller has no passkey step", async () => {
  const t = testBackend();
  expect(await t.query(api.api.passkeys.step, {})).toBeNull();
  await expect(t.mutation(api.api.passkeys.start, {})).rejects.toThrow("Unauthenticated");
});

test("a new account adds a passkey, which verifies that session", async () => {
  const t = testBackend();
  const alice = await signIn(t, "Alice", { passkeyVerified: false });
  expect(await alice.asUser.query(api.api.passkeys.step, {})).toBe("enroll");

  const { result } = await enroll(alice.asUser);

  expect(result).toEqual({ error: null });
  expect(await alice.asUser.query(api.api.passkeys.step, {})).toBe("done");
  await alice.asUser.mutation(api.api.orgs.create, { name: "Acme" });
});

test("a second passkey can't be enrolled without verifying", async () => {
  const t = testBackend();
  const first = await signIn(t, "Alice", { passkeyVerified: false });
  await enroll(first.asUser);
  const started = await first.asUser.mutation(api.api.passkeys.start, {});
  expect(started.step).toBe("verify");
  const authenticator = await createAuthenticator();
  await expect(
    first.asUser.mutation(api.api.passkeys.finishEnroll, {
      response: await authenticator.register({ challenge: "AAAA", user: { id: "AAAA" } }),
    }),
  ).rejects.toThrow("You already have a passkey");
});

test("a later session is verified with the passkey", async () => {
  const t = testBackend();
  const enrolled = await signIn(t, "Alice", { passkeyVerified: false });
  const { authenticator } = await enroll(enrolled.asUser);
  const later = await newSession(t, enrolled.userId, { passkeyVerified: false });
  expect(await later.query(api.api.passkeys.step, {})).toBe("verify");

  const started = await later.mutation(api.api.passkeys.start, {});
  if (started.step !== "verify") throw new Error("Expected a verification");
  const result = await later.mutation(api.api.passkeys.finishVerify, {
    response: await authenticator.assert(started.options),
  });

  expect(result).toEqual({ error: null });
  expect(await later.query(api.api.passkeys.step, {})).toBe("done");
});

test("someone else's passkey doesn't verify the session", async () => {
  const t = testBackend();
  const alice = await signIn(t, "Alice", { passkeyVerified: false });
  await enroll(alice.asUser);
  const mallory = await signIn(t, "Mallory", { passkeyVerified: false });
  const { authenticator: mallorysKey } = await enroll(mallory.asUser);
  const aliceLater = await newSession(t, alice.userId, { passkeyVerified: false });

  const started = await aliceLater.mutation(api.api.passkeys.start, {});
  if (started.step !== "verify") throw new Error("Expected a verification");
  const result = await aliceLater.mutation(api.api.passkeys.finishVerify, {
    response: await mallorysKey.assert(started.options),
  });

  expect(result.error).not.toBeNull();
  expect(await aliceLater.query(api.api.passkeys.step, {})).toBe("verify");
});

test("an account that didn't sign up with Google or GitHub is refused", async () => {
  const t = testBackend();
  const legacy = await signIn(t, "Legacy");
  await t.run((ctx) => ctx.db.patch("users", legacy.userId, { method: "usernamePasskey" }));

  expect(await legacy.asUser.query(api.api.passkeys.step, {})).toBe("oauth");
  await expect(legacy.asUser.mutation(api.api.orgs.create, { name: "Acme" })).rejects.toThrow(
    "Sign in with Google or GitHub",
  );
  await expect(legacy.asUser.mutation(api.api.passkeys.start, {})).rejects.toThrow(
    "Sign in with Google or GitHub",
  );
});

const ticketFor = async (caller: Caller) =>
  (await caller.mutation(api.api.passkeys.ticket, {})).ticket;

test("a ticket lets a browser add the first passkey for the app's session", async () => {
  const t = testBackend();
  const app = await signIn(t, "Alice", { passkeyVerified: false });
  const ticket = await ticketFor(app.asUser);
  const authenticator = await createAuthenticator();

  const started = await t.mutation(api.api.passkeys.startWithTicket, { ticket });
  if (started.step !== "enroll") throw new Error("Expected an enrollment");
  const result = await t.mutation(api.api.passkeys.finishEnrollWithTicket, {
    ticket,
    response: await authenticator.register(started.options),
  });

  expect(result).toEqual({ error: null });
  expect(await app.asUser.query(api.api.passkeys.step, {})).toBe("done");
});

test("a ticket verifies the app's session with the user's passkey, once", async () => {
  const t = testBackend();
  const web = await signIn(t, "Alice", { passkeyVerified: false });
  const { authenticator } = await enroll(web.asUser);
  const app = await newSession(t, web.userId, { passkeyVerified: false });
  const ticket = await ticketFor(app);

  const started = await t.mutation(api.api.passkeys.startWithTicket, { ticket });
  if (started.step !== "verify") throw new Error("Expected a verification");
  const result = await t.mutation(api.api.passkeys.finishVerifyWithTicket, {
    ticket,
    response: await authenticator.assert(started.options),
  });

  expect(result).toEqual({ error: null });
  expect(await app.query(api.api.passkeys.step, {})).toBe("done");
  await expect(t.mutation(api.api.passkeys.startWithTicket, { ticket })).rejects.toThrow(
    "This passkey link has expired",
  );
});

test("someone else's passkey doesn't verify through a ticket", async () => {
  const t = testBackend();
  const alice = await signIn(t, "Alice", { passkeyVerified: false });
  await enroll(alice.asUser);
  const mallory = await signIn(t, "Mallory", { passkeyVerified: false });
  const { authenticator: mallorysKey } = await enroll(mallory.asUser);
  const aliceApp = await newSession(t, alice.userId, { passkeyVerified: false });
  const ticket = await ticketFor(aliceApp);

  const started = await t.mutation(api.api.passkeys.startWithTicket, { ticket });
  if (started.step !== "verify") throw new Error("Expected a verification");
  const result = await t.mutation(api.api.passkeys.finishVerifyWithTicket, {
    ticket,
    response: await mallorysKey.assert(started.options),
  });

  expect(result.error).not.toBeNull();
  expect(await aliceApp.query(api.api.passkeys.step, {})).toBe("verify");
});

test("an expired or unknown ticket is refused", async () => {
  const t = testBackend();
  const app = await signIn(t, "Alice", { passkeyVerified: false });
  const ticket = await ticketFor(app.asUser);
  await t.run(async (ctx) => {
    for (const token of await ctx.db.query("tokens").take(10)) {
      await ctx.db.patch("tokens", token._id, { expiresAt: Date.now() - 1 });
    }
  });

  await expect(t.mutation(api.api.passkeys.startWithTicket, { ticket })).rejects.toThrow(
    "This passkey link has expired",
  );
  await expect(
    t.mutation(api.api.passkeys.startWithTicket, { ticket: "0".repeat(64) }),
  ).rejects.toThrow("This passkey link has expired");
});

test("a signed-out caller can't get a ticket", async () => {
  const t = testBackend();
  await expect(t.mutation(api.api.passkeys.ticket, {})).rejects.toThrow("Unauthenticated");
});
