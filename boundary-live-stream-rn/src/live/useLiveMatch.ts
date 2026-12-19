import { useEffect, useState } from 'react';
import { api } from '../api/client';
import type { LiveMatch } from '../api/types';
import { SpanStatus, startSpan, trackError, type Span } from '../telemetry/measure';

/**
 * Keeps the whole match up to date while the Watch screen is open: score,
 * scorecards, commentary and win probability, fetched together every second.
 */
export function useLiveMatch(id: string, session?: Span) {
  const [match, setMatch] = useState<LiveMatch | null>(null);
  const [error, setError] = useState<string | null>(null);

  useEffect(() => {
    let cancelled = false;
    const load = startSpan('match.load', { match_id: id });
    const refresh = async (first = false) => {
      try {
        const next = await api.live(id, session);
        if (cancelled) return;
        setMatch(next);
        setError(null);
        if (first) load.setStatus(SpanStatus.Ok).end();
      } catch (e) {
        if (first) load.setStatus(SpanStatus.Error).end();
        if (!cancelled) setError('Live score unavailable. Retrying…');
        trackError(e, { match_id: id, step: 'score_refresh' });
      }
    };
    refresh(true);
    const timer = setInterval(() => refresh(), 1000);
    return () => {
      cancelled = true;
      clearInterval(timer);
      if (!load.hasEnded()) load.end();
    };
  }, [id, session]);

  return { match, error };
}
