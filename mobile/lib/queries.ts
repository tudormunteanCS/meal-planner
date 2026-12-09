import { useQuery } from '@tanstack/react-query';

import { api } from './api';
import type { Recipe, ShoppingList } from './types';

export const queryKeys = {
  recipes: ['recipes'] as const,
  shoppingList: ['shopping-list'] as const,
};

const fetchRecipes = () => api.get<Recipe[]>('/recipes');

export function useRecipes() {
  return useQuery({
    queryKey: queryKeys.recipes,
    queryFn: fetchRecipes,
  });
}

export function useRecipe(slug: string) {
  // Detaliile vin din aceeași listă (deja în cache după tabul Plan), fără alt request.
  return useQuery({
    queryKey: queryKeys.recipes,
    queryFn: fetchRecipes,
    select: (recipes) => recipes.find((r) => r.slug === slug),
  });
}

export function useShoppingList() {
  return useQuery({
    queryKey: queryKeys.shoppingList,
    // Fără ?recipes=, backend-ul ia toate rețetele active, adică exact cele afișate în Plan.
    queryFn: () => api.get<ShoppingList>('/shopping-list'),
  });
}
