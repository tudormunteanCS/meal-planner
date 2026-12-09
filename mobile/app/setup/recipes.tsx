import { StyleSheet, View } from 'react-native';

import { QuestionCard } from '@/components/setup/QuestionCard';
import { SetupStep } from '@/components/setup/SetupStep';
import { WeekCoverage } from '@/components/setup/WeekCoverage';
import { Stepper } from '@/components/Stepper';
import { recipesUnit } from '@/lib/format';
import {
  MEALS_PER_DAY,
  mealsPerPersonOf,
  recipesPerWeekOf,
  suggestedRecipesPerWeek,
  useSetupPlan,
  weeklyServingsOf,
} from '@/lib/setup/SetupPlanProvider';
import { space } from '@/lib/theme';

// Toată săptămâna la MEALS_PER_DAY mese pe zi, la o masă dintr-o rețetă: 7 × 2 = 14.
const MAX_RECIPES = 7 * MEALS_PER_DAY;

export default function RecipesStep() {
  const { plan, update } = useSetupPlan();
  const recipes = recipesPerWeekOf(plan);
  const suggested = suggestedRecipesPerWeek(plan);

  const hint =
    recipes === suggested
      ? `Cu ${plan.mealsPerRecipe === 1 ? 'o masă' : `${plan.mealsPerRecipe} mese`} dintr-o rețetă, atâtea acoperă toată săptămâna, la ${MEALS_PER_DAY} mese pe zi.`
      : 'Îți propunem exact atâtea rețete în plan.';

  return (
    <SetupStep
      step="recipes"
      title="Câte rețete vrei săptămâna asta?"
      subtitle="Din atâtea rețete îți facem planul și lista de cumpărături."
    >
      <View style={styles.content}>
        <QuestionCard question="Câte rețete vrei să gătești săptămâna asta?" hint={hint}>
          <Stepper
            value={recipes}
            onChange={(recipesPerWeek) => update({ recipesPerWeek })}
            max={MAX_RECIPES}
            unit={recipesUnit}
            accessibilityLabel="Câte rețete vrei să gătești săptămâna asta"
          />
        </QuestionCard>

        <WeekCoverage servings={weeklyServingsOf(plan)} mealsPerPerson={mealsPerPersonOf(plan)} />
      </View>
    </SetupStep>
  );
}

const styles = StyleSheet.create({
  content: { gap: space.md },
});
