import Ionicons from '@expo/vector-icons/Ionicons';
import { StyleSheet, Text, View } from 'react-native';

import type { BudgetTooLow } from '@/lib/api';
import { formatBudget, formatPortions, mealsUnit, peopleUnit, recipesUnit } from '@/lib/format';
import { servingsPerRecipeOf, useSetupPlan } from '@/lib/setup/SetupPlanProvider';
import { colors, radius, space } from '@/lib/theme';

import { PressableScale } from './PressableScale';

type Props = {
  /** Bugetul minim, în lei întregi (rotunjit în sus). */
  minimum: number;
  /** Câte rețete are planul la bugetul minim (cele mai ieftine). */
  recipes: number;
};

/**
 * Bugetul minim pentru cerințele utilizatorului (persoane × mese dintr-o rețetă, câte rețete), cu un
 * buton care îl alege. Apare când bugetul ales e sub el: nicio combinație de rețete nu încape.
 */
export function MinimumBudgetNotice({ minimum, recipes }: Props) {
  const { plan, update } = useSetupPlan();
  const portions = servingsPerRecipeOf(plan);

  return (
    <View style={styles.notice} accessibilityLiveRegion="polite">
      <View style={styles.row}>
        <Ionicons name="wallet-outline" size={18} color={colors.danger} aria-hidden />
        <Text style={styles.title} role="heading">
          Bugetul minim: {formatBudget(minimum)} pe săptămână
        </Text>
      </View>
      <Text style={styles.body}>
        Pentru {plan.people} {peopleUnit(plan.people)}, cu {plan.mealsPerRecipe} {mealsUnit(plan.mealsPerRecipe)}{' '}
        din fiecare rețetă: atât costă cele mai ieftine {recipes} {recipesUnit(recipes)}, la{' '}
        {formatPortions(portions)} fiecare. Sub el nu încape nicio rețetă în plan.
      </Text>
      <PressableScale
        onPress={() => update({ weeklyBudget: minimum })}
        style={styles.button}
        role="button"
        aria-label={`Folosește bugetul minim, ${formatBudget(minimum)}`}
      >
        <Text style={styles.buttonText}>Folosește bugetul minim</Text>
      </PressableScale>
    </View>
  );
}

/** Ecranul Plan / Cumpărături când API-ul răspunde că bugetul ales e sub minim. */
export function BudgetTooLowState({ detail }: { detail: BudgetTooLow }) {
  return (
    <View style={styles.center}>
      <Text style={styles.screenTitle}>Bugetul nu ajunge</Text>
      <Text style={styles.screenDetail}>Cu {formatBudget(detail.budget_ron)} pe săptămână nu încape nicio rețetă.</Text>
      <MinimumBudgetNotice minimum={Math.ceil(detail.min_budget_ron)} recipes={detail.recipes} />
    </View>
  );
}

const styles = StyleSheet.create({
  notice: {
    gap: space.sm,
    padding: space.lg,
    borderRadius: radius.md,
    backgroundColor: colors.surface,
    borderWidth: 1,
    borderColor: colors.line,
    alignSelf: 'stretch',
  },
  row: { flexDirection: 'row', alignItems: 'center', gap: space.sm },
  title: { flex: 1, fontSize: 16, fontWeight: '600', color: colors.ink },
  body: { fontSize: 14, lineHeight: 20, color: colors.muted },
  button: {
    alignSelf: 'flex-start',
    marginTop: space.xs,
    paddingHorizontal: space.lg,
    paddingVertical: space.sm,
    borderRadius: 999,
    backgroundColor: colors.ink,
  },
  buttonText: { color: colors.surface, fontSize: 14, fontWeight: '600' },
  center: { flex: 1, justifyContent: 'center', padding: space.xl, gap: space.md },
  screenTitle: { fontSize: 22, fontWeight: '700', color: colors.ink, textAlign: 'center' },
  screenDetail: { fontSize: 15, lineHeight: 21, color: colors.muted, textAlign: 'center' },
});
