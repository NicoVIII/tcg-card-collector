import { createQuery, useQueryClient } from "@tanstack/solid-query";
import { cardBatcher } from "./batcher";
import {
  type CatalogCard,
  type CatalogCardKey,
  getCatalogRefreshStatus,
  listCatalogCards,
} from "./request";
import type { CardFilter } from "../../lib/card_filter";
import { queryKeys } from "../query-keys/factory";

export function useCatalogCardsQuery(
  filter: () => CardFilter,
  offset: () => number,
  limit: () => number,
) {
  return createQuery(() => ({
    queryKey: queryKeys.catalogList(filter(), offset(), limit()),
    queryFn: () => listCatalogCards(filter(), offset(), limit()),
  }));
}

export function useCatalogRefreshStatusQuery(refetchIntervalMs?: () => number | false) {
  return createQuery(() => ({
    queryKey: queryKeys.catalogRefreshStatus(),
    queryFn: getCatalogRefreshStatus,
    refetchInterval: refetchIntervalMs?.() ?? false,
  }));
}

async function findCard(key: CatalogCardKey): Promise<CatalogCard | null> {
  const result = await cardBatcher.fetch(key);
  return result ?? null;
}

export function useCardQuery(key: () => CatalogCardKey) {
  return createQuery(() => ({
    queryKey: queryKeys.card(key().set_code, key().collector_number),
    queryFn: () => findCard(key()),
  }));
}

// A fresh read for a check made at the moment of acting, the same posture as
// useFetchOwnedCopies: a cached miss may predate a catalog refresh.
export function useFetchCard() {
  const queryClient = useQueryClient();

  return (key: CatalogCardKey) =>
    queryClient.fetchQuery({
      queryKey: queryKeys.card(key.set_code, key.collector_number),
      queryFn: () => findCard(key),
      staleTime: 0,
    });
}
