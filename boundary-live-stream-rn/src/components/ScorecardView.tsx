import { ScrollView, StyleSheet, Text, View } from 'react-native';
import type { Scorecard } from '../api/types';
import { colors } from './theme';

export function ScorecardView({ cards }: { cards: Scorecard[] }) {
  return (
    <ScrollView contentContainerStyle={styles.page}>
      {cards.map((card) => (
        <View key={card.innings} style={styles.card}>
          <Text style={styles.title}>{card.team} {card.total.runs}/{card.total.wickets} ({card.overs})</Text>
          <Row cells={['Batter', 'R', 'B', '4s', '6s']} header />
          {card.batting.map((b) => (
            <View key={b.name}>
              <Row cells={[b.name, b.runs, b.balls, b.fours, b.sixes]} />
              <Text style={styles.out}>{b.out ?? 'not out'}</Text>
            </View>
          ))}
          <View style={styles.gap} />
          <Row cells={['Bowler', 'O', 'R', 'W', 'Econ']} header />
          {card.bowling.map((b) => (
            <Row key={b.name} cells={[b.name, b.overs, b.runs, b.wickets, b.economy.toFixed(1)]} />
          ))}
        </View>
      ))}
    </ScrollView>
  );
}

function Row({ cells, header }: { cells: (string | number)[]; header?: boolean }) {
  return (
    <View style={styles.row}>
      {cells.map((c, i) => (
        <Text key={i} style={[i === 0 ? styles.first : styles.cell, header && styles.header]}>{c}</Text>
      ))}
    </View>
  );
}

const styles = StyleSheet.create({
  page: { padding: 16, gap: 16 },
  card: { backgroundColor: colors.card, borderRadius: 14, padding: 14 },
  title: { color: colors.text, fontWeight: '800', fontSize: 16, marginBottom: 8 },
  row: { flexDirection: 'row', paddingVertical: 4 },
  first: { flex: 1, color: colors.text, fontSize: 13 },
  cell: { width: 40, textAlign: 'right', color: colors.text, fontSize: 13, fontVariant: ['tabular-nums'] },
  header: { color: colors.muted, fontWeight: '700' },
  out: { color: colors.muted, fontSize: 11, marginBottom: 2 },
  gap: { height: 10 },
});
