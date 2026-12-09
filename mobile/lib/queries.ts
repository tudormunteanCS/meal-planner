import { queryOptions, useQueries, useQuery, useQueryClient, type UseQueryResult } from '@tanstack/react-query';
import { useCallback, useEffect, useMemo } from 'react';

import { api } from './api';
import {
  budgetQueryParams,
  planFiltersFor,
  recipeFiltersFor,
  recipesQueryParams,
  shoppingListQueryParams,
  type PlanFilters,
  type RecipeFilters,
  type ShoppingListFilters,
} from './filters';
import { mergeShoppingLists, scaleRecipe, servingsGroups } from './servings';
import { useSetupPlan } from './setup/SetupPlanProvider';
import type { BudgetInfo, Recipe, ShoppingList } from './types';

// Filtrele fac parte din cheie: alt magazin, alt număr de rețete, de porții sau alt buget = altă
// intrare în cache, nu date amestecate.
export const queryKeys = {
  budget: (filters: PlanFilters) => ['budget', filters] as const,
  recipes: (filters: RecipeFilters) => ['recipes', filters] as const,
  shoppingList: (filters: ShoppingListFilters) => ['shopping-list', filters] as const,
};

// Validarea (Zod) rulează în queryFn: o valoare invalidă ajunge în starea de eroare a query-ului,
// nu aruncă în randare.
const recipesQuery = (filters: RecipeFilters) =>
  queryOptions({
    queryKey: queryKeys.recipes(filters),
    queryFn: () => api.get<Recipe[]>('/recipes', { query: recipesQueryParams(filters) }),
  });

const budgetQuery = (filters: PlanFilters) =>
  queryOptions({
    queryKey: queryKeys.budget(filters),
    queryFn: () => api.get<BudgetInfo>('/budget', { query: budgetQueryParams(filters) }),
  });

/** Cerințele planului (magazin, câte rețete, câte porții), fără buget: pentru GET /budget. */
export function usePlanFilters(): PlanFilters {
  const { plan } = useSetupPlan();
  const { store, limit, servings } = planFiltersFor(plan);
  // Doar filtrele în dependențe: restul planului (bugetul) nu trebuie să schimbe referința și nici cheia.
  return useMemo(() => ({ store, limit, servings }), [store, limit, servings]);
}

/** Filtrele din alegerile utilizatorului: magazin, câte rețete, câte porții, buget (vezi lib/filters.ts). */
export function useRecipeFilters(): RecipeFilters {
  const { plan } = useSetupPlan();
  const { store, limit, servings, budget } = recipeFiltersFor(plan);
  return useMemo(() => ({ store, limit, servings, budget }), [store, limit, servings, budget]);
}

/** Bugetul minim și cel estimat pentru cerințele planului (pasul Buget). */
export function useBudgetInfo() {
  return useQuery(budgetQuery(usePlanFilters()));
}

/**
 * Aplică porțiile alese pe rețetă (contorul din pagina rețetei) peste răspunsul API-ului. Abaterile nu
 * fac parte din cheia cererii: schimbarea lor nu cere nimic de la server, doar recalculează `select`.
 */
function useScaleToChosenServings() {
  const { plan } = useSetupPlan();
  const chosen = plan.recipeServings;
  return useCallback(
    (recipes: Recipe[]) => recipes.map((r) => scaleRecipe(r, chosen[r.slug] ?? r.servings)),
    [chosen],
  );
}

/**
 * Rețetele planului, la porțiile alese pentru fiecare. `enabled: false` = doar citește cache-ul, fără
 * cereri noi (ex. LaunchScreen).
 */
export function useRecipes({ enabled = true }: { enabled?: boolean } = {}) {
  const filters = useRecipeFilters();
  const select = useScaleToChosenServings();
  return useQuery({ ...recipesQuery(filters), enabled, select });
}

export function useRecipe(slug: string) {
  // Detaliile vin din aceeași listă (deja în cache după tabul Plan), fără alt request.
  const filters = useRecipeFilters();
  const scale = useScaleToChosenServings();
  const select = useCallback((recipes: Recipe[]) => scale(recipes).find((r) => r.slug === slug), [scale, slug]);
  return useQuery({ ...recipesQuery(filters), select });
}

