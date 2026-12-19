import type { ExpoConfig } from 'expo/config';

// Measure credentials come from the environment, so they never land in git.
// Put them in .env.local (see .env.example) or export them in your shell.
const env = process.env;
const measure = {
  androidApiKey: env.MEASURE_ANDROID_API_KEY,
  androidApiUrl: env.MEASURE_ANDROID_API_URL,
  iosApiKey: env.MEASURE_IOS_API_KEY,
  iosApiUrl: env.MEASURE_IOS_API_URL,
};

const config: ExpoConfig = {
  name: 'Boundary',
  slug: 'boundary-live',
  scheme: 'boundary',
  version: '1.0.0',
  runtimeVersion: { policy: 'appVersion' },
  orientation: 'portrait',
  icon: './assets/icon.png',
  userInterfaceStyle: 'dark',
  ios: {
    bundleIdentifier: 'dev.boundarydemo.live',
    supportsTablet: false,
    // The demo server is plain http on your Mac.
    infoPlist: { NSAppTransportSecurity: { NSAllowsLocalNetworking: true } },
  },
  android: {
    package: 'dev.boundarydemo.live',
    adaptiveIcon: {
      backgroundColor: '#0b1020',
      foregroundImage: './assets/android-icon-foreground.png',
      backgroundImage: './assets/android-icon-background.png',
      monochromeImage: './assets/android-icon-monochrome.png',
    },
  },
  web: { favicon: './assets/favicon.png' },
  updates: env.EAS_UPDATE_URL ? { url: env.EAS_UPDATE_URL } : undefined,
  plugins: [
    'expo-router',
    'expo-video',
    'expo-updates',
    // The demo server is plain http on your computer.
    ['expo-build-properties', { android: { usesCleartextTraffic: true } }],
    ['@measuresh/react-native', measure],
  ],
  experiments: { typedRoutes: false },
};

export default config;
