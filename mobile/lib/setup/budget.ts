import { useRecipes } from '@/lib/queries';

import { weeklyServingsOf, type SetupPlan } from './SetupPlanProvider';

/**
 * Limitele sliderului de buget, în lei pe săptămână. Minimul e sub 100 lei pentru că datele
 * reale o cer: 7 cine × 2 porții costă ~98 lei la prețurile Lidl, deci un minim de 100 ar fi
 * pus cel mai des răspuns exact în capătul sliderului.
 */
export const BUDGET_MIN = 50;
export const BUDGET_MAX = 1500;
/** Cât arătăm până sosesc prețurile rețetelor (sau dacă API-ul nu răspunde). */
export const BUDGET_FALLBACK = 300;

const LOG_RATIO = Math.log(BUDGET_MAX / BUDGET_MIN);

/**
 * Scară logaritmică: bugetele obișnuite (100–400 lei) ocupă mijlocul sliderului, nu primul lui
 * sfert, iar pașii sunt fini jos și mari sus, unde 10 lei nu mai contează.
 * Funcțiile rulează și pe UI thread, în gestul sliderului.
 */
export const budgetScale = {
  toProgress(value: number): number {
    'worklet';
    return Math.log(value / BUDGET_MIN) / LOG_RATIO;
  },
  fromProgress(progress: number): number {
    'worklet';
    return BUDGET_MIN * Math.exp(progress * LOG_RATIO);
  },
  /** Pasul la o valoare: 5 lei sub 200, 10 sub 1.000, apoi 50. */
  step(value: number): number {
    'worklet';
    if (value < 200) return 5;
    if (value < 1000) return 10;
    return 50;
  },
  snap(value: number): number {
    'worklet';
    const step = value < 200 ? 5 : value < 1000 ? 10 : 50;
    return Math.min(BUDGET_MAX, Math.max(BUDGET_MIN, Math.round(value / step) * step));
  },
};

/** Media costului pe porție din rețetele cunoscute (cele cu preț calculat). */
function averageCostPerServing(costs: (number | null)[]): number | null {
  const known = costs.filter((c): c is number => c != null);
  if (known.length === 0) return null;
  return known.reduce((sum, c) => sum + c, 0) / known.length;
}

/**
 * Cât ar costa planul descris până aici: porții pe săptămână × costul mediu al unei porții.
 * null cât nu avem prețuri. Folosește aceeași cerere ca tabul Plan, deja în cache de la lansare.
 */
export function useBudgetEstimate(plan: SetupPlan) {
  const { data: recipes } = useRecipes();
  const perServing = recipes ? averageCostPerServing(recipes.map((r) => r.cost_per_serving_ron)) : null;
  const servings = weeklyServingsOf(plan);
  const estimate = perServing == null ? null : Math.round((perServing * servings) / 5) * 5;
  return { estimate, perServing, servings };
}