/**
 * Cere bugetul minim și estimat în fundal, la `delayMs` după ultima schimbare a cerințelor: pasul în care
 * utilizatorul alege câte rețete vrea le pregătește pentru pasul Buget, fără o cerere la fiecare +/−.
 */
export function usePrefetchBudgetInfo(delayMs = 400) {
  const queryClient = useQueryClient();
  const filters = usePlanFilters();
  useEffect(() => {
    const timer = setTimeout(() => void queryClient.prefetchQuery(budgetQuery(filters)), delayMs);
    return () => clearTimeout(timer);
  }, [queryClient, filters, delayMs]);
}

const shoppingListQuery = (filters: ShoppingListFilters) =>
  queryOptions({
    queryKey: queryKeys.shoppingList(filters),
    queryFn: () => api.get<ShoppingList>('/shopping-list', { query: shoppingListQueryParams(filters) }),
  });

const EMPTY_SHOPPING_LIST: ShoppingList = { recipes: [], total_cost_ron: 0, groups: [], pantry: [], unavailable: [] };

/**
 * Listele parțiale (câte una pe grup de porții) ca o singură listă, cu starea lor comună. Când sunt mai
 * multe grupuri, ultimul rezultat e lista de referință (vezi useShoppingList), nu un grup.
 */
function combineShoppingLists(results: UseQueryResult<ShoppingList>[]) {
  const all = results.map((r) => r.data);
  const [lists, reference] = all.length > 1 ? [all.slice(0, -1), all.at(-1)] : [all, undefined];
  return {
    data: all.every((l) => l != null)
      ? lists.length
        ? mergeShoppingLists(lists as ShoppingList[], reference)
        : EMPTY_SHOPPING_LIST
      : undefined,
    isPending: results.some((r) => r.isPending),
    error: results.find((r) => r.error)?.error ?? null,
    isRefetching: results.some((r) => r.isRefetching),
    refetchAll: () => Promise.all(results.map((r) => r.refetch())),
  };
}

/**
 * Lista de cumpărături pentru rețetele din Plan, exact la porțiile afișate acolo.
 *
 * Rețetele vin din aceeași cerere ca Planul (deci aceleași, inclusiv cu bugetul), iar lista se cere
 * pentru ele explicit (`recipes`), câte o cerere pe grup de rețete cu aceleași porții: fără porții
 * alese pe rețetă e o singură cerere, cu exact rezultatul API-ului; altfel listele se combină în
 * aplicație (lib/servings.ts).
 */
export function useShoppingList() {
  const { store } = useRecipeFilters();
  const recipes = useRecipes();
  const groups = useMemo(() => servingsGroups(recipes.data ?? []), [recipes.data]);
  const queries = groups.map((g) => shoppingListQuery({ store, recipes: g.recipes, servings: g.servings }));
  if (groups.length > 1) {
    // Referința: toate rețetele la porțiile cele mai mari, ca sursă de ambalaje pentru cantitățile totale.
    const all = groups.flatMap((g) => g.recipes).sort();
    queries.push(shoppingListQuery({ store, recipes: all, servings: groups[groups.length - 1].servings }));
  }
  const lists = useQueries({ queries, combine: combineShoppingLists });

  // Fără rețete nu există listă: eroarea lor (ex. bugetul sub minim) e și a listei.
  if (recipes.isError) {
    return {
      data: undefined,
      isPending: false,
      isError: true,
      error: recipes.error,
      isRefetching: recipes.isRefetching,
      refetch: () => recipes.refetch(),
    };
  }
  return {
    data: recipes.isPending ? undefined : lists.data,
    isPending: recipes.isPending || lists.isPending,
    isError: lists.error != null,
    error: lists.error,
    isRefetching: recipes.isRefetching || lists.isRefetching,
    refetch: async () => {
      await recipes.refetch();
      await lists.refetchAll();
    },
  };
}
