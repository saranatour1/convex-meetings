import { createFileRoute, useLocation } from "@tanstack/react-router";
import { MacPasskeyCard } from "#/features/auth/mac-passkey.tsx";
import { pageHead } from "#/lib/seo.ts";

const TICKET = /^[0-9a-f]{64}$/;

const ticketFromHash = (hash: string) => {
  const ticket = new URLSearchParams(hash).get("ticket");
  return ticket && TICKET.test(ticket) ? ticket : null;
};

const NativePasskeyPage = () => {
  const ticket = useLocation({ select: (location) => ticketFromHash(location.hash) });

  return (
    <div className="grid min-h-dvh place-items-center bg-sidebar p-4">
      <MacPasskeyCard ticket={ticket} />
    </div>
  );
};

export const Route = createFileRoute("/native/passkey")({
  ssr: "data-only",
  head: () =>
    pageHead({
      title: "Confirm it's you · Meetings",
      description: "Use your passkey to finish signing in to Meetings on your Mac.",
    }),
  component: NativePasskeyPage,
});
