import 'dart:ui';

import 'package:bonfire/bonfire.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  group('TileComponent.insetSourceRect', () {
    test('trims half a texel from a tileset cell', () {
      // A 32x32 cell at column 1, row 2 of a 256x256 atlas.
      final source = Rect.fromLTWH(32, 64, 32, 32);
      final image = Rect.fromLTWH(0, 0, 256, 256);

      final rect = TileComponent.insetSourceRect(source, image);

      expect(rect.left, 32.5);
      expect(rect.top, 64.5);
      expect(rect.right, 63.5);
      expect(rect.bottom, 95.5);
    });

    test('leaves a sprite that fills the whole image untouched', () {
      // No atlas: there is no neighbouring cell to bleed from.
      final image = Rect.fromLTWH(0, 0, 64, 64);

      expect(TileComponent.insetSourceRect(image, image), image);
    });

    test('does nothing when the inset is zero', () {
      final source = Rect.fromLTWH(32, 64, 32, 32);
      final image = Rect.fromLTWH(0, 0, 256, 256);

      expect(
        TileComponent.insetSourceRect(source, image, inset: 0),
        source,
      );
    });

    test('never eats more than a quarter of a tiny cell', () {
      // A 1x1 cell: a full half texel per side would invert the rect.
      final source = Rect.fromLTWH(7, 9, 1, 1);
      final image = Rect.fromLTWH(0, 0, 16, 16);

      final rect = TileComponent.insetSourceRect(source, image);

      expect(rect.width, 0.5);
      expect(rect.height, 0.5);
      expect(rect.left, 7.25);
      expect(rect.top, 9.25);
    });
  });

  group('TileComponent.nominalRect', () {
    test('draws on the nominal area when the layer is pixel perfect', () {
      // applyBleedingPixel grew a 32x32 tile by 1.28 px and moved it back by
      // half of that, so the art belongs in the middle.
      final rect = TileComponent.nominalRect(
        Vector2(33.28, 33.28),
        Vector2(32, 32),
        pixelPerfect: true,
      );

      expect(rect.left, closeTo(0.64, 1e-6));
      expect(rect.top, closeTo(0.64, 1e-6));
      expect(rect.width, closeTo(32, 1e-6));
      expect(rect.height, closeTo(32, 1e-6));
    });

    test('keeps the expanded area when the layer is not pixel perfect', () {
      final rect = TileComponent.nominalRect(
        Vector2(33.28, 33.28),
        Vector2(32, 32),
        pixelPerfect: false,
      );

      // `Vector2` stores float32, so compare with that precision.
      expect(rect.left, 0);
      expect(rect.top, 0);
      expect(rect.width, closeTo(33.28, 1e-4));
      expect(rect.height, closeTo(33.28, 1e-4));
    });

    test('is a no-op when there was no bleeding', () {
      final rect = TileComponent.nominalRect(
        Vector2(32, 32),
        Vector2(32, 32),
        pixelPerfect: true,
      );

      expect(rect, Rect.fromLTWH(0, 0, 32, 32));
    });
  });
}
