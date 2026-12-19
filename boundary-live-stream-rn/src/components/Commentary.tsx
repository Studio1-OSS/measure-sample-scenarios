import { ScrollView, StyleSheet, Text } from 'react-native';
import type { Ball } from '../api/types';
import { BallRow } from './BallRow';
import { colors } from './theme';

/** Ball-by-ball commentary, newest first, both innings. */
export function Commentary({ balls }: { balls: Ball[] }) {
  return (
    <ScrollView contentContainerStyle={styles.list}>
      {balls.map((ball) => (
        <BallRow key={ball.seq} ball={ball} />
      ))}
      <Text style={styles.end}>Start of the match</Text>
    </ScrollView>
  );
}

const styles = StyleSheet.create({
  list: { paddingHorizontal: 16, paddingBottom: 40 },
  end: { color: colors.muted, textAlign: 'center', paddingVertical: 16 },
});
