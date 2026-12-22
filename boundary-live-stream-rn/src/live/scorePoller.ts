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
  private inFlight = false;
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

  /** Starts polling after the ball with sequence number `since`. */
  start(since: number) {
    this.since = since;
    this.resume();
  }

  /** Starts again after `stop`, from the last ball we have. */
  resume() {
    this.running = true;
    // A request sent before the pause may still be out. It schedules the
    // next one when it finishes; starting another here would make two.
    if (!this.inFlight) this.schedule(0);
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

  private async poll() {
    this.timer = null;
    this.inFlight = true;
    const askedSince = this.since;
    let next: number;
    try {
      const delta = await this.fetchDelta(askedSince);
      this.inFlight = false;
      if (!this.running) return;
      this.failures = 0;
      // `start` may have moved us to another ball while we waited. Then this
      // answer is about the old position: drop it and ask again.
      if (this.since !== askedSince) return this.schedule(0);
      if (delta.balls.length > 0) this.since = delta.balls[delta.balls.length - 1].seq;
      next = Math.max(1000, delta.pollAfterMs || 2000);
      this.onDelta(delta);
    } catch (error) {
      this.inFlight = false;
      if (!this.running) return;
      this.failures++;
      next = Math.min(30_000, 2000 * 2 ** (this.failures - 1));
      this.onError(error, this.failures);
    }
    this.schedule(next);
  }
}
