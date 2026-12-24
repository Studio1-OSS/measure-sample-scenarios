import { Platform } from 'react-native';
import {
  Measure,
  MeasureConfig,
  SpanStatus,
  type Span,
  type ValidAttributeValue,
} from '@measuresh/react-native';

export type Attributes = Record<string, ValidAttributeValue>;

/** Measure's SDK is native. The web build (used for screenshots) skips it. */
export const measureEnabled = Platform.OS === 'android' || Platform.OS === 'ios';

/**
 * Attributes added to every span and event, such as the match phase. Measure
 * adds the app version, device and network itself, and the Expo update ID
 * when the app runs an over-the-air update.
 */
const context: Attributes = {};

export function setTelemetryContext(values: Attributes) {
  Object.assign(context, values);
}

export function initMeasure() {
  if (!measureEnabled) return;
  // The native SDKs start first (the Expo plugin adds them to MainApplication
  // and AppDelegate). This connects the JavaScript side to them.
  Measure.init({ config: new MeasureConfig({}) })
    .then(() => Measure.onShake({ handler: () => reportProblem('shake') }))
    .catch(() => {});
}

export function now(): number {
  return measureEnabled ? Measure.getCurrentTime() : Date.now();
}

export function startSpan(name: string, attributes: Attributes = {}, startedAtMs?: number): Span {
  if (!measureEnabled) return new NoopSpan();
  const span =
    startedAtMs === undefined
      ? Measure.startSpan({ name })
      : Measure.startSpanWithTimestamp({ name, timestampMs: startedAtMs });
  return span.setAttributes({ ...context, ...attributes });
}

export function trackEvent(name: string, attributes: Attributes = {}) {
  if (!measureEnabled) return;
  Measure.trackEvent({ name, attributes: { ...context, ...attributes } }).catch(() => {});
}

export function trackScreenView(screenName: string) {
  if (!measureEnabled) return;
  Measure.trackScreenView({ screenName }).catch(() => {});
}

export function trackError(error: unknown, attributes: Attributes = {}) {
  if (!measureEnabled) return;
  Measure.trackError({ error, attributes: { ...context, ...attributes } }).catch(() => {});
}

/** The W3C traceparent header for a span, for requests made inside it. */
export function traceHeaders(span: Span): Record<string, string> {
  if (!measureEnabled || span instanceof NoopSpan) return {};
  return { [Measure.getTraceParentHeaderKey()]: Measure.getTraceParentHeaderValue({ span }) };
}

/** Opens Measure's bug report screen, with the session attached. */
export function reportProblem(source: string, attributes: Attributes = {}) {
  if (!measureEnabled) return;
  Measure.launchBugReport({ attributes: { ...context, ...attributes, source } }).catch(() => {});
}

export { SpanStatus };
export type { Span };

/** Stands in for a span where Measure isn't available. */
class NoopSpan implements Span {
  traceId = '';
  spanId = '';
  parentId = undefined;
  isSampled = false;
  private ended = false;
  setStatus() { return this; }
  setParent() { return this; }
  setCheckpoint() { return this; }
  setName() { return this; }
  setAttribute() { return this; }
  setAttributes() { return this; }
  removeAttribute() { return this; }
  end() { this.ended = true; return this; }
  hasEnded() { return this.ended; }
  getDuration() { return 0; }
}
