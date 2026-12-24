import type { Attributes } from './measure';

/**
 * Counts what happened during a watch session and reports it as one
 * `stream_health` event every 30 seconds, instead of an event per poll or per
 * stall. One event per half minute is cheap to send and easy to chart.
 */
export class StreamHealth {
  private window = StreamHealth.emptyWindow();
  private totals = { rebuffers: 0, rebufferMs: 0, stalls: 0 };
  private inFlight = 0;
  private timer: ReturnType<typeof setInterval> | null = null;
  private watchStartedAt = 0;

  constructor(
    private readonly emit: (name: string, attributes: Attributes) => void,
    private readonly clock: () => number = Date.now,
    private readonly intervalMs = 30_000,
  ) {}

  private static emptyWindow() {
    return {
      rebuffers: 0,
      rebufferMs: 0,
      jsStalls: 0,
      jsStallMaxMs: 0,
      scoreRequests: 0,
      scoreBytes: 0,
      scoreMaxMs: 0,
      maxScoreInFlight: 0,
    };
  }

  start() {
    this.stop(false);
    this.window = StreamHealth.emptyWindow();
    this.totals = { rebuffers: 0, rebufferMs: 0, stalls: 0 };
    this.watchStartedAt = this.clock();
    this.timer = setInterval(() => this.flush(), this.intervalMs);
  }

  /** Sends the last partial window and a `watch_ended` summary. */
  stop(report = true) {
    if (this.timer) clearInterval(this.timer);
    const wasRunning = this.timer !== null;
    this.timer = null;
    if (!report || !wasRunning) return;
    this.flush();
    this.emit('watch_ended', {
      watch_seconds: Math.round((this.clock() - this.watchStartedAt) / 1000),
      rebuffer_count: this.totals.rebuffers,
      rebuffer_ms: this.totals.rebufferMs,
      js_stall_count: this.totals.stalls,
    });
  }

  get scoreRequestsInFlight() {
    return this.inFlight;
  }

  scoreRequestStarted() {
    this.inFlight++;
    this.window.scoreRequests++;
    this.window.maxScoreInFlight = Math.max(this.window.maxScoreInFlight, this.inFlight);
  }

  scoreResponse(bytes: number, ms: number) {
    this.window.scoreBytes += bytes;
    this.window.scoreMaxMs = Math.max(this.window.scoreMaxMs, ms);
  }

  scoreRequestFinished() {
    this.inFlight = Math.max(0, this.inFlight - 1);
  }

  rebuffered(ms: number) {
    this.window.rebuffers++;
    this.window.rebufferMs += ms;
    this.totals.rebuffers++;
    this.totals.rebufferMs += ms;
  }

  jsStalled(ms: number) {
    this.window.jsStalls++;
    this.window.jsStallMaxMs = Math.max(this.window.jsStallMaxMs, ms);
    this.totals.stalls++;
  }

  flush() {
    const w = this.window;
    this.window = StreamHealth.emptyWindow();
    this.window.maxScoreInFlight = this.inFlight;
    this.emit('stream_health', {
      rebuffer_count: w.rebuffers,
      rebuffer_ms: w.rebufferMs,
      js_stall_count: w.jsStalls,
      js_stall_max_ms: w.jsStallMaxMs,
      score_requests: w.scoreRequests,
      score_kb: Math.round(w.scoreBytes / 1024),
      score_max_ms: w.scoreMaxMs,
      score_max_in_flight: w.maxScoreInFlight,
    });
  }
}

let emitter: (name: string, attributes: Attributes) => void = () => {};

/** The app's one instance. `bindStreamHealth` connects it to Measure. */
export const streamHealth = new StreamHealth((name, attributes) => emitter(name, attributes));

export function bindStreamHealth(emit: (name: string, attributes: Attributes) => void) {
  emitter = emit;
}
