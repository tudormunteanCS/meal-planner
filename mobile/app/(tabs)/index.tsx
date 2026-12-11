import { useRouter } from 'expo-router';
import { RefreshControl, ScrollView, StyleSheet, Text, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { FadeIn } from '@/components/FadeIn';
import { BudgetTooLowState } from '@/components/MinimumBudget';
import { RecipeCard } from '@/components/RecipeCard';
import { CardSkeleton, ErrorState } from '@/components/ScreenState';
import { budgetTooLowOf } from '@/lib/api';
import { formatBudget, formatDinners, formatLei, formatPortions } from '@/lib/format';
import { useRecipes } from '@/lib/queries';
import { useSetupPlan } from '@/lib/setup/SetupPlanProvider';
import { colors, space } from '@/lib/theme';

export default function PlanScreen() {
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const { data: recipes, isPending, isError, error, refetch, isRefetching } = useRecipes();
  const { plan } = useSetupPlan();

  if (isError && !recipes) {
    const budgetTooLow = budgetTooLowOf(error);
    return (
      <View style={[styles.screen, { paddingTop: insets.top }]}>
        {budgetTooLow ? (
          <BudgetTooLowState detail={budgetTooLow} />
        ) : (
          <ErrorState error={error} onRetry={() => refetch()} />
        )}
      </View>
    );
  }

  const list = recipes ?? [];
  const totalCost = list.reduce((sum, r) => sum + (r.estimated_cost_ron ?? 0), 0);
  const totalPortions = list.reduce((sum, r) => sum + r.servings, 0);
  // Rețetele au fost alese să încapă în buget la porțiile planului; porțiile adăugate pe o rețetă îl
  // pot depăși, iar asta trebuie să se vadă.
  const overBudget = plan.weeklyBudget != null && totalCost > plan.weeklyBudget ? totalCost - plan.weeklyBudget : 0;

  return (
    <ScrollView
      style={styles.screen}
      contentContainerStyle={[styles.content, { paddingTop: insets.top + space.xl }]}
      refreshControl={
        <RefreshControl refreshing={isRefetching} onRefresh={() => void refetch()} tintColor={colors.faint} />
      }
    >
      <View style={styles.header}>
        <Text style={styles.title} accessibilityRole="header">
          Săptămâna ta
        </Text>
        <Text style={styles.subtitle}>
          {recipes
            ? `${formatDinners(list.length)}  ·  ${formatPortions(totalPortions)}  ·  aprox. ${formatLei(totalCost)}`
            : ' '}
        </Text>
        {overBudget > 0 ? (
          <Text style={styles.overBudget} accessibilityLiveRegion="polite">
            Cu porțiile alese, planul depășește bugetul de {formatBudget(plan.weeklyBudget ?? 0)} cu{' '}
            {formatLei(overBudget)}.
          </Text>
        ) : null}
      </View>

      <View style={styles.list}>
        {isPending
          ? [0, 1, 2].map((i) => <CardSkeleton key={i} />)
          : list.map((recipe, index) => (
              <FadeIn key={recipe.slug} index={index}>
                <RecipeCard
                  recipe={recipe}
                  onPress={() => router.push({ pathname: '/recipe/[slug]', params: { slug: recipe.slug } })}
                />
              </FadeIn>
            ))}
      </View>
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { paddingHorizontal: space.lg, paddingBottom: space.xxl, gap: space.xxl },
  list: { gap: space.md },
  header: { gap: space.xs, paddingHorizontal: space.xs },
  title: { fontSize: 34, fontWeight: '700', letterSpacing: -0.6, color: colors.ink },
  subtitle: { fontSize: 15, color: colors.muted, fontVariant: ['tabular-nums'] },
  overBudget: { fontSize: 14, lineHeight: 20, color: colors.danger },
});
