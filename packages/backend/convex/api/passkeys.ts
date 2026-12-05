import { publicMutation, publicQuery, signedInMutation } from "../lib/functions";
import { zSecret } from "../lib/validate";
import { zAuthenticationResponse, zRegistrationResponse } from "../lib/webauthn";
import {
  finishEnroll as finishEnrollPasskey,
  finishTicketEnroll,
  finishTicketVerify,
  finishVerify as finishVerifyPasskey,
  issuePasskeyTicket,
  passkeyStep,
  startPasskeyStep,
  startTicketStep,
} from "../models/passkeys";

export const step = publicQuery({
  args: {},
  handler: (ctx) => passkeyStep(ctx),
});

export const start = signedInMutation({
  args: {},
  handler: (ctx) => startPasskeyStep(ctx, ctx.userId),
});

export const finishEnroll = signedInMutation({
  args: { response: zRegistrationResponse },
  handler: (ctx, { response }) => finishEnrollPasskey(ctx, ctx, response),
});

export const finishVerify = signedInMutation({
  args: { response: zAuthenticationResponse },
  handler: (ctx, { response }) => finishVerifyPasskey(ctx, ctx, response),
});

export const ticket = signedInMutation({
  args: {},
  handler: async (ctx) => ({
    ticket: await issuePasskeyTicket(ctx, { userId: ctx.userId, sessionId: ctx.sessionId }),
  }),
});

export const startWithTicket = publicMutation({
  args: { ticket: zSecret },
  handler: (ctx, { ticket }) => startTicketStep(ctx, ticket),
});

export const finishEnrollWithTicket = publicMutation({
  args: { ticket: zSecret, response: zRegistrationResponse },
  handler: (ctx, { ticket, response }) => finishTicketEnroll(ctx, ticket, response),
});

export const finishVerifyWithTicket = publicMutation({
  args: { ticket: zSecret, response: zAuthenticationResponse },
  handler: (ctx, { ticket, response }) => finishTicketVerify(ctx, ticket, response),
});
