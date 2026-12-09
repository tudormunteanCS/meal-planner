import { useState } from 'react';
import { Pressable, RefreshControl, SectionList, StyleSheet, Text, View } from 'react-native';
import { useSafeAreaInsets } from 'react-native-safe-area-context';

import { BudgetTooLowState } from '@/components/MinimumBudget';
import { ErrorState } from '@/components/ScreenState';
import { budgetTooLowOf } from '@/lib/api';
import { formatLei, formatQuantity } from '@/lib/format';
import { useShoppingList } from '@/lib/queries';
import { colors, space } from '@/lib/theme';
import type { NeededItem, ShoppingItem } from '@/lib/types';

type Row = { kind: 'buy'; item: ShoppingItem } | { kind: 'pantry'; item: NeededItem };

export default function ShoppingListScreen() {
  const insets = useSafeAreaInsets();
  const { data, isPending, isError, error, refetch, isRefetching } = useShoppingList();
  const [checked, setChecked] = useState<Set<string>>(new Set());

  if (isError && !data) {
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

  const toggle = (slug: string) =>
    setChecked((prev) => {
      const next = new Set(prev);
      if (next.has(slug)) next.delete(slug);
      else next.add(slug);
      return next;
    });

  const sections = data
    ? [
        ...data.groups.map((g) => ({
          title: g.category,
          data: g.items.map((item): Row => ({ kind: 'buy', item })),
        })),
        ...(data.pantry.length
          ? [{ title: 'Verifică în cămară', data: data.pantry.map((item): Row => ({ kind: 'pantry', item })) }]
          : []),
      ]
    : [];

  const itemCount = data?.groups.reduce((n, g) => n + g.items.length, 0) ?? 0;

  return (
    <SectionList
      style={styles.screen}
      contentContainerStyle={[styles.content, { paddingTop: insets.top + space.xl }]}
      sections={sections}
      keyExtractor={(row) => `${row.kind}:${row.item.ingredient_slug}`}
      stickySectionHeadersEnabled={false}
      initialNumToRender={40}
      refreshControl={<RefreshControl refreshing={isRefetching} onRefresh={() => void refetch()} tintColor={colors.faint} />}
      ListHeaderComponent={
        <View style={styles.header}>
          <Text style={styles.title} accessibilityRole="header">
            Cumpărături
          </Text>
          <Text style={styles.subtitle}>
            {isPending ? 'Se încarcă…' : `${checked.size} din ${itemCount} produse  ·  ${formatLei(data?.total_cost_ron)}`}
          </Text>
        </View>
      }
      renderSectionHeader={({ section }) => <Text style={styles.section}>{section.title}</Text>}
      renderItem={({ item: row }) => {
        if (row.kind === 'pantry') {
          return (
            <View style={styles.row}>
              <Text style={[styles.name, styles.pantry]}>{row.item.name}</Text>
              <Text style={styles.cost}>{formatQuantity(row.item.needed_quantity, row.item.unit)}</Text>
            </View>
          );
        }
        const { item } = row;
        const done = checked.has(item.ingredient_slug);
        const amount = item.packs ? `${item.packs} × ${item.size ?? ''}`.trim() : formatQuantity(item.needed_quantity, item.unit);
        // Bifarea se face des, deci e instantanee: fără animație.
        return (
          <Pressable
            onPress={() => toggle(item.ingredient_slug)}
            style={styles.row}
            accessibilityRole="checkbox"
            accessibilityState={{ checked: done }}
            accessibilityLabel={`${item.name}, ${amount}, ${formatLei(item.cost_ron)}`}
          >
            <View style={[styles.box, done && styles.boxDone]}>{done ? <Text style={styles.tick}>✓</Text> : null}</View>
            <View style={[styles.body, done && styles.done]}>
              <Text style={[styles.name, done && styles.strike]}>{item.name}</Text>
              <Text style={styles.product} numberOfLines={1}>
                {amount}  ·  {item.product_name}
              </Text>
            </View>
            <Text style={[styles.cost, done && styles.done]}>{formatLei(item.cost_ron)}</Text>
          </Pressable>
        );
      }}
    />
  );
}

const styles = StyleSheet.create({
  screen: { flex: 1, backgroundColor: colors.background },
  content: { paddingHorizontal: space.lg + space.xs, paddingBottom: space.xxl },
  header: { gap: space.xs, marginBottom: space.md },
  title: { fontSize: 34, fontWeight: '700', letterSpacing: -0.6, color: colors.ink },
  subtitle: { fontSize: 15, color: colors.muted, fontVariant: ['tabular-nums'] },
  section: {
    fontSize: 12,
    fontWeight: '600',
    letterSpacing: 0.8,
    textTransform: 'uppercase',
    color: colors.faint,
    marginTop: space.xl,
    marginBottom: space.xs,
  },
  row: {
    flexDirection: 'row',
    alignItems: 'center',
    gap: space.md,
    paddingVertical: space.md,
    borderBottomWidth: StyleSheet.hairlineWidth,
    borderBottomColor: colors.line,
  },
  box: {
    width: 22,
    height: 22,
    borderRadius: 11,
    borderWidth: 1.5,
    borderColor: colors.faint,
    alignItems: 'center',
    justifyContent: 'center',
  },
  boxDone: { backgroundColor: colors.ink, borderColor: colors.ink },
  tick: { color: colors.surface, fontSize: 13, fontWeight: '700' },
  body: { flex: 1, gap: 2 },
  name: { fontSize: 16, color: colors.ink },
  pantry: { flex: 1, color: colors.muted },
  product: { fontSize: 13, color: colors.muted },
  cost: { fontSize: 15, color: colors.muted, fontVariant: ['tabular-nums'] },
  done: { opacity: 0.4 },
  strike: { textDecorationLine: 'line-through' },
});
