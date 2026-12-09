import { Stack } from 'expo-router';
import { StyleSheet, View } from 'react-native';

import { SetupHeader } from '@/components/setup/SetupHeader';
import { colors } from '@/lib/theme';

/** Fluxul „Configurează planul”: antetul cu progresul stă fix, pașii intră cu tranziția nativă. */
export default function SetupLayout() {
  return (
    <View style={styles.root}>
      <SetupHeader />
      <Stack
        screenOptions={{
          headerShown: false,
          contentStyle: { backgroundColor: colors.background },
        }}
      />
    </View>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1, backgroundColor: colors.background },
});
