import { Platform } from 'react-native';

/** Base URL of server/boundary_server.mjs. */
export const API_BASE =
  process.env.EXPO_PUBLIC_BOUNDARY_API ??
  (Platform.OS === 'android' ? 'http://10.0.2.2:8790' : 'http://localhost:8790');

/**
 * Identifies this install to the demo server, which keeps per-client
 * bandwidth and download stats. It's random per launch and means nothing
 * outside the demo.
 */
export const CLIENT_ID = `bd-${Math.random().toString(36).slice(2, 10)}`;
