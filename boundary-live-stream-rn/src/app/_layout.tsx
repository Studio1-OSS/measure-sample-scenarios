import { Stack, usePathname } from 'expo-router';
import { StatusBar } from 'expo-status-bar';
import { useEffect } from 'react';
import { colors } from '../components/theme';
import { initMeasure, trackScreenView } from '../telemetry/measure';

initMeasure();

function screenName(path: string) {
  if (path.startsWith('/watch')) return 'Watch';
  if (path === '/schedule') return 'Schedule';
  if (path === '/account') return 'Account';
  return 'Home';
}

export default function RootLayout() {
  const pathname = usePathname();
  useEffect(() => {
    trackScreenView(screenName(pathname));
  }, [pathname]);

  return (
    <>
      <StatusBar style="light" />
      <Stack
        screenOptions={{
          headerStyle: { backgroundColor: colors.bg },
          headerTintColor: colors.text,
          contentStyle: { backgroundColor: colors.bg },
        }}
      >
        <Stack.Screen name="(tabs)" options={{ headerShown: false }} />
        <Stack.Screen name="watch/[id]" options={{ title: 'Live' }} />
      </Stack>
    </>
  );
}
