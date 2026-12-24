import { memo } from 'react';
import { StyleSheet, Text, View } from 'react-native';
import type { Ball } from '../api/types';
import { colors } from './theme';

function chip(ball: Ball) {
  if (ball.wicket) return { label: 'W', bg: colors.wicket };
  if (ball.runs === 6) return { label: '6', bg: colors.six };
  if (ball.runs === 4) return { label: '4', bg: colors.four };
  return { label: String(ball.runs), bg: colors.cardHigh };
}

/** One ball of commentary. A ball never changes once bowled, so it renders once. */
export const BallRow = memo(function BallRow({ ball }: { ball: Ball }) {
  const c = chip(ball);
  return (
    <View style={styles.row}>
      <View style={styles.left}>
        <Text style={styles.over}>{ball.over}.{ball.ball}</Text>
        <View style={[styles.chip, { backgroundColor: c.bg }]}><Text style={styles.chipText}>{c.label}</Text></View>
      </View>
      <View style={styles.body}>
        <Text style={styles.text}>{ball.text}</Text>
        <Text style={styles.meta}>
          {ball.speedKph} km/h · {ball.pitch.length}, {ball.pitch.line} · {ball.total.runs}/{ball.total.wickets}
          {ball.winProbability !== null ? ` · win ${ball.winProbability}%` : ''}
        </Text>
      </View>
    </View>
  );
});

const styles = StyleSheet.create({
  row: { flexDirection: 'row', gap: 12, paddingVertical: 10, borderBottomWidth: StyleSheet.hairlineWidth, borderBottomColor: colors.border },
  left: { alignItems: 'center', width: 40, gap: 4 },
  over: { color: colors.muted, fontSize: 12, fontVariant: ['tabular-nums'] },
  chip: { width: 28, height: 28, borderRadius: 14, alignItems: 'center', justifyContent: 'center' },
  chipText: { color: 'white', fontWeight: '800' },
  body: { flex: 1, gap: 3 },
  text: { color: colors.text, fontSize: 14, lineHeight: 19 },
  meta: { color: colors.muted, fontSize: 12 },
});
