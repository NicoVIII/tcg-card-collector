import { mapError } from "../data/http/error";
import { entryKey } from "./deck_editing";
import type { EntryInput } from "./remove_cards_staging";

// One submit of the Decks page's add form: which calls it makes, what a
// failure between them leaves behind, and what the next submit may safely do
// (ADR 0026).

// "owned" builds a deck from cards already in the collection. "new" means the
// copies aren't logged yet, so they join the collection as well.
export type AdditionMode = "owned" | "new";

export type AdditionOutcome =
  | { kind: "added"; collectionGrewBy: number }
  // The deck is untouched. Whether the collection grew is unknown: the answer
  // may have been lost after the write.
  | { kind: "collection_failed"; cause: unknown }
  | { kind: "deck_failed"; cause: unknown; collectionGrewBy: number };

// Both reject when the call fails.
export type AdditionCalls = {
  addToCollection: (entry: EntryInput) => Promise<void>;
  addToDeck: (entry: EntryInput) => Promise<void>;
};

// Runs the calls the mode needs, in order, and says how far it got.
export async function runAddition(
  mode: AdditionMode,
  entry: EntryInput,
  calls: AdditionCalls,
): Promise<AdditionOutcome> {
  let collectionGrewBy = 0;
  if (mode === "new") {
    try {
      await calls.addToCollection(entry);
    } catch (cause) {
      return { kind: "collection_failed", cause };
    }
    collectionGrewBy = entry.quantity;
  }

  try {
    await calls.addToDeck(entry);
  } catch (cause) {
    return { kind: "deck_failed", cause, collectionGrewBy };
  }
  return { kind: "added", collectionGrewBy };
}

// The mode the form should be in for the next submit.
export function modeAfter(mode: AdditionMode, outcome: AdditionOutcome): AdditionMode {
  switch (outcome.kind) {
    case "added":
    case "collection_failed":
      return mode;
    case "deck_failed":
      // The copies are owned and free by now, so only the deck call is left.
      // Staying in "new" would add them to the collection a second time.
      return "owned";
  }
}

export function describeOutcome(entry: EntryInput, outcome: AdditionOutcome): string {
  const copies = `${entry.quantity}x ${entryKey(entry)}`;
  switch (outcome.kind) {
    case "added":
      return outcome.collectionGrewBy > 0
        ? `Added ${copies} to the deck. Your collection grew by ${outcome.collectionGrewBy}.`
        : `Added ${copies} to the deck.`;
    case "collection_failed":
      return `Adding ${copies} to your collection failed (${mapError(outcome.cause).message}), so the deck is unchanged. Check your collection before trying again: the copies may be there already.`;
    case "deck_failed":
      return outcome.collectionGrewBy > 0
        ? `Your collection grew by ${outcome.collectionGrewBy}, but adding ${copies} to the deck failed (${mapError(outcome.cause).message}). The form is now set to "Cards I own": if the deck doesn't list them, submit again to finish.`
        : `Adding ${copies} to the deck failed (${mapError(outcome.cause).message}). Check the deck before trying again.`;
  }
}
