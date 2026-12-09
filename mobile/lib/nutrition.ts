import type { Nutrition } from './types';

export type Macro = {
  key: 'protein_g' | 'carbs_g' | 'fat_g';
  label: string;
  kcalPerGram: number;
  color: string;
};

// Factorii Atwater: 4 kcal/g pentru proteine și carbohidrați, 9 pentru grăsimi.
export const MACROS: Macro[] = [
  { key: 'protein_g', label: 'Proteine', kcalPerGram: 4, color: '#3F6212' },
  { key: 'carbs_g', label: 'Carbohidrați', kcalPerGram: 4, color: '#B45309' },
  { key: 'fat_g', label: 'Grăsimi', kcalPerGram: 9, color: '#A8A29E' },
];

// Fibrele sunt deja în carbohidrați: au culoare proprie, dar nu intră în bara de energie.
export const FIBER_COLOR = '#0F766E';

/** Partea din energie (0–1) a fiecărui macronutrient, raportat la suma lor (nu la kcal, care e rotunjit). */
export function energyShares(n: Nutrition): Record<Macro['key'], number> {
  const kcal = MACROS.map((m) => n[m.key] * m.kcalPerGram);
  const total = kcal.reduce((a, b) => a + b, 0) || 1;
  return {
    protein_g: kcal[0] / total,
    carbs_g: kcal[1] / total,
    fat_g: kcal[2] / total,
  };
}
