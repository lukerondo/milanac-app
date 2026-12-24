import 'package:flutter_test/flutter_test.dart';
import 'package:milanac/features/home/home_page.dart';

void main() {
  test('quanto manca alla prossima partita, in giorni italiani', () {
    final now = DateTime.utc(2027, 1, 4, 23, 50);
    expect(countdownLabel(now, DateTime.utc(2027, 1, 4, 23, 55)), 'Stasera');
    expect(countdownLabel(now, DateTime.utc(2027, 1, 5, 0, 10)), 'Domani');
    expect(
      countdownLabel(now, DateTime.utc(2027, 1, 7, 21, 30)),
      'Tra 3 giorni',
    );
    expect(
      countdownLabel(DateTime.utc(2027, 1, 9, 9), DateTime.utc(2027, 1, 9, 15)),
      'Oggi',
    );
    // A cavallo del cambio dell'ora (fine marzo) contano i giorni del calendario.
    expect(
      countdownLabel(
        DateTime.utc(2027, 3, 27, 22),
        DateTime.utc(2027, 3, 29, 21, 30),
      ),
      'Tra 2 giorni',
    );
  });
}
