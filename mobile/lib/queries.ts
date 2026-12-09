import { useQuery } from '@tanstack/react-query';
import { useMemo } from 'react';

import { api } from './api';
import {
  recipeFiltersFor,
  recipesQueryParams,
  shoppingListQueryParams,
  type RecipeFilters,
  type ShoppingListFilters,
} from './filters';
import { useSetupPlan } from './setup/SetupPlanProvider';
import type { Recipe, ShoppingList } from './types';

// Filtrele fac parte din cheie: alt magazin = altă intrare în cache, nu date amestecate.
export const queryKeys = {
  recipes: (filters: RecipeFilters) => ['recipes', filters] as const,
  shoppingList: (filters: ShoppingListFilters) => ['shopping-list', filters] as const,
};

// Validarea (Zod) rulează în queryFn: o valoare invalidă ajunge în starea de eroare a query-ului,
// nu aruncă în randare.
const fetchRecipes = (filters: RecipeFilters) =>
  api.get<Recipe[]>('/recipes', { query: recipesQueryParams(filters) });

/** Filtrele din alegerile utilizatorului (deocamdată magazinul, vezi lib/filters.ts). */
export function useRecipeFilters(): RecipeFilters {
  const { plan } = useSetupPlan();
  return useMemo(() => recipeFiltersFor(plan.store), [plan.store]);
}

export function useRecipes() {
  const filters = useRecipeFilters();
  return useQuery({
    queryKey: queryKeys.recipes(filters),
    queryFn: () => fetchRecipes(filters),
  });
}

export function useRecipe(slug: string) {
  // Detaliile vin din aceeași listă (deja în cache după tabul Plan), fără alt request.
  const filters = useRecipeFilters();
  return useQuery({
    queryKey: queryKeys.recipes(filters),
    queryFn: () => fetchRecipes(filters),
    select: (recipes) => recipes.find((r) => r.slug === slug),
  });
}

export function useShoppingList() {
  const recipeFilters = useRecipeFilters();
  // Fără `recipes`, backend-ul ia toate rețetele active, adică exact cele afișate în Plan.
  const filters: ShoppingListFilters = recipeFilters;
  return useQuery({
    queryKey: queryKeys.shoppingList(filters),
    queryFn: () => api.get<ShoppingList>('/shopping-list', { query: shoppingListQueryParams(filters) }),
  });
}
