export type TeamInfo = { code: string; name: string; color: string };

export type Total = { runs: number; wickets: number };

export type Ball = {
  seq: number;
  innings: 1 | 2;
  over: number; // 0-based
  ball: number; // 1-6
  batter: string;
  bowler: string;
  runs: number;
  wicket: boolean;
  wicketKind?: string;
  text: string;
  total: Total;
  winProbability: number | null;
  speedKph: number;
  pitch: { line: string; length: string };
  wagon: { angle: number; distance: number } | null;
};

export type Phase = 'powerplay' | 'middle' | 'death' | 'final_over' | 'result';

export type ScoreSummary = {
  seq: number;
  batting: string;
  total: Total;
  overs: string;
  target: number;
  need: number;
  ballsLeft: number;
  requiredRate: number;
  winProbability: number | null;
  phase: Phase;
  result: string | null;
};

export type MatchInfo = {
  id: string;
  title: string;
  venue: string;
  status: 'live' | 'upcoming' | 'completed';
  teams: TeamInfo[];
  streamUrl: string;
};

export type Scorecard = {
  innings: 1 | 2;
  team: string;
  against: string;
  total: Total;
  overs: string;
  batting: { name: string; runs: number; balls: number; fours: number; sixes: number; out: string | null }[];
  bowling: { name: string; overs: string; runs: number; wickets: number; economy: number }[];
};

/** GET /matches/:id/live — the whole match in one response. */
export type LiveMatch = MatchInfo & {
  score: ScoreSummary;
  scorecards: Scorecard[];
  commentary: Ball[]; // newest first
  winProbabilityHistory: { seq: number; value: number | null }[];
};

/** GET /matches/:id/score?since= — only what changed. */
export type ScoreDelta = {
  score: ScoreSummary;
  balls: Ball[]; // oldest first
  /** When the server wants to be asked again. Longer when it's busy. */
  pollAfterMs: number;
};

export type Catalog = {
  live: (MatchInfo & { score: ScoreSummary })[];
  upcoming: { id: string; title: string; teams: string[]; startsAt: string; status: 'upcoming' }[];
};
