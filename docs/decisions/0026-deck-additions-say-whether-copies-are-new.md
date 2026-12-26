# 0026 — Adding to a deck says whether the copies are new; the client logs new ones first

- Status: accepted
- Date: 2026-12-26

## Context

A card often reaches a deck box before anyone has logged it. The Decks page
refused such an add, because a managed location may only claim free copies
(ADR 0022: owned, minus what managed locations already claim), so the
collector had to log the card on the Collection page and enter it again
(#173).

Letting the add grow the collection raises three questions. How many of the
copies are new? The numbers can't tell: with one free Bolt in the binder and a
second one just bought, "add one Bolt" looks the same whichever is meant. Who
makes the two writes, which belong to two contexts? And what is left when the
second one fails?

## Considered options

Which copies are new:

- **Add only what's missing** (requested minus free) — lost. It miscounts in
  both directions: a new copy isn't logged while a free one is owned, and a
  card moved from another deck is logged as a new one.
- **Ask per entry when the numbers are ambiguous** — lost. It interrupts
  entry, and "taken from another deck" would need a move operation with its
  own halfway failure.
- **A mode on the form** — chosen. The collector knows the answer, usually
  for a whole session: this deck was bought, or it's built from owned cards.

Who writes:

- **One server command** — lost. Each context writes in its own transaction
  (ADR 0011), so it could stop halfway just like two calls, while costing a
  contract change, a second door, and Inventory Planning's first write to
  Collection.
- **Let a deck claim unowned copies** — lost. It makes a deck a wish list,
  which the vision rules out.
- **The client calls `AddCards`, then `AddToManagedLocation`** — chosen, the
  same shape as ADR 0023.

## Decision

- The add form has two modes. **Cards I own** claims free copies and refuses
  anything beyond them. **New cards** adds the full quantity to the
  collection, then to the deck, whatever is already free.
- ADR 0022's rejection stands unchanged: new copies are owned and free by the
  time the deck claims them.
- New cards are refused before anything is written when the printing isn't in
  the catalog, or when decks already claim more of the copy than is owned. In
  that shortfall the new copy only closes the gap, so the server would refuse
  the deck after the collection had grown.
- If the deck call fails, the form switches to "Cards I own", so the next
  submit repeats only that call. If the collection call fails, the mode stays
  and the message says to check the collection first.
- The mode isn't kept across a reload. It starts at "Cards I own", because a
  wrong guess there is refused, while a wrong guess in "New cards" invents
  copies.

## Consequences

- The two calls aren't atomic. A failure between them leaves a copy owned but
  not in the deck, which is true of a card in hand and visible in the message.
- When the collection call's answer is lost after the write, the client can't
  tell. Submitting again without checking logs the copies twice.
- Adding in the wrong mode miscounts: a card moved between decks as "New
  cards" is logged as an extra copy. Every such add reports that the
  collection grew, which is the only guard.
- After a deck failure the form stays on "Cards I own" until the collector
  switches back.
- The catalog check lives only in the client. `AddCards` still accepts any
  printing.
- A REST client makes both calls itself.
