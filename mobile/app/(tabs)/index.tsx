import { useRouter } from 'expo-router';
import { RefreshControl, ScrollView, StyleSheet, Text, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { FadeIn } from '@/components/FadeIn';
import { RecipeCard } from '@/components/RecipeCard';
import { CardSkeleton, ErrorState } from '@/components/ScreenState';
import { formatDinners, formatLei, formatPortions } from '@/lib/format';
import { useRecipes } from '@/lib/queries';
import { colors, space } from '@/lib/theme';

export default function PlanScreen() {
  const insets = useSafeAreaInsets();
  const router = useRouter();
  const { data: recipes, isPending, isError, error, refetch, isRefetching } = useRecipes();

  if (isError && !recipes) {
    return (
      <View style={[styles.screen, { paddingTop: insets.top }]}>
        <ErrorState error={error} onRetry={() => refetch()} />
      </View>
    );
  }

  const list = recipes ?? [];
  const totalCost = list.reduce((sum, r) => sum + (r.estimated_cost_ron ?? 0), 0);
  const totalPortions = list.reduce((sum, r) => sum + r.servings, 0);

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
      </View>

      {isPending
        ? [0, 1].map((i) => <CardSkeleton key={i} />)
        : list.map((recipe, index) => (
            <FadeIn key={recipe.slug} index={index}>
              <RecipeCard
                recipe={recipe}
                onPress={() => router.push({ pathname: '/recipe/[slug]', params: { slug: recipe.slug } })}
              />
            </FadeIn>
          ))}
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { paddingHorizontal: space.lg, paddingBottom: space.xxl, gap: space.xxl },
  header: { gap: space.xs, paddingHorizontal: space.xs },
  title: { fontSize: 34, fontWeight: '700', letterSpacing: -0.6, color: colors.ink },
  subtitle: { fontSize: 15, color: colors.muted, fontVariant: ['tabular-nums'] },
});
