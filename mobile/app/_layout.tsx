import { QueryClient, QueryClientProvider } from '@tanstack/react-query';
import { Stack } from 'expo-router';
import * as SplashScreen from 'expo-splash-screen';
import { StatusBar } from 'expo-status-bar';
import { useState } from 'react';
import { StyleSheet } from 'react-native';
import { GestureHandlerRootView } from 'react-native-gesture-handler';

import { LaunchScreen } from '@/components/LaunchScreen';
import { SetupPlanProvider, useSetupPlan } from '@/lib/setup/SetupPlanProvider';
import { FIRST_SETUP_STEP } from '@/lib/setup/steps';
import { colors } from '@/lib/theme';

// La nivel de modul, nu într-un hook: altfel splash-ul nativ se poate ascunde înainte de primul cadru.
// LaunchScreen îl ascunde când overlay-ul lui (identic vizual) e deja pe ecran.
void SplashScreen.preventAutoHideAsync();

export default function RootLayout() {
  // One QueryClient per app instance, kept stable across re-renders.
  const [queryClient] = useState(
    () =>
      new QueryClient({
        defaultOptions: {
          queries: { retry: 1, staleTime: 60_000 },
        },
      }),
  );

  return (
    // Gesture Handler cere rădăcina asta deasupra oricărui GestureDetector (ex. sliderul de buget).
    <GestureHandlerRootView style={styles.root}>
      <QueryClientProvider client={queryClient}>
        <SetupPlanProvider>
          <RootNavigator />
          {/* În provider: cererea de rețete depinde de magazinul ales (lib/queries.ts). */}
          <LaunchScreen />
        </SetupPlanProvider>
        <StatusBar style="auto" />
      </QueryClientProvider>
    </GestureHandlerRootView>
  );
}

const styles = StyleSheet.create({
  root: { flex: 1 },
});

function RootNavigator() {
  const { completed } = useSetupPlan();

  return (
    <Stack
      screenOptions={{
        headerShadowVisible: false,
        headerStyle: { backgroundColor: colors.background },
        headerTintColor: colors.ink,
        headerBackButtonDisplayMode: 'minimal',
        contentStyle: { backgroundColor: colors.background },
      }}
    >
      {/* Aplicația se deschide după configurarea planului; până atunci orice rută duce la primul pas. */}
      <Stack.Protected guard={completed} redirectTo={FIRST_SETUP_STEP}>
        {/* fade: intrarea în aplicație după ultimul pas nu e un pas înainte în ierarhie. */}
        <Stack.Screen name="(tabs)" options={{ headerShown: false, animation: 'fade' }} />
        <Stack.Screen name="recipe/[slug]" options={{ title: '' }} />
        <Stack.Screen name="nutrition/[slug]" options={{ title: 'Nutriție' }} />
      </Stack.Protected>
      <Stack.Screen name="setup" options={{ headerShown: false }} />
    </Stack>
  );
}
