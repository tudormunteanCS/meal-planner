import Ionicons from '@expo/vector-icons/Ionicons';
import { StyleSheet, Text, View } from 'react-native';

import { QuestionCard } from '@/components/setup/QuestionCard';
import { SetupStep } from '@/components/setup/SetupStep';
import { Stepper } from '@/components/Stepper';
import { formatPortions, mealsUnit, peopleUnit } from '@/lib/format';
import {
  MAX_MEALS_PER_RECIPE,
  MAX_PEOPLE,
  servingsPerRecipeOf,
  useSetupPlan,
} from '@/lib/setup/SetupPlanProvider';
import { colors, radius, space } from '@/lib/theme';

/** Explică numărul ales, nu doar întrebarea: textul se schimbă odată cu valoarea. */
function mealsHint(meals: number): string {
  if (meals === 1) return 'Gătești pentru fiecare masă.';
  return `Gătești o dată, mănânci de ${meals} ori.`;
}

export default function PortionsStep() {
  const { plan, update } = useSetupPlan();
  // Atâtea porții are fiecare rețetă din Plan (filtrul `servings`, vezi lib/filters.ts).
  const portions = servingsPerRecipeOf(plan);

  return (
    <SetupStep
      step="portions"
      title="Pentru câți gătești?"
      subtitle="Ajustăm cantitățile din rețete și din lista de cumpărături."
    >
      <View style={styles.questions}>
        <QuestionCard question="Câți oameni mănâncă de obicei?">
          <Stepper
            value={plan.people}
            onChange={(people) => update({ people })}
            max={MAX_PEOPLE}
            unit={peopleUnit}
            accessibilityLabel="Câți oameni mănâncă de obicei"
          />
        </QuestionCard>

        <QuestionCard question="Câte mese iei dintr-o rețetă?" hint={mealsHint(plan.mealsPerRecipe)}>
          <Stepper
            value={plan.mealsPerRecipe}
            onChange={(mealsPerRecipe) => update({ mealsPerRecipe })}
            max={MAX_MEALS_PER_RECIPE}
            unit={mealsUnit}
            accessibilityLabel="Câte mese iei dintr-o rețetă"
          />
        </QuestionCard>

        {/* Rezultatul celor două răspunsuri, ca să fie clar ce înseamnă pentru rețete. */}
        <View style={styles.summary} accessibilityLiveRegion="polite">
          <Ionicons name="restaurant-outline" size={18} color={colors.accent} />
          <Text style={styles.summaryText}>
            Gătim <Text style={styles.summaryStrong}>{formatPortions(portions)}</Text> din fiecare rețetă
          </Text>
        </View>
      </View>
    </SetupStep>
  );
}

const styles = StyleSheet.create({
  questions: { gap: space.md },
  summary: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: space.sm,
    paddingHorizontal: space.lg,
    paddingVertical: space.md,
    borderRadius: radius.md,
    borderCurve: 'continuous',
    backgroundColor: colors.accentSoft,
  },
  summaryText: { flex: 1, fontSize: 15, lineHeight: 20, color: colors.ink },
  summaryStrong: { fontWeight: '700', color: colors.accent, fontVariant: ['tabular-nums'] },
});
