import { Stack, useLocalSearchParams } from 'expo-router';
import { ScrollView, StyleSheet, Text, View } from 'react-native';

import { formatGrams, formatKcal, formatPortions } from '@/lib/format';
import { FIBER_COLOR, MACROS, energyShares } from '@/lib/nutrition';
import { useRecipe } from '@/lib/queries';
import { colors, space } from '@/lib/theme';

/** Valorile nutriționale estimate ale unei rețete: pe porție, cu împărțirea energiei pe macronutrienți. */
export default function NutritionScreen() {
  const { slug } = useLocalSearchParams<{ slug: string }>();
  const { data: recipe } = useRecipe(slug);

  if (!recipe) {
    return <View style={styles.screen} />;
  }

  const n = recipe.nutrition;
  if (!n) {
    return (
      <View style={[styles.screen, styles.content]}>
        <Stack.Screen options={{ title: 'Nutriție' }} />
        <Text style={styles.note}>Rețeta nu are încă valori nutriționale estimate.</Text>
      </View>
    );
  }

  const shares = energyShares(n);

  return (
    <>
      <Stack.Screen options={{ title: 'Nutriție' }} />
      <ScrollView style={styles.screen} contentContainerStyle={styles.content}>
        <View style={styles.block}>
          <Text style={styles.recipe} numberOfLines={2}>
            {recipe.name}
          </Text>
          <Text style={styles.kcal} accessibilityLabel={`${Math.round(n.kcal)} kilocalorii pe porție`}>
            {Math.round(n.kcal)}
            <Text style={styles.kcalUnit}> kcal / porție</Text>
          </Text>
        </View>

        <View
          style={styles.bar}
          accessible
          accessibilityLabel={MACROS.map((m) => `${m.label} ${Math.round(shares[m.key] * 100)}%`).join(', ')}
        >
          {MACROS.map((m) => (
            <View key={m.key} style={{ flex: shares[m.key], backgroundColor: m.color }} />
          ))}
        </View>

        <View>
          {MACROS.map((m) => (
            <View key={m.key} style={styles.row}>
              <View style={[styles.dot, { backgroundColor: m.color }]} />
              <Text style={styles.name}>{m.label}</Text>
              <Text style={styles.share}>{Math.round(shares[m.key] * 100)}%</Text>
              <Text style={styles.amount}>{formatGrams(n[m.key])}</Text>
            </View>
          ))}
          {n.fiber_g != null ? (
            <View style={styles.row}>
              <View style={[styles.dot, { backgroundColor: FIBER_COLOR }]} />
              <Text style={styles.name}>Fibre</Text>
              <Text style={styles.amount}>{formatGrams(n.fiber_g)}</Text>
            </View>
          ) : null}
          <View style={styles.row}>
            <View style={[styles.dot, { backgroundColor: colors.ink }]} />
            <Text style={styles.name}>Rețeta întreagă ({formatPortions(recipe.servings)})</Text>
            <Text style={styles.amount}>{formatKcal(n.kcal * recipe.servings)}</Text>
          </View>
        </View>

        <Text style={styles.note}>
          {n.source === 'manual'
            ? 'Valori introduse manual.'
            : 'Valori estimate din cantitățile ingredientelor (crude), fără ingredientele opționale.'}
          {n.complete ? '' : ' Unele ingrediente nu au date, așa că totalul e subestimat.'}
        </Text>
      </ScrollView>
    </>
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { padding: space.lg, paddingBottom: space.xxl * 2, gap: space.xl },
  block: { gap: space.xs, paddingHorizontal: space.xs },
  recipe: { fontSize: 15, color: colors.muted },
  kcal: {
    fontSize: 44,
    lineHeight: 50,
    fontWeight: '700',
    letterSpacing: -1,
    color: colors.ink,
    fontVariant: ['tabular-nums'],
  },
  kcalUnit: { fontSize: 17, fontWeight: '500', letterSpacing: 0, color: colors.muted },
  bar: { flexDirection: 'row', height: 8, borderRadius: 4, overflow: 'hidden', gap: 2 },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: space.md,
    paddingVertical: space.md,
    paddingHorizontal: space.xs,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: colors.line,
  },
  dot: { width: 8, height: 8, borderRadius: 4 },
  name: { flex: 1, fontSize: 16, color: colors.ink },
  share: { fontSize: 15, color: colors.faint, fontVariant: ['tabular-nums'] },
  amount: { minWidth: 64, textAlign: 'right', fontSize: 16, color: colors.ink, fontVariant: ['tabular-nums'] },
  note: { fontSize: 13, lineHeight: 18, color: colors.faint, paddingHorizontal: space.xs },
});
