import { memo } from 'react';
import { StyleSheet, Text, View } from 'react-native';
import type { ScoreSummary } from '../api/types';
import { colors } from './theme';

const phaseLabel: Record<ScoreSummary['phase'], string> = {
  powerplay: 'Powerplay',
  middle: 'Middle overs',
  death: 'Death overs',
  final_over: 'Final over',
  result: 'Result',
};

/** The score graphic over the video. Renders only when the score changes. */
export const ScoreBug = memo(function ScoreBug({ score, projection }: { score: ScoreSummary; projection: { projected: number; chance: number } | null }) {
  return (
    <View style={styles.bug}>
      <View style={styles.row}>
        <View style={styles.live}><Text style={styles.liveText}>{score.result ? 'FT' : 'LIVE'}</Text></View>
        <Text style={styles.team}>{score.batting}</Text>
        <Text style={styles.total}>{score.total.runs}/{score.total.wickets}</Text>
        <Text style={styles.overs}>({score.overs})</Text>
        <Text style={styles.phase}>{phaseLabel[score.phase]}</Text>
      </View>
      <Text style={styles.line}>
        {score.result ??
          `Need ${score.need} off ${score.ballsLeft} · RRR ${score.requiredRate.toFixed(1)}` +
            (projection ? ` · Projected ${projection.projected} · Win ${projection.chance}%` : '')}
      </Text>
    </View>
  );
});

const styles = StyleSheet.create({
  bug: { position: 'absolute', left: 8, right: 8, bottom: 8, backgroundColor: 'rgba(8,12,28,0.82)', borderRadius: 10, paddingHorizontal: 10, paddingVertical: 6 },
  row: { flexDirection: 'row', alignItems: 'center', gap: 8 },
  live: { backgroundColor: colors.live, borderRadius: 4, paddingHorizontal: 6, paddingVertical: 1 },
  liveText: { color: 'white', fontWeight: '800', fontSize: 11 },
  team: { color: colors.text, fontWeight: '800', fontSize: 16 },
  total: { color: colors.accent, fontWeight: '900', fontSize: 18 },
  overs: { color: colors.muted, fontSize: 13 },
  phase: { color: colors.muted, fontSize: 12, marginLeft: 'auto' },
  line: { color: colors.text, fontSize: 12, marginTop: 2 },
});
