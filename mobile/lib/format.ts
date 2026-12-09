import type { Unit } from './types';

/** 12.5 -> "12,50 lei" (fără Intl, ca să arate la fel pe orice motor JS). */
export function formatLei(value: number | null | undefined): string {
  if (value == null) return '—';
  return `${value.toFixed(2).replace('.', ',')} lei`;
}

/** 1 -> "1 porție", 14 -> "14 porții". */
export function formatPortions(count: number): string {
  return `${count} ${count === 1 ? 'porție' : 'porții'}`;
}

/** 1 -> "1 rețetă", 7 -> "7 rețete". */
export function formatDinners(count: number): string {
  return `${count} ${count === 1 ? 'rețetă' : 'rețete'}`;
}

export function formatMinutes(minutes: number | null | undefined): string | null {
  if (minutes == null) return null;
  if (minutes < 60) return `${minutes} min`;
  const h = Math.floor(minutes / 60);
  const m = minutes % 60;
  return m ? `${h} h ${m} min` : `${h} h`;
}

/** 673 -> "673 kcal". */
export function formatKcal(value: number): string {
  return `${Math.round(value)} kcal`;
}

/** 39.4 -> "39 g", 2.8 -> "2,8 g" (zecimala doar sub 10 g, unde contează). */
export function formatGrams(value: number): string {
  const n = value < 10 ? Number(value.toFixed(1)) : Math.round(value);
  return `${String(n).replace('.', ',')} g`;
}

export function formatQuantity(value: number | null, unit: Unit): string {
  if (value == null) return '';
  if (unit === 'buc') {
    const n = Number.isInteger(value) ? value : Number(value.toFixed(1));
    return `${String(n).replace('.', ',')} buc`;
  }
  const big = unit === 'g' ? 'kg' : 'l';
  if (value >= 1000) return `${String(Number((value / 1000).toFixed(2))).replace('.', ',')} ${big}`;
  return `${Math.round(value)} ${unit}`;
}

/** 1 -> "persoană", 3 -> "persoane" (fără număr; până la 19, apoi ar fi „de persoane”). */
export function peopleUnit(count: number): string {
  return count === 1 ? 'persoană' : 'persoane';
}

/** 1 -> "masă", 3 -> "mese". */
export function mealsUnit(count: number): string {
  return count === 1 ? 'masă' : 'mese';
}

/** 1 -> "porție", 3 -> "porții" (fără număr, pentru Stepper). */
export function portionsUnit(count: number): string {
  return count === 1 ? 'porție' : 'porții';
}

/** 1 -> "rețetă", 3 -> "rețete". */
export function recipesUnit(count: number): string {
  return count === 1 ? 'rețetă' : 'rețete';
}

/** 1500 -> "1.500 lei" (lei întregi, cu punct la mii, ca în română). */
export function formatBudget(value: number): string {
  return `${String(Math.round(value)).replace(/\B(?=(\d{3})+(?!\d))/g, '.')} lei`;
}

export const WEEKDAYS = ['Luni', 'Marți', 'Miercuri', 'Joi', 'Vineri', 'Sâmbătă', 'Duminică'];
