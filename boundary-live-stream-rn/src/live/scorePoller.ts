import type { ScoreDelta } from '../api/types';

type Timer = ReturnType<typeof setTimeout>;

/**
 * Polls for score changes, politely:
 *
 * - One request at a time. The next one is scheduled only after the last one
 *   finished, so a slow server never ends up with a pile of requests from us.
 * - The server says when to ask again (`pollAfterMs`), and asks for less
 *   often when it's busy.
 * - Only what changed since the last ball we have (`since`), not the match.
 * - After a failure it waits longer each time, up to 30 seconds.
 */
export class ScorePoller {
  private since = 0;
  private timer: Timer | null = null;
  private running = false;
  private failures = 0;

  constructor(
    private readonly fetchDelta: (since: number) => Promise<ScoreDelta>,
    private readonly onDelta: (delta: ScoreDelta) => void,
    private readonly onError: (error: unknown, failures: number) => void,
    private readonly timers: { set: (fn: () => void, ms: number) => Timer; clear: (t: Timer) => void } = {
      set: (fn, ms) => setTimeout(fn, ms),
      clear: (t) => clearTimeout(t),
    },
  ) {}

  /** The last ball we have, to resume from after a pause. */
  get lastSeq() {
    return this.since;
  }

  /** Starts polling after the ball with sequence number `since`. */
  start(since: number) {
    this.since = since;
    this.running = true;
    this.schedule(0);
  }

  stop() {
    this.running = false;
    if (this.timer) this.timers.clear(this.timer);
    this.timer = null;
  }

  private schedule(ms: number) {
    if (!this.running) return;
    if (this.timer) this.timers.clear(this.timer);
    this.timer = this.timers.set(() => this.poll(), ms);
  }

  /** Exposed for tests. */
  async poll() {
    this.timer = null;
    let next: number;
    try {
      const delta = await this.fetchDelta(this.since);
      if (!this.running) return;
      this.failures = 0;
      if (delta.balls.length > 0) this.since = delta.balls[delta.balls.length - 1].seq;
      this.onDelta(delta);
      next = Math.max(1000, delta.pollAfterMs || 2000);
    } catch (error) {
      if (!this.running) return;
      this.failures++;
      this.onError(error, this.failures);
      next = Math.min(30_000, 2000 * 2 ** (this.failures - 1));
    }
    this.schedule(next);
  }
}
