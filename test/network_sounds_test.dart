import 'package:fluffychat/utils/network_sounds.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('channel ids are stable Android-safe slugs', () {
    expect(NetworkSounds.channelId('WhatsApp'), 'net_whatsapp');
    expect(NetworkSounds.channelId('Google Messages'), 'net_google_messages');
    expect(NetworkSounds.channelId('X (Twitter)'), 'net_x_twitter_');
  });
}
