import { Image } from 'expo-image';
import { StyleSheet, Text, View } from 'react-native';

import { formatLei, formatMinutes, formatPortions } from '@/lib/format';
import { colors, radius, space } from '@/lib/theme';
import type { Recipe } from '@/lib/types';

import { PressableScale } from './PressableScale';

type Props = {
  recipe: Recipe;
  dayLabel?: string;
  onPress: () => void;
};

export function RecipeCard({ recipe, dayLabel, onPress }: Props) {
  // Porțiile pot diferi de la o rețetă la alta (contorul din pagina rețetei), deci le arătăm pe card.
  const meta = [
    formatMinutes(recipe.total_minutes),
    formatPortions(recipe.servings),
    `${formatLei(recipe.cost_per_serving_ron)} / porție`,
  ]
    .filter(Boolean)
    .join('  ·  ');

  return (
    <PressableScale
      onPress={onPress}
      accessibilityRole="button"
      accessibilityLabel={[dayLabel, `${recipe.name}, ${meta}`].filter(Boolean).join(': ')}
      accessibilityHint="Deschide rețeta"
    >
      <Image
        source={recipe.image_url ? { uri: recipe.image_url } : null}
        style={styles.image}
        contentFit="cover"
        transition={{ duration: 200, effect: 'cross-dissolve', timing: 'ease-out' }}
        recyclingKey={recipe.slug}
        accessible={false}
      />
      <View style={styles.text}>
        {dayLabel ? <Text style={styles.day}>{dayLabel}</Text> : null}
        <Text style={styles.name} numberOfLines={2}>
          {recipe.name}
        </Text>
        <Text style={styles.meta}>{meta}</Text>
      </View>
    </PressableScale>
  );
}

const styles = StyleSheet.create({
  image: {
    width: '100%',
    aspectRatio: 4 / 3,
    borderRadius: radius.lg,
    backgroundColor: colors.placeholder,
  },
  text: {
    paddingTop: space.md,
    paddingHorizontal: space.xs,
    gap: 2,
  },
  day: {
    fontSize: 12,
    fontWeight: '600',
    letterSpacing: 0.8,
    textTransform: 'uppercase',
    color: colors.faint,
  },
  name: {
    fontSize: 19,
    lineHeight: 24,
    fontWeight: '600',
    letterSpacing: -0.2,
    color: colors.ink,
  },
  meta: {
    fontSize: 14,
    color: colors.muted,
    fontVariant: ['tabular-nums'],
  },
});
