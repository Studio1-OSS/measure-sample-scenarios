import { StyleSheet, Text, View } from 'react-native';
import { colors } from './theme';

/** Win probability for the chasing team after every ball, as bars. */
export function WinChart({ history, team }: { history: { seq: number; value: number | null }[]; team: string }) {
  const points = history.filter((p): p is { seq: number; value: number } => p.value !== null);
  const latest = points.at(-1)?.value;
  return (
    <View style={styles.wrap}>
      <Text style={styles.title}>{team} win probability{latest !== undefined ? `: ${latest}%` : ''}</Text>
      <View style={styles.chart}>
        <View style={styles.mid} />
        {points.map((p) => (
          <View key={p.seq} style={styles.slot}>
            <View style={[styles.bar, { height: `${p.value}%`, backgroundColor: p.value >= 50 ? colors.good : colors.live }]} />
          </View>
        ))}
      </View>
      <Text style={styles.caption}>One bar per ball of the chase. The line is 50%.</Text>
    </View>
  );
}

const styles = StyleSheet.create({
  wrap: { padding: 16, gap: 10 },
  title: { color: colors.text, fontWeight: '800', fontSize: 16 },
  chart: { height: 180, flexDirection: 'row', alignItems: 'flex-end', backgroundColor: colors.card, borderRadius: 12, padding: 8, gap: 1 },
  mid: { position: 'absolute', left: 8, right: 8, bottom: 98, height: 1, backgroundColor: colors.border },
  slot: { flex: 1, height: '100%', justifyContent: 'flex-end' },
  bar: { width: '100%', borderTopLeftRadius: 2, borderTopRightRadius: 2 },
  caption: { color: colors.muted, fontSize: 12 },
});
