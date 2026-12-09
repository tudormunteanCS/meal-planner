// Formele răspunsurilor backend-ului (backend/app/schemas.py).

export type Unit = 'g' | 'ml' | 'buc';

export type ProductRef = {
  id: number;
  name: string;
  brand: string | null;
  size: string | null;
  price_ron: number;
  store_category: string | null;
};

export type RecipeIngredient = {
  position: number;
  slug: string;
  name: string;
  quantity: number;
  unit: Unit;
  display_text: string | null;
  preparation: string | null;
  is_optional: boolean;
  is_pantry: boolean;
  estimated_cost_ron: number | null;
  product: ProductRef | null;
};

/** Valori estimate per porție, din ingredientele rețetei. */
export type Nutrition = {
  kcal: number;
  protein_g: number;
  fat_g: number;
  carbs_g: number;
  fiber_g: number | null;
  /** false: un ingredient obligatoriu nu are valori nutriționale, totalul e subestimat. */
  complete: boolean;
  source: 'estimat' | 'manual';
};

export type Recipe = {
  id: number;
  slug: string;
  name: string;
  description: string | null;
  servings: number;
  prep_minutes: number | null;
  cook_minutes: number | null;
  total_minutes: number | null;
  tags: string[];
  steps: string[];
  /** Fiecare rețetă are poză (planner.image în bază, fișierul pe server). */
  image_url: string;
  estimated_cost_ron: number | null;
  cost_per_serving_ron: number | null;
  cost_complete: boolean;
  nutrition: Nutrition | null;
  ingredients: RecipeIngredient[];
};

export type ShoppingItem = {
  ingredient_slug: string;
  name: string;
  needed_quantity: number;
  unit: Unit;
  used_in: string[];
  product_id: number;
  product_name: string;
  size: string | null;
  packs: number | null;
  buy_quantity: number;
  cost_ron: number;
};

export type NeededItem = {
  ingredient_slug: string;
  name: string;
  needed_quantity: number | null;
  unit: Unit;
  used_in: string[];
};

/** GET /budget: bugetul minim și cel estimat pentru cerințele planului. */
export type BudgetInfo = {
  recipes: number;
  servings: number | null;
  min_budget_ron: number | null;
  /** Minimul rotunjit în sus la lei întregi: cel mai mic buget care se poate alege. */
  min_budget_lei: number | null;
  estimated_budget_ron: number | null;
};

export type ShoppingList = {
  recipes: string[];
  total_cost_ron: number;
  groups: { category: string; items: ShoppingItem[] }[];
  pantry: NeededItem[];
  unavailable: NeededItem[];
};
