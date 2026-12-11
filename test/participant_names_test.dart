import 'package:fluffychat/utils/participant_names.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('first names, full name on clash, phone numbers kept whole', () {
    expect(
      shortParticipantNames([
        'Gina Smith',
        'Angela Long',
        'Mike Jones',
        'Mike Brown',
        '+1 801-555-0100',
      ]),
      ['+1 801-555-0100', 'Angela', 'Gina', 'Mike Brown', 'Mike Jones'],
    );
  });

  test('fits as many names as the width allows', () {
    final names = ['Ang', 'Gina', 'Mike', 'Sarah'];
    expect(
      fitParticipantNames('You', names, (_) => true),
      'You, Ang, Gina, Mike, Sarah',
    );
    expect(
      fitParticipantNames('You', names, (t) => t.length <= 24),
      'You, Ang, Gina, +2 more',
    );
    expect(fitParticipantNames('You', names, (t) => t.length <= 5), isNull);
  });
}
