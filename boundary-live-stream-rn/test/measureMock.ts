// Jest stand-in for @measuresh/react-native, which needs the native SDK.
export enum SpanStatus { Unset = 0, Ok = 1, Error = 2 }
export class MeasureConfig { constructor(_options: object = {}) {} }
export const Measure = {
  init: async () => {},
  onShake: () => {},
  getCurrentTime: () => Date.now(),
  startSpan: () => { throw new Error('not used in tests'); },
  startSpanWithTimestamp: () => { throw new Error('not used in tests'); },
  trackEvent: async () => {},
  trackScreenView: async () => {},
  trackError: async () => {},
  launchBugReport: async () => {},
  getTraceParentHeaderKey: () => 'traceparent',
  getTraceParentHeaderValue: () => '',
};
export type Span = any;
export type ValidAttributeValue = string | number | boolean;
