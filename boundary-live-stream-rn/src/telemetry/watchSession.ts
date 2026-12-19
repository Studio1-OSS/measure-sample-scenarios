import { JsStallMonitor } from './jsStallMonitor';
import { PlaybackMonitor } from './playbackMonitor';
import { bindStreamHealth, streamHealth } from './streamHealth';
import { now, setTelemetryContext, startSpan, trackError, trackEvent, type Attributes, type Span } from './measure';

bindStreamHealth(trackEvent);

/** What's happening in the match right now, added to playback spans. */
let matchContext: Attributes = {};

export function updateMatchContext(values: Attributes) {
  matchContext = { ...matchContext, ...values };
  setTelemetryContext(values);
}

/**
 * Everything Measure records while someone watches a match:
 *
 * - `watch.session`: the whole visit. API requests made while watching carry
 *   its traceparent.
 * - `playback.startup` and `playback.rebuffer`, from the player's status.
 * - `js.stall`: whenever the JavaScript thread was blocked for 250 ms or more.
 *   Shorter stalls, from 100 ms, are counted in `stream_health`.
 * - `watch_started`, `stream_health` every 30 seconds, and `watch_ended`.
 */
export class WatchSession {
  readonly span: Span;
  readonly playback: PlaybackMonitor;
  private readonly stalls: JsStallMonitor;

  constructor(private readonly matchId: string) {
    this.span = startSpan('watch.session', { match_id: matchId });
    this.playback = new PlaybackMonitor(
      { startSpan, trackError, now },
      () => ({ ...matchContext, score_requests_in_flight: streamHealth.scoreRequestsInFlight }),
      (ms) => streamHealth.rebuffered(ms),
    );
    // Every stall of 100 ms or more is counted in stream_health. The long
    // ones, 250 ms or more, also get their own span.
    this.stalls = new JsStallMonitor((lagMs, startedAtMs) => {
      streamHealth.jsStalled(Math.round(lagMs));
      if (lagMs >= 250) {
        startSpan('js.stall', { ...matchContext, lag_ms: Math.round(lagMs), screen: 'Watch' }, startedAtMs).end();
      }
    }, now);
  }

  start() {
    trackEvent('watch_started', { match_id: this.matchId });
    streamHealth.start();
    this.stalls.start();
    this.playback.opened(this.matchId);
  }

  stop() {
    this.playback.closed();
    this.stalls.stop();
    streamHealth.stop();
    this.span.end();
  }
}
