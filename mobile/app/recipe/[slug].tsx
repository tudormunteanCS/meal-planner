import { Image } from 'expo-image';
import { Stack, useLocalSearchParams, useRouter } from 'expo-router';
import { ScrollView, StyleSheet, Text, View } from 'react-native';

import { NutritionSummary } from '@/components/NutritionSummary';
import { formatLei, formatMinutes } from '@/lib/format';
import { useRecipe } from '@/lib/queries';
import { colors, radius, space } from '@/lib/theme';

export default function RecipeScreen() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  const router = useRouter();
  const { data: recipe } = useRecipe(slug);

  if (!recipe) {
    return <View style={styles.screen} />;
  }

  const meta = [
    formatMinutes(recipe.total_minutes),
    `${recipe.servings} porții`,
    `${formatLei(recipe.cost_per_serving_ron)} / porție`,
  ]
    .filter(Boolean)
    .join('  ·  ');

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
              <Text style={styles.amount}>{ing.display_text ?? `${ing.quantity} ${ing.unit}`}</Text>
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
          Cost estimat la Lidl: {formatLei(recipe.estimated_cost_ron)} pentru {recipe.servings} porții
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
});
