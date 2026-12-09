import { Image } from 'expo-image';
import { Stack, useLocalSearchParams, useRouter } from 'expo-router';
import { Pressable, ScrollView, StyleSheet, Text, View } from 'react-native';

import { NutritionSummary } from '@/components/NutritionSummary';
import { QuestionCard } from '@/components/setup/QuestionCard';
import { Stepper } from '@/components/Stepper';
import { MAX_SERVINGS_PER_RECIPE } from '@/lib/filters';
import {
  formatLei,
  formatMinutes,
  formatPortions,
  formatQuantity,
  mealsUnit,
  peopleUnit,
  portionsUnit,
} from '@/lib/format';
import { useRecipe } from '@/lib/queries';
import { servingsPerRecipeOf, useSetupPlan } from '@/lib/setup/SetupPlanProvider';
import { colors, radius, space } from '@/lib/theme';

export default function RecipeScreen() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  const router = useRouter();
  const { data: recipe } = useRecipe(slug);
  const { plan, setRecipeServings } = useSetupPlan();
  const planServings = servingsPerRecipeOf(plan);

  if (!recipe) {
    return <View style={styles.screen} />;
  }

  const meta = [
    formatMinutes(recipe.total_minutes),
    formatPortions(recipe.servings),
    `${formatLei(recipe.cost_per_serving_ron)} / porție`,
  ]
    .filter(Boolean)
    .join('  ·  ');

  // Contorul schimbă doar rețeta asta: cantitățile, costul, nutriția pe rețetă, totalurile din Plan și
  // lista de cumpărături se recalculează din plan.recipeServings (vezi lib/servings.ts).
  const custom = recipe.servings !== planServings;
  const servingsHint = custom
    ? `Planul are ${formatPortions(planServings)} din fiecare rețetă.`
    : `Ca în plan: ${plan.people} ${peopleUnit(plan.people)} × ${plan.mealsPerRecipe} ${mealsUnit(plan.mealsPerRecipe)}.`;

  return (
    <>
      <Stack.Screen options={{ title: '' }} />
      <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
        <Image
          source={recipe.image_url ? { uri: recipe.image_url } : null}
          style={styles.image}
          contentFit="cover"
          transition={{ duration: 200, effect: 'cross-dissolve', timing: 'ease-out' }}
          accessible={false}
        />

        <View style={styles.block}>
          <Text style={styles.title} accessibilityRole="header">
            {recipe.name}
          </Text>
          <Text style={styles.meta}>{meta}</Text>
          {recipe.description ? <Text style={styles.description}>{recipe.description}</Text> : null}
        </View>

        <QuestionCard question="Câte porții gătești?" hint={servingsHint}>
          <Stepper
            value={recipe.servings}
            onChange={(servings) => setRecipeServings(recipe.slug, servings)}
            max={MAX_SERVINGS_PER_RECIPE}
            unit={portionsUnit}
            accessibilityLabel={`Porții din ${recipe.name}`}
          />
          {custom ? (
            <Pressable
              onPress={() => setRecipeServings(recipe.slug, null)}
              role="button"
              aria-label={`Revino la porțiile planului, ${formatPortions(planServings)}`}
              hitSlop={8}
              style={styles.reset}
            >
              <Text style={styles.resetText}>Revino la {formatPortions(planServings)}</Text>
            </Pressable>
          ) : null}
        </QuestionCard>

        {recipe.nutrition ? (
          <View style={styles.block}>
            <Text style={styles.section}>Nutriție estimată / porție</Text>
            <NutritionSummary
              nutrition={recipe.nutrition}
              onPress={() => router.push({ pathname: '/nutrition/[slug]', params: { slug: recipe.slug } })}
            />
          </View>
        ) : null}

        <View style={styles.block}>
          <Text style={styles.section}>Ingrediente</Text>
          {recipe.ingredients.map((ing) => (
            <View key={ing.position} style={styles.row}>
              <Text style={styles.ingredient}>
                {ing.name}
                {ing.preparation ? <Text style={styles.soft}>, {ing.preparation}</Text> : null}
                {ing.is_optional ? <Text style={styles.soft}> (opțional)</Text> : null}
              </Text>
              {/* Cantitățile vin scalate la porțiile planului (filtrul `servings`), ex. 333,33 g → „333 g”. */}
              <Text style={styles.amount}>{ing.display_text ?? formatQuantity(ing.quantity, ing.unit)}</Text>
            </View>
          ))}
        </View>

        <View style={styles.block}>
          <Text style={styles.section}>Preparare</Text>
          {recipe.steps.map((step, i) => (
            <View key={i} style={styles.step}>
              <Text style={styles.stepNumber}>{i + 1}</Text>
              <Text style={styles.stepText}>{step}</Text>
            </View>
          ))}
        </View>

        <Text style={styles.footnote}>
          Cost estimat la Lidl: {formatLei(recipe.estimated_cost_ron)} pentru {formatPortions(recipe.servings)}
          {recipe.cost_complete ? '' : ' (incomplet)'}.
        </Text>
      </ScrollView>
    </>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: space.lg, paddingBottom: space.xxl * 2, gap: space.xl },
  image: { width: '100%', aspectRatio: 4 / 3, borderRadius: radius.lg, backgroundColor: colors.placeholder },
  block: { gap: space.sm, paddingHorizontal: space.xs },
  title: { fontSize: 28, lineHeight: 33, fontWeight: '700', letterSpacing: -0.5, color: colors.ink },
  meta: { fontSize: 15, color: colors.muted, fontVariant: ['tabular-nums'] },
  description: { fontSize: 16, lineHeight: 23, color: colors.ink, marginTop: space.xs },
  section: {
    fontSize: 12,
    fontWeight: '600',
    letterSpacing: 0.8,
    textTransform: 'uppercase',
    color: colors.faint,
    marginBottom: space.xs,
  },
  row: {
    flexDirection: 'row',
    justifyContent: 'space-between',
    gap: space.lg,
    paddingVertical: space.sm,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: colors.line,
  },
  ingredient: { flex: 1, fontSize: 16, color: colors.ink },
  soft: { color: colors.muted },
  amount: { fontSize: 16, color: colors.muted, fontVariant: ['tabular-nums'] },
  step: { flexDirection: 'row', gap: space.md, paddingVertical: space.xs },
  stepNumber: { width: 18, fontSize: 16, lineHeight: 23, fontWeight: '600', color: colors.faint },
  stepText: { flex: 1, fontSize: 16, lineHeight: 23, color: colors.ink },
  footnote: { fontSize: 13, color: colors.faint, paddingHorizontal: space.xs },
  reset: { alignSelf: 'center', marginTop: -space.xs },
  resetText: { fontSize: 15, fontWeight: '600', color: colors.accent },
});
