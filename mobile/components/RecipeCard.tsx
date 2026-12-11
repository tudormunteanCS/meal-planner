import Ionicons from '@expo/vector-icons/Ionicons';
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

/** Rând compact: poza pătrată în stânga, numele și detaliile la mijloc, prețul pe porție în dreapta. */
export function RecipeCard({ recipe, dayLabel, onPress }: Props) {
  const minutes = formatMinutes(recipe.total_minutes);
  // Porțiile pot diferi de la o rețetă la alta (contorul din pagina rețetei), deci le arătăm pe card.
  const portions = formatPortions(recipe.servings);
  const price = formatLei(recipe.cost_per_serving_ron);
  const meta = [minutes, portions, `${price} / porție`].filter(Boolean).join(', ');

  return (
    <PressableScale
      onPress={onPress}
      style={styles.card}
      scaleTo={0.98}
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
      <View style={styles.body}>
        {dayLabel ? <Text style={styles.day}>{dayLabel}</Text> : null}
        <Text style={styles.name} numberOfLines={2}>
          {recipe.name}
        </Text>
        <View style={styles.meta}>
          {minutes ? (
            <View style={styles.metaItem}>
              <Ionicons name="time-outline" size={14} color={colors.muted} />
              <Text style={styles.metaText}>{minutes}</Text>
            </View>
          ) : null}
          <View style={styles.metaItem}>
            <Ionicons name="people-outline" size={14} color={colors.muted} />
            <Text style={styles.metaText}>{portions}</Text>
          </View>
        </View>
      </View>
      <View style={styles.price}>
        <Text style={styles.priceValue}>{price}</Text>
        <Text style={styles.priceUnit}>/ porție</Text>
      </View>
    </PressableScale>
  );
}

const IMAGE_SIZE = 116;

const styles = StyleSheet.create({
  card: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: space.md,
    padding: space.md,
    borderRadius: radius.lg,
    borderWidth: StyleSheet.hairlineWidth,
    borderColor: colors.line,
    backgroundColor: colors.surface,
    boxShadow: '0 1px 3px rgba(28, 25, 23, 0.06)',
  },
  image: {
    width: IMAGE_SIZE,
    height: IMAGE_SIZE,
    borderRadius: radius.md,
    backgroundColor: colors.placeholder,
  },
  body: { flex: 1, gap: space.xs },
  day: {
    fontSize: 12,
    fontWeight: '600',
    letterSpacing: 0.8,
    textTransform: 'uppercase',
    color: colors.faint,
  },
  name: {
    fontSize: 17,
    lineHeight: 22,
    fontWeight: '600',
    letterSpacing: -0.2,
    color: colors.ink,
  },
  meta: {
    flexDirection: 'row',
    flexWrap: 'wrap',
    alignItems: 'center',
    columnGap: space.sm + 2,
    rowGap: 2,
  },
  metaItem: { flexDirection: 'row', alignItems: 'center', gap: 3 },
  metaText: {
    fontSize: 13,
    color: colors.muted,
    fontVariant: ['tabular-nums'],
  },
  price: { alignItems: 'flex-end' },
  priceValue: {
    fontSize: 17,
    fontWeight: '700',
    color: colors.accent,
    fontVariant: ['tabular-nums'],
  },
  priceUnit: { fontSize: 13, color: colors.muted },
});
