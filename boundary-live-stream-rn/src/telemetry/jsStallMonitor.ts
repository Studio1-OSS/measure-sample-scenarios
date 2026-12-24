/**
 * Notices when the JavaScript thread is blocked.
 *
 * A timer asks to run every `intervalMs`. If it runs much later than asked,
 * something held the JS thread for that long: rendering, JSON parsing or our
 * own code. While the JS thread is blocked, taps, the score overlay and the
 * player controls can't respond, even though the video keeps playing on the
 * native side.
 *
 * Measure records ANRs and app hangs on the main thread. A blocked JS thread
 * in React Native is neither, so the app measures it itself.
 */
export class JsStallMonitor {
  private timer: ReturnType<typeof setTimeout> | null = null;
  private expectedAt = 0;

  constructor(
    private readonly onStall: (lagMs: number, startedAtMs: number) => void,
    private readonly clock: () => number = Date.now,
    private readonly intervalMs = 100,
    private readonly thresholdMs = 100,
  ) {}

  start() {
    this.stop();
    this.schedule();
  }

  stop() {
    if (this.timer) clearTimeout(this.timer);
    this.timer = null;
  }

  private schedule() {
    this.expectedAt = this.clock() + this.intervalMs;
    this.timer = setTimeout(() => this.tick(), this.intervalMs);
  }

  /** Exposed for tests. */
  tick() {
    const lag = this.clock() - this.expectedAt;
    if (lag >= this.thresholdMs) this.onStall(lag, this.expectedAt);
    if (this.timer !== null) this.schedule();
  }
}
