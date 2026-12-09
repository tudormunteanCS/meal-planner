import { StyleSheet, View } from 'react-native';

import { QuestionCard } from '@/components/setup/QuestionCard';
import { SetupStep } from '@/components/setup/SetupStep';
import { WeekCoverage } from '@/components/setup/WeekCoverage';
import { Stepper } from '@/components/Stepper';
import { MAX_RECIPES_PER_PLAN } from '@/lib/filters';
import { recipesUnit } from '@/lib/format';
import { usePrefetchBudgetInfo } from '@/lib/queries';
import {
  MEALS_PER_DAY,
  mealsPerPersonOf,
  recipesPerWeekOf,
  suggestedRecipesPerWeek,
  useSetupPlan,
  weeklyServingsOf,
} from '@/lib/setup/SetupPlanProvider';
import { space } from '@/lib/theme';

export default function RecipesStep() {
  const { plan, update } = useSetupPlan();
  // Numărul ales aici e câte rețete arată Planul (filtrul `limit`): pregătim bugetul minim și estimat
  // pentru pasul următor.
  usePrefetchBudgetInfo();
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
            max={MAX_RECIPES_PER_PLAN}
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
