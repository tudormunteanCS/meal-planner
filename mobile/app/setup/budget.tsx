import { StyleSheet, Text, View } from 'react-native';

import { MinimumBudgetNotice } from '@/components/MinimumBudget';
import { QuestionCard } from '@/components/setup/QuestionCard';
import { SetupStep } from '@/components/setup/SetupStep';
import { Slider } from '@/components/Slider';
import { formatBudget, formatLei, formatPortions } from '@/lib/format';
import { BUDGET_FALLBACK, BUDGET_MAX, BUDGET_MIN, budgetScale, useBudgetEstimate } from '@/lib/setup/budget';
import { useSetupPlan } from '@/lib/setup/SetupPlanProvider';
import { colors, space } from '@/lib/theme';

/** Ce înseamnă bugetul ales față de estimare: textul se schimbă odată cu valoarea. */
function verdict(budget: number, estimate: number | null, tooLow: boolean): string {
  if (tooLow) return 'Sub bugetul minim: nicio combinație de rețete nu încape.';
  if (estimate == null) return 'Alegem rețetele astfel încât lista de cumpărături să încapă în buget.';
  if (budget < estimate * 0.95) return 'Sub estimare: îți propunem rețete mai ieftine.';
  if (budget > estimate * 1.05) return 'Peste estimare: ai loc și de rețete mai scumpe.';
  return 'Cam cât costă planul tău.';
}

export default function BudgetStep() {
  const { plan, update } = useSetupPlan();
  const { estimate, perServing, servings, minimum, minimumRecipes } = useBudgetEstimate(plan);

  // Până o atinge utilizatorul, bugetul urmează estimarea (sau o valoare de rezervă, fără prețuri).
  const budget = plan.weeklyBudget ?? budgetScale.snap(estimate ?? BUDGET_FALLBACK);
  // Doar un buget ales ajunge la API (filtrul `budget`). Sub minim planul n-ar avea nicio rețetă,
  // deci arătăm minimul și nu lăsăm planul să fie creat așa.
  const tooLow = plan.weeklyBudget != null && minimum != null && plan.weeklyBudget < minimum;

  return (
    <SetupStep
      step="budget"
      title="Cât vrei să cheltui pe săptămână?"
      subtitle="Pentru mâncarea din plan, la prețurile magazinului ales."
      canContinue={!tooLow}
      blockedLabel={minimum == null ? undefined : `Bugetul minim e ${formatBudget(minimum)}`}
    >
      <QuestionCard question="Buget săptămânal" hint={verdict(budget, estimate, tooLow)}>
        <View style={styles.value} aria-hidden>
          <Text style={styles.amount}>{formatBudget(budget)}</Text>
          <Text style={styles.unit}>pe săptămână</Text>
        </View>

        <Slider
          value={budget}
          onChange={(weeklyBudget) => update({ weeklyBudget })}
          min={BUDGET_MIN}
          max={BUDGET_MAX}
          scale={budgetScale}
          marker={
            tooLow && minimum != null
              ? { value: minimum, label: `minim ${formatBudget(minimum)}` }
              : estimate == null
                ? null
                : { value: estimate, label: `estimat ${formatBudget(estimate)}` }
          }
          formatValue={formatBudget}
          accessibilityLabel="Buget săptămânal"
        />

        {estimate != null && perServing != null ? (
          <Text style={styles.basis}>
            Estimarea: {formatPortions(servings)} × ~{formatLei(perServing)} pe porție.
          </Text>
        ) : null}
      </QuestionCard>

      {tooLow && minimum != null ? <MinimumBudgetNotice minimum={minimum} recipes={minimumRecipes} /> : null}
    </SetupStep>
  );
}

const styles = StyleSheet.create({
  value: { alignItems: 'center', gap: 2 },
  amount: {
    fontSize: 44,
    lineHeight: 52,
    fontWeight: '700',
    letterSpacing: -1,
    color: colors.ink,
    fontVariant: ['tabular-nums'],
  },
  unit: { fontSize: 14, color: colors.muted },
  basis: { fontSize: 13, lineHeight: 18, color: colors.muted, marginTop: -space.xs },
});
