import 'package:flutter_test/flutter_test.dart';
import 'package:zync/core/media/media_controller.dart';
import 'package:zync/core/media/media_models.dart';
import 'package:zync/platform/media_controller_factory.dart';

void main() {
  group('NoOpMediaController', () {
    test('starts with empty state and completes control calls', () async {
      final controller = NoOpMediaController();

      expect(controller.currentState, const MediaState.empty());

      await controller.play();
      await controller.pause();
      await controller.next();
      await controller.previous();
      await controller.seek(const Duration(seconds: 12));

      expect(controller.currentState, const MediaState.empty());

      await controller.dispose();
    });

    test(
      'closes stateStream on dispose and tolerates repeat dispose',
      () async {
        final controller = NoOpMediaController();
        var streamDone = false;
        controller.stateStream.listen((_) {}, onDone: () => streamDone = true);

        await controller.dispose();
        await controller.dispose();

        expect(streamDone, isTrue);
      },
    );
  });

  group('createPlatformMediaController', () {
    test('returns a usable MediaController that can be disposed', () async {
      final controller = createPlatformMediaController();

      expect(controller.currentState, const MediaState.empty());
      await controller.dispose();
    });
  });
}
