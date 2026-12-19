import type { Span } from '@measuresh/react-native';
import { API_BASE, CLIENT_ID } from './config';
import { traceHeaders } from '../telemetry/measure';
import { streamHealth } from '../telemetry/streamHealth';
import type { Catalog, LiveMatch, MatchInfo, ScoreDelta } from './types';

export class ApiError extends Error {
  constructor(readonly status: number, readonly path: string) {
    super(`HTTP ${status} from ${path}`);
  }
}

/**
 * GET a JSON resource. Measure records the request itself (URL, status and
 * timing) on Android and iOS; we add a traceparent so the server's log line
 * can be matched to the trace.
 */
async function get<T>(path: string, parent?: Span, kind?: 'score'): Promise<T> {
  const started = Date.now();
  if (kind) streamHealth.scoreRequestStarted();
  try {
    const res = await fetch(`${API_BASE}${path}`, {
      headers: { 'x-client-id': CLIENT_ID, ...(parent ? traceHeaders(parent) : {}) },
    });
    if (!res.ok) throw new ApiError(res.status, path);
    const text = await res.text();
    if (kind) streamHealth.scoreResponse(text.length, Date.now() - started);
    return JSON.parse(text) as T;
  } finally {
    if (kind) streamHealth.scoreRequestFinished();
  }
}

export const api = {
  catalog: () => get<Catalog>('/matches'),
  match: (id: string) => get<MatchInfo>(`/matches/${id}`),
  /** The whole match, commentary and all. */
  live: (id: string, parent?: Span) => get<LiveMatch>(`/matches/${id}/live`, parent, 'score'),
  /** Only the balls after `since`, and when to ask again. */
  score: (id: string, since: number, parent?: Span) =>
    get<ScoreDelta>(`/matches/${id}/score?since=${since}`, parent, 'score'),
};
