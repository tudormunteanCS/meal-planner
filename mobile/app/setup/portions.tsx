import Ionicons from '@expo/vector-icons/Ionicons';
import { StyleSheet, Text, View } from 'react-native';

import { QuestionCard } from '@/components/setup/QuestionCard';
import { SetupStep } from '@/components/setup/SetupStep';
import { Stepper } from '@/components/Stepper';
import { formatPortions, mealsUnit, peopleUnit } from '@/lib/format';
import { useSetupPlan } from '@/lib/setup/SetupPlanProvider';
import { colors, radius, space } from '@/lib/theme';

const MAX = 10;

/** Explică numărul ales, nu doar întrebarea: textul se schimbă odată cu valoarea. */
function mealsHint(meals: number): string {
  if (meals === 1) return 'Gătești pentru fiecare masă.';
  if (meals === 2) return 'Gătești o dată, mănânci și a doua zi.';
  return `Gătești o dată, mănânci ${meals} zile la rând.`;
}

export default function PortionsStep() {
  const { plan, update } = useSetupPlan();
  const portions = plan.people * plan.mealsPerRecipe;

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
            max={MAX}
            unit={peopleUnit}
            accessibilityLabel="Câți oameni mănâncă de obicei"
          />
        </QuestionCard>

        <QuestionCard question="Câte mese iei dintr-o rețetă?" hint={mealsHint(plan.mealsPerRecipe)}>
          <Stepper
            value={plan.mealsPerRecipe}
            onChange={(mealsPerRecipe) => update({ mealsPerRecipe })}
            max={MAX}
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
