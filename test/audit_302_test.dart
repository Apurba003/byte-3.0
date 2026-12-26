// Byte 3.0 (Apu video 23 Dec): Radhimaa khatam -> Veezha Veera 0:00
// aaya -> 1-2 sec mein Radhimaa wapas 0:00 se repeat. Do raaste:
// (1) element purani file baja raha tha aur 5s refresh owner-correction
//     UI/queue ko PEECHE purane gaane par le gaya (repeat official ho gaya);
// (2) radio queue mein A,B,A-duplicate tha aur B ke baad advance
//     duplicate par land karke A phir baja diya.
// Dono mein asal nateeja ek hi: dusra gaana nahi, pehla repeat.
import 'package:byte/core/models.dart';
import 'package:byte/player/byte_handler.dart';
import 'package:byte/player/queue.dart' as q;
import 'package:byte/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'helpers.dart';

Item s(String id, String title, {int dur = 200}) => Item(
      kind: ItemKind.song,
      id: id,
      title: title,
      artists: const [ArtistRef('Sai Abhyankkar')],
      durationSec: dur,
    );

void main() {
  late Services sv;
  late ByteAudioHandler p;
  setUp(() async {
    sv = await makeServices();
    p = sv.player;
    p.webLockMode = true;
    p.pageHidden = () => false;
    p.queueModel.setShuffle(false);
    p.queueModel.repeat = q.RepeatMode.off;
    sv.settings.autoplay = false;
    sv.settings.normalizeVolume = false;
    sv.settings.verifyStreams = false;
    fakeAudio.durationFor = (_) => const Duration(seconds: 200);
    p.webSilenceAll = () {};
    p.retryBackoff = (_) => Duration.zero;
    p.maxAttempts = 3;
    p.webAudioState = () {
      if (fakeAudio.players.isEmpty) return null;
      final deck = fakeAudio.players.values.first;
      return (
        posMs: 0,
        paused: !deck.playing,
        readyState: 4,
        src: deck.uri ?? '',
      );
    };
  });
  tearDown(() async => p.stop());

  Future<void> until(bool Function() ok, String what) async {
    final end = DateTime.now().add(const Duration(seconds: 15));
    while (!ok()) {
      if (DateTime.now().isAfter(end)) fail('timeout $what');
      await Future<void>.delayed(const Duration(milliseconds: 25));
    }
  }

  bool sounding(String part) => fakeAudio.players.values
      .any((x) => x.playing && (x.uri?.contains(part) ?? false));

  test('video sequence: refresh UI ko peeche purane gaane par nahi le jata',
      () async {
    await p.playItems([
      s('vidAAAAAAA1', 'Radhimaa [From "Think Indie"]'),
      s('vidBBBBBBB2', 'Veezha Veera (From "O.M.")'),
      s('vidCCCCCCC3', 'Pasoori'),
    ]);
    await until(() => sounding('/vidAAAAAAA1/'), 'Radhimaa sounds');
    await p.seek(const Duration(milliseconds: 199500));
    await until(() => p.current.value?.id == 'vidBBBBBBB2', 'Veezha UI');
    await until(() => sounding('/vidBBBBBBB2/'), 'Veezha sounds');
    // Video wala pal: element asal mein purani Radhimaa file 0:01 se
    // baja raha hai (src switch nahi hua / wrong link), UI Veezha par hai.
    p.webAudioState = () => (
          posMs: 1000,
          paused: false,
          readyState: 4,
          src: 'https://media.example/vidAAAAAAA1/140?expire=1',
        );
    p.refreshNowState();
    expect(p.current.value?.id, 'vidBBBBBBB2',
        reason: 'refresh peeche jump karke Radhimaa repeat official na kare');
    expect(p.queueModel.position, 1, reason: 'queue peeche nahi');
    // Recovery: purana gaana silent, Veezha fresh load hokar baje.
    p.webAudioState = () {
      if (fakeAudio.players.isEmpty) return null;
      final deck = fakeAudio.players.values.first;
      return (
        posMs: 0,
        paused: !deck.playing,
        readyState: 4,
        src: deck.uri ?? '',
      );
    };
    await until(() => sounding('/vidBBBBBBB2/'), 'Veezha recovery sounds');
    expect(p.current.value?.id, 'vidBBBBBBB2');
  }, timeout: const Timeout(Duration(seconds: 60)));

  test('radio duplicate A,B,A: B ke baad A repeat nahi, C baje', () async {
    await p.playItems([
      s('vidAAAAAAA1', 'Radhimaa [From "Think Indie"]', dur: 260),
      s('vidBBBBBBB2', 'Veezha Veera (From "O.M.")', dur: 237),
      // Same recording, dusra id/title variant (radio refill duplicate).
      s('vidAAAAAAA9', 'Radhimaa (From Think Indie) - Official Audio',
          dur: 259),
      s('vidCCCCCCC3', 'Pasoori'),
    ]);
    await until(() => sounding('/vidAAAAAAA1/'), 'Radhimaa sounds');
    await p.seek(const Duration(milliseconds: 199500));
    await until(() => sounding('/vidBBBBBBB2/'), 'Veezha sounds');
    await p.seek(const Duration(milliseconds: 199500));
    await until(() => p.current.value?.id != 'vidBBBBBBB2', 'advance');
    expect(p.current.value?.id, 'vidCCCCCCC3',
        reason: 'ek gaana pehle wala duplicate phir repeat na ho');
    await until(() => sounding('/vidCCCCCCC3/'), 'Pasoori sounds');
  }, timeout: const Timeout(Duration(seconds: 60)));
}
