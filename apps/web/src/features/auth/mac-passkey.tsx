import { useForm } from "@tanstack/react-form";
import { useMutation } from "convex/react";
import { CircleCheckIcon, KeyRoundIcon } from "lucide-react";
import { api } from "@meetings/backend";
import { Button } from "@meetings/ui/components/button";
import {
  Card,
  CardDescription,
  CardHeader,
  CardPanel,
  CardTitle,
} from "@meetings/ui/components/card";
import { describeAuthError } from "./auth-errors.ts";
import { authenticateWithPasskey, createPasskey } from "./webauthn.ts";
import { FormError } from "#/components/form-error.tsx";
import { describeError } from "#/lib/errors.ts";

const DoneCard = () => (
  <Card className="w-full max-w-sm">
    <CardHeader>
      <CircleCheckIcon className="size-6 text-success-foreground" />
      <CardTitle>You're signed in on your Mac</CardTitle>
      <CardDescription>Go back to Meetings. You can close this tab.</CardDescription>
    </CardHeader>
  </Card>
);

export const MacPasskeyCard = ({ ticket }: { ticket: string | null }) => {
  const start = useMutation(api.passkeys.startWithTicket);
  const finishEnroll = useMutation(api.passkeys.finishEnrollWithTicket);
  const finishVerify = useMutation(api.passkeys.finishVerifyWithTicket);
  const form = useForm({
    validators: {
      onSubmitAsync: async () => {
        if (!ticket) return "This link is incomplete. Start again from Meetings on your Mac.";
        try {
          const started = await start({ ticket });
          if (started.step === "enroll") {
            const created = await createPasskey(started.options);
            if ("error" in created) return describeAuthError(created.error);
            const { error } = await finishEnroll({ ticket, response: created.response });
            return error ? describeAuthError(error) : undefined;
          }
          const asserted = await authenticateWithPasskey(started.options);
          if ("error" in asserted) return describeAuthError(asserted.error);
          const { error } = await finishVerify({ ticket, response: asserted.response });
          return error ? describeAuthError(error) : undefined;
        } catch (error) {
          return describeError(error);
        }
      },
    },
  });

  return (
    <form.Subscribe selector={(state) => state.isSubmitSuccessful}>
      {(done) =>
        done ? (
          <DoneCard />
        ) : (
          <Card className="w-full max-w-sm">
            <CardHeader>
              <CardTitle>Confirm it's you</CardTitle>
              <CardDescription>
                Use your passkey to finish signing in to Meetings on your Mac. If you don't have one
                yet, this adds it.
              </CardDescription>
            </CardHeader>
            <CardPanel>
              <form
                className="flex flex-col gap-4"
                onSubmit={(event) => {
                  event.preventDefault();
                  void form.handleSubmit();
                }}
              >
                <form.Subscribe selector={(state) => state.errorMap.onSubmit}>
                  {(error) => <FormError error={error} />}
                </form.Subscribe>
                <form.Subscribe selector={(state) => state.isSubmitting}>
                  {(isSubmitting) => (
                    <Button type="submit" className="w-full" disabled={isSubmitting}>
                      <KeyRoundIcon />
                      {isSubmitting ? "Waiting for your passkey…" : "Use my passkey"}
                    </Button>
                  )}
                </form.Subscribe>
              </form>
            </CardPanel>
          </Card>
        )
      }
    </form.Subscribe>
  );
};
